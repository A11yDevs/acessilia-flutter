import 'dart:convert';

import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// A lista aberta acompanha o estado REAL: enquanto o servidor diz
/// Processando ela rebusca sozinha (sem roubar foco) e só mostra
/// Processado quando o servidor muda — nunca no envio.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'materials: Processando vira Processado sozinho quando o servidor muda',
    (WidgetTester tester) async {
      ensureSemantics(tester);
      useTallViewport(tester);
      final announcements = captureAnnouncements(tester);
      final payload = fixturePayload('materials');
      var calls = 0;

      Map<String, Object> dataWithStatus(String metaLabel, String listen) {
        final data = Map<String, Object>.from(payload.initialData);
        final items = (payload.initialData['items']! as List<Object>)
            .map((Object item) => Map<String, Object>.from(item as Map))
            .toList();
        items[0]['metaLabel'] = metaLabel;
        items[0]['listenState'] = listen;
        data['items'] = items;
        return data;
      }

      final repository = RfwRepository(
        baseUrl: 'http://localhost:8080',
        httpClient: MockClient((http.Request request) async {
          calls++;
          final data = calls == 1
              ? dataWithStatus('Status: Processando', 'none')
              : dataWithStatus('Status: Processado', 'ready');
          return http.Response(
            jsonEncode(<String, Object?>{
              'screenId': payload.screenId,
              'title': payload.title,
              'rfwtxt': payload.rfwtxt,
              'initialData': data,
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: RfwScreenPage(screenId: 'materials', repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Status: Processando'), findsWidgets);
      expect(calls, 1);

      // Sem toque do usuário: o polling silencioso rebusca em 5s.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(calls, greaterThanOrEqualTo(2));
      expect(find.textContaining('Status: Processado'), findsWidgets);
      expect(
        announcements.where(
          (String a) => a.contains('Processamento concluído'),
        ),
        isNotEmpty,
        reason: 'conclusão precisa ser anunciada ao leitor de tela',
      );
    },
  );

  // Sequência de status servida chamada a chamada; devolve contador.
  Future<({int Function() calls, List<String> announcements})> pumpSequence(
    WidgetTester tester,
    List<String> metaLabels,
  ) async {
    ensureSemantics(tester);
    useTallViewport(tester);
    final announcements = captureAnnouncements(tester);
    final payload = fixturePayload('materials');
    var calls = 0;
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((http.Request request) async {
        final label =
            metaLabels[calls < metaLabels.length
                ? calls
                : metaLabels.length - 1];
        calls++;
        final data = Map<String, Object>.from(payload.initialData);
        final items = (payload.initialData['items']! as List<Object>)
            .map((Object item) => Map<String, Object>.from(item as Map))
            .toList();
        items[0]['metaLabel'] = label;
        items[0]['listenState'] = label.contains('Processado')
            ? 'ready'
            : 'none';
        data['items'] = items;
        return http.Response(
          jsonEncode(<String, Object?>{
            'screenId': payload.screenId,
            'title': payload.title,
            'rfwtxt': payload.rfwtxt,
            'initialData': data,
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RfwScreenPage(screenId: 'materials', repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    return (calls: () => calls, announcements: announcements);
  }

  testWidgets('ENVIADO também dispara polling até Processado', (
    WidgetTester tester,
  ) async {
    final seq = await pumpSequence(tester, <String>[
      'Status: Enviado',
      'Status: Processado',
    ]);
    expect(find.textContaining('Status: Enviado'), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('Status: Processado'), findsWidgets);
    // Parou: nenhum fetch novo depois de concluir.
    final done = seq.calls();
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(seq.calls(), done);
  });

  testWidgets('falha anuncia falha, nunca concluído', (
    WidgetTester tester,
  ) async {
    final seq = await pumpSequence(tester, <String>[
      'Status: Processando',
      'Status: Falha processamento',
    ]);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(
      seq.announcements.where((String a) => a.contains('falhou')),
      isNotEmpty,
    );
    expect(
      seq.announcements.where((String a) => a.contains('concluído')),
      isEmpty,
    );
  });

  testWidgets('dispose cancela o polling', (WidgetTester tester) async {
    final seq = await pumpSequence(tester, <String>[
      'Status: Processando',
      'Status: Processando',
    ]);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(seq.calls(), 1);
  });

  testWidgets('sessão expirada no polling não troca a tela em silêncio', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    useTallViewport(tester);
    final announcements = captureAnnouncements(tester);
    final payload = fixturePayload('materials');
    var calls = 0;
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((http.Request request) async {
        calls++;
        final Map<String, Object> data;
        if (calls == 1) {
          data = Map<String, Object>.from(payload.initialData);
          final items = (payload.initialData['items']! as List<Object>)
              .map((Object item) => Map<String, Object>.from(item as Map))
              .toList();
          items[0]['metaLabel'] = 'Status: Processando';
          items[0]['listenState'] = 'none';
          data['items'] = items;
        } else {
          data = <String, Object>{
            'state': 'error',
            'errorAction': 'login',
            'errorMessage': 'Você precisa entrar na sua conta.',
            'items': <Object>[],
          };
        }
        return http.Response(
          jsonEncode(<String, Object?>{
            'screenId': payload.screenId,
            'title': payload.title,
            'rfwtxt': payload.rfwtxt,
            'initialData': data,
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RfwScreenPage(screenId: 'materials', repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    // Tela anterior preservada + anúncio + polling parado.
    expect(find.textContaining('Status: Processando'), findsWidgets);
    expect(
      announcements.where((String a) => a.contains('sessão expirou')),
      isNotEmpty,
    );
    final stopped = calls;
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(calls, stopped);
  });
}
