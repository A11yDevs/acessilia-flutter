import 'dart:convert';

import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  final handler = createSduiRouter().call;

  test('GET /health returns 200 ok', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/health')),
    );
    expect(response.statusCode, 200);
    final body = jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['status'], 'ok');
    expect(body['service'], 'acessilia-rfw-server');
  });

  test('GET /api/v1/screens/home returns valid RFW payload', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/screens/home')),
    );
    expect(response.statusCode, 200);
    final body = jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    expect(body['screenId'], 'home');
    expect(body['title'], 'Acessilia RFW');
    expect(body['rfwtxt'], contains('widget root ='));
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
}
