import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_multipart/shelf_multipart.dart';

import '../auth/middleware.dart';
import '../data/database.dart';
import '../data/repositories/material_repository.dart';
import '../data/repositories/user_repository.dart';

/// Handles multipart upload of materials with validation, SHA-256, and v1 ORIGINAL version creation.
class MaterialUploadService {
  MaterialUploadService({
    required AcessiliaDatabase database,
    required UserRepository users,
    required MaterialRepository materials,
    UploadConfig config = UploadConfig.defaultConfig,
  })  : _db = database.db,
        _users = users,
        _materials = materials,
        _config = config;

  final Database _db;
  final UserRepository _users;
  final MaterialRepository _materials;
  final UploadConfig _config;

  /// Processes a multipart upload request.
  ///
  /// Expected fields:
  /// - `file` (required): the file to upload
  /// - `title` (required): material title
  /// - `subjectId` (required): subject ID
  /// - `category` (required): one of SLIDE, LIVRO, APOSTILA, EXERCICIO, AVALIACAO, ARTIGO, OUTRO
  /// - `description` (optional)
  /// - `classId` (optional): class ID for scope. When omitted, the
  ///   teacher's only class in the subject is inferred (if they teach
  ///   exactly one); with several classes it stays unlinked rather
  ///   than guessing. When present, the class must belong to
  ///   `subjectId`.
  /// - `publishAt` (optional): ISO8601 datetime for scheduled publishing
  Future<UploadResult> handleUpload(
    Request request,
    AuthIdentity identity,
  ) async {
    // Parse multipart form-data
    final formData = request.formData();
    if (formData == null) {
      throw UploadError(400, 'Content-Type deve ser multipart/form-data');
    }

    // Collect parts
    final parts = <String, FormData>{};
    FormData? filePart;
    await for (final data in formData.formData) {
      if (data.filename != null) {
        if (filePart != null) {
          throw UploadError(400, 'Apenas um arquivo é permitido');
        }
        filePart = data;
      } else {
        parts[data.name] = data;
      }
    }

    if (filePart == null) {
      throw UploadError(400, 'Arquivo é obrigatório');
    }

    // Validate fields
    final title = await _requireField(parts, 'title', 'Título');
    final subjectIdStr = await _requireField(parts, 'subjectId', 'Disciplina');
    final category = await _requireField(parts, 'category', 'Categoria');

    final subjectId = int.tryParse(subjectIdStr);
    if (subjectId == null || subjectId <= 0) {
      throw UploadError(400, 'Disciplina inválida');
    }

    if (!_config.allowedCategories.contains(category.toUpperCase())) {
      throw UploadError(
        400,
        'Categoria inválida. Permitidas: ${_config.allowedCategories.join(', ')}',
      );
    }

    final description = await _optionalField(parts, 'description');
    final classIdStr = await _optionalField(parts, 'classId');
    int? classId;
    if (classIdStr != null && classIdStr.isNotEmpty) {
      classId = int.tryParse(classIdStr);
      if (classId == null || classId <= 0) {
        throw UploadError(400, 'Turma inválida');
      }
    }
    final publishAtStr = await _optionalField(parts, 'publishAt');
    final publishAt = publishAtStr != null ? DateTime.tryParse(publishAtStr) : null;

    // Scope check: teacher must own the subject or class
    if (!_users.hasPermission(identity.user.id, 'materiais.enviar')) {
      throw UploadError(403, 'Sem permissão para enviar materiais');
    }

    // Check subject scope. `subjects` has no teacher column: a teacher
    // is linked to a subject through a class (classes.subject_id +
    // class_teachers). Admin/gestor may upload to any existing subject.
    final subjectExists = _db.select(
      'SELECT 1 FROM subjects WHERE id = ?',
      [subjectId],
    );
    if (subjectExists.isEmpty) {
      throw UploadError(400, 'Disciplina não encontrada');
    }
    final bypassScope = identity.user.isAdmin ||
        identity.user.roles.contains('GESTOR_ACESSIBILIDADE');
    if (!bypassScope) {
      final subjectRows = _db.select(
        'SELECT 1 FROM classes c '
        'JOIN class_teachers ct ON ct.class_id = c.id '
        'WHERE c.subject_id = ? AND ct.teacher_user_id = ?',
        [subjectId, identity.user.id],
      );
      if (subjectRows.isEmpty) {
        throw UploadError(403, 'Você não leciona esta disciplina');
      }
    }
    if (classId != null) {
      // A turma precisa existir e ser da disciplina informada;
      // senão o material cairia no escopo dos alunos de outra
      // disciplina (ou de turma nenhuma).
      final classRows = _db.select(
        'SELECT subject_id FROM classes WHERE id = ?',
        [classId],
      );
      if (classRows.isEmpty) {
        throw UploadError(400, 'Turma não encontrada');
      }
      if (classRows.first['subject_id'] != subjectId) {
        throw UploadError(
          400,
          'Turma não pertence à disciplina informada',
        );
      }
      if (!bypassScope) {
        final teacherRows = _db.select(
          'SELECT 1 FROM class_teachers WHERE class_id = ? AND teacher_user_id = ?',
          [classId, identity.user.id],
        );
        if (teacherRows.isEmpty) {
          throw UploadError(403, 'Você não leciona esta turma');
        }
      }
    } else {
      // Sem classId: infere a turma única do professor na disciplina
      // (o fluxo de upload não pede turma). Com várias turmas fica
      // sem vínculo — adivinhar exporia o material à turma errada.
      classId = _materials.uniqueClassIdForTeacher(
        teacherUserId: identity.user.id,
        subjectId: subjectId,
      );
    }

    // Read and validate file
    final uploadedFile = await _readFile(filePart.part);

    // Save file to disk
    final storageKey = _generateStorageKey(uploadedFile.originalFilename);
    final storagePath = _saveFile(uploadedFile, storageKey);

    // Create material + v1 ORIGINAL version in transaction
    // Note: sqlite3 package doesn't have transaction method, execute statements sequentially
    final material = _materials.create(
      subjectId: subjectId,
      teacherUserId: identity.user.id,
      title: title,
      description: description,
      category: category.toUpperCase(),
      classId: classId,
      publishAt: publishAt,
    );

    final version = _materials.createVersion(
      materialId: material.id,
      storageKey: storageKey,
      storagePath: storagePath,
      originalFilename: uploadedFile.originalFilename,
      mimeType: uploadedFile.mimeType,
      fileSizeBytes: uploadedFile.size,
      sha256Hash: uploadedFile.sha256Hash,
      versionType: 'ORIGINAL',
      uploadedByUserId: identity.user.id,
    );

    // Update material status to AGUARDANDO_PROCESSAMENTO (triggers Core dispatch in Fase 4)
    _materials.update(material.id, currentStatus: 'AGUARDANDO_PROCESSAMENTO');

    return UploadResult(
      material: material,
      version: version,
      file: uploadedFile,
    );
  }

  Future<String> _requireField(Map<String, FormData> parts, String name, String label) async {
    final part = parts[name];
    if (part == null) {
      throw UploadError(400, '$label é obrigatório');
    }
    final value = (await part.part.readString()).trim();
    if (value.isEmpty) {
      throw UploadError(400, '$label não pode ser vazio');
    }
    return value;
  }

  Future<String?> _optionalField(Map<String, FormData> parts, String name) async {
    final part = parts[name];
    if (part == null) return null;
    return (await part.part.readString()).trim();
  }

  Future<UploadedFile> _readFile(Multipart part) async {
    final originalFilename = part.headers['content-disposition']?.split('filename="').last.split('"').first ?? 'file';
    final extension = originalFilename.split('.').last.toLowerCase();
    if (!_config.allowedExtensions.contains(extension)) {
      throw UploadError(
        400,
        'Extensão não permitida. Permitidas: ${_config.allowedExtensions.join(', ')}',
      );
    }

    final contentType = part.headers['content-type'] ?? 'application/octet-stream';
    final mimeType = contentType.split(';').first.trim().toLowerCase();

    final tempFile = File('${_config.uploadDir}/.tmp_${DateTime.now().millisecondsSinceEpoch}');
    tempFile.parent.createSync(recursive: true);
    final sink = tempFile.openWrite();

    // Write file content
    await for (final chunk in part) {
      sink.add(chunk);
    }
    await sink.close();

    final fileSize = tempFile.lengthSync();
    if (fileSize > _config.maxBytes) {
      tempFile.deleteSync();
      throw UploadError(
        400,
        'Arquivo excede o limite de ${(_config.maxBytes / (1024 * 1024)).toStringAsFixed(0)} MB',
      );
    }

    // Compute SHA-256
    final bytes = tempFile.readAsBytesSync();
    final sha256Hash = sha256.convert(bytes).toString();

    return UploadedFile(
      path: tempFile.path,
      originalFilename: originalFilename,
      mimeType: mimeType,
      size: fileSize,
      sha256Hash: sha256Hash,
    );
  }

  String _generateStorageKey(String originalFilename) {
    final extension = originalFilename.split('.').last;
    final timestamp = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[:.-]'), '');
    return 'materials/$timestamp.$extension';
  }

  String _saveFile(UploadedFile file, String storageKey) {
    final uploadDir = Directory(_config.uploadDir);
    uploadDir.createSync(recursive: true);

    final targetPath = '${uploadDir.path}/$storageKey';
    final targetFile = File(targetPath);
    targetFile.parent.createSync(recursive: true);
    File(file.path).copySync(targetPath);

    // Clean up temp file
    try {
      File(file.path).deleteSync();
    } catch (_) {}

    return targetPath;
  }
}

class UploadError implements Exception {
  UploadError(this.statusCode, this.message);
  final int statusCode;
  final String message;
}
