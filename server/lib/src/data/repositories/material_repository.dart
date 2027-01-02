import 'package:sqlite3/sqlite3.dart';

import '../repositories/user_repository.dart';

/// Material row with computed fields for API responses.
class Material {
  Material({
    required this.id,
    required this.subjectId,
    this.classId,
    required this.teacherUserId,
    required this.title,
    this.description,
    required this.category,
    required this.currentStatus,
    this.publishAt,
    required this.createdAt,
    required this.updatedAt,
    this.subjectName,
    this.teacherName,
  });

  final int id;
  final int subjectId;
  final int? classId;
  final int teacherUserId;
  final String title;
  final String? description;
  final String category;
  final String currentStatus;
  final DateTime? publishAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? subjectName;
  final String? teacherName;

  Map<String, Object?> toJson({bool includeContent = false}) => {
        'id': id,
        'subjectId': subjectId,
        'classId': classId,
        'teacherUserId': teacherUserId,
        'title': title,
        'description': description,
        'category': category,
        'currentStatus': currentStatus,
        'publishAt': publishAt?.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (subjectName != null) 'subjectName': subjectName,
        if (teacherName != null) 'teacherName': teacherName,
      };
}

/// Material version with file metadata and SHA-256.
class MaterialVersion {
  MaterialVersion({
    required this.id,
    required this.materialId,
    required this.versionNumber,
    required this.storageProvider,
    required this.storageKey,
    required this.storagePath,
    required this.originalFilename,
    required this.mimeType,
    required this.fileSizeBytes,
    required this.sha256Hash,
    required this.versionType,
    required this.uploadedByUserId,
    required this.createdAt,
    this.materialTitle,
  });

  final int id;
  final int materialId;
  final int versionNumber;
  final String storageProvider;
  final String storageKey;
  final String storagePath;
  final String originalFilename;
  final String mimeType;
  final int fileSizeBytes;
  final String sha256Hash;
  final String versionType;
  final int uploadedByUserId;
  final DateTime createdAt;
  final String? materialTitle;

  // Sem storageProvider/storageKey/storagePath: caminho interno do
  // servidor não vai para a API (download é pela rota de download).
  Map<String, Object?> toJson() => {
        'id': id,
        'materialId': materialId,
        'versionNumber': versionNumber,
        'originalFilename': originalFilename,
        'mimeType': mimeType,
        'fileSizeBytes': fileSizeBytes,
        'sha256Hash': sha256Hash,
        'versionType': versionType,
        'uploadedByUserId': uploadedByUserId,
        'createdAt': createdAt.toIso8601String(),
        if (materialTitle != null) 'materialTitle': materialTitle,
      };
}

/// Uploaded file metadata.
class UploadedFile {
  UploadedFile({
    required this.path,
    required this.originalFilename,
    required this.mimeType,
    required this.size,
    required this.sha256Hash,
  });

  final String path;
  final String originalFilename;
  final String mimeType;
  final int size;
  final String sha256Hash;
}

/// Upload result with material and version info.
class UploadResult {
  UploadResult({
    required this.material,
    required this.version,
    required this.file,
  });

  final Material material;
  final MaterialVersion version;
  final UploadedFile file;
}

/// Supported download formats.
enum DownloadFormat { html, txt, docx, pdf, pdfUa, mp3, zip }

/// Parse a string to DownloadFormat.
///
/// Accepts `pdf_ua`, `pdf-ua`, `pdfua` and `PDF/UA` spellings for
/// [DownloadFormat.pdfUa] (the enum name is camelCase, so the
/// comparison must lower-case both sides — `pdf_ua` used to 400).
DownloadFormat? parseDownloadFormat(String value) {
  final normalized = value
      .trim()
      .toLowerCase()
      .replaceAll('_', '')
      .replaceAll('-', '')
      .replaceAll('/', '');
  final formats = DownloadFormat.values.where(
    (f) => f.name.toLowerCase() == normalized,
  );
  return formats.isEmpty ? null : formats.first;
}

extension DownloadFormatExt on DownloadFormat {
  String get contentType {
    switch (this) {
      case DownloadFormat.html:
        return 'text/html; charset=utf-8';
      case DownloadFormat.txt:
        return 'text/plain; charset=utf-8';
      case DownloadFormat.docx:
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case DownloadFormat.pdf:
        return 'application/pdf';
      case DownloadFormat.pdfUa:
        return 'application/pdf';
      case DownloadFormat.mp3:
        return 'audio/mpeg';
      case DownloadFormat.zip:
        return 'application/zip';
    }
  }

  String get extension {
    switch (this) {
      case DownloadFormat.html:
        return '.html';
      case DownloadFormat.txt:
        return '.txt';
      case DownloadFormat.docx:
        return '.docx';
      case DownloadFormat.pdf:
        return '.pdf';
      case DownloadFormat.pdfUa:
        return '.pdf';
      case DownloadFormat.mp3:
        return '.mp3';
      case DownloadFormat.zip:
        return '.zip';
    }
  }

  static DownloadFormat? fromString(String value) =>
      parseDownloadFormat(value);
}

/// Multipart upload configuration.
class UploadConfig {
  const UploadConfig({
    this.maxBytes = 50 * 1024 * 1024,
    this.allowedExtensions = const {
      'pdf',
      'docx',
      'doc',
      'pptx',
      'ppt',
      'txt',
      'png',
      'jpg',
      'jpeg',
    },
    this.allowedCategories = const {
      'SLIDE',
      'LIVRO',
      'APOSTILA',
      'EXERCICIO',
      'AVALIACAO',
      'ARTIGO',
      'OUTRO',
    },
    this.uploadDir = 'uploads',
  });

  final int maxBytes;
  final Set<String> allowedExtensions;
  final Set<String> allowedCategories;
  final String uploadDir;

  static const UploadConfig defaultConfig = UploadConfig();
}

/// Result of a scope check for material access.
class ScopeCheck {
  const ScopeCheck({
    required this.allowed,
    this.reason,
    this.material,
  });

  final bool allowed;
  final String? reason;
  final Material? material;
}

/// Typed access to materials, versions, alt-texts, feedbacks, and processing jobs.
class MaterialRepository {
  MaterialRepository(
    this._db, {
    this.config = UploadConfig.defaultConfig,
  });

  final Database _db;
  final UploadConfig config;

  // ──────────────────────────────────────────────────────────────
  // Materials
  // ──────────────────────────────────────────────────────────────

  Material? findById(int id) {
    final rows = _db.select(
      'SELECT m.*, s.name AS subject_name, u.name AS teacher_name '
      'FROM materials m '
      'JOIN subjects s ON s.id = m.subject_id '
      'JOIN users u ON u.id = m.teacher_user_id '
      'WHERE m.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _materialFromRow(rows.first);
  }

  List<Material> list({
    String? status,
    int? subjectId,
    int? classId,
    int? teacherUserId,
    int limit = 200,
    int offset = 0,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('m.current_status = ?');
      params.add(status);
    }
    if (subjectId != null) {
      where.add('m.subject_id = ?');
      params.add(subjectId);
    }
    if (classId != null) {
      where.add('m.class_id = ?');
      params.add(classId);
    }
    if (teacherUserId != null) {
      where.add('m.teacher_user_id = ?');
      params.add(teacherUserId);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT m.*, s.name AS subject_name, u.name AS teacher_name '
      'FROM materials m '
      'JOIN subjects s ON s.id = m.subject_id '
      'JOIN users u ON u.id = m.teacher_user_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY m.created_at DESC LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_materialFromRow).toList();
  }

  int count({
    String? status,
    int? subjectId,
    int? classId,
    int? teacherUserId,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('current_status = ?');
      params.add(status);
    }
    if (subjectId != null) {
      where.add('subject_id = ?');
      params.add(subjectId);
    }
    if (classId != null) {
      where.add('class_id = ?');
      params.add(classId);
    }
    if (teacherUserId != null) {
      where.add('teacher_user_id = ?');
      params.add(teacherUserId);
    }
    return _db.select(
      'SELECT COUNT(*) AS total FROM materials '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      params,
    ).first['total'] as int;
  }

  Material create({
    required int subjectId,
    required int teacherUserId,
    required String title,
    String? description,
    required String category,
    int? classId,
    DateTime? publishAt,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO materials (subject_id, class_id, teacher_user_id, title, '
      'description, category, current_status, publish_at, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        subjectId,
        classId,
        teacherUserId,
        title,
        description,
        category,
        'ENVIADO',
        publishAt?.toUtc().toIso8601String(),
        now,
        now,
      ],
    );
    final id = _db.lastInsertRowId;
    return findById(id)!;
  }

  void update(
    int id, {
    String? title,
    String? description,
    String? category,
    String? currentStatus,
    DateTime? publishAt,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }
    add('title', title);
    add('description', description);
    add('category', category);
    add('current_status', currentStatus);
    add('publish_at', publishAt?.toUtc().toIso8601String());
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE materials SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void delete(int id) {
    _db.execute('DELETE FROM materials WHERE id = ?', [id]);
  }

  /// A turma do professor na disciplina, quando ela é única.
  ///
  /// Retorna `null` quando o professor não leciona nenhuma turma da
  /// disciplina ou leciona mais de uma (ambíguo: não adivinhar a turma
  /// de um material, pois isso daria acesso aos alunos errados).
  int? uniqueClassIdForTeacher({
    required int teacherUserId,
    required int subjectId,
  }) {
    final rows = _db.select(
      'SELECT c.id FROM classes c '
      'JOIN class_teachers ct ON ct.class_id = c.id '
      'WHERE c.subject_id = ? AND ct.teacher_user_id = ?',
      [subjectId, teacherUserId],
    );
    return rows.length == 1 ? rows.first['id'] as int : null;
  }

  /// Backfill idempotente de `class_id` em materiais legados.
  ///
  /// Materiais enviados sem `classId` ficaram com `class_id NULL` e,
  /// por isso, invisíveis para o aluno (o escopo exige matrícula na
  /// turma do material). Quando o professor do material leciona uma
  /// única turma da disciplina, essa é a turma do material. Com zero
  /// ou várias turmas, o material continua sem turma. Rodar de novo
  /// não altera nada: só linhas ainda `NULL` são tocadas.
  ///
  /// Retorna quantos materiais foram vinculados. Com [materialId],
  /// limita o backfill a um material (ex.: ao concluir a revisão).
  int backfillUniqueClassIds({int? materialId}) {
    _db.execute(
      'UPDATE materials SET class_id = ('
      '  SELECT c.id FROM classes c '
      '  JOIN class_teachers ct ON ct.class_id = c.id '
      '  WHERE c.subject_id = materials.subject_id '
      '    AND ct.teacher_user_id = materials.teacher_user_id'
      '), updated_at = CURRENT_TIMESTAMP '
      'WHERE class_id IS NULL '
      '${materialId != null ? 'AND id = ? ' : ''}'
      'AND ('
      '  SELECT COUNT(*) FROM classes c '
      '  JOIN class_teachers ct ON ct.class_id = c.id '
      '  WHERE c.subject_id = materials.subject_id '
      '    AND ct.teacher_user_id = materials.teacher_user_id'
      ') = 1',
      [?materialId],
    );
    return _db.updatedRows;
  }

  /// Escopo de um material para um usuário — a mesma regra vale
  /// para detalhe, versões, diff, download, TTS, processado e para
  /// a lista ([listScoped] espelha esta lógica em SQL):
  ///
  /// * ADMINISTRADOR, GESTOR_ACESSIBILIDADE, REVISOR e COORDENADOR:
  ///   supervisão/gestão, qualquer material;
  /// * PROFESSOR: material dele ou de turma que leciona;
  /// * MONITOR: material de turma que monitora (ACTIVE);
  /// * ALUNO: matriculado na turma e material PUBLICADO com
  ///   `publish_at` vencido (quando [requirePublished]).
  ///
  /// Papéis acumulam (união): quem é ALUNO e REVISOR não perde o
  /// acesso de revisor por estar matriculado numa turma onde o
  /// material ainda não foi publicado.
  ScopeCheck checkScope({
    required int materialId,
    required int userId,
    required UserRepository users,
    bool requirePublished = true,
  }) {
    var material = findById(materialId);
    if (material == null) {
      return const ScopeCheck(allowed: false, reason: 'Material não encontrado');
    }
    final user = users.findById(userId);
    if (user == null) {
      return const ScopeCheck(allowed: false, reason: 'Usuário não encontrado');
    }
    ScopeCheck allowed() => ScopeCheck(allowed: true, material: material);
    if (user.isAdmin ||
        user.roles.contains('GESTOR_ACESSIBILIDADE') ||
        user.roles.contains('REVISOR') ||
        user.roles.contains('COORDENADOR')) {
      return allowed();
    }
    if (user.roles.contains('PROFESSOR')) {
      if (material.teacherUserId == userId) return allowed();
      if (material.classId != null &&
          _db.select(
            'SELECT 1 FROM class_teachers WHERE class_id = ? AND teacher_user_id = ?',
            [material.classId!, userId],
          ).isNotEmpty) {
        return allowed();
      }
    }
    if (user.roles.contains('MONITOR') && material.classId != null) {
      if (_db.select(
        "SELECT 1 FROM class_monitors WHERE class_id = ? AND monitor_user_id = ? AND status = 'ACTIVE'",
        [material.classId!, userId],
      ).isNotEmpty) {
        return allowed();
      }
    }
    if (user.roles.contains('ALUNO')) {
      if (material.classId == null) {
        // Material legado sem turma: se o professor leciona uma única
        // turma da disciplina, vincula (backfill idempotente) e segue
        // para a checagem de matrícula/publicação abaixo.
        backfillUniqueClassIds(materialId: material.id);
        material = findById(material.id) ?? material;
      }
      if (material.classId == null) {
        return const ScopeCheck(
            allowed: false, reason: 'Material não está vinculado a uma turma');
      }
      final enrolled = _db.select(
        "SELECT 1 FROM class_students WHERE class_id = ? AND student_user_id = ? AND status = 'MATRICULADO'",
        [material.classId!, userId],
      ).isNotEmpty;
      if (!enrolled) {
        return const ScopeCheck(
            allowed: false, reason: 'Não matriculado na turma deste material');
      }
      if (requirePublished) {
        if (material.currentStatus != 'PUBLICADO') {
          return const ScopeCheck(
              allowed: false, reason: 'Material ainda não publicado');
        }
        if (material.publishAt != null &&
            material.publishAt!.isAfter(DateTime.now().toUtc())) {
          return const ScopeCheck(
              allowed: false,
              reason: 'Material agendado para publicação futura');
        }
      }
      return allowed();
    }
    return const ScopeCheck(
        allowed: false, reason: 'Sem permissão para acessar este material');
  }

  /// Lista de materiais já filtrada pelo escopo de [user] — a lista
  /// nunca mostra metadado de material que o detalhe recusaria.
  /// Espelha [checkScope] (aluno sempre com publicação exigida,
  /// como no detalhe para ALUNO).
  List<Material> listScoped({
    required AppUser user,
    String? status,
    int? subjectId,
    int? classId,
    int? teacherUserId,
    int limit = 200,
    int offset = 0,
    // A solicitação de acessibilidade existe justamente para o
    // material ainda não publicado: nela o aluno matriculado vê o
    // material da turma dele sem a exigência de publicação.
    bool studentRequirePublished = true,
  }) {
    final supervision = user.isAdmin ||
        user.roles.contains('GESTOR_ACESSIBILIDADE') ||
        user.roles.contains('REVISOR') ||
        user.roles.contains('COORDENADOR');
    if (!supervision && user.roles.contains('ALUNO')) {
      // Legado sem turma: mesmo backfill do checkScope, para o
      // material aparecer na lista e não só no detalhe.
      backfillUniqueClassIds();
    }
    final scope = <String>[];
    final scopeParams = <Object?>[];
    if (supervision) {
      scope.add('1 = 1');
    } else {
      if (user.roles.contains('PROFESSOR')) {
        scope.add('(m.teacher_user_id = ? OR EXISTS ('
            'SELECT 1 FROM class_teachers ct '
            'WHERE ct.class_id = m.class_id AND ct.teacher_user_id = ?))');
        scopeParams.addAll([user.id, user.id]);
      }
      if (user.roles.contains('MONITOR')) {
        scope.add("EXISTS (SELECT 1 FROM class_monitors cm "
            "WHERE cm.class_id = m.class_id AND cm.monitor_user_id = ? "
            "AND cm.status = 'ACTIVE')");
        scopeParams.add(user.id);
      }
      if (user.roles.contains('ALUNO')) {
        scope.add("(EXISTS (SELECT 1 FROM class_students cs "
            "WHERE cs.class_id = m.class_id AND cs.student_user_id = ? "
            "AND cs.status = 'MATRICULADO')"
            '${studentRequirePublished ? " AND m.current_status = 'PUBLICADO' AND (m.publish_at IS NULL OR datetime(m.publish_at) <= datetime(?))" : ''})');
        scopeParams.add(user.id);
        if (studentRequirePublished) {
          scopeParams.add(DateTime.now().toUtc().toIso8601String());
        }
      }
      if (scope.isEmpty) scope.add('1 = 0');
    }
    final where = <String>['(${scope.join(' OR ')})'];
    final params = <Object?>[...scopeParams];
    if (status != null) {
      where.add('m.current_status = ?');
      params.add(status);
    }
    if (subjectId != null) {
      where.add('m.subject_id = ?');
      params.add(subjectId);
    }
    if (classId != null) {
      where.add('m.class_id = ?');
      params.add(classId);
    }
    if (teacherUserId != null) {
      where.add('m.teacher_user_id = ?');
      params.add(teacherUserId);
    }
    params.addAll([limit, offset]);
    final rows = _db.select(
      'SELECT m.*, s.name AS subject_name, u.name AS teacher_name '
      'FROM materials m '
      'JOIN subjects s ON s.id = m.subject_id '
      'JOIN users u ON u.id = m.teacher_user_id '
      'WHERE ${where.join(' AND ')} '
      'ORDER BY m.created_at DESC LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_materialFromRow).toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Versions
  // ──────────────────────────────────────────────────────────────

  List<MaterialVersion> versions(int materialId) {
    final rows = _db.select(
      'SELECT mv.*, m.title AS material_title '
      'FROM material_versions mv '
      'JOIN materials m ON m.id = mv.material_id '
      'WHERE mv.material_id = ? '
      'ORDER BY mv.version_number DESC',
      [materialId],
    );
    return rows.map(_versionFromRow).toList();
  }

  MaterialVersion? latestVersion(int materialId) {
    final rows = _db.select(
      'SELECT mv.*, m.title AS material_title '
      'FROM material_versions mv '
      'JOIN materials m ON m.id = mv.material_id '
      'WHERE mv.material_id = ? '
      'ORDER BY mv.version_number DESC LIMIT 1',
      [materialId],
    );
    return rows.isEmpty ? null : _versionFromRow(rows.first);
  }

  MaterialVersion createVersion({
    required int materialId,
    required String storageKey,
    required String storagePath,
    required String originalFilename,
    required String mimeType,
    required int fileSizeBytes,
    required String sha256Hash,
    required String versionType,
    required int uploadedByUserId,
    String storageProvider = 'LOCAL_DISK',
  }) {
    final nextNumber = (_db
            .select('SELECT COALESCE(MAX(version_number), 0) + 1 AS next FROM material_versions WHERE material_id = ?', [materialId])
            .first['next'] as int);
    _db.execute(
      'INSERT INTO material_versions (material_id, version_number, storage_provider, '
      'storage_key, storage_path, original_filename, mime_type, file_size_bytes, '
      'sha256_hash, version_type, uploaded_by_user_id, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)',
      [
        materialId,
        nextNumber,
        storageProvider,
        storageKey,
        storagePath,
        originalFilename,
        mimeType,
        fileSizeBytes,
        sha256Hash,
        versionType,
        uploadedByUserId,
      ],
    );
    final id = _db.lastInsertRowId;
    final rows = _db.select('SELECT * FROM material_versions WHERE id = ?', [id]);
    return _versionFromRow(rows.first);
  }

  // ──────────────────────────────────────────────────────────────
  // Alt texts
  // ──────────────────────────────────────────────────────────────

  void addAltText({
    required int materialVersionId,
    required String imageUrlOrPath,
    required String aiSuggestedAlt,
  }) {
    _db.execute(
      'INSERT INTO material_alt_texts (material_version_id, image_url_or_path, ai_suggested_alt, status) '
      'VALUES (?, ?, ?, \'PENDENTE\')',
      [materialVersionId, imageUrlOrPath, aiSuggestedAlt],
    );
  }

  void updateAltText({
    required int altTextId,
    String? humanReviewedAlt,
    String? status,
    int? reviewedByUserId,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }
    add('human_reviewed_alt', humanReviewedAlt);
    add('status', status);
    add('reviewed_by_user_id', reviewedByUserId);
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(altTextId);
    _db.execute('UPDATE material_alt_texts SET ${sets.join(', ')} WHERE id = ?', params);
  }

  List<Map<String, Object?>> listAltTexts(int materialVersionId) {
    return _db.select(
      'SELECT * FROM material_alt_texts WHERE material_version_id = ? ORDER BY id',
      [materialVersionId],
    ).map((r) => Map<String, Object?>.from(r)).toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Feedbacks
  // ──────────────────────────────────────────────────────────────

  int addFeedback({
    required int materialId,
    required int studentUserId,
    required String issueType,
    required String description,
  }) {
    _db.execute(
      'INSERT INTO material_feedbacks (material_id, student_user_id, issue_type, description, status) '
      'VALUES (?, ?, ?, ?, \'ABERTO\')',
      [materialId, studentUserId, issueType, description],
    );
    return _db.lastInsertRowId;
  }

  void updateFeedbackStatus(int feedbackId, String status) {
    _db.execute(
      'UPDATE material_feedbacks SET status = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [status, feedbackId],
    );
  }

  List<Map<String, Object?>> listFeedbacks({int? materialId, int? studentUserId}) {
    final where = <String>[];
    final params = <Object?>[];
    if (materialId != null) {
      where.add('material_id = ?');
      params.add(materialId);
    }
    if (studentUserId != null) {
      where.add('student_user_id = ?');
      params.add(studentUserId);
    }
    return _db.select(
      'SELECT mf.*, u.name AS student_name '
      'FROM material_feedbacks mf '
      'JOIN users u ON u.id = mf.student_user_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY mf.created_at DESC',
      params,
    ).map((r) => Map<String, Object?>.from(r)).toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Processing Jobs
  // ──────────────────────────────────────────────────────────────

  int createJob({
    required String idempotencyKey,
    required int materialVersionId,
    String provider = 'bot-acess',
    String? externalJobId,
  }) {
    try {
      _db.execute(
        'INSERT INTO processing_jobs (idempotency_key, material_version_id, provider, external_job_id, status) '
        'VALUES (?, ?, ?, ?, \'PENDING\')',
        [idempotencyKey, materialVersionId, provider, externalJobId],
      );
      return _db.lastInsertRowId;
    } on Exception {
      // Idempotency conflict - return existing
      final rows = _db.select(
        'SELECT id FROM processing_jobs WHERE idempotency_key = ?',
        [idempotencyKey],
      );
      return rows.first['id'] as int;
    }
  }

  void updateJob({
    required int jobId,
    String? status,
    String? externalJobId,
    String? jobToken,
    DateTime? startedAt,
    DateTime? finishedAt,
    String? errorMessage,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }
    add('status', status);
    add('external_job_id', externalJobId);
    add('job_token', jobToken);
    add('started_at', startedAt?.toIso8601String());
    add('finished_at', finishedAt?.toIso8601String());
    add('error_message', errorMessage);
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(jobId);
    _db.execute('UPDATE processing_jobs SET ${sets.join(', ')} WHERE id = ?', params);
  }

  /// Transição condicional atômica de job (etapa 6, corrida de
  /// cancelamento): só aplica se o status atual estiver em
  /// [fromStatuses]. É a única forma segura de mudar o status
  /// depois de um `await` (Core/rede/disco): quem transiciona
  /// primeiro vence — cancelamento, conclusão, falha e deadline
  /// concorrem sem sobrescrever um status terminal alheio.
  /// Retorna `true` se esta chamada fez a transição; `false` se
  /// outro caminho já encerrou/mudou o job (re-ler para saber).
  bool transitionJob({
    required int jobId,
    required List<String> fromStatuses,
    required String status,
    String? externalJobId,
    String? jobToken,
    DateTime? startedAt,
    DateTime? finishedAt,
    String? errorMessage,
  }) {
    final sets = <String>['status = ?'];
    final params = <Object?>[status];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }

    add('external_job_id', externalJobId);
    add('job_token', jobToken);
    add('started_at', startedAt?.toIso8601String());
    add('finished_at', finishedAt?.toIso8601String());
    add('error_message', errorMessage);
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(jobId);
    params.addAll(fromStatuses);
    final placeholders = List.filled(fromStatuses.length, '?').join(', ');
    _db.execute(
      'UPDATE processing_jobs SET ${sets.join(', ')} '
      'WHERE id = ? AND status IN ($placeholders)',
      params,
    );
    return _db.updatedRows > 0;
  }

  /// Remove uma versão (compensação: versão PROCESSADO_BOT criada
  /// numa corrida perdida para o cancelamento não pode ficar).
  void deleteVersion(int versionId) {
    _db.execute('DELETE FROM material_versions WHERE id = ?', [versionId]);
  }

  Map<String, Object?>? findJobByIdempotencyKey(String key) {
    final rows = _db.select(
      'SELECT * FROM processing_jobs WHERE idempotency_key = ?',
      [key],
    );
    return rows.isEmpty ? null : Map<String, Object?>.from(rows.first);
  }

  // ──────────────────────────────────────────────────────────────
  // Bulk actions
  // ──────────────────────────────────────────────────────────────

  int bulkAction({
    required List<int> materialIds,
    required String action,
    int? actorId,
  }) {
    int affected = 0;
    for (final id in materialIds) {
      final mat = findById(id);
      if (mat == null) continue;
      String? newStatus;
      switch (action) {
        case 'APPROVE':
          newStatus = 'APROVADO';
          break;
        case 'REPROCESS':
          newStatus = 'AGUARDANDO_PROCESSAMENTO';
          break;
        case 'ARCHIVE':
          newStatus = 'ARQUIVADO';
          break;
      }
      if (newStatus != null) {
        update(id, currentStatus: newStatus);
        affected++;
      }
    }
    return affected;
  }

  // ──────────────────────────────────────────────────────────────
  // Processing Jobs (extended queries for bot-acess integration)
  // ──────────────────────────────────────────────────────────────

  /// Encontra um job de processamento ativo (PENDING/PROCESSING) por material.
  Map<String, Object?>? findProcessingJobByMaterial(int materialId) {
    final rows = _db.select(
      'SELECT pj.* FROM processing_jobs pj '
      'JOIN material_versions mv ON mv.id = pj.material_version_id '
      'WHERE mv.material_id = ? AND pj.status IN '
      '(\'PENDING\', \'QUEUED\', \'PROCESSING\') '
      'ORDER BY pj.created_at DESC, pj.id DESC LIMIT 1',
      [materialId],
    );
    return rows.isEmpty ? null : Map<String, Object?>.from(rows.first);
  }

  /// Encontra um job de processamento pelo ID externo (do Core/bot-acess).
  Map<String, Object?>? findProcessingJobByExternalId(String externalJobId) {
    final rows = _db.select(
      'SELECT * FROM processing_jobs WHERE external_job_id = ?',
      [externalJobId],
    );
    return rows.isEmpty ? null : Map<String, Object?>.from(rows.first);
  }

  /// Encontra um job de processamento pelo ID local.
  Map<String, Object?>? findProcessingJobById(int id) {
    final rows = _db.select(
      'SELECT * FROM processing_jobs WHERE id = ?',
      [id],
    );
    return rows.isEmpty ? null : Map<String, Object?>.from(rows.first);
  }

  /// Resolve o [materialId] a partir do id de uma versão de material.
  int? findMaterialIdByVersionId(int versionId) {
    final rows = _db.select(
      'SELECT material_id FROM material_versions WHERE id = ?',
      [versionId],
    );
    return rows.isEmpty ? null : rows.first['material_id'] as int?;
  }

  /// Atualiza o status de um job de processamento.
  void updateProcessingJobStatus(int jobId, String status) {
    _db.execute(
      'UPDATE processing_jobs SET status = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [status, jobId],
    );
  }

  /// Cria um job de processamento vinculado à versão original do material.
  int createProcessingJob({
    required int materialVersionId,
    required String? externalJobId,
    required String status,
  }) {
    final key =
        'bot-acess_v${materialVersionId}_${DateTime.now().toUtc().microsecondsSinceEpoch}';
    _db.execute(
      'INSERT INTO processing_jobs (idempotency_key, material_version_id, provider, external_job_id, status) '
      'VALUES (?, ?, ?, ?, ?)',
      [key, materialVersionId, 'bot-acess', externalJobId, status],
    );
    return _db.lastInsertRowId;
  }

  /// Jobs ativos (para o poller; sobrevive a restart do servidor).
  List<Map<String, Object?>> listActiveProcessingJobs() {
    return _db
        .select(
          "SELECT * FROM processing_jobs WHERE status IN "
          "('PENDING', 'QUEUED', 'PROCESSING') ORDER BY id",
        )
        .map((r) => Map<String, Object?>.from(r))
        .toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Alt texts (extended)
  // ──────────────────────────────────────────────────────────────

  /// Salva um alt-text sugerido para uma versão de material.
  void saveMaterialAltText({
    required int materialId,
    required int versionId,
    required String elementId,
    required String altText,
    required String source,
  }) {
    _db.execute(
      'INSERT INTO material_alt_texts (material_version_id, image_url_or_path, ai_suggested_alt, status, source) '
      'VALUES (?, ?, ?, \'PENDENTE\', ?)',
      [versionId, elementId, altText, source],
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Helpers
  // ──────────────────────────────────────────────────────────────

  /// Data do banco como instante UTC. Sem fuso no texto (o formato do
  /// `datetime()` do SQLite), já é UTC: `DateTime.parse` sozinho leria
  /// como hora local do servidor.
  static DateTime _parseUtc(String raw) {
    final text = raw.trim();
    final parsed = DateTime.parse(text);
    if (parsed.isUtc) return parsed;
    final dateOnly = !text.contains(RegExp('[ Tt]'));
    return DateTime.parse(dateOnly ? '${text}T00:00:00Z' : '${text}Z');
  }

  Material _materialFromRow(Row row) {
    final createdAtStr = row['created_at'] as String;
    final updatedAtStr = row['updated_at'] as String;
    final publishAtStr = row['publish_at'] as String?;
    return Material(
      id: row['id'] as int,
      subjectId: row['subject_id'] as int,
      classId: row['class_id'] as int?,
      teacherUserId: row['teacher_user_id'] as int,
      title: row['title'] as String,
      description: row['description'] as String?,
      category: row['category'] as String,
      currentStatus: row['current_status'] as String,
      publishAt: publishAtStr != null ? _parseUtc(publishAtStr) : null,
      createdAt: DateTime.parse(createdAtStr),
      updatedAt: DateTime.parse(updatedAtStr),
      subjectName: row['subject_name'] as String?,
      teacherName: row['teacher_name'] as String?,
    );
  }

  MaterialVersion _versionFromRow(Row row) {
    final createdAtStr = row['created_at'] as String;
    return MaterialVersion(
      id: row['id'] as int,
      materialId: row['material_id'] as int,
      versionNumber: row['version_number'] as int,
      storageProvider: row['storage_provider'] as String,
      storageKey: row['storage_key'] as String,
      storagePath: row['storage_path'] as String,
      originalFilename: row['original_filename'] as String,
      mimeType: row['mime_type'] as String,
      fileSizeBytes: row['file_size_bytes'] as int,
      sha256Hash: row['sha256_hash'] as String,
      versionType: row['version_type'] as String,
      uploadedByUserId: row['uploaded_by_user_id'] as int,
      createdAt: DateTime.parse(createdAtStr),
      materialTitle: row['material_title'] as String?,
    );
  }
}
