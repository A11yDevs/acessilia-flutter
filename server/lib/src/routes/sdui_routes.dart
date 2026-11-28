import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../screens/screen_builders.dart';
import '../store/acessilia_store.dart';

String? _configuredToken(String? value) =>
    value != null && value.isNotEmpty ? value : null;

bool _isAuthorized(Request request, String? token) {
  if (token == null) return true;
  return request.headers['authorization'] == 'Bearer $token';
}

Response _unauthorized() => _jsonResponse(401, <String, dynamic>{
      'error': 'Não autorizado.',
    });

String? _stringValue(Map<String, dynamic> data, String key) {
  final value = data[key];
  return value is String ? value : null;
}

/// Error-handling middleware that keeps internal exceptions out of responses.
Middleware errorHandlerMiddleware() {
  return (Handler innerHandler) {
    return (Request request) async {
      try {
        return await innerHandler(request);
      } catch (_) {
        return _jsonResponse(500, <String, dynamic>{
          'error': 'Erro interno do servidor.',
        });
      }
    };
  };
}

/// Builds the Shelf [Router] for the RFW SDUI + Acessilia backend API.
Router createSduiRouter({
  AcessiliaStore? store,
  String? apiToken,
  String? webhookToken,
}) {
  final router = Router();
  final dataStore = store ?? AcessiliaStore();
  final effectiveApiToken =
      _configuredToken(apiToken ?? Platform.environment['SDUI_API_TOKEN']);
  final effectiveWebhookToken = _configuredToken(
    webhookToken ?? Platform.environment['SDUI_WEBHOOK_TOKEN'],
  );

  router.get('/health', (Request request) {
    return _jsonResponse(200, <String, dynamic>{
      'status': 'ok',
      'service': 'acessilia-rfw-server',
    });
  });

  // --- RFW SDUI Endpoints ---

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
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    final name = _stringValue(data, 'name')?.trim() ?? '';
    final message = _stringValue(data, 'message')?.trim() ?? '';

    if (name.isEmpty || message.isEmpty) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Preencha seu nome e mensagem antes de enviar.',
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'ok': true,
      'received': <String, Object>{
        'name': name,
        'message': message,
        if (data['highContrast'] is bool)
          'highContrast': data['highContrast'] as bool,
      },
      'message': 'Obrigado, $name! Feedback recebido pelo servidor.',
    });
  });

  router.post('/api/v1/actions/login', (Request request) async {
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    final email = _stringValue(data, 'email')?.trim() ?? '';
    final password = _stringValue(data, 'password') ?? '';

    if (email.isEmpty || password.isEmpty || !email.contains('@')) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Informe um e-mail e uma senha válidos.',
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'ok': true,
      'email': email,
      'message': 'Credenciais recebidas. Autenticação completa em breve.',
    });
  });

  // --- Acessilia Backend Endpoints (espelhando acessilia-ufg) ---

  router.get('/api/v1/usuarios/preferencias', (Request request) {
    if (!_isAuthorized(request, effectiveApiToken)) return _unauthorized();
    final userId = request.url.queryParameters['userId'] ?? 'default';
    return _jsonResponse(200, dataStore.getPreferences(userId));
  });

  router.post('/api/v1/usuarios/preferencias', (Request request) async {
    if (!_isAuthorized(request, effectiveApiToken)) return _unauthorized();
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    dataStore.savePreferences(data, userId: userId);
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'preferences': dataStore.getPreferences(userId),
    });
  });

  router.get('/api/v1/materials', (Request request) {
    return _jsonResponse(200, <String, dynamic>{
      'materials': dataStore.listMaterials(),
    });
  });

  router.get('/api/v1/materials/<id>/tts/chunks', (
    Request request,
    String id,
  ) {
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'ID de material inválido.',
      });
    }

    final material = dataStore.findMaterialById(materialId);
    if (material == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Material não encontrado.',
      });
    }

    final html = material['htmlContent'] as String? ?? '';
    final chunks = dataStore.createTtsChunksFromHtml(html);

    return _jsonResponse(200, <String, dynamic>{
      'materialId': materialId,
      'totalChunks': chunks.length,
      'chunks': chunks,
      'voices': dataStore.getAvailableVoices(),
    });
  });

  router.get('/api/v1/notifications/stream', (Request request) {
    if (!_isAuthorized(request, effectiveApiToken)) return _unauthorized();

    final controller = StreamController<List<int>>();
    late final StreamSubscription<Map<String, dynamic>> sub;
    late final Timer heartbeat;

    controller.add(
      utf8.encode(
        'data: ${jsonEncode(<String, dynamic>{'type': 'CONNECTED', 'message': 'Canal de notificações conectado'})}\n\n',
      ),
    );

    sub = dataStore.notificationsStream.listen(
      (event) {
        if (!controller.isClosed) {
          controller.add(utf8.encode('data: ${jsonEncode(event)}\n\n'));
        }
      },
      onDone: () {
        heartbeat.cancel();
        if (!controller.isClosed) controller.close();
      },
    );

    heartbeat = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (controller.isClosed) {
        timer.cancel();
        return;
      }
      controller.add(utf8.encode(': keep-alive\n\n'));
    });

    controller.onCancel = () {
      heartbeat.cancel();
      sub.cancel();
    };

    return Response.ok(
      controller.stream,
      headers: const <String, String>{
        'content-type': 'text/event-stream; charset=utf-8',
        'cache-control': 'no-cache',
        'connection': 'keep-alive',
      },
    );
  });

  router.post('/api/v1/webhooks/bot-acess', (Request request) async {
    if (!_isAuthorized(request, effectiveWebhookToken)) return _unauthorized();
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    final externalJobId = _stringValue(data, 'externalJobId');
    final status = _stringValue(data, 'status');

    if (externalJobId == null ||
        externalJobId.isEmpty ||
        status == null ||
        status.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'externalJobId e status são obrigatórios',
      });
    }

    if (status != 'COMPLETED' && status != 'FAILED') {
      return _jsonResponse(400, <String, dynamic>{
        'error':
            'Status desconhecido ($status). Permitidos: COMPLETED, FAILED.',
      });
    }

    final job = dataStore.findJob(externalJobId);
    if (job == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Job externo não localizado',
      });
    }

    if (job['status'] == 'COMPLETED') {
      return _jsonResponse(200, <String, dynamic>{
        'success': true,
        'message': 'Job já concluído anteriormente; nenhuma alteração feita.',
      });
    }

    dataStore.completeJob(externalJobId, status);
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'externalJobId': externalJobId,
      'status': status,
    });
  });

  return router;
}

Future<Map<String, dynamic>?> _readJsonObject(Request request) async {
  final bodyText = await request.readAsString();
  if (bodyText.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(bodyText);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
  } on FormatException {
    return null;
  }
  return null;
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
