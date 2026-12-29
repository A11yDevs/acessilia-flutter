part of 'sdui_routes.dart';

// Rotas de solicitações de acessibilidade e webhook do Core.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas de solicitações de acessibilidade e webhook do Core.
void _registerRequestWebhookRoutes(_SduiContext c) {
  final router = c.router;
  final users = c.users;
  final materials = c.materials;
  final reqNotifService = c.reqNotifService;
  final effectiveWebhookToken = c.effectiveWebhookToken;
  final botAcessService = c.botAcessService;
  final scopedRequesterId = c.scopedRequesterId;

  // Accessibility requests

  // Alias em inglês das solicitações: mesma sessão/permissão da rota
  // /solicitacoes (o Bearer é o da sessão do usuário).
  router.post('/api/v1/accessibility-requests', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'error': 'Não autorizado.',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('solicitacoes.criar')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }

    // Form values arrive as strings; API clients may send an int.
    final materialId = _intValue(data, 'materialId');
    if (materialId == null) {
      return _jsonResponse(422, <String, dynamic>{
        'success': false,
        'message':
            'Informe o material da solicitação: escolha um material '
            'na lista ou digite o código dele.',
      });
    }
    // Mesmo escopo do detalhe: solicitar material fora do alcance
    // (ou inexistente) é 403 igual, sem confirmar existência.
    final scope = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      // Sem exigir publicação: solicitar acessibilidade é o
      // caminho para o material ainda não acessível da turma.
      requirePublished: false,
    );
    if (!scope.allowed) {
      return _jsonResponse(403, <String, dynamic>{
        'success': false,
        'error': 'forbidden',
        'message': 'Sem acesso a este material',
      });
    }
    try {
      // Pelo serviço (não direto no repositório): é ele que grava
      // auditoria, notifica gestors/revisores no banco e emite o
      // SSE filtrado por usuário. O alias direto pulava tudo isso.
      final created = reqNotifService.createRequest(
        materialId: materialId,
        requesterUserId: identity.user.id,
        priority: _stringValue(data, 'priority') ?? 'NORMAL',
        specificNotes: _stringValue(data, 'description'),
      );
      final requestId = created.id;
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'message': 'Solicitação de acessibilidade submetida.',
        'requestId': requestId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  router.get('/api/v1/accessibility-requests', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'error': 'Não autorizado.',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('solicitacoes.visualizar')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final query = request.url.queryParameters;
    final requests = reqNotifService.listRequests(
      status: query['status'],
      priority: query['priority'],
      // Gerenciar vê tudo (filtro opcional); demais só as próprias.
      requesterId: scopedRequesterId(
        identity.user,
        int.tryParse(query['requesterId'] ?? ''),
      ),
      limit: int.tryParse(query['limit'] ?? '200') ?? 200,
      offset: int.tryParse(query['offset'] ?? '0') ?? 0,
    );
    final list = requests.map((r) => r.toJson()).toList();
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'accessibilityRequests': list,
      'requests': list,
    });
  });

  // Webhooks

  router.post('/api/v1/webhooks/bot-acess', (Request request) async {
    // Fail-closed: sem SDUI_WEBHOOK_TOKEN configurado o webhook não
    // aceita nada (antes, sem token, qualquer um gravava
    // processedContent arbitrário como material processado). O
    // poller do Core continua sincronizando os jobs enquanto o
    // token não é definido na operação.
    if (effectiveWebhookToken == null ||
        !_bearerTokenMatches(request, effectiveWebhookToken)) {
      return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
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

    // Delegar ao serviço de integração bot-acess, que cria a versão
    // PROCESSADO_BOT, salva alt-texts e atualiza o job de processamento.
    final result = await botAcessService.handleJobCompleted(
      externalJobId: externalJobId,
      status: status,
      resultData: data,
    );

    if (!result['success']) {
      final error = result['error'] as String?;
      if (error == 'job_not_found') {
        return _jsonResponse(404, <String, dynamic>{
          'error': 'Job externo não localizado',
        });
      }
      return _jsonResponse(400, <String, dynamic>{
        'error': error ?? 'Falha ao processar job',
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'externalJobId': externalJobId,
      'status': status,
      'jobId': result['jobId'],
      'materialId': result['materialId'],
      'versionId': result['versionId'],
      'versionType': result['versionType'],
      'message': result['message'],
    });
  });
}
