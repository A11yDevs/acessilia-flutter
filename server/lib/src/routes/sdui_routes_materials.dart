part of 'sdui_routes.dart';

// Rotas de materiais (upload, detalhe, versões, download).
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas de materiais (upload, detalhe, versões, download).
void _registerMaterialRoutes(_SduiContext c) {
  final router = c.router;
  final db = c.db;
  final users = c.users;
  final audit = c.audit;
  final materials = c.materials;
  final materialUpload = c.materialUpload;
  final botAcessService = c.botAcessService;
  final materialDownload = c.materialDownload;
  final unauthorizedResponse = c.unauthorizedResponse;

  // ==================== PHASE 2: MATERIALS ROUTES ====================
  // GET /api/v1/materials/upload-subjects - disciplinas p/ upload
  router.get('/api/v1/materials/upload-subjects', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) return _jsonResponse(401, unauthorizedResponse());
    if (!identity.user.can('materiais.enviar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para enviar materiais',
      });
    }
    final bypass =
        identity.user.isAdmin ||
        identity.user.roles.contains('GESTOR_ACESSIBILIDADE');
    final rows = bypass
        ? db.db.select(
            "SELECT id, code, name FROM subjects WHERE status = 'ACTIVE' ORDER BY name",
          )
        : db.db.select(
            'SELECT DISTINCT s.id, s.code, s.name FROM subjects s '
            'JOIN classes c ON c.subject_id = s.id '
            'JOIN class_teachers ct ON ct.class_id = c.id '
            "WHERE ct.teacher_user_id = ? AND s.status = 'ACTIVE' ORDER BY s.name",
            [identity.user.id],
          );
    return _jsonResponse(200, {
      'success': true,
      'subjects': [
        for (final r in rows)
          {'id': r['id'], 'code': r['code'], 'name': r['name']},
      ],
    });
  });

  // POST /api/v1/materials - Upload material (multipart/form-data)
  router.post('/api/v1/materials', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.enviar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para enviar materiais',
      });
    }
    try {
      final result = await materialUpload.handleUpload(request, identity);
      // Pós-commit: nem auditoria nem agendamento podem virar 500
      // (cliente reenviaria e duplicaria o material já salvo).
      try {
        audit.add(
          userId: identity.user.id,
          action: 'MATERIAL_UPLOADED',
          resource: 'material',
          resourceId: result.material.id.toString(),
          details: {
            'title': result.material.title,
            'category': result.material.category,
            'version': result.version.versionNumber,
            'sha256': result.version.sha256Hash,
          },
        );
      } catch (e) {
        stderr.writeln('[upload] auditoria falhou pós-commit: $e');
      }
      // Dispatch assíncrono ao Core (etapa 6): o job nasce PENDING
      // no banco e a submissão roda em segundo plano; a resposta
      // 202 não espera o Core, então timeout de proxy não vira
      // 502 com o job andando. Falha do Core não desfaz o upload;
      // material vai a FALHA_PROCESSAMENTO e pode reprocessar.
      // Exceção ao agendar idem: 202 reprocessável (ver helper).
      final processing = _scheduleDispatchSafe(
        botAcessService,
        materials,
        materialId: result.material.id,
        email: identity.user.email,
      );
      final materialNow = materials.findById(result.material.id);
      return _jsonResponse(202, {
        'success': true,
        'material': (materialNow ?? result.material).toJson(),
        'version': result.version.toJson(),
        'processing': processing,
      });
    } on BodyTooLargeException {
      // Contagem em streaming estourou: o middleware traduz em 413.
      rethrow;
    } on UploadError catch (e) {
      return _jsonResponse(e.statusCode, {
        'success': false,
        'error': 'upload_error',
        'message': e.message,
      });
    } catch (e) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message': 'Erro ao processar upload: $e',
      });
    }
  });

  // GET /api/v1/materials - List materials with filters
  router.get('/api/v1/materials', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    final status = request.url.queryParameters['status'];
    final subjectId = int.tryParse(
      request.url.queryParameters['subjectId'] ?? '',
    );
    final classId = int.tryParse(request.url.queryParameters['classId'] ?? '');
    final teacherId = int.tryParse(
      request.url.queryParameters['teacherId'] ?? '',
    );
    // LIMIT negativo no SQLite é "sem limite": clamp 1..200.
    final limit =
        (int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200)
            .clamp(1, 200);
    final offset =
        (int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0).clamp(
          0,
          1 << 31,
        );
    final items = materials.listScoped(
      user: identity.user,
      status: status,
      subjectId: subjectId,
      classId: classId,
      teacherUserId: teacherId,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      // Aliases status/subject: cliente nativo e telas RFW leem esses nomes.
      'materials': items
          .map(
            (m) => <String, Object?>{
              ...m.toJson(),
              'status': m.currentStatus,
              'subject': m.subjectName,
            },
          )
          .toList(),
    });
  });

  // GET /api/v1/materials/<id> - Get material detail with scope check
  router.get('/api/v1/materials/<id>', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: identity.user.roles.contains('ALUNO'),
    );
    if (!check.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    final material = check.material!;
    // Detalhe rico (etapa 13): audiodescrição das imagens e
    // fórmulas verbalizadas da versão processada, as mesmas
    // seções da tela material_detail. Material não processado
    // não busca o Core; o vazio declara o motivo.
    final richDetail = await c.richDetailScreenData(material);
    return _jsonResponse(200, {
      'success': true,
      'material': <String, Object?>{
        ...material.toJson(includeContent: true),
        'status': material.currentStatus,
        'subject': material.subjectName,
        'htmlContent': '',
      },
      'richDetail': <String, Object?>{
        'images': richDetail['images'],
        'imagesState': richDetail['imagesState'],
        'imagesNotice': richDetail['imagesNotice'],
        'imagesEmptyLabel': richDetail['imagesEmptyLabel'],
        'formulas': richDetail['formulas'],
        'formulasState': richDetail['formulasState'],
        'formulasNotice': richDetail['formulasNotice'],
        'formulasEmptyLabel': richDetail['formulasEmptyLabel'],
      },
      // Campos planos para as telas RFW (material_detail lê title direto).
      'materialId': material.id,
      'title': material.title,
      'description': material.description ?? '',
      'status': material.currentStatus,
      'subject': material.subjectName,
      'htmlContent': '',
    });
  });

  // GET /api/v1/materials/<id>/versions - List material versions
  router.get('/api/v1/materials/<id>/versions', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    // Mesmo gate do detalhe: aluno só vê versões de material
    // publicado (e com publish_at já vencido); professor/revisor
    // seguem vendo antes da publicação.
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: identity.user.roles.contains('ALUNO'),
    );
    if (!check.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    final versions = materials.versions(materialId);
    return _jsonResponse(200, {
      'success': true,
      'materialId': materialId,
      'versions': versions.map((v) => v.toJson()).toList(),
    });
  });

  // GET /api/v1/materials/<id>/diff?v1=<n>&v2=<n> - Diff real
  // entre duas versões (n = version_number) do mesmo material:
  // metadados sempre, linhas quando há texto acessível dos dois
  // lados. Mesmo gate de escopo do detalhe/versions.
  router.get('/api/v1/materials/<id>/diff', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final v1 = int.tryParse(request.url.queryParameters['v1'] ?? '');
    final v2 = int.tryParse(request.url.queryParameters['v2'] ?? '');
    if (v1 == null || v2 == null || v1 < 1 || v2 < 1) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message':
            'Informe v1 e v2 com o número das versões a comparar.',
      });
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: identity.user.roles.contains('ALUNO'),
    );
    if (!check.allowed) {
      final notFound = materials.findById(materialId) == null;
      return _jsonResponse(notFound ? 404 : 403, {
        'success': false,
        'error': notFound ? 'not_found' : 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    final versions = materials.versions(materialId);
    MaterialVersion? byNumber(int number) {
      for (final version in versions) {
        if (version.versionNumber == number) return version;
      }
      return null;
    }

    final from = byNumber(v1);
    final to = byNumber(v2);
    if (from == null || to == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'version_not_found',
        'message':
            'Versão ${from == null ? v1 : v2} não existe neste material.',
        'availableVersions':
            versions.map((v) => v.versionNumber).toList(),
      });
    }
    final result = const MaterialDiffService().diff(
      from: from,
      to: to,
      fromText: await c.versionDiffText(from),
      toText: await c.versionDiffText(to),
    );
    return _jsonResponse(200, {
      'success': true,
      'materialId': materialId,
      'v1': v1,
      'v2': v2,
      'versions': {'v1': from.toJson(), 'v2': to.toJson()},
      ...result,
    });
  });

  // POST /api/v1/materials/<id>/alt-texts/<versionId> - Update alt-text
  router.post('/api/v1/materials/<id>/alt-texts/<versionId>', (
    Request request,
    String id,
    String versionId,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.alt_texts')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar alt-texts',
      });
    }
    final materialId = int.tryParse(id);
    final vid = int.tryParse(versionId);
    if (materialId == null || vid == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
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
    final altTextId = int.tryParse(data['altTextId']?.toString() ?? '');
    final humanAlt = data['humanReviewedAlt'] as String?;
    final status = data['status'] as String?;
    if (altTextId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'altTextId é obrigatório',
      });
    }
    materials.updateAltText(
      altTextId: altTextId,
      humanReviewedAlt: humanAlt,
      status: status,
      reviewedByUserId: identity.user.id,
    );
    return _jsonResponse(200, {
      'success': true,
      'message': 'Alt-text atualizado',
    });
  });

  // POST /api/v1/materials/<id>/feedback - Add feedback
  router.post('/api/v1/materials/<id>/feedback', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.roles.contains('ALUNO')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Apenas alunos podem enviar feedback',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: true,
    );
    if (!check.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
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
    final issueType = data['issueType'] as String?;
    final description = data['description'] as String?;
    if (issueType == null || description == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'issueType e description são obrigatórios',
      });
    }
    final feedbackId = materials.addFeedback(
      materialId: materialId,
      studentUserId: identity.user.id,
      issueType: issueType,
      description: description,
    );
    audit.add(
      userId: identity.user.id,
      action: 'FEEDBACK_CREATED',
      resource: 'material_feedback',
      resourceId: feedbackId.toString(),
      details: {'materialId': materialId, 'issueType': issueType},
    );
    return _jsonResponse(201, {'success': true, 'feedbackId': feedbackId});
  });

  // POST /api/v1/materials/feedbacks/<feedbackId>/status - Update feedback status
  router.post('/api/v1/materials/feedbacks/<feedbackId>/status', (
    Request request,
    String feedbackId,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.feedbacks')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar feedbacks',
      });
    }
    final fid = int.tryParse(feedbackId);
    if (fid == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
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
    final status = data['status'] as String?;
    if (status == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'status é obrigatório',
      });
    }
    materials.updateFeedbackStatus(fid, status);
    return _jsonResponse(200, {
      'success': true,
      'message': 'Status do feedback atualizado',
    });
  });

  // POST /api/v1/materials/bulk - Bulk actions on materials
  router.post('/api/v1/materials/bulk', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.bulk')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para ações em lote',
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
    final materialIds =
        (data['materialIds'] as List?)
            ?.map((e) => int.tryParse(e.toString()) ?? 0)
            .where((e) => e > 0)
            .toList() ??
        [];
    final action = data['action'] as String?;
    if (materialIds.isEmpty || action == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'materialIds e action são obrigatórios',
      });
    }
    final affected = materials.bulkAction(
      materialIds: materialIds,
      action: action,
      actorId: identity.user.id,
    );
    audit.add(
      userId: identity.user.id,
      action: 'MATERIAL_BULK_${action.toUpperCase()}',
      resource: 'material',
      details: {
        'materialIds': materialIds,
        'action': action,
        'affected': affected,
      },
    );
    return _jsonResponse(200, {'success': true, 'affected': affected});
  });

  // GET /api/v1/materials/<id>/download - Multi-format download
  router.get('/api/v1/materials/<id>/download', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.baixar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para baixar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final formatStr =
        request.url.queryParameters['format']?.toLowerCase() ?? 'html';
    final format = parseDownloadFormat(formatStr);
    if (format == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_format',
        'message':
            'Formato inválido. Use: html, txt, docx, pdf, pdf_ua, mp3, zip',
      });
    }
    final check = materialDownload.checkDownloadScope(
      materialId: materialId,
      userId: identity.user.id,
      format: format,
    );
    if (!check.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    try {
      final (bytes, filename) = await materialDownload.generateDownload(
        materialId,
        format,
      );
      // ASCII fallback + RFC 5987 UTF-8 name (titles have accents);
      // a raw non-ASCII header value can break the download.
      final asciiName = filename.replaceAll(RegExp(r'[^\x20-\x7E]'), '_');
      return Response.ok(
        bytes,
        headers: {
          'content-type': format.contentType,
          'content-disposition':
              'attachment; filename="$asciiName"; '
              "filename*=UTF-8''${Uri.encodeComponent(filename)}",
        },
      );
    } on DownloadUnavailableException catch (e) {
      return _jsonResponse(503, {
        'success': false,
        'error': 'format_unavailable',
        'message': e.message,
      });
    } on StateError catch (e) {
      // StateError messages from the download service are pt-BR and
      // user-safe (no internal paths).
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_available',
        'message': e.message,
      });
    } catch (_) {
      // Never echo the exception: it can carry internal paths.
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message':
            'Não foi possível gerar o download agora. '
            'Tente novamente em instantes.',
      });
    }
  });
}
