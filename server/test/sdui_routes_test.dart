import 'dart:convert';

import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:acessilia_sdui_server/src/store/acessilia_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  final handler =
      createSduiRouter(store: AcessiliaStore(enablePersistence: false)).call;

  test('GET /health returns 200 ok', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/health')),
    );
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['status'], 'ok');
    expect(body['service'], 'acessilia-rfw-server');
  });

  test('GET /api/v1/screens/home returns valid RFW payload', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/screens/home')),
    );
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['screenId'], 'home');
    expect(body['title'], 'Acessilia');
    expect(body['rfwtxt'], contains('Entrar na sua conta'));
  });

  test('GET /api/v1/screens/unknown returns 404', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/screens/unknown')),
    );
    expect(response.statusCode, 404);
  });

  test('POST /api/v1/actions/submit validates required fields', () async {
    final invalidResponse = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: jsonEncode(<String, dynamic>{'name': '', 'message': ''}),
      ),
    );
    expect(invalidResponse.statusCode, 422);

    final validResponse = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: jsonEncode(<String, dynamic>{
          'name': 'Ana',
          'message': 'Ótima experiência!',
        }),
      ),
    );
    expect(validResponse.statusCode, 200);
    final body =
        jsonDecode(await validResponse.readAsString()) as Map<String, dynamic>;
    expect(body['ok'], isTrue);
    expect(body['message'], contains('Obrigado, Ana!'));
  });

  test('GET and POST /api/v1/usuarios/preferencias', () async {
    final postResponse = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/usuarios/preferencias'),
        body: jsonEncode(<String, dynamic>{
          'contrastMode': 'high',
          'fontSize': 20,
          'dyslexiaFont': true,
        }),
      ),
    );
    expect(postResponse.statusCode, 200);

    final getResponse = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/usuarios/preferencias')),
    );
    expect(getResponse.statusCode, 200);
    final prefs =
        jsonDecode(await getResponse.readAsString()) as Map<String, dynamic>;
    expect(prefs['contrastMode'], 'high');
    expect(prefs['fontSize'], 20);
    expect(prefs['dyslexiaFont'], isTrue);
  });

  test('GET /api/v1/materials and /tts/chunks', () async {
    final listResponse = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/materials')),
    );
    expect(listResponse.statusCode, 200);

    final chunksResponse = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/materials/1/tts/chunks')),
    );
    expect(chunksResponse.statusCode, 200);
    final body =
        jsonDecode(await chunksResponse.readAsString()) as Map<String, dynamic>;
    expect(body['materialId'], 1);
    expect(body['totalChunks'], greaterThan(0));
    expect(body['voices'], contains('pt_BR-faber-medium'));
  });

  test('POST /api/v1/webhooks/bot-acess completes job idempotently', () async {
    final first = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/webhooks/bot-acess'),
        body: jsonEncode(<String, dynamic>{
          'externalJobId': 'job-demo-1',
          'status': 'COMPLETED',
        }),
      ),
    );
    expect(first.statusCode, 200);

    final second = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/webhooks/bot-acess'),
        body: jsonEncode(<String, dynamic>{
          'externalJobId': 'job-demo-1',
          'status': 'COMPLETED',
        }),
      ),
    );
    expect(second.statusCode, 200);
    final body =
        jsonDecode(await second.readAsString()) as Map<String, dynamic>;
    expect(body['message'], contains('já concluído anteriormente'));
  });

  test('POST /api/v1/actions/login returns 401 for invalid email', () async {
    final invalid = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/login'),
        body: jsonEncode(<String, dynamic>{
          'email': 'nonexistent@acessilia.ufg.br',
          'password': 'any',
        }),
      ),
    );
    expect(invalid.statusCode, 401);
    final body = jsonDecode(await invalid.readAsString());
    expect(body['ok'], isFalse);
    expect(body['message'], contains('E-mail ou senha inválidos.'));
  });

  test('POST /api/v1/actions/login returns 401 for wrong password', () async {
    final invalid = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/login'),
        body: jsonEncode(<String, dynamic>{
          'email': 'admin@acessilia.ufg.br',
          'password': 'wrong-password',
        }),
      ),
    );
    expect(invalid.statusCode, 401);
    final body = jsonDecode(await invalid.readAsString());
    expect(body['ok'], isFalse);
    expect(body['message'], contains('E-mail ou senha inválidos.'));
  });

  test('POST /api/v1/actions/login validates credentials without echoing password', () async {
    final valid = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/login'),
        body: jsonEncode(<String, dynamic>{
          'email': 'admin@acessilia.ufg.br',
          'password': 'hashed_admin',
        }),
      ),
    );
    expect(valid.statusCode, 200);
    final body = jsonDecode(await valid.readAsString()) as Map<String, dynamic>;
    expect(body['ok'], isTrue);
    expect(body['email'], 'admin@acessilia.ufg.br');
    expect(body.containsKey('password'), isFalse);
    expect(jsonEncode(body), isNot(contains('hashed_admin')));
  });

  test('POST /api/v1/actions/submit does not echo sensitive fields', () async {
    final response = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: jsonEncode(<String, dynamic>{
          'name': 'Ana',
          'message': 'Ótimo!',
          'password': 'segredo123',
        }),
      ),
    );
    expect(response.statusCode, 200);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    final received = body['received'] as Map<String, dynamic>;
    expect(received.containsKey('password'), isFalse);
    expect(received['name'], 'Ana');
  });

  test('invalid JSON and wrong field types return clean errors', () async {
    final invalidJson = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: '{invalid',
      ),
    );
    expect(invalidJson.statusCode, 400);

    final wrongType = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/actions/submit'),
        body: jsonEncode(<String, dynamic>{'name': 42, 'message': <String>[]}),
      ),
    );
    expect(wrongType.statusCode, 422);

    final wrongWebhookType = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/webhooks/bot-acess'),
        body: jsonEncode(<String, dynamic>{'externalJobId': 1, 'status': true}),
      ),
    );
    expect(wrongWebhookType.statusCode, 400);
  });

  test('TTS chunks validate the material id', () async {
    final invalid = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/materials/abc/tts/chunks'),
      ),
    );
    expect(invalid.statusCode, 400);

    final missing = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/materials/999/tts/chunks'),
      ),
    );
    expect(missing.statusCode, 404);
  });

  test('SSE stream starts with a CONNECTED event', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/notifications/stream')),
    );
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], contains('text/event-stream'));
    final stream = response.read();
    final firstLine = await stream.first;
    expect(utf8.decode(firstLine), contains('CONNECTED'));
  });

  test('tokens protect preferences, SSE and webhook when configured', () async {
    final secured = createSduiRouter(
      store: AcessiliaStore(enablePersistence: false),
      apiToken: 'api-secret',
      webhookToken: 'webhook-secret',
    ).call;

    final prefs = await secured(
      Request('GET', Uri.parse('http://localhost/api/v1/usuarios/preferencias')),
    );
    expect(prefs.statusCode, 401);

    final authorizedPrefs = await secured(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/usuarios/preferencias'),
        headers: <String, String>{'authorization': 'Bearer api-secret'},
      ),
    );
    expect(authorizedPrefs.statusCode, 200);

    final stream = await secured(
      Request('GET', Uri.parse('http://localhost/api/v1/notifications/stream')),
    );
    expect(stream.statusCode, 401);

    final webhook = await secured(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/webhooks/bot-acess'),
        body: jsonEncode(<String, dynamic>{
          'externalJobId': 'job-demo-1',
          'status': 'FAILED',
        }),
      ),
    );
    expect(webhook.statusCode, 401);
  });

  test('errorHandlerMiddleware converts exceptions into JSON 500', () async {
    final secured = const Pipeline()
        .addMiddleware(errorHandlerMiddleware())
        .addHandler((Request request) => throw StateError('boom'));
    final response = await secured(
      Request('GET', Uri.parse('http://localhost/health')),
    );
    expect(response.statusCode, 500);
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['error'], 'Erro interno do servidor.');
  });
}
