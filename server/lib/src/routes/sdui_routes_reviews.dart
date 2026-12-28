part of 'sdui_routes.dart';

// Rotas de revisão de acessibilidade.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas de revisão de acessibilidade.
void _registerReviewRoutes(_SduiContext c) {
  final router = c.router;
  final reviewService = c.reviewService;
  final unauthorizedResponse = c.unauthorizedResponse;

  // ==================== PHASE 2: REVIEWS ROUTES ====================

  // POST /api/v1/reviews/iniciar - Start a review
  router.post('/api/v1/reviews/iniciar', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para iniciar revisão',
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
    final materialVersionId = _intValue(data, 'materialVersionId');
    final notes = _stringValue(data, 'notes');
    if (materialVersionId == null || materialVersionId <= 0) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe o material da fila para iniciar a revisão.',
      });
    }
    try {
      // Versão inexistente é ArgumentError no repositório -> 400,
      // nunca o 500 da FK. Iniciar põe o material EM_REVISAO.
      final review = reviewService.startReview(
        materialVersionId: materialVersionId,
        reviewerUserId: identity.user.id,
        notes: notes,
      );
      return _jsonResponse(201, {
        'success': true,
        'message':
            'Revisão iniciada de ${review.materialTitle ?? 'material'}. '
            'O material está em revisão.',
        'review': review.toJson(),
      });
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } on StateError catch (e) {
      return _jsonResponse(409, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    } catch (_) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message':
            'Não foi possível iniciar a revisão agora. '
            'Tente novamente em instantes.',
      });
    }
  });

  // GET /api/v1/reviews/fila - Materiais PROCESSADO aguardando revisão
  router.get('/api/v1/reviews/fila', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para ver a fila de revisão',
      });
    }
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    return _jsonResponse(200, {
      'success': true,
      'queue': reviewService
          .listQueue(limit: limit.clamp(1, 200))
          .map((q) => q.toJson())
          .toList(),
    });
  });

  // POST /api/v1/reviews/<id>/concluir - Conclude a review
  router.post('/api/v1/reviews/<id>/concluir', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para concluir revisão',
      });
    }
    final reviewId = int.tryParse(id);
    if (reviewId == null) {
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
    final statusStr = _stringValue(data, 'status');
    // A tela chama o campo de justificativa; API aceita notes.
    final notes =
        _stringValue(data, 'notes') ?? _stringValue(data, 'reviewNotes');
    final status = statusStr == null
        ? null
        : ReviewStatus.fromString(statusStr);
    if (status == null || status == ReviewStatus.emAndamento) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_status',
        'message':
            'Conclusão inválida. Aprove, reprove, solicite correção '
            'ou encerre a revisão superada.',
      });
    }
    // Encerrar como superada não decide o conteúdo e dispensa
    // justificativa; as decisões continuam exigindo.
    if (status != ReviewStatus.superada &&
        (notes == null || notes.trim().isEmpty)) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message':
            'Informe a justificativa para aprovar, reprovar ou '
            'solicitar correção.',
      });
    }
    // Decidir (aprovar/reprovar) exige revisoes.aprovar além de
    // avaliar; solicitar correção continua só com avaliar.
    final decides =
        status == ReviewStatus.aprovado || status == ReviewStatus.reprovado;
    if (decides && !identity.user.can('revisoes.aprovar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para aprovar ou reprovar materiais',
      });
    }
    try {
      final review = reviewService.concludeReview(
        reviewId: reviewId,
        status: status,
        notes: (notes ?? '').trim(),
        actorId: identity.user.id,
      );
      // Mensagem pelo status EFETIVO: concluir versão superada
      // (mesmo pedindo aprovar/reprovar/correção) encerra como
      // superada, sem publicar nem reprovar, e a versão nova
      // volta à fila como processada.
      final message = review.status == ReviewStatus.superada
          ? 'Revisão encerrada como superada: '
                '${review.materialTitle ?? 'material'} foi '
                'reprocessado durante a revisão, não foi publicado '
                'nem reprovado e a versão nova aguarda revisão na '
                'fila.'
          : 'Revisão concluída: '
                '${review.materialTitle ?? 'material'} '
                '${switch (review.status) {
                  ReviewStatus.aprovado => 'aprovado e publicado',
                  ReviewStatus.reprovado => 'reprovado',
                  ReviewStatus.correcaoSolicitada => 'com correção solicitada',
                  _ => 'em revisão',
                }}.';
      return _jsonResponse(200, {
        'success': true,
        'message': message,
        'review': review.toJson(),
      });
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } on StateError catch (e) {
      return _jsonResponse(409, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    } catch (_) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message':
            'Não foi possível concluir a revisão agora. '
            'Tente novamente em instantes.',
      });
    }
  });

  // GET /api/v1/reviews - List reviews (queue/history)
  router.get('/api/v1/reviews', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar revisões',
      });
    }
    final status = request.url.queryParameters['status'];
    final reviewerId = int.tryParse(
      request.url.queryParameters['reviewerId'] ?? '',
    );
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final reviewsList = reviewService.listReviews(
      status: status,
      reviewerId: reviewerId,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'reviews': reviewsList.map((r) => r.toJson()).toList(),
    });
  });

  // GET /api/v1/reviews/<id>/comentarios - List review comments
  router.get('/api/v1/reviews/<id>/comentarios', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar comentários',
      });
    }
    final reviewId = int.tryParse(id);
    if (reviewId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final comments = reviewService.listComments(reviewId);
    return _jsonResponse(200, {
      'success': true,
      'comments': comments.map((c) => c.toJson()).toList(),
    });
  });

  // POST /api/v1/reviews/<id>/comentarios - Add comment to review
  router.post('/api/v1/reviews/<id>/comentarios', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para comentar revisão',
      });
    }
    final reviewId = int.tryParse(id);
    if (reviewId == null) {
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
    final pageOrSection = data['pageOrSection'] as String?;
    final comment = data['comment'] as String?;
    final severity = data['severity'] as String? ?? 'OBSERVACAO';
    if (comment == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'comment é obrigatório',
      });
    }
    reviewService.addComment(
      reviewId: reviewId,
      userId: identity.user.id,
      pageOrSection: pageOrSection,
      comment: comment,
      severity: severity,
    );
    return _jsonResponse(201, {
      'success': true,
      'message': 'Comentário adicionado',
    });
  });
}
