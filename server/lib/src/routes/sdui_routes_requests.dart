part of 'sdui_routes.dart';

// Rotas de solicitações (solicitacoes).
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas de solicitações (solicitacoes).
void _registerSolicitacaoRoutes(_SduiContext c) {
  final router = c.router;
  final users = c.users;
  final materials = c.materials;
  final reqNotifService = c.reqNotifService;
  final scopedRequesterId = c.scopedRequesterId;
  final unauthorizedResponse = c.unauthorizedResponse;

  // ==================== PHASE 2: ACCESSIBILITY REQUESTS ROUTES ====================

  // POST /api/v1/solicitacoes - Create accessibility request
  router.post('/api/v1/solicitacoes', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('solicitacoes.criar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para criar solicitações',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_body',
        'message': 'Corpo inválido',
      });
    }
    final materialId = int.tryParse(data['materialId']?.toString() ?? '');
    final priority = data['priority'] as String? ?? 'NORMAL';
    final specificNotes = data['specificNotes'] as String?;
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'materialId é obrigatório',
      });
    }
    final scope = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      // Sem exigir publicação: solicitar acessibilidade é o
      // caminho para o material ainda não acessível da turma.
      requirePublished: false,
    );
    if (!scope.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem acesso a este material',
      });
    }
    try {
      final requestObj = reqNotifService.createRequest(
        materialId: materialId,
        requesterUserId: identity.user.id,
        priority: priority,
        specificNotes: specificNotes,
      );
      return _jsonResponse(201, {
        'success': true,
        'request': requestObj.toJson(),
      });
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } catch (e) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message': 'Erro ao criar solicitação: $e',
      });
    }
  });

  // GET /api/v1/solicitacoes - List accessibility requests
  router.get('/api/v1/solicitacoes', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('solicitacoes.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar solicitações',
      });
    }
    final status = request.url.queryParameters['status'];
    final priority = request.url.queryParameters['priority'];
    final requesterId = int.tryParse(
      request.url.queryParameters['requesterId'] ?? '',
    );
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final requests = reqNotifService.listRequests(
      status: status,
      priority: priority,
      // Gerenciar vê tudo (filtro opcional); demais só as próprias,
      // mesmo pedindo outro requesterId.
      requesterId: scopedRequesterId(identity.user, requesterId),
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'requests': requests.map((r) => r.toJson()).toList(),
    });
  });

  // POST /api/v1/solicitacoes/<id>/status - Update request status
  // POST /api/v1/solicitacoes/status?id=<id>&status=<status> - idem,
  // endpoint pré-composto pelos botões da fila na tela SDUI (o
  // cliente valida id/status e manda os mesmos valores no corpo).
  Future<Response> updateRequestStatusHandler(
    Request request, {
    String? pathId,
  }) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('solicitacoes.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar solicitações',
      });
    }
    final data = await _readJsonObject(request) ?? <String, dynamic>{};
    final reqId =
        int.tryParse(pathId ?? '') ??
        _intValue(data, 'id') ??
        int.tryParse(request.url.queryParameters['id'] ?? '');
    if (reqId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final status =
        (data['status'] as String? ??
                request.url.queryParameters['status'] ??
                '')
            .trim()
            .toUpperCase();
    if (status.isEmpty) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'status é obrigatório',
      });
    }
    if (!_requestStatuses.contains(status)) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Status inválido. Use: ${_requestStatuses.join(', ')}',
      });
    }
    try {
      reqNotifService.updateRequestStatus(
        id: reqId,
        status: status,
        notes: data['notes'] as String?,
        actorId: identity.user.id,
      );
    } on ArgumentError {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Solicitação não encontrada',
      });
    }
    return _jsonResponse(200, {
      'success': true,
      'message': 'Status da solicitação atualizado',
    });
  }

  router.post(
    '/api/v1/solicitacoes/<id>/status',
    (Request request, String id) =>
        updateRequestStatusHandler(request, pathId: id),
  );
  router.post(
    '/api/v1/solicitacoes/status',
    (Request request) => updateRequestStatusHandler(request),
  );
}
