import 'package:sqlite3/sqlite3.dart';

import 'material_repository.dart';

/// Review status enum matching the ufg schema.
enum ReviewStatus {
  emAndamento('EM_ANDAMENTO'),
  aprovado('APROVADO'),
  reprovado('REPROVADO'),
  correcaoSolicitada('CORRECAO_SOLICITADA');

  const ReviewStatus(this.value);
  final String value;

  static ReviewStatus? fromString(String value) {
    final statuses = ReviewStatus.values.where(
      (s) => s.value == value.toUpperCase(),
    );
    return statuses.isEmpty ? null : statuses.first;
  }
}

/// A review row with joined data.
class Review {
  Review({
    required this.id,
    required this.materialVersionId,
    required this.reviewerUserId,
    required this.status,
    this.generalNotes,
    required this.createdAt,
    this.finishedAt,
    this.materialTitle,
    this.reviewerName,
  });

  final int id;
  final int materialVersionId;
  final int reviewerUserId;
  final ReviewStatus status;
  final String? generalNotes;
  final DateTime createdAt;
  final DateTime? finishedAt;
  final String? materialTitle;
  final String? reviewerName;

  Map<String, Object?> toJson() => {
        'id': id,
        'materialVersionId': materialVersionId,
        'reviewerUserId': reviewerUserId,
        'status': status.value,
        'generalNotes': generalNotes,
        'createdAt': createdAt.toIso8601String(),
        'finishedAt': finishedAt?.toIso8601String(),
        if (materialTitle != null) 'materialTitle': materialTitle,
        if (reviewerName != null) 'reviewerName': reviewerName,
      };
}

/// Review comment (apontamento) row.
class ReviewComment {
  ReviewComment({
    required this.id,
    required this.reviewId,
    required this.userId,
    this.pageOrSection,
    required this.comment,
    required this.severity,
    required this.createdAt,
    this.userName,
  });

  final int id;
  final int reviewId;
  final int userId;
  final String? pageOrSection;
  final String comment;
  final String severity;
  final DateTime createdAt;
  final String? userName;

  Map<String, Object?> toJson() => {
        'id': id,
        'reviewId': reviewId,
        'userId': userId,
        'pageOrSection': pageOrSection,
        'comment': comment,
        'severity': severity,
        'createdAt': createdAt.toIso8601String(),
        if (userName != null) 'userName': userName,
      };
}

/// Typed access to reviews and review comments.
class ReviewRepository {
  ReviewRepository(this._db);

  final Database _db;

  Review? findById(int id) {
    final rows = _db.select(
      'SELECT r.*, mv.material_id, m.title AS material_title, u.name AS reviewer_name '
      'FROM reviews r '
      'JOIN material_versions mv ON mv.id = r.material_version_id '
      'JOIN materials m ON m.id = mv.material_id '
      'JOIN users u ON u.id = r.reviewer_user_id '
      'WHERE r.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _reviewFromRow(rows.first);
  }

  /// Find an active (not finished) review for a material version.
  Review? findActiveByVersion(int materialVersionId) {
    final rows = _db.select(
      'SELECT r.*, mv.material_id, m.title AS material_title, u.name AS reviewer_name '
      'FROM reviews r '
      'JOIN material_versions mv ON mv.id = r.material_version_id '
      'JOIN materials m ON m.id = mv.material_id '
      'JOIN users u ON u.id = r.reviewer_user_id '
      'WHERE r.material_version_id = ? AND r.status IN (\'EM_ANDAMENTO\') '
      'LIMIT 1',
      [materialVersionId],
    );
    return rows.isEmpty ? null : _reviewFromRow(rows.first);
  }

  List<Review> list({
    String? status,
    int? reviewerId,
    int? materialVersionId,
    int limit = 200,
    int offset = 0,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('r.status = ?');
      params.add(status);
    }
    if (reviewerId != null) {
      where.add('r.reviewer_user_id = ?');
      params.add(reviewerId);
    }
    if (materialVersionId != null) {
      where.add('r.material_version_id = ?');
      params.add(materialVersionId);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT r.*, mv.material_id, m.title AS material_title, u.name AS reviewer_name '
      'FROM reviews r '
      'JOIN material_versions mv ON mv.id = r.material_version_id '
      'JOIN materials m ON m.id = mv.material_id '
      'JOIN users u ON u.id = r.reviewer_user_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY r.created_at DESC LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_reviewFromRow).toList();
  }

  int count({String? status, int? reviewerId}) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('status = ?');
      params.add(status);
    }
    if (reviewerId != null) {
      where.add('reviewer_user_id = ?');
      params.add(reviewerId);
    }
    return _db.select(
      'SELECT COUNT(*) AS total FROM reviews '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      params,
    ).first['total'] as int;
  }

  Review startReview({
    required int materialVersionId,
    required int reviewerUserId,
    String? notes,
  }) {
    // Check for existing active review
    final existing = findActiveByVersion(materialVersionId);
    if (existing != null) {
      throw StateError('Já existe uma revisão em andamento para esta versão');
    }

    _db.execute(
      'INSERT INTO reviews (material_version_id, reviewer_user_id, status, general_notes, created_at) '
      'VALUES (?, ?, \'EM_ANDAMENTO\', ?, CURRENT_TIMESTAMP)',
      [materialVersionId, reviewerUserId, notes],
    );
    final id = _db.lastInsertRowId;
    return findById(id)!;
  }

  Review concludeReview({
    required int reviewId,
    required ReviewStatus status,
    required String notes,
    int? actorId,
  }) {
    final review = findById(reviewId);
    if (review == null) {
      throw StateError('Revisão não encontrada');
    }
    if (review.status != ReviewStatus.emAndamento) {
      throw StateError('Apenas revisões em andamento podem ser concluídas');
    }
    if (status == ReviewStatus.aprovado || status == ReviewStatus.reprovado) {
      if (notes.trim().isEmpty) {
        throw ArgumentError('Justificativa é obrigatória para aprovar ou reprovar');
      }
    }

    // reviews não tem updated_at (001_initial_schema.sql); incluí-lo
    // aqui fazia concluir revisão sempre dar 500.
    _db.execute(
      'UPDATE reviews SET status = ?, general_notes = ?, finished_at = CURRENT_TIMESTAMP '
      'WHERE id = ?',
      [status.value, notes, reviewId],
    );

    // Update material status based on review outcome
    final mvRows = _db.select(
      'SELECT mv.material_id, m.current_status FROM material_versions mv '
      'JOIN materials m ON m.id = mv.material_id '
      'WHERE mv.id = ?',
      [review.materialVersionId],
    );
    if (mvRows.isNotEmpty) {
      final materialId = mvRows.first['material_id'] as int;
      String newStatus;
      switch (status) {
        case ReviewStatus.aprovado:
          // Aprovar publica: o escopo do aluno exige PUBLICADO, então
          // parar em APROVADO deixava o material processado e revisado
          // inacessível para quem ele foi feito. O agendamento continua
          // valendo — publish_at futuro segue barrando o aluno no
          // checkScope até a data chegar. Material legado sem turma
          // ganha a turma única do professor na disciplina.
          MaterialRepository(_db)
              .backfillUniqueClassIds(materialId: materialId);
          newStatus = 'PUBLICADO';
          break;
        case ReviewStatus.reprovado:
          newStatus = 'REPROVADO';
          break;
        case ReviewStatus.correcaoSolicitada:
          newStatus = 'CORRECAO_SOLICITADA';
          break;
        default:
          newStatus = mvRows.first['current_status'] as String;
      }
      _db.execute(
        'UPDATE materials SET current_status = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?',
        [newStatus, materialId],
      );
    }

    return findById(reviewId)!;
  }

  void addComment({
    required int reviewId,
    required int userId,
    String? pageOrSection,
    required String comment,
    String severity = 'OBSERVACAO',
  }) {
    _db.execute(
      'INSERT INTO review_comments (review_id, user_id, page_or_section, comment, severity, created_at) '
      'VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)',
      [reviewId, userId, pageOrSection, comment, severity],
    );
  }

  List<ReviewComment> listComments(int reviewId) {
    final rows = _db.select(
      'SELECT rc.*, u.name AS user_name FROM review_comments rc '
      'JOIN users u ON u.id = rc.user_id '
      'WHERE rc.review_id = ? ORDER BY rc.created_at',
      [reviewId],
    );
    return rows.map(_commentFromRow).toList();
  }

  Review _reviewFromRow(Row row) {
    final createdAtStr = row['created_at'] as String;
    final finishedAtStr = row['finished_at'] as String?;
    return Review(
      id: row['id'] as int,
      materialVersionId: row['material_version_id'] as int,
      reviewerUserId: row['reviewer_user_id'] as int,
      status: ReviewStatus.fromString(row['status'] as String) ?? ReviewStatus.emAndamento,
      generalNotes: row['general_notes'] as String?,
      createdAt: DateTime.parse(createdAtStr),
      finishedAt: finishedAtStr != null ? DateTime.parse(finishedAtStr) : null,
      materialTitle: row['material_title'] as String?,
      reviewerName: row['reviewer_name'] as String?,
    );
  }

  ReviewComment _commentFromRow(Row row) {
    final createdAtStr = row['created_at'] as String;
    return ReviewComment(
      id: row['id'] as int,
      reviewId: row['review_id'] as int,
      userId: row['user_id'] as int,
      pageOrSection: row['page_or_section'] as String?,
      comment: row['comment'] as String,
      severity: row['severity'] as String,
      createdAt: DateTime.parse(createdAtStr),
      userName: row['user_name'] as String?,
    );
  }
}
