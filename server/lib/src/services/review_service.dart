import 'dart:async';

import 'package:sqlite3/sqlite3.dart';

import '../data/repositories/review_repository.dart';
import '../data/repositories/user_repository.dart';
import '../data/repositories/audit_repository.dart';
import 'notification_sse_event.dart';

/// Review service orchestrating the human review flow with SSE and audit.
class ReviewService {
  ReviewService({
    required Database db,
    required UserRepository users,
    required ReviewRepository reviews,
    required AuditRepository audit,
    required StreamController<NotificationSseEvent>? sseController,
  }) : _db = db,
       _users = users,
       _reviews = reviews,
       _audit = audit,
       _sse = sseController;

  final Database _db;
  final UserRepository _users;
  final ReviewRepository _reviews;
  final AuditRepository _audit;
  final StreamController<NotificationSseEvent>? _sse;

  /// Starts a review for [materialVersionId] by [reviewerUserId].
  ///
  /// Throws if a review is already in progress for this version.
  /// Requires REVISOR or GESTOR_ACESSIBILIDADE role.
  Review startReview({
    required int materialVersionId,
    required int reviewerUserId,
    String? notes,
  }) {
    final reviewer = _users.findById(reviewerUserId);
    if (reviewer == null || !reviewer.isActive) {
      throw ArgumentError('Revisor não encontrado ou inativo');
    }
    if (!reviewer.can('revisoes.avaliar')) {
      throw ArgumentError('Usuário não tem permissão para revisar materiais');
    }

    final review = _reviews.startReview(
      materialVersionId: materialVersionId,
      reviewerUserId: reviewerUserId,
      notes: notes,
    );

    _audit.add(
      userId: reviewerUserId,
      action: 'REVIEW_STARTED',
      resource: 'review',
      resourceId: review.id.toString(),
      details: {'materialVersionId': materialVersionId, 'notes': notes},
    );

    _broadcastSse(
      'review.started',
      recipientUserIds: _reviewRecipients(
        materialVersionId: materialVersionId,
        excludeUserId: reviewerUserId,
      ),
      title: 'Revisão iniciada',
      message: 'A revisão de um material foi iniciada.',
      data: {
        'reviewId': review.id,
        'materialVersionId': materialVersionId,
        'reviewerId': reviewerUserId,
      },
    );

    return review;
  }

  /// Concludes a review with the given [status] and mandatory [notes].
  ///
  /// Updates material status, emits SSE, and logs audit.
  Review concludeReview({
    required int reviewId,
    required ReviewStatus status,
    required String notes,
    int? actorId,
  }) {
    // Avaliar não basta para decidir: aprovar/reprovar exige
    // `revisoes.aprovar` (solicitar correção fica em `revisoes.avaliar`).
    // A rota já responde 403 antes; aqui é a segunda trava para
    // quem chamar o serviço direto.
    if (actorId != null) {
      final actor = _users.findById(actorId);
      if (actor == null || !actor.isActive) {
        throw ArgumentError('Usuário não encontrado ou inativo');
      }
      if (!actor.can('revisoes.avaliar')) {
        throw ArgumentError('Usuário não tem permissão para concluir revisão');
      }
      final decides =
          status == ReviewStatus.aprovado || status == ReviewStatus.reprovado;
      if (decides && !actor.can('revisoes.aprovar')) {
        throw ArgumentError('Sem permissão para aprovar ou reprovar materiais');
      }
    }
    final review = _reviews.concludeReview(
      reviewId: reviewId,
      status: status,
      notes: notes,
      actorId: actorId,
    );

    // Status efetivo, não o pedido: concluir versão superada por
    // reprocessamento encerra como SUPERADA mesmo se pediram
    // aprovar/reprovar/correção — auditoria e SSE registram o que
    // de fato aconteceu (e o pedido, quando difere).
    _audit.add(
      userId: actorId,
      action: 'REVIEW_CONCLUDED',
      resource: 'review',
      resourceId: reviewId.toString(),
      details: {
        'status': review.status.value,
        if (review.status != status) 'requestedStatus': status.value,
        'notes': notes,
        'materialVersionId': review.materialVersionId,
      },
    );

    _broadcastSse(
      'review.concluded',
      recipientUserIds: _reviewRecipients(
        materialVersionId: review.materialVersionId,
        excludeUserId: actorId,
      ),
      title: 'Revisão concluída',
      message: 'Uma revisão foi concluída.',
      data: {
        'reviewId': reviewId,
        'status': review.status.value,
        'materialVersionId': review.materialVersionId,
      },
    );

    return review;
  }

  /// Adds a comment (apontamento) to a review.
  void addComment({
    required int reviewId,
    required int userId,
    String? pageOrSection,
    required String comment,
    String severity = 'OBSERVACAO',
  }) {
    final review = _reviews.findById(reviewId);
    if (review == null) {
      throw ArgumentError('Revisão não encontrada');
    }
    if (review.status != ReviewStatus.emAndamento) {
      throw StateError(
        'Comentários só podem ser adicionados a revisões em andamento',
      );
    }

    _reviews.addComment(
      reviewId: reviewId,
      userId: userId,
      pageOrSection: pageOrSection,
      comment: comment,
      severity: severity,
    );

    _audit.add(
      userId: userId,
      action: 'REVIEW_COMMENT_ADDED',
      resource: 'review_comment',
      resourceId: reviewId.toString(),
      details: {'pageOrSection': pageOrSection, 'severity': severity},
    );
  }

  /// Fila do revisor: materiais PROCESSADO aguardando revisão.
  List<ReviewQueueItem> listQueue({int limit = 200}) =>
      _reviews.listQueue(limit: limit);

  List<Review> listReviews({
    String? status,
    int? reviewerId,
    int limit = 200,
    int offset = 0,
  }) {
    return _reviews.list(
      status: status,
      reviewerId: reviewerId,
      limit: limit,
      offset: offset,
    );
  }

  int countReviews({String? status, int? reviewerId}) {
    return _reviews.count(status: status, reviewerId: reviewerId);
  }

  List<ReviewComment> listComments(int reviewId) {
    return _reviews.listComments(reviewId);
  }

  /// Quem acompanha a revisão: o professor dono do material e a
  /// supervisão (admin/gestor/revisor ativos), menos quem fez a
  /// ação (a tela dele já confirma o envio; ecoar duplicaria o
  /// anúncio). Aluno e demais professores não recebem nada.
  Set<int> _reviewRecipients({
    required int materialVersionId,
    int? excludeUserId,
  }) {
    final rows = _db.select(
      'SELECT m.teacher_user_id AS id FROM material_versions mv '
      'JOIN materials m ON m.id = mv.material_id WHERE mv.id = ? '
      'UNION '
      'SELECT DISTINCT u.id FROM users u '
      'JOIN user_roles ur ON ur.user_id = u.id '
      'JOIN roles r ON r.id = ur.role_id '
      "WHERE r.code IN ('ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', "
      "'REVISOR') AND u.status = 'ACTIVE'",
      [materialVersionId],
    );
    return <int>{
      for (final row in rows)
        if (row['id'] is int && row['id'] != excludeUserId) row['id'] as int,
    };
  }

  /// Emite só para [recipientUserIds]; conjunto vazio não emite
  /// nada (fail-closed, nunca broadcast para todo autenticado).
  void _broadcastSse(
    String event, {
    required Set<int> recipientUserIds,
    String? title,
    String? message,
    Map<String, Object?> data = const <String, Object?>{},
  }) {
    final controller = _sse;
    if (controller == null || controller.isClosed) return;
    if (recipientUserIds.isEmpty) return;
    controller.add(
      NotificationSseEvent(
        type: event,
        recipientUserIds: recipientUserIds,
        title: title,
        message: message,
        data: data,
      ),
    );
  }
}
