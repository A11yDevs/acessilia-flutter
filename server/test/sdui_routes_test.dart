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
}
