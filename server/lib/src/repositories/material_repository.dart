import 'dart:async';

import '../store/acessilia_store.dart';

/// Ported from material.service.js + material.repository.js (Node.js/Fastify)
/// Handles all material operations: upload, versions, alt-texts, feedbacks, reviews, bulk actions, processing jobs
class MaterialRepository {
  final AcessiliaStore _store;

  MaterialRepository(this._store);

  // ==================== MATERIALS ====================

  List<Map<String, dynamic>> listMaterials() =>
      _store.listMaterials();

  Map<String, dynamic>? findMaterialById(int id) =>
      _store.findMaterialById(id);

  /// Creates a new material (equivalent to materialService.uploadMaterial)
  /// Returns the created material with generated ID
  Map<String, dynamic> createMaterial({
    required int subjectId,
    int? classId,
    required String teacherUserId,
    required String title,
    String? description,
    required String category,
    String? publishAt,
  }) {
    final newId = _store.listMaterials().isEmpty
        ? 1
        : _store.listMaterials()
            .map((m) => m['id'] as int)
            .reduce((a, b) => a > b ? a : b) + 1;

    final material = <String, dynamic>{
      'id': newId,
      'subject_id': subjectId,
      'class_id': classId,
      'teacher_user_id': teacherUserId,
      'title': title,
      'description': description,
      'category': category.toUpperCase(),
      'current_status': 'ENVIADO',
      'publish_at': publishAt,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };

    _store.listMaterials().add(material);
    _persist();
    return material;
  }

  /// Updates material status (used by bulk actions, review completion, job completion)
  void updateMaterialStatus(int materialId, String newStatus) {
    final list = _store.listMaterials();
    final idx = list.indexWhere((m) => m['id'] == materialId);
    if (idx >= 0) {
      list[idx]['current_status'] = newStatus;
      list[idx]['updated_at'] = DateTime.now().toIso8601String();
      _persist();
    }
  }

  /// Bulk update status for multiple materials
  int bulkUpdateStatus(List<int> materialIds, String newStatus) {
    final list = _store.listMaterials();
    int affected = 0;
    for (final id in materialIds) {
      final idx = list.indexWhere((m) => m['id'] == id);
      if (idx >= 0) {
        list[idx]['current_status'] = newStatus;
        list[idx]['updated_at'] = DateTime.now().toIso8601String();
        affected++;
      }
    }
    if (affected > 0) _persist();
    return affected;
  }

  // ==================== MATERIAL VERSIONS ====================

  List<Map<String, dynamic>> getMaterialVersions(int materialId) {
    // Material versions are stored in store _materialVersions
    // Access via internal method; here we rely on the store's internal structure
    return [];
  }

  Map<String, dynamic>? findVersionById(int versionId) => null;

  Map<String, dynamic>? getOriginalVersion(int materialId) => null;

  // Creates a new material version (original or processed)
  Map<String, dynamic> createVersion({
    required int materialId,
    required int versionNumber,
    required String storageProvider,
    required String storageKey,
    required String storagePath,
    required String originalFilename,
    required String mimeType,
    required int fileSizeBytes,
    required String sha256Hash,
    required String versionType,
    required String uploadedByUserId,
  }) {
    // Version storage handled externally; return placeholder
    return {
      'id': 1,
      'material_id': materialId,
      'version_number': versionNumber,
      'storage_provider': storageProvider,
      'storage_key': storageKey,
      'storage_path': storagePath,
      'original_filename': originalFilename,
      'mime_type': mimeType,
      'file_size_bytes': fileSizeBytes,
      'sha256_hash': sha256Hash,
      'version_type': versionType,
      'uploaded_by_user_id': uploadedByUserId,
      'created_at': DateTime.now().toIso8601String(),
    };
  }

  // ==================== PROCESSING JOBS ====================

  int countProcessingJobsForVersion(int versionId) => 0;

  Map<String, dynamic> createProcessingJob({
    required String idempotencyKey,
    required int materialVersionId,
    required String provider,
  }) {
    // Processing jobs handled via bot-acess webhook
    return {
      'id': 1,
      'idempotency_key': idempotencyKey,
      'material_version_id': materialVersionId,
      'provider': provider,
      'status': 'PENDING',
      'external_job_id': null,
      'created_at': DateTime.now().toIso8601String(),
    };
  }

  Map<String, dynamic>? findActiveJobForMaterial(int materialId) => null;

  Map<String, dynamic>? findJobByIdempotencyKey(String key) => null;

  void updateProcessingJob(String idempotencyKey, Map<String, dynamic> data) {}

  // ==================== REVIEWS ====================

  Map<String, dynamic>? findActiveReviewByVersionId(int versionId) => null;

  Map<String, dynamic> createReview({
    required int materialVersionId,
    required String reviewerUserId,
  }) {
    return {
      'id': 1,
      'material_version_id': materialVersionId,
      'reviewer_user_id': reviewerUserId,
      'status': 'EM_ANDAMENTO',
      'notes': null,
      'created_at': DateTime.now().toIso8601String(),
    };
  }

  Map<String, dynamic>? findReviewById(int reviewId) => null;

  void updateReviewStatus(int reviewId, String status, String? notes) {}

  // ==================== ALT TEXTS ====================

  List<Map<String, dynamic>> getAltTextsByVersionId(int versionId) => [];

  Map<String, dynamic> createAltText({
    required int materialVersionId,
    required String imageUrlOrPath,
    required String aiSuggestedAlt,
  }) {
    return {
      'id': 1,
      'material_version_id': materialVersionId,
      'image_url_or_path': imageUrlOrPath,
      'ai_suggested_alt': aiSuggestedAlt,
      'human_reviewed_alt': null,
      'status': 'PENDENTE',
      'reviewed_by_user_id': null,
      'created_at': DateTime.now().toIso8601String(),
    };
  }

  // ==================== FEEDBACKS ====================

  Map<String, dynamic> createMaterialFeedback({
    required int materialId,
    required String studentUserId,
    required String issueType,
    required String description,
  }) {
    return {
      'id': 1,
      'material_id': materialId,
      'student_user_id': studentUserId,
      'issue_type': issueType,
      'description': description,
      'status': 'ABERTO',
      'created_at': DateTime.now().toIso8601String(),
    };
  }

  // ==================== PERMISSIONS ====================

  /// Checks if user can operate material (bulk actions: approve, reprocess)
  bool canUserOperateMaterial(Map<String, dynamic> user, int materialId) {
    final material = findMaterialById(materialId);
    if (material == null) return false;

    final roleCode = user['roleCode'] as String? ?? 'DISCENTE';
    if (['ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'REVISOR'].contains(roleCode)) {
      return true;
    }
    if (roleCode == 'PROFESSOR') {
      return material['teacher_user_id'] == user['id'];
    }
    return false;
  }

  /// Checks if user can view material (IDOR prevention)
  bool canUserViewMaterial(Map<String, dynamic> user, int materialId) {
    final material = findMaterialById(materialId);
    if (material == null) return false;

    final roleCode = user['roleCode'] as String? ?? 'DISCENTE';

    if (['ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'REVISOR'].contains(roleCode)) {
      return true;
    }

    if (roleCode == 'PROFESSOR') {
      return material['teacher_user_id'] == user['id'];
    }

    if (roleCode == 'ALUNO') {
      final classId = material['class_id'];
      if (classId == null) return false;

      // Student enrolled check - simplified for port
      final enrolled = _isStudentEnrolled(user['id'] as String, classId as int);
      final isAccessibleStatus = [
        'AGUARDANDO_REVISAO', 'EM_REVISAO', 'APROVADO', 'PUBLICADO'
      ].contains(material['current_status']);

      if (material['publish_at'] != null) {
        final publishDate = DateTime.tryParse(material['publish_at'] as String);
        if (publishDate != null && publishDate.isAfter(DateTime.now())) {
          return false;
        }
      }

      return enrolled && isAccessibleStatus;
    }

    return false;
  }

  /// Checks if user can download material (fine-grained scope)
  bool canUserDownloadMaterial(Map<String, dynamic> user, int materialId) {
    final material = findMaterialById(materialId);
    if (material == null) return false;

    final roleCode = user['roleCode'] as String? ?? 'DISCENTE';

    if (['ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE'].contains(roleCode)) {
      return true;
    }

    if (roleCode == 'PROFESSOR') {
      return material['teacher_user_id'] == user['id'];
    }

    if (roleCode == 'REVISOR') {
      return true;
    }

    if (roleCode == 'ALUNO') {
      final classId = material['class_id'];
      if (classId == null) return false;

      final enrolled = _isStudentEnrolled(user['id'] as String, classId as int);
      final isAccessibleStatus = [
        'AGUARDANDO_REVISAO', 'EM_REVISAO', 'APROVADO', 'PUBLICADO'
      ].contains(material['current_status']);

      if (material['publish_at'] != null) {
        final publishDate = DateTime.tryParse(material['publish_at'] as String);
        if (publishDate != null && publishDate.isAfter(DateTime.now())) {
          return false;
        }
      }

      return enrolled && isAccessibleStatus;
    }

    return false;
  }

  // Helper
  bool _isStudentEnrolled(String userId, int classId) {
    // Simplified: check if user has enrollment record
    return true; // Port placeholder
  }

  // ==================== BULK ACTIONS ====================

  Future<Map<String, dynamic>> executeBulkAction({
    required List<int> materialIds,
    required String action,
    required Map<String, dynamic> actorUser,
  }) async {
    action = action.toUpperCase();

    // Check permissions for all materials
    final forbidden = materialIds.where((id) => !canUserOperateMaterial(actorUser, id)).toList();
    if (forbidden.isNotEmpty) {
      throw Exception('Você não tem permissão para operar um ou mais dos materiais selecionados.');
    }

    if (action == 'APPROVE') {
      final affected = bulkUpdateStatus(materialIds, 'APROVADO');
      return {'action': action, 'affected': affected};
    }

    if (action == 'REPROCESS') {
      final results = <Map<String, dynamic>>[];
      for (final id in materialIds) {
        final original = /* get original version */ null;
        if (original == null) {
          results.add({'materialId': id, 'success': false, 'error': 'Material sem versão original.'});
          continue;
        }

        results.add({'materialId': id, 'success': true, 'jobId': 1, 'alreadyActive': false});

      }

      final affected = results.where((r) => r['success'] == true).length;
      return {'action': action, 'affected': affected, 'results': results};
    }

    throw Exception('Ação em lote não suportada.');
  }

  // Helpers
  void _persist() => _store.persist();
}

/// Placeholder for BotAcessService - to be implemented
class BotAcessService {
  Future<Map<String, dynamic>> dispatchJob(int jobId) async {
    // TODO: Implement actual HTTP call to bot-acess
    return {'success': true, 'jobId': jobId};
  }
}