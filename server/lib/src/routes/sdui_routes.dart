import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../screens/screen_builders.dart';

/// Builds the Shelf [Router] for the RFW SDUI server.
Router createSduiRouter() {
  final router = Router();

  router.get('/health', (Request request) {
    return _jsonResponse(200, <String, dynamic>{
      'status': 'ok',
      'service': 'acessilia-rfw-server',
    });
  });

  router.get('/api/v1/screens/<screenId>', (Request request, String screenId) {
    final screen = ScreenBuilders.buildScreen(
      screenId,
      queryParams: request.url.queryParameters,
    );

    if (screen == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Screen not found',
        'screenId': screenId,
      });
    }

    return _jsonResponse(200, screen.toJson());
  });

  router.post('/api/v1/actions/submit', (Request request) async {
    final bodyText = await request.readAsString();
    if (bodyText.trim().isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Request body cannot be empty',
      });
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(bodyText);
    } on FormatException {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid JSON payload',
      });
    }

    if (decoded is! Map) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Expected a JSON object',
      });
    }

    final data = Map<String, dynamic>.from(decoded);
    final name = (data['name'] as String? ?? '').trim();
    final message = (data['message'] as String? ?? '').trim();

    if (name.isEmpty || message.isEmpty) {
      return _jsonResponse(
        422,
        <String, dynamic>{
          'ok': false,
          'message': 'Preencha seu nome e mensagem antes de enviar.',
        },
      );
    }

    return _jsonResponse(
      200,
      <String, dynamic>{
        'ok': true,
        'received': data,
        'message': 'Obrigado, $name! Feedback recebido pelo servidor.',
      },
    );
  });

  return router;
}

Response _jsonResponse(int statusCode, Map<String, dynamic> body) {
  return Response(
    statusCode,
    body: jsonEncode(body),
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}
