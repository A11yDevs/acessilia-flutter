import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acessilia_app/src/data/notification_stream.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Etapa 8 (cliente): parser/cliente SSE de notificações, telas
/// dedicadas forbidden/not_found vindas com 403/404 e semântica/
/// foco das telas novas (subjects/forbidden/not_found) a partir das
/// fixtures geradas do servidor real.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('SseParser', () {
    test('frame partido em chunks, heartbeat e vários frames juntos', () {
      final parser = SseParser();
      expect(parser.addChunk(': keep-alive\n\n'), isEmpty);
      expect(parser.addChunk('event: notifi'), isEmpty);
      final events = parser.addChunk(
        'cation\ndata: {"id":"1","type":"notification",'
        '"title":"Nova solicitação","message":"Aluno solicitou"}\n\n'
        'event: CONNECTED\ndata: {"type":"CONNECTED"}\n\n',
      );
      expect(events, hasLength(2));
      expect(events.first.type, 'notification');
      expect(events.first.id, '1');
      expect(
        events.first.announcement,
        'Nova notificação: Nova solicitação. Aluno solicitou',
      );
      // CONNECTED não anuncia nada.
      expect(events.last.announcement, isNull);
    });

    test('dupla codificação antiga e payload inválido são descartados', () {
      final parser = SseParser();
      // Formato quebrado pré-etapa-8: data era uma string escapada.
      expect(
        parser.addChunk('data: "event: x\\ndata: {\\"a\\":1}\\n\\n"\n\n'),
        isEmpty,
      );
      expect(parser.addChunk('data: não-é-json\n\n'), isEmpty);
      // O próximo evento válido continua chegando.
      final events = parser.addChunk(
        'event: notification\ndata: {"type":"notification","title":"Ok"}\n\n',
      );
      expect(events.single.title, 'Ok');
    });

    test('data em várias linhas junta antes de decodificar', () {
      final parser = SseParser();
      final events = parser.addChunk(
        'event: notification\ndata: {"type":"notification",\ndata: "title":"T"}\n\n',
      );
      expect(events.single.title, 'T');
    });
  });

  group('NotificationStreamClient', () {
    test('conecta com Bearer, entrega e deduplica por id', () async {
      http.Request? sent;
      final client = MockClient.streaming((request, bodyStream) async {
        sent = request as http.Request;
        final body = Stream<List<int>>.fromIterable([
          utf8.encode(
            'event: CONNECTED\ndata: {"type":"CONNECTED","id":"c1"}\n\n',
          ),
          utf8.encode(
            'event: notification\ndata: {"id":"9","type":"notification",'
            '"title":"Nova solicitação","message":"Aluno solicitou"}\n\n',
          ),
          // Reentrega do mesmo id: não anuncia de novo.
          utf8.encode(
            'event: notification\ndata: {"id":"9","type":"notification",'
            '"title":"Nova solicitação","message":"Aluno solicitou"}\n\n',
          ),
        ]);
        return http.StreamedResponse(body, 200);
      });
      final streamClient = NotificationStreamClient(
        baseUrl: 'http://localhost:8080',
        httpClient: client,
        tokenProvider: () async => 'token-da-sessao',
        tokenCheckInterval: const Duration(hours: 1),
      );
      final received = <NotificationEvent>[];
      streamClient.start(received.add);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      streamClient.stop();

      expect(sent?.url.path, '/api/v1/notifications/stream');
      expect(sent?.headers['authorization'], 'Bearer token-da-sessao');
      expect(sent?.headers['accept'], 'text/event-stream');
      expect(received.map((e) => e.type), ['CONNECTED', 'notification']);
      expect(received.last.announcement, contains('Nova solicitação'));
    });

    test('sem token não conecta; com login depois, conecta', () async {
      var connections = 0;
      String? token;
      final client = MockClient.streaming((request, bodyStream) async {
        connections++;
        return http.StreamedResponse(
          Stream<List<int>>.fromIterable([
            utf8.encode('event: CONNECTED\ndata: {"type":"CONNECTED"}\n\n'),
          ]),
          200,
        );
      });
      final streamClient = NotificationStreamClient(
        baseUrl: 'http://localhost:8080',
        httpClient: client,
        tokenProvider: () async => token,
        tokenCheckInterval: const Duration(hours: 1),
        idleRetryDelay: const Duration(milliseconds: 50),
      );
      final received = <NotificationEvent>[];
      streamClient.start(received.add);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(connections, 0);
      expect(received, isEmpty);

      token = 'token-novo';
      await Future<void>.delayed(const Duration(milliseconds: 200));
      streamClient.stop();
      expect(connections, 1);
      expect(received.single.type, 'CONNECTED');
    });
  });

  group('fetchScreen com tela dedicada de erro', () {
    Map<String, dynamic> errorPayload(String screenId, String title) =>
        <String, dynamic>{
          'screenId': screenId,
          'title': title,
          'rfwtxt': 'import core.widgets;\nwidget root = Text(text: "x");',
          'initialData': <String, dynamic>{
            'state': 'error',
            'errorKind': screenId,
          },
        };

    test('403 forbidden e 404 not_found viram tela, sem cache', () async {
      for (final (status, screenId, title) in [
        (403, 'forbidden', 'Acesso não permitido'),
        (404, 'not_found', 'Não encontrado'),
      ]) {
        final repository = RfwRepository(
          baseUrl: 'http://localhost:8080',
          httpClient: MockClient(
            (request) async =>
                http.Response(jsonEncode(errorPayload(screenId, title)), status),
          ),
        );
        final result = await repository.fetchScreen('admin_users');
        expect(result.screen.screenId, screenId);
        expect(result.screen.title, title);
        expect(result.isFromCache, isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getKeys().where((k) => k.startsWith('rfw_cache_')),
          isEmpty,
          reason: 'tela de erro não pode ir para o cache',
        );
      }
    });

    test('403 genérico (sem tela) continua sendo negativa explícita',
        () async {
      final repository = RfwRepository(
        baseUrl: 'http://localhost:8080',
        httpClient: MockClient(
          (request) async =>
              http.Response('{"error":"Permissão negada"}', 403),
        ),
      );
      expect(
        repository.fetchScreen('admin_users'),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('precisa entrar'),
          ),
        ),
      );
    });
  });

  group('semântica e foco das telas novas (fixtures do servidor)', () {
    Map<String, dynamic> fixturePayload(String screenId) {
      final file = File('test/fixtures/sdui_screens.json');
      final doc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      for (final raw in doc['screens'] as List<dynamic>) {
        final screen = raw as Map<String, dynamic>;
        if (screen['screenId'] == screenId) {
          return (screen['variants'] as Map<String, dynamic>)['ready']
              as Map<String, dynamic>;
        }
      }
      fail('fixture sem a tela $screenId');
    }

    Future<void> pumpScreen(
      WidgetTester tester,
      String screenId, {
      int status = 200,
    }) async {
      final payload = fixturePayload(screenId);
      final repository = RfwRepository(
        baseUrl: 'http://localhost:8080',
        httpClient: MockClient(
          (request) async => http.Response(jsonEncode(payload), status),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: RfwScreenPage(screenId: screenId, repository: repository),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('forbidden: heading, mensagem uma vez e saídas focáveis',
        (tester) async {
      await pumpScreen(tester, 'forbidden', status: 403);
      expect(find.text('Acesso não permitido'), findsWidgets);
      expect(
        find.textContaining('Você não tem permissão para acessar esta tela'),
        findsOneWidget,
      );
      expect(find.text('Ir para o painel'), findsOneWidget);
      expect(find.text('Voltar'), findsOneWidget);
      // Sem loop de retry: repetir não muda a permissão.
      expect(find.text('Tentar novamente'), findsNothing);
      // Tab alcança as saídas (foco de teclado operável).
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, isNotNull);
    });

    testWidgets('not_found: heading, mensagem uma vez e saídas focáveis',
        (tester) async {
      await pumpScreen(tester, 'not_found', status: 404);
      expect(find.text('Não encontrado'), findsWidgets);
      expect(
        find.textContaining('não existe ou foi movido'),
        findsOneWidget,
      );
      expect(find.text('Ir para o painel'), findsOneWidget);
      expect(find.text('Voltar'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsNothing);
    });

    testWidgets('subjects: itens com botão nomeado por disciplina',
        (tester) async {
      await pumpScreen(tester, 'subjects');
      expect(
        find.text('Disciplinas vinculadas à sua conta'),
        findsOneWidget,
      );
      expect(
        find.text('Ver turmas de Algoritmos e Estruturas de Dados'),
        findsOneWidget,
      );
      expect(find.text('Ver turmas de Banco de Dados Relacionais'),
          findsOneWidget);
      // Voltar fica no fim da lista rolável.
      await tester.scrollUntilVisible(find.text('Voltar'), 200);
      expect(find.text('Voltar'), findsOneWidget);
    });
  });
}
