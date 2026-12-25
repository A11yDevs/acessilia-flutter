import 'dart:convert';

import 'package:acessilia_app/src/data/api_service.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('RfwScreenData.fromJson ignores null values at any depth', () {
    final screen = RfwScreenData.fromJson(<String, dynamic>{
      'screenId': 'form',
      'title': 'Formulário',
      'rfwtxt': 'import core.widgets;\nwidget root = Text(text: "ok");',
      'initialData': <String, dynamic>{
        'form': <String, dynamic>{'name': null, 'age': 30},
        'missing': null,
      },
    });

    expect(screen.initialData.containsKey('missing'), isFalse);
    final form = screen.initialData['form'] as Map<String, Object>;
    expect(form.containsKey('name'), isFalse);
    expect(form['age'], 30);
  });

  test('submitForm surfaces server error message for non-2xx responses', () async {
    final client = MockClient((http.Request request) async {
      return http.Response(
        jsonEncode(<String, dynamic>{
          'ok': false,
          'message': 'Preencha seu nome e mensagem antes de enviar.',
        }),
        422,
      );
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: client,
    );

    expect(
      repository.submitForm('/api/v1/actions/submit', <String, Object>{}),
      throwsA(
        isA<RfwSubmitException>().having(
          (error) => error.message,
          'message',
          contains('Preencha seu nome'),
        ),
      ),
    );
  });

  test('submitForm returns the success message for 2xx responses', () async {
    final client = MockClient((http.Request request) async {
      return http.Response(
        jsonEncode(<String, dynamic>{'ok': true, 'message': 'Recebido!'}),
        200,
      );
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: client,
    );

    expect(
      await repository.submitForm(
        '/api/v1/actions/submit',
        <String, Object>{'name': 'Ana', 'message': 'Olá'},
      ),
      'Recebido!',
    );
  });

  test('submitForm rejects endpoints outside the allowlist', () async {
    final client = MockClient((http.Request request) async {
      return http.Response('{}', 200);
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: client,
    );

    expect(
      repository.submitForm('https://evil.example/collect', <String, Object>{}),
      throwsArgumentError,
    );
  });

  test('fetchScreen sends the session Bearer token', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      ApiService.tokenPrefsKey: 'token-da-sessao',
    });
    String? authorization;
    final client = MockClient((http.Request request) async {
      authorization = request.headers['authorization'];
      return http.Response(
        jsonEncode(<String, dynamic>{
          'screenId': 'admin_institutions',
          'title': 'Instituições',
          'initialData': <String, dynamic>{},
          'rfwtxt': 'import core.widgets;\nwidget root = Text(text: "ok");',
        }),
        200,
      );
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: client,
    );

    final result = await repository.fetchScreen('admin_institutions');
    expect(result.screen.screenId, 'admin_institutions');
    expect(authorization, 'Bearer token-da-sessao');
  });

  test('fetchScreen does not serve cache after an explicit denial',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'rfw_cache_admin_institutions': jsonEncode(<String, dynamic>{
        'screenId': 'admin_institutions',
        'title': 'Instituições',
        'initialData': <String, dynamic>{},
        'rfwtxt': 'import core.widgets;\nwidget root = Text(text: "ok");',
      }),
    });
    final client = MockClient((http.Request request) async {
      return http.Response('{"error":"Permissão negada"}', 403);
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: client,
    );

    expect(
      repository.fetchScreen('admin_institutions'),
      throwsA(isA<Exception>()),
    );
  });

  test('admin form submit: POST creates, ?id= edits via PUT /<id>',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      ApiService.tokenPrefsKey: 'token-da-sessao',
    });
    final requests = <http.Request>[];
    final client = MockClient((http.Request request) async {
      requests.add(request);
      return http.Response(
        jsonEncode(<String, dynamic>{'success': true, 'id': 7}),
        200,
      );
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: client,
    );

    await repository.submitForm(
      '/api/v1/admin/institutions',
      <String, Object>{'code': 'IFG', 'name': 'Instituto', 'isActive': true},
    );
    await repository.submitForm(
      '/api/v1/admin/institutions?id=7',
      <String, Object>{'code': 'IFG', 'name': 'Instituto 2', 'isActive': false},
    );

    expect(requests[0].method, 'POST');
    expect(requests[0].url.path, '/api/v1/admin/institutions');
    expect(requests[1].method, 'PUT');
    expect(requests[1].url.path, '/api/v1/admin/institutions/7');
    expect(requests[1].url.query, isEmpty);
    for (final request in requests) {
      expect(request.headers['authorization'], 'Bearer token-da-sessao');
    }
  });

  test('user form roleCodes string becomes a list in the payload',
      () async {
    Map<String, dynamic>? sentBody;
    final client = MockClient((http.Request request) async {
      sentBody = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode(<String, dynamic>{'success': true}),
        200,
      );
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: client,
    );

    await repository.submitForm(
      '/api/v1/admin/users?id=3',
      <String, Object>{
        'name': 'Ana',
        'roleCodes': ' professor, ALUNO ,professor ',
      },
    );

    expect(sentBody!['roleCodes'], <String>['PROFESSOR', 'ALUNO']);
  });

  test('submitForm rejects smuggled paths and queries', () async {
    final client = MockClient((http.Request request) async {
      return http.Response('{}', 200);
    });
    final repository = RfwRepository(
      baseUrl: 'http://localhost:8080',
      httpClient: client,
    );

    for (final endpoint in <String>[
      '/api/v1/admin/users/3',
      '/api/v1/admin/users?id=abc',
      '/api/v1/admin/users?id=3&next=/evil',
      '/api/v1/actions/submit?id=3',
      '//evil.example/api/v1/admin/users',
      '/api/v1/admin/audit-logs',
    ]) {
      expect(
        repository.submitForm(endpoint, <String, Object>{}),
        throwsArgumentError,
        reason: endpoint,
      );
    }
  });
}
