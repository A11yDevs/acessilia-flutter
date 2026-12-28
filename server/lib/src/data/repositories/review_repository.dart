import 'package:sqlite3/sqlite3.dart';

import 'material_repository.dart';

/// Review status enum matching the ufg schema.
enum ReviewStatus {
  emAndamento('EM_ANDAMENTO'),
  aprovado('APROVADO'),
  reprovado('REPROVADO'),
  correcaoSolicitada('CORRECAO_SOLICITADA'),
  // Encerrada sem decisão: o Core reprocessou o material durante a
  // revisão e a versão revisada deixou de ser a atual. Não publica,
  // não reprova e não pede correção — a versão nova volta à fila.
  superada('SUPERADA');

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
    this.materialId,
    required this.reviewerUserId,
    required this.status,
    this.generalNotes,
    required this.createdAt,
    this.finishedAt,
    this.materialTitle,
    this.reviewerName,
    this.superseded = false,
  });

  final int id;
  final int materialVersionId;
  final int? materialId;
  final int reviewerUserId;
  final ReviewStatus status;
  final String? generalNotes;
  final DateTime createdAt;
  final DateTime? finishedAt;
  final String? materialTitle;
  final String? reviewerName;

  /// Existe versão `PROCESSADO_BOT` mais nova que a revisada
  /// (reprocessamento durante a revisão): concluir esta revisão
  /// não pode decidir o destino da versão nova.
  final bool superseded;

  Map<String, Object?> toJson() => {
    'id': id,
    'materialVersionId': materialVersionId,
    if (materialId != null) 'materialId': materialId,
    'reviewerUserId': reviewerUserId,
    'status': status.value,
    'generalNotes': generalNotes,
    'createdAt': createdAt.toIso8601String(),
    'finishedAt': finishedAt?.toIso8601String(),
    if (materialTitle != null) 'materialTitle': materialTitle,
    if (reviewerName != null) 'reviewerName': reviewerName,
    'superseded': superseded,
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

/// Material `PROCESSADO` aguardando o revisor iniciar a revisão:
/// a versão a revisar é a `PROCESSADO_BOT` mais recente dele.
class ReviewQueueItem {
  ReviewQueueItem({
    required this.materialId,
    required this.materialVersionId,
    required this.title,
    required this.status,
    this.subjectName,
    this.teacherName,
    required this.updatedAt,
  });

  final int materialId;
  final int materialVersionId;
  final String title;
  final String status;
  final String? subjectName;
  final String? teacherName;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'materialId': materialId,
    'materialVersionId': materialVersionId,
    'title': title,
    'status': status,
    if (subjectName != null) 'subjectName': subjectName,
    if (teacherName != null) 'teacherName': teacherName,
    'updatedAt': updatedAt.toIso8601String(),
  };
}

/// Typed access to reviews and review comments.
class ReviewRepository {
  ReviewRepository(this._db);

  final Database _db;

  /// SELECT comum com `is_superseded`: há `PROCESSADO_BOT` mais
  /// novo que a versão da revisão (comparando version_number e,
  /// em empate, id — mesma ordem da fila/início).
  static const _reviewSelect =
      'SELECT r.*, mv.material_id, m.title AS material_title, '
      'u.name AS reviewer_name, '
      'EXISTS (SELECT 1 FROM material_versions mv_new '
      'WHERE mv_new.material_id = mv.material_id '
      "AND mv_new.version_type = 'PROCESSADO_BOT' "
      'AND (mv_new.version_number > mv.version_number '
      'OR (mv_new.version_number = mv.version_number '
      'AND mv_new.id > mv.id))) AS is_superseded '
      'FROM reviews r '
      'JOIN material_versions mv ON mv.id = r.material_version_id '
      'JOIN materials m ON m.id = mv.material_id '
      'JOIN users u ON u.id = r.reviewer_user_id ';

  Review? findById(int id) {
    final rows = _db.select(
      '$_reviewSelect'
      'WHERE r.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _reviewFromRow(rows.first);
  }

  /// Find an active (not finished) review for a material version.
  Review? findActiveByVersion(int materialVersionId) {
    final rows = _db.select(
      '$_reviewSelect'
      'WHERE r.material_version_id = ? AND r.status IN (\'EM_ANDAMENTO\') '
      'LIMIT 1',
      [materialVersionId],
    );
    return rows.isEmpty ? null : _reviewFromRow(rows.first);
  }

  /// Revisão ativa de QUALQUER versão do material: uma revisão em
  /// andamento numa versão antiga barra iniciar outra (duas revisões
  /// paralelas do mesmo material decidiriam status conflitantes).
  Review? findActiveByMaterial(int materialId) {
    final rows = _db.select(
      '$_reviewSelect'
      "WHERE mv.material_id = ? AND r.status = 'EM_ANDAMENTO' "
      'ORDER BY r.id LIMIT 1',
      [materialId],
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
      '$_reviewSelect'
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
    return _db
            .select(
              'SELECT COUNT(*) AS total FROM reviews '
              '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
              params,
            )
            .first['total']
        as int;
  }

  /// Fila do revisor: materiais `PROCESSADO` (Core terminou) com a
  /// versão `PROCESSADO_BOT` mais recente e nenhuma revisão em
  /// andamento em qualquer versão dele, do mais antigo para o mais novo (FIFO).
  /// Material processado sem versão do bot não entra: não há o que
  /// revisar nem versão válida para iniciar.
  List<ReviewQueueItem> listQueue({int limit = 200}) {
    final rows = _db.select(
      'SELECT m.id AS material_id, m.title, m.current_status, '
      'm.updated_at, s.name AS subject_name, u.name AS teacher_name, '
      'mv.id AS material_version_id '
      'FROM materials m '
      'JOIN subjects s ON s.id = m.subject_id '
      'JOIN users u ON u.id = m.teacher_user_id '
      'JOIN material_versions mv ON mv.id = ('
      '  SELECT mv2.id FROM material_versions mv2 '
      '  WHERE mv2.material_id = m.id '
      "  AND mv2.version_type = 'PROCESSADO_BOT' "
      '  ORDER BY mv2.version_number DESC, mv2.id DESC LIMIT 1'
      ') '
      "WHERE m.current_status = 'PROCESSADO' "
      // Revisão ativa em QUALQUER versão tira o material da fila:
      // senão ele apareceria aguardando com revisão já em andamento
      // numa versão antiga, e iniciar criaria revisão paralela.
      'AND NOT EXISTS ('
      '  SELECT 1 FROM reviews r '
      '  JOIN material_versions mv_any '
      '    ON mv_any.id = r.material_version_id '
      '  WHERE mv_any.material_id = m.id '
      "  AND r.status = 'EM_ANDAMENTO'"
      ') '
      'ORDER BY m.updated_at ASC, m.id ASC LIMIT ?',
      [limit],
    );
    return rows
        .map(
          (row) => ReviewQueueItem(
            materialId: row['material_id'] as int,
            materialVersionId: row['material_version_id'] as int,
            title: row['title'] as String,
            status: row['current_status'] as String,
            subjectName: row['subject_name'] as String?,
            teacherName: row['teacher_name'] as String?,
            updatedAt: DateTime.parse(row['updated_at'] as String),
          ),
        )
        .toList();
  }

  Review startReview({
    required int materialVersionId,
    required int reviewerUserId,
    String? notes,
  }) {
    // BEGIN IMMEDIATE: a checagem "sem revisão ativa" e o INSERT
    // precisam ser atômicos, senão dois inícios simultâneos (outro
    // processo na mesma base) passariam os dois na checagem. Se quem
    // chamou já abriu transação, ela é quem comanda commit/rollback.
    final ownTransaction = _db.autocommit;
    if (ownTransaction) _db.execute('BEGIN IMMEDIATE');
    try {
      final review = _startReviewChecked(
        materialVersionId: materialVersionId,
        reviewerUserId: reviewerUserId,
        notes: notes,
      );
      if (ownTransaction) _db.execute('COMMIT');
      return review;
    } catch (_) {
      if (ownTransaction && !_db.autocommit) _db.execute('ROLLBACK');
      rethrow;
    }
  }

  Review _startReviewChecked({
    required int materialVersionId,
    required int reviewerUserId,
    String? notes,
  }) {
    // A versão precisa existir ANTES do INSERT: sem esta checagem a
    // FK de reviews estourava como erro interno (500) para um id
    // simplesmente inexistente, que é erro do cliente (400).
    final versionRows = _db.select(
      'SELECT mv.material_id, mv.version_type, m.current_status '
      'FROM material_versions mv '
      'JOIN materials m ON m.id = mv.material_id WHERE mv.id = ?',
      [materialVersionId],
    );
    if (versionRows.isEmpty) {
      throw ArgumentError(
        'Versão do material não encontrada. Atualize a fila de revisão '
        'e tente de novo.',
      );
    }
    final materialId = versionRows.first['material_id'] as int;
    final versionType = versionRows.first['version_type'] as String;
    final materialStatus = versionRows.first['current_status'] as String;
    // Só entra em revisão o que o Core já processou (ou já estava
    // aguardando/em revisão sem revisão ativa, ex.: legado).
    const startable = {'PROCESSADO', 'AGUARDANDO_REVISAO', 'EM_REVISAO'};
    if (!startable.contains(materialStatus)) {
      throw StateError('Este material ainda não está pronto para revisão.');
    }
    // Revisão ativa em qualquer versão do material barra outra.
    if (findActiveByMaterial(materialId) != null) {
      throw StateError(
        'Já existe uma revisão em andamento para este material. '
        'Conclua a revisão atual antes de iniciar outra.',
      );
    }

    // Só a versão PROCESSADO_BOT mais recente pode iniciar: revisar
    // o ORIGINAL ou um processamento antigo aprovaria/publicaria
    // conteúdo que não é o resultado atual do Core.
    final latestBotRows = _db.select(
      'SELECT id FROM material_versions '
      "WHERE material_id = ? AND version_type = 'PROCESSADO_BOT' "
      'ORDER BY version_number DESC, id DESC LIMIT 1',
      [materialId],
    );
    final latestBotId = latestBotRows.isEmpty
        ? null
        : latestBotRows.first['id'] as int;
    if (versionType != 'PROCESSADO_BOT' || materialVersionId != latestBotId) {
      throw StateError(
        'Só a versão processada mais recente deste material pode '
        'entrar em revisão. Atualize a fila de revisão e tente de novo.',
      );
    }
    _db.execute(
      'INSERT INTO reviews (material_version_id, reviewer_user_id, status, general_notes, created_at) '
      "VALUES (?, ?, 'EM_ANDAMENTO', ?, CURRENT_TIMESTAMP)",
      [materialVersionId, reviewerUserId, notes],
    );
    final id = _db.lastInsertRowId;
    // Iniciar a revisão tira o material da fila: EM_REVISAO até a
    // conclusão decidir PUBLICADO/REPROVADO/CORRECAO_SOLICITADA.
    _db.execute(
      "UPDATE materials SET current_status = 'EM_REVISAO', "
      'updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [materialId],
    );
    return findById(id)!;
  }

  /// Conclui a revisão. Se o Core reprocessou o material durante a
  /// revisão (existe `PROCESSADO_BOT` mais novo que a versão
  /// revisada), a decisão pedida — aprovar, reprovar ou solicitar
  /// correção — NÃO vale para a versão nova: a revisão é encerrada
  /// como [ReviewStatus.superada], sem publicar nem reprovar, e o
  /// material volta a `PROCESSADO` para a versão nova entrar na
  /// fila. Encerrar explicitamente como superada (sem
  /// justificativa) só é aceito nesse caso.
  Review concludeReview({
    required int reviewId,
    required ReviewStatus status,
    required String notes,
    int? actorId,
  }) {
    // BEGIN IMMEDIATE: checar a superação e gravar revisão +
    // material precisam ser atômicos — sem isso, um reprocessamento
    // gravando a versão nova entre a checagem e o UPDATE faria a
    // conclusão antiga publicar/reprovar a versão nova. Se quem
    // chamou já abriu transação, ela comanda commit/rollback.
    final ownTransaction = _db.autocommit;
    if (ownTransaction) _db.execute('BEGIN IMMEDIATE');
    try {
      final review = _concludeReviewChecked(
        reviewId: reviewId,
        status: status,
        notes: notes,
      );
      if (ownTransaction) _db.execute('COMMIT');
      return review;
    } catch (_) {
      if (ownTransaction && !_db.autocommit) _db.execute('ROLLBACK');
      rethrow;
    }
  }

  Review _concludeReviewChecked({
    required int reviewId,
    required ReviewStatus status,
    required String notes,
  }) {
    final review = findById(reviewId);
    if (review == null) {
      throw ArgumentError(
        'Revisão não encontrada. Atualize a tela de revisões e tente de novo.',
      );
    }
    if (review.status != ReviewStatus.emAndamento) {
      throw StateError('Apenas revisões em andamento podem ser concluídas');
    }
    if (status == ReviewStatus.emAndamento) {
      throw ArgumentError(
        'Concluir exige aprovar, reprovar ou solicitar correção.',
      );
    }
    // Justificativa sempre nas decisões: aprovar, reprovar e pedir
    // correção são decisões que o professor/aluno precisam entender
    // depois. Encerrar como superada não é decisão sobre o
    // conteúdo, então dispensa justificativa (a explicação é
    // gravada pelo servidor).
    if (status != ReviewStatus.superada && notes.trim().isEmpty) {
      throw ArgumentError(
        'Justificativa é obrigatória para aprovar, reprovar ou '
        'solicitar correção.',
      );
    }
    if (status == ReviewStatus.superada && !review.superseded) {
      // Sem reprocessamento não há superação: encerrar assim
      // pularia a decisão que a revisão precisa tomar.
      throw StateError(
        'Esta revisão não está superada: a versão revisada continua '
        'sendo a mais recente. Aprove, reprove ou solicite correção.',
      );
    }

    final mvRows = _db.select(
      'SELECT mv.material_id, m.current_status FROM material_versions mv '
      'JOIN materials m ON m.id = mv.material_id '
      'WHERE mv.id = ?',
      [review.materialVersionId],
    );
    final materialId = mvRows.isEmpty
        ? null
        : mvRows.first['material_id'] as int;
    final materialStatus = mvRows.isEmpty
        ? null
        : mvRows.first['current_status'] as String;

    if (review.superseded) {
      // Versão superada: encerra sem decidir o material. A
      // justificativa digitada (se houver) fica registrada, mas
      // rotulada como não aplicada à versão nova.
      final trimmed = notes.trim();
      final explanation =
          'Revisão encerrada como superada: o material foi '
          'reprocessado durante a revisão e esta versão deixou de '
          'ser a atual, por isso a conclusão não publicou nem '
          'reprovou o material. A versão nova aguarda revisão.'
          '${trimmed.isEmpty ? '' : ' Justificativa registrada: $trimmed'}';
      _db.execute(
        'UPDATE reviews SET status = ?, general_notes = ?, '
        'finished_at = CURRENT_TIMESTAMP WHERE id = ?',
        [ReviewStatus.superada.value, explanation, reviewId],
      );
      // Volta para a fila como PROCESSADO (a versão nova é a que
      // será revisada). Status terminal fora do fluxo de revisão
      // (ex.: arquivado/publicado por outra via) não é desfeito
      // por uma revisão antiga.
      const backToQueue = {'EM_REVISAO', 'PROCESSADO', 'AGUARDANDO_REVISAO'};
      if (materialId != null && backToQueue.contains(materialStatus)) {
        _db.execute(
          "UPDATE materials SET current_status = 'PROCESSADO', "
          'updated_at = CURRENT_TIMESTAMP WHERE id = ?',
          [materialId],
        );
      }
      return findById(reviewId)!;
    }

    // reviews não tem updated_at (001_initial_schema.sql); incluí-lo
    // aqui fazia concluir revisão sempre dar 500.
    _db.execute(
      'UPDATE reviews SET status = ?, general_notes = ?, finished_at = CURRENT_TIMESTAMP '
      'WHERE id = ?',
      [status.value, notes, reviewId],
    );

    if (materialId != null) {
      String newStatus;
      switch (status) {
        case ReviewStatus.aprovado:
          // Aprovar publica: o escopo do aluno exige PUBLICADO, então
          // parar em APROVADO deixava o material processado e revisado
          // inacessível para quem ele foi feito. O agendamento continua
          // valendo — publish_at futuro segue barrando o aluno no
          // checkScope até a data chegar. Material legado sem turma
          // ganha a turma única do professor na disciplina.
          MaterialRepository(
            _db,
          ).backfillUniqueClassIds(materialId: materialId);
          newStatus = 'PUBLICADO';
          break;
        case ReviewStatus.reprovado:
          newStatus = 'REPROVADO';
          break;
        case ReviewStatus.correcaoSolicitada:
          newStatus = 'CORRECAO_SOLICITADA';
          break;
        default:
          newStatus = materialStatus!;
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
      materialId: row['material_id'] as int?,
      reviewerUserId: row['reviewer_user_id'] as int,
      status:
          ReviewStatus.fromString(row['status'] as String) ??
          ReviewStatus.emAndamento,
      generalNotes: row['general_notes'] as String?,
      createdAt: DateTime.parse(createdAtStr),
      finishedAt: finishedAtStr != null ? DateTime.parse(finishedAtStr) : null,
      materialTitle: row['material_title'] as String?,
      reviewerName: row['reviewer_name'] as String?,
      superseded: (row['is_superseded'] as int? ?? 0) != 0,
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
