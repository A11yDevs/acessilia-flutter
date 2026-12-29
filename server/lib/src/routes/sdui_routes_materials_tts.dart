part of 'sdui_routes.dart';

// Rotas de TTS/processamento de material e síntese de fala.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas de TTS/processamento de material e síntese de fala.
void _registerMaterialTtsProcessRoutes(_SduiContext c) {
  final router = c.router;
  final users = c.users;
  final materials = c.materials;
  final botAcessService = c.botAcessService;
  final ttsService = c.ttsService;
  final processedDocumentService = c.processedDocumentService;
  final createTtsChunksFromHtml = c.createTtsChunksFromHtml;
  final getAvailableVoices = c.getAvailableVoices;
  final ttsAccessError = c.ttsAccessError;
  final handleTtsSynthesize = c.handleTtsSynthesize;

  router.get('/api/v1/materials/<id>/tts/chunks', (
    Request request,
    String id,
  ) async {
    final materialId = int.tryParse(id);
    if (materialId == null) {
      // Sem sessão nem o id é validado: 401 antes de qualquer pista.
      return ttsAccessError(request) ??
          _jsonResponse(400, <String, dynamic>{
            'error': 'ID de material inválido.',
          });
    }
    final accessError = ttsAccessError(request, materialId: materialId);
    if (accessError != null) return accessError;

    // Material orfao de processamento (sem versao PROCESSADO_BOT)
    // nao tem texto para ler: erro claro em vez de 200 com zero
    // chunks, que a tela nao distinguia de "material vazio".
    final processedVersion = processedDocumentService
        .findProcessedVersionOrNull(materialId);
    if (processedVersion == null) {
      return _jsonResponse(409, <String, dynamic>{
        'success': false,
        'error': 'material_not_processed',
        'message':
            'Este material ainda não tem texto processado para leitura '
            'em voz alta. Solicite a acessibilidade do material ou '
            'aguarde o processamento terminar.',
        'materialId': materialId,
        'totalChunks': 0,
        'chunks': <Map<String, dynamic>>[],
        'voices': getAvailableVoices(),
      });
    }
    final enhanced = await processedDocumentService.loadProcessedHtmlEnhanced(
      processedVersion,
    );
    final chunks = createTtsChunksFromHtml(enhanced ?? '');
    if (chunks.isEmpty) {
      return _jsonResponse(409, <String, dynamic>{
        'success': false,
        'error': 'material_without_readable_text',
        'message':
            'O material foi processado, mas não foi encontrado texto '
            'legível para leitura em voz alta. Solicite o '
            'reprocessamento do material.',
        'materialId': materialId,
        'totalChunks': 0,
        'chunks': <Map<String, dynamic>>[],
        'voices': getAvailableVoices(),
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'materialId': materialId,
      'totalChunks': chunks.length,
      'chunks': chunks,
      'voices': getAvailableVoices(),
    });
  });

  /// Síntese de áudio (TTS) de um material.
  ///
  /// Sintetiza o `text` informado (ou o htmlContent do material, quando
  /// `text` não for fornecido) e retorna o áudio WAV.
  router.get('/api/v1/materials/<id>/tts/audio', (
    Request request,
    String id,
  ) async {
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return ttsAccessError(request) ??
          _jsonResponse(400, <String, dynamic>{
            'error': 'ID de material inválido.',
          });
    }
    final accessError = ttsAccessError(request, materialId: materialId);
    if (accessError != null) return accessError;

    final text = request.url.queryParameters['text'];
    final voice = request.url.queryParameters['voice'] ?? 'pt_BR-cadu-medium';
    final rate =
        double.tryParse(request.url.queryParameters['rate'] ?? '1.0') ?? 1.0;

    // Try to get processed HTML from the latest processed version if no text provided
    String rawText = text?.trim() ?? '';
    if (rawText.isEmpty) {
      final processedVersion = processedDocumentService
          .findProcessedVersionOrNull(materialId);
      if (processedVersion != null) {
        final enhanced = await processedDocumentService
            .loadProcessedHtmlEnhanced(processedVersion);
        rawText = (enhanced ?? '').trim();
      }
    }
    if (rawText.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Nenhum texto disponível para síntese.',
      });
    }

    try {
      final wav = await ttsService.synthesizeChunk(
        rawText,
        voice: voice,
        rate: rate,
      );
      return Response(
        200,
        body: wav as List<int>,
        headers: <String, String>{
          'content-type': 'audio/wav',
          'cache-control': 'no-cache',
        },
      );
    } on ArgumentError catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.message});
    } on StateError catch (e) {
      // Mensagens do serviço de TTS são pt-BR e seguras (sem caminho).
      return _jsonResponse(503, <String, dynamic>{'error': e.message});
    } catch (_) {
      return _jsonResponse(500, <String, dynamic>{
        'error': 'Não foi possível sintetizar o áudio agora.',
      });
    }
  });

  /// Retorna o HTML processado (acessível) de um material.
  ///
  /// Busca a versão `PROCESSADO_BOT` do material, carrega o HTML processado
  /// (cópia local primeiro, fetch remoto do Core como fallback) e o enriquece
  /// com o [MetaParser] para exibição acessível ao aluno.
  router.get('/api/v1/materials/<id>/processed', (
    Request request,
    String id,
  ) async {
    // Mesmo gate do TTS: o HTML processado é o conteúdo do material,
    // então exige sessão e o escopo do material (aluno só em material
    // publicado da turma dele). O 401 vem antes de validar id ou
    // existência, para anônimo não enumerar materiais.
    final authError = ttsAccessError(request);
    if (authError != null) return authError;
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'ID de material inválido.',
      });
    }
    final scopeError = ttsAccessError(request, materialId: materialId);
    if (scopeError != null) return scopeError;

    final material = materials.findById(materialId);
    if (material == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Material não encontrado.',
      });
    }

    final processedVersion = processedDocumentService
        .findProcessedVersionOrNull(materialId);
    if (processedVersion == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Nenhuma versão processada encontrada para este material.',
      });
    }

    final enhanced = await processedDocumentService.loadProcessedHtmlEnhanced(
      processedVersion,
    );
    if (enhanced == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Documento processado não disponível.',
      });
    }

    final meta = await processedDocumentService.loadProcessedMeta(
      processedVersion,
    );

    return _jsonResponse(200, <String, dynamic>{
      'materialId': materialId,
      'versionId': processedVersion.id,
      'versionNumber': processedVersion.versionNumber,
      'versionType': processedVersion.versionType,
      'html': enhanced,
      'meta': meta,
    });
  });

  /// Síntese de fala (TTS) de texto livre.
  ///
  /// Recebe `text` (e opcionalmente `voice` e `rate`) no body JSON ou nos
  /// parâmetros de query e retorna o áudio WAV. Suporta GET e POST.
  router.get('/api/v1/tts/synthesize', (Request request) async {
    return handleTtsSynthesize(request);
  });

  router.post('/api/v1/tts/synthesize', (Request request) async {
    return handleTtsSynthesize(request);
  });

  /// Dispara (ou re-dispara) o processamento no Core real a partir da
  /// versão ORIGINAL já salva. Sem body obrigatório.
  router.post('/api/v1/materials/<id>/process', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, {
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('materiais.enviar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para processar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {'error': 'ID de material inválido.'});
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: false,
    );
    if (!check.allowed) {
      final notFound = materials.findById(materialId) == null;
      return _jsonResponse(notFound ? 404 : 403, {
        'success': false,
        'error': notFound ? 'not_found' : 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    // Assíncrono (etapa 6): agenda e responde 202 sem esperar o
    // Core; o poller acompanha até concluir/falhar/cancelar.
    // Exceção pós-commit também é 202 reprocessável, nunca 500.
    final result = _scheduleDispatchSafe(
      botAcessService,
      materials,
      materialId: materialId,
      email: identity.user.email,
    );
    if (result['success'] == true || result['reprocessable'] == true) {
      return _jsonResponse(202, result);
    }
    return _jsonResponse(502, result);
  });

  /// Cancela o processamento ativo do material no Core e aqui.
  /// Mesmo gate do /process: permissão de envio + escopo.
  router.post('/api/v1/materials/<id>/process/cancel', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, {
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('materiais.enviar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para processar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {'error': 'ID de material inválido.'});
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: false,
    );
    if (!check.allowed) {
      final notFound = materials.findById(materialId) == null;
      return _jsonResponse(notFound ? 404 : 403, {
        'success': false,
        'error': notFound ? 'not_found' : 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    final result = await botAcessService.cancelActiveJobForMaterial(materialId);
    if (result['success'] == true) {
      return _jsonResponse(200, result);
    }
    return _jsonResponse(409, result);
  });
}
