import 'dart:async';
import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../screens/screen_builders.dart';
import '../store/acessilia_store.dart';

/// Builds the Shelf [Router] for the RFW SDUI + Acessilia backend API.
Router createSduiRouter({AcessiliaStore? store}) {
  final router = Router();
  final dataStore = store ?? AcessiliaStore();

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

    final name = (data['name'] as String? ?? '').trim();
    final message = (data['message'] as String? ?? '').trim();

    if (name.isEmpty || message.isEmpty) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Preencha seu nome e mensagem antes de enviar.',
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'ok': true,
      'received': data,
      'message': 'Obrigado, $name! Feedback recebido pelo servidor.',
    });
  });

  // --- Acessilia Backend Endpoints (espelhando acessilia-ufg) ---

  router.get('/api/v1/usuarios/preferencias', (Request request) {
    final userId = request.url.queryParameters['userId'] ?? 'default';
    return _jsonResponse(200, dataStore.getPreferences(userId));
  });

  router.post('/api/v1/usuarios/preferencias', (Request request) async {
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
    final controller = StreamController<List<int>>();
    late final StreamSubscription<Map<String, dynamic>> sub;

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
        if (!controller.isClosed) controller.close();
      },
    );

    controller.onCancel = () {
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
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    final externalJobId = data['externalJobId'] as String?;
    final status = data['status'] as String?;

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
