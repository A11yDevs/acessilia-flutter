import 'dart:convert';

import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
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
}
