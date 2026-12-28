import 'dart:convert';

import 'package:acessilia_app/src/data/api_service.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// Etapa 3 (correção da reprovação do juiz), cliente:
/// * concluir revisão pede confirmação nomeando material, decisão
///   e justificativa antes de qualquer POST (Cancelar não envia);
/// * visualizador não vê fila nem campo de justificativa, e sim o
///   aviso de somente leitura;
/// * avaliador sem ação de conclusão vê o aviso, não o campo;
/// * revisão superada por reprocessamento avisa, não oferece
///   aprovar/reprovar/correção nem campo, e encerrar confirma
///   que não publica nem reprova antes do POST SUPERADA.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      ApiService.tokenPrefsKey: 'token-da-sessao',
    });
  });

  /// Serve a fixture `reviews` (gerada do servidor) com [mutate]
  /// aplicado aos dados, capturando POSTs de conclusão.
  Future<List<http.Request>> pumpReviews(
    WidgetTester tester, {
    void Function(Map<String, dynamic> data)? mutate,
  }) async {
    useTallViewport(tester);
    final payload = fixturePayload('reviews');
    final data =
        jsonDecode(jsonEncode(payload.initialData)) as Map<String, dynamic>;
    mutate?.call(data);
    final posts = <http.Request>[];
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/screens/reviews') {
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
        }
        if (request.method == 'POST') {
          posts.add(request);
          return http.Response(
            jsonEncode(<String, Object?>{
              'success': true,
              'message':
                  'Revisão concluída: Algoritmos e Estruturas de '
                  'Dados aprovado e publicado.',
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RfwScreenPage(screenId: 'reviews', repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    return posts;
  }

  testWidgets(
    'concluir confirma material, decisão e justificativa antes do POST',
    (tester) async {
      final posts = await pumpReviews(tester);

      final approve = find.text('Aprovar Algoritmos e Estruturas de Dados');
      await tester.ensureVisible(approve);
      await tester.tap(approve);
      await tester.pumpAndSettle();

      // Diálogo nomeia material, decisão, justificativa e efeito;
      // nada foi enviado ainda.
      expect(find.text('Concluir revisão?'), findsOneWidget);
      expect(
        find.textContaining(
          'aprovar e publicar "Algoritmos e Estruturas de Dados"',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Justificativa: "Descrições das figuras conferidas uma a uma."',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('será publicado'), findsOneWidget);
      expect(posts, isEmpty);

      // Cancelar não envia.
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Concluir revisão?'), findsNothing);
      expect(posts, isEmpty);

      // Confirmar envia uma vez, com a decisão e a justificativa.
      await tester.ensureVisible(approve);
      await tester.tap(approve);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar conclusão'));
      await tester.pumpAndSettle();
      expect(posts, hasLength(1));
      expect(posts.single.url.path, '/api/v1/reviews/71/concluir');
      expect(jsonDecode(posts.single.body), <String, Object?>{
        'status': 'APROVADO',
        'notes': 'Descrições das figuras conferidas uma a uma.',
      });
    },
  );

  testWidgets('visualizador: sem fila, sem campo, com aviso honesto', (
    tester,
  ) async {
    await pumpReviews(
      tester,
      mutate: (data) {
        data['canEvaluateState'] = 'none';
        data['canConcludeState'] = 'none';
        data['queueState'] = 'empty';
        data['queueItems'] = <Object?>[];
        final active = (data['activeItems'] as List).first as Map;
        active['concludeActions'] = <Object?>[];
      },
    );

    expect(find.textContaining('somente leitura'), findsOneWidget);
    expect(find.text('Materiais aguardando revisão'), findsNothing);
    expect(
      find.text('Nenhum material processado aguardando revisão no momento.'),
      findsNothing,
    );
    expect(find.textContaining('Justificativa da conclusão'), findsNothing);
    // Acompanhar continua possível: revisão em andamento visível.
    expect(find.text('Revisões em andamento'), findsOneWidget);
    expect(find.text('Algoritmos e Estruturas de Dados'), findsWidgets);
  });

  testWidgets('avaliador sem ação de conclusão: aviso, não campo', (
    tester,
  ) async {
    await pumpReviews(
      tester,
      mutate: (data) {
        data['canConcludeState'] = 'none';
        data['concludeNoticeState'] = 'ready';
        data['concludeNotice'] =
            'As revisões em andamento são de outro revisor e você '
            'não tem permissão para aprovar ou reprovar, por isso '
            'não há conclusão disponível para você.';
        final active = (data['activeItems'] as List).first as Map;
        active['concludeActions'] = <Object?>[];
      },
    );

    // Fila continua visível para quem avalia...
    expect(find.text('Materiais aguardando revisão'), findsOneWidget);
    // ...mas o campo de justificativa não, e o motivo aparece.
    expect(find.textContaining('Justificativa da conclusão'), findsNothing);
    expect(
      find.textContaining('revisões em andamento são de outro revisor'),
      findsOneWidget,
    );
  });

  testWidgets(
    'revisão superada: aviso, sem conclusão normal, encerrar confirma',
    (tester) async {
      final posts = await pumpReviews(
        tester,
        mutate: (data) {
          data['canConcludeState'] = 'none';
          (data['form'] as Map)['reviewNotes'] = '';
          final active = (data['activeItems'] as List).first as Map;
          active['subtitle'] =
              'Versão superada por reprocessamento - Revisor: '
              'Ana Beatriz Souza - iniciada em 05/03/2026';
          active['statusLabel'] = 'Revisão superada';
          active['supersededNoticeState'] = 'ready';
          active['supersededNotice'] =
              'Atenção: este material foi reprocessado durante a '
              'revisão e a versão revisada foi superada. Aprovar, '
              'reprovar ou solicitar correção nesta versão não '
              'publica nem reprova o material. Encerre esta revisão '
              'como superada para a versão nova voltar à fila e ser '
              'revisada.';
          active['concludeActions'] = <Object?>[
            <String, Object?>{
              'label':
                  'Encerrar revisão superada de '
                  'Algoritmos e Estruturas de Dados',
              'decisionLabel': 'encerrar como superada a revisão de',
              'endpoint':
                  '/api/v1/reviews/concluir?reviewId=71&status=SUPERADA',
            },
          ];
        },
      );

      // Aviso de superação visível; nenhuma conclusão normal nem
      // campo de justificativa.
      expect(find.textContaining('foi superada'), findsOneWidget);
      expect(find.textContaining('não publica nem reprova'), findsOneWidget);
      expect(
        find.text('Aprovar Algoritmos e Estruturas de Dados'),
        findsNothing,
      );
      expect(
        find.text('Reprovar Algoritmos e Estruturas de Dados'),
        findsNothing,
      );
      expect(
        find.textContaining('Solicitar correção de Algoritmos'),
        findsNothing,
      );
      expect(find.textContaining('Justificativa da conclusão'), findsNothing);

      final close = find.text(
        'Encerrar revisão superada de Algoritmos e Estruturas de Dados',
      );
      await tester.ensureVisible(close);
      await tester.tap(close);
      await tester.pumpAndSettle();

      // Confirmação explica o efeito sem pedir justificativa;
      // nada enviado ainda, Cancelar não envia.
      expect(find.text('Encerrar revisão superada?'), findsOneWidget);
      expect(
        find.textContaining('não será publicado nem reprovado'),
        findsOneWidget,
      );
      expect(find.textContaining('voltará à fila'), findsOneWidget);
      expect(find.textContaining('Justificativa:'), findsNothing);
      expect(posts, isEmpty);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(posts, isEmpty);

      await tester.ensureVisible(close);
      await tester.tap(close);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Encerrar revisão superada'));
      await tester.pumpAndSettle();
      expect(posts, hasLength(1));
      expect(posts.single.url.path, '/api/v1/reviews/71/concluir');
      expect(jsonDecode(posts.single.body), <String, Object?>{
        'status': 'SUPERADA',
        'notes': '',
      });
    },
  );
}
