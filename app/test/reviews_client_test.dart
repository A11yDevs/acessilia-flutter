import 'dart:convert';

import 'package:acessilia_app/src/data/api_service.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Etapa 3 (cliente): iniciar/concluir revisão com allowlist
/// estrita (query exata, corpo só do alvo + justificativa) e
/// cliente tipado (ApiService sem Map solto).
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      ApiService.tokenPrefsKey: 'token-da-sessao',
    });
  });

  test('iniciar: corpo é só a versão da query, formulário não troca', () async {
    http.Request? sent;
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080/app',
      httpClient: MockClient((request) async {
        sent = request;
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Revisão iniciada. O material está em revisão.',
          }),
          201,
        );
      }),
    );

    final message = await repository.submitForm(
      '/api/v1/reviews/iniciar?materialVersionId=61',
      <String, Object>{'materialVersionId': 999, 'reviewNotes': 'x'},
    );

    expect(message, contains('em revisão'));
    expect(sent!.method, 'POST');
    expect(sent!.url.path, '/app/api/v1/reviews/iniciar');
    expect(sent!.url.query, isEmpty);
    expect(jsonDecode(sent!.body), {'materialVersionId': 61});
    expect(sent!.headers['authorization'], 'Bearer token-da-sessao');
  });

  test('concluir: traduz para /reviews/<id>/concluir só com decisão '
      'da query e justificativa do campo', () async {
    http.Request? sent;
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080/app',
      httpClient: MockClient((request) async {
        sent = request;
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Revisão concluída: Material A aprovado e publicado.',
          }),
          200,
        );
      }),
    );

    await repository.submitForm(
      '/api/v1/reviews/concluir?reviewId=71&status=APROVADO',
      <String, Object>{
        'reviewId': 999,
        'status': 'REPROVADO',
        'reviewNotes': '  Descrições conferidas.  ',
      },
    );

    expect(sent!.url.path, '/app/api/v1/reviews/71/concluir');
    expect(sent!.url.query, isEmpty);
    expect(jsonDecode(sent!.body), {
      'status': 'APROVADO',
      'notes': 'Descrições conferidas.',
    });
  });

  test('concluir sem justificativa não sai do cliente', () async {
    var called = false;
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((request) async {
        called = true;
        return http.Response('{}', 200);
      }),
    );

    expect(
      repository.submitForm(
        '/api/v1/reviews/concluir?reviewId=71&status=CORRECAO_SOLICITADA',
        <String, Object>{'reviewNotes': '   '},
      ),
      throwsA(
        isA<RfwSubmitException>().having(
          (e) => e.message,
          'message',
          contains('justificativa'),
        ),
      ),
    );
    expect(called, isFalse);
  });

  test('allowlist rejeita revisão contrabandeada', () async {
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((request) async => http.Response('{}', 200)),
    );

    for (final endpoint in <String>[
      '/api/v1/reviews/iniciar',
      '/api/v1/reviews/iniciar?materialVersionId=abc',
      '/api/v1/reviews/iniciar?materialVersionId=0',
      '/api/v1/reviews/iniciar?materialVersionId=61&next=/evil',
      '/api/v1/reviews/concluir',
      '/api/v1/reviews/concluir?reviewId=71',
      '/api/v1/reviews/concluir?status=APROVADO',
      '/api/v1/reviews/concluir?reviewId=71&status=EM_ANDAMENTO',
      '/api/v1/reviews/concluir?reviewId=71&status=APROVADO&next=/evil',
      '/api/v1/reviews/71/concluir',
      '/api/v1/reviews/fila',
      'https://evil.example/api/v1/reviews/iniciar?materialVersionId=61',
    ]) {
      expect(
        repository.submitForm(endpoint, <String, Object>{
          'reviewNotes': 'Justificativa.',
        }),
        throwsArgumentError,
        reason: endpoint,
      );
      expect(
        () => RfwRepository.tryParseReviewEndpoint(endpoint),
        endpoint == '/api/v1/reviews/71/concluir' ||
                endpoint == '/api/v1/reviews/fila'
            ? returnsNormally
            : throwsArgumentError,
        reason: endpoint,
      );
    }
  });

  test('ação tipada: parse de iniciar/concluir', () {
    final start = RfwRepository.tryParseReviewEndpoint(
      '/api/v1/reviews/iniciar?materialVersionId=61',
    );
    expect(start, isA<StartReviewAction>());
    expect((start! as StartReviewAction).materialVersionId, 61);

    final conclude = RfwRepository.tryParseReviewEndpoint(
      '/api/v1/reviews/concluir?reviewId=71&status=CORRECAO_SOLICITADA',
    );
    expect(conclude, isA<ConcludeReviewAction>());
    final action = conclude! as ConcludeReviewAction;
    expect(action.reviewId, 71);
    expect(action.conclusion, ReviewConclusion.correcaoSolicitada);

    expect(
      RfwRepository.tryParseReviewEndpoint('/api/v1/actions/submit'),
      isNull,
    );
  });

  test('ApiService tipado: fila, iniciar e concluir', () async {
    final requests = <http.Request>[];
    final api = ApiService(
      baseUrl: 'http://localhost:8080/app',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/reviews/fila')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'queue': [
                {
                  'materialId': 51,
                  'materialVersionId': 61,
                  'title': 'Material A',
                  'status': 'PROCESSADO',
                  'subjectName': 'Matemática',
                  'teacherName': 'Carlos',
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Revisão registrada.',
            'review': {
              'id': 71,
              'materialVersionId': 61,
              'materialId': 51,
              'reviewerUserId': 7,
              'status': 'EM_ANDAMENTO',
              'materialTitle': 'Material A',
              'createdAt': '2026-03-05T10:00:00.000Z',
            },
          }),
          request.url.path.endsWith('/iniciar') ? 201 : 200,
        );
      }),
    );

    final queue = await api.getReviewQueue();
    expect(queue, hasLength(1));
    expect(queue.first.materialVersionId, 61);
    expect(queue.first.title, 'Material A');
    expect(queue.first.status, 'PROCESSADO');

    final started = await api.startReview(materialVersionId: 61);
    expect(started.id, 71);
    expect(started.materialId, 51);
    expect(started.message, 'Revisão registrada.');

    final concluded = await api.concludeReview(
      reviewId: 71,
      status: ReviewConclusionStatus.aprovado,
      notes: ' Descrições conferidas. ',
    );
    expect(concluded.id, 71);

    expect(requests[0].url.path, '/app/api/v1/reviews/fila');
    expect(requests[1].url.path, '/app/api/v1/reviews/iniciar');
    expect(jsonDecode(requests[1].body), {'materialVersionId': 61});
    expect(requests[2].url.path, '/app/api/v1/reviews/71/concluir');
    expect(jsonDecode(requests[2].body), {
      'status': 'APROVADO',
      'notes': 'Descrições conferidas.',
    });
    for (final request in requests) {
      expect(request.headers['authorization'], 'Bearer token-da-sessao');
    }
  });

  test('ApiService tipado valida id e justificativa antes da rede', () async {
    var called = false;
    final api = ApiService(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((request) async {
        called = true;
        return http.Response('{}', 200);
      }),
    );

    expect(api.startReview(materialVersionId: 0), throwsArgumentError);
    expect(
      api.concludeReview(
        reviewId: 71,
        status: ReviewConclusionStatus.reprovado,
        notes: '  ',
      ),
      throwsArgumentError,
    );
    expect(called, isFalse);
  });

  test('ApiService traduz recusa do servidor (403 aprovar)', () async {
    final api = ApiService(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient(
        (request) async => http.Response(
          jsonEncode({
            'success': false,
            'error': 'forbidden',
            'message': 'Sem permissão para aprovar ou reprovar materiais',
          }),
          403,
        ),
      ),
    );

    expect(
      api.concludeReview(
        reviewId: 71,
        status: ReviewConclusionStatus.aprovado,
        notes: 'Justificativa.',
      ),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having((e) => e.message, 'message', contains('aprovar')),
      ),
    );
  });

  test(
    'encerrar superada: parse, sem justificativa, corpo só SUPERADA',
    () async {
      final parsed = RfwRepository.tryParseReviewEndpoint(
        '/api/v1/reviews/concluir?reviewId=71&status=SUPERADA',
      );
      expect(parsed, isA<ConcludeReviewAction>());
      expect(
        (parsed! as ConcludeReviewAction).conclusion,
        ReviewConclusion.superada,
      );

      http.Request? sent;
      final repository = RfwRepository(
        baseUrl: 'http://localhost:8080/app',
        httpClient: MockClient((request) async {
          sent = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'message': 'Revisão encerrada como superada.',
            }),
            200,
          );
        }),
      );
      // Justificativa vazia (ou de outra revisão) não acompanha.
      final message = await repository.submitForm(
        '/api/v1/reviews/concluir?reviewId=71&status=SUPERADA',
        <String, Object>{'reviewNotes': '   '},
      );
      expect(message, contains('superada'));
      expect(sent!.url.path, '/app/api/v1/reviews/71/concluir');
      expect(jsonDecode(sent!.body), {'status': 'SUPERADA', 'notes': ''});

      // ApiService tipado também dispensa justificativa só aqui.
      final api = ApiService(
        baseUrl: 'http://localhost:8080/app',
        httpClient: MockClient((request) async {
          sent = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'message': 'Revisão encerrada como superada.',
              'review': {
                'id': 71,
                'materialVersionId': 61,
                'materialId': 51,
                'reviewerUserId': 7,
                'status': 'SUPERADA',
                'materialTitle': 'Material A',
                'createdAt': '2026-03-05T10:00:00.000Z',
              },
            }),
            200,
          );
        }),
      );
      final closed = await api.concludeReview(
        reviewId: 71,
        status: ReviewConclusionStatus.superada,
        notes: '',
      );
      expect(closed.status, 'SUPERADA');
      expect(jsonDecode(sent!.body), {'status': 'SUPERADA', 'notes': ''});
    },
  );
}
