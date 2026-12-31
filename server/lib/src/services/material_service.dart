import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_multipart/shelf_multipart.dart';
import 'package:sqlite3/sqlite3.dart';

import '../auth/middleware.dart';
import '../data/database.dart';
import '../data/repositories/material_repository.dart';
import '../data/repositories/user_repository.dart';

/// MIME canônico por extensão permitida. O Content-Type declarado
/// pelo cliente nunca é confiado nem gravado: quem manda é a
/// extensão conferida contra os magic bytes do conteúdo.
const Map<String, String> _mimeByExtension = {
  'pdf': 'application/pdf',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'doc': 'application/msword',
  'pptx':
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'ppt': 'application/vnd.ms-powerpoint',
  'txt': 'text/plain',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
};

/// Teto de cada campo de texto do multipart (título, descrição…).
const int _maxFieldBytes = 64 * 1024;

/// Handles multipart upload of materials with validation, SHA-256, and v1 ORIGINAL version creation.
///
/// Etapa 6 (upload robusto):
/// * arquivo gravado em streaming para temporário com contagem e
///   SHA-256 incrementais, abortando ao passar de
///   [UploadConfig.maxBytes] (413) sem encher o disco;
/// * magic bytes conferidos contra a extensão (docx/pptx também
///   precisam ser OOXML de verdade por dentro), então executável
///   renomeado para `.pdf` é recusado;
/// * nome de armazenamento aleatório (128 bits), nunca derivado
///   do nome original nem previsível por horário;
/// * arquivo × banco transacionais: o temporário só vira arquivo
///   final e material/versão/status só são gravados numa única
///   transação; qualquer falha apaga o arquivo e não deixa
///   material órfão nem arquivo órfão.
class MaterialUploadService {
  MaterialUploadService({
    required AcessiliaDatabase database,
    required UserRepository users,
    required MaterialRepository materials,
    UploadConfig config = UploadConfig.defaultConfig,
  }) : _database = database,
       _db = database.db,
       _users = users,
       _materials = materials,
       _config = config;

  final AcessiliaDatabase _database;
  final Database _db;
  final UserRepository _users;
  final MaterialRepository _materials;
  final UploadConfig _config;

  static final Random _random = Random.secure();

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
  /// - `publishAt` (optional): ISO8601 datetime for scheduled publishing;
  ///   must carry a time zone (`Z` or an offset such as `-03:00`)
  Future<UploadResult> handleUpload(
    Request request,
    AuthIdentity identity,
  ) async {
    final formData = request.formData();
    if (formData == null) {
      throw UploadError(400, 'Content-Type deve ser multipart/form-data');
    }

    // Partes processadas em ordem, em streaming: campo de texto é
    // lido com teto e o arquivo vai direto para o temporário.
    // Nada fica bufferizado por inteiro em memória.
    final fields = <String, String>{};
    _StagedFile? staged;
    try {
      await for (final data in formData.formData) {
        if (data.filename != null) {
          if (staged != null) {
            await _drain(data.part);
            throw UploadError(400, 'Apenas um arquivo é permitido');
          }
          staged = await _stageFile(data);
        } else {
          fields[data.name] = await _readField(data);
        }
      }

      if (BodyLimitState.of(request)?.exceeded ?? false) {
        // Corpo truncado pelo limite da rota: o arquivo em
        // staging está parcial e nunca pode ser confirmado.
        throw UploadError(413, 'Arquivo excede o limite permitido');
      }
      if (staged == null) {
        throw UploadError(400, 'Arquivo é obrigatório');
      }
      final file = staged;

      final title = _requireField(fields, 'title', 'Título');
      final subjectIdStr = _requireField(fields, 'subjectId', 'Disciplina');
      final category = _requireField(fields, 'category', 'Categoria');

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

      final description = _optionalField(fields, 'description');
      final classIdStr = _optionalField(fields, 'classId');
      int? classId;
      if (classIdStr != null && classIdStr.isNotEmpty) {
        classId = int.tryParse(classIdStr);
        if (classId == null || classId <= 0) {
          throw UploadError(400, 'Turma inválida');
        }
      }
      final publishAt = _parsePublishAt(_optionalField(fields, 'publishAt'));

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
      final bypassScope =
          identity.user.isAdmin ||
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
          throw UploadError(400, 'Turma não pertence à disciplina informada');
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

      // Magic bytes antes de qualquer gravação definitiva: disfarce
      // morre aqui, com o temporário apagado pelo catch abaixo.
      _validateMagicBytes(file);

      // Promove o temporário ao nome final aleatório e grava
      // material + versão + status numa transação só. Se o banco
      // falhar, o arquivo final é apagado; se a promoção falhar,
      // nada foi gravado no banco.
      final storageKey = _generateStorageKey(file.extension);
      final storagePath = '${_config.uploadDir}/$storageKey';
      final target = File(storagePath);
      target.parent.createSync(recursive: true);
      file.tempFile.renameSync(storagePath);
      try {
        final created = _database.transaction(() {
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
            originalFilename: file.originalFilename,
            mimeType: file.mimeType,
            fileSizeBytes: file.size,
            sha256Hash: file.sha256Hash,
            versionType: 'ORIGINAL',
            uploadedByUserId: identity.user.id,
          );
          _materials.update(
            material.id,
            currentStatus: 'AGUARDANDO_PROCESSAMENTO',
          );
          return (material: material, version: version);
        });
        // Arquivo e banco confirmados: nada mais para compensar.
        staged = null;
        return UploadResult(
          material: _materials.findById(created.material.id) ??
              created.material,
          version: created.version,
          file: UploadedFile(
            path: storagePath,
            originalFilename: file.originalFilename,
            mimeType: file.mimeType,
            size: file.size,
            sha256Hash: file.sha256Hash,
          ),
        );
      } catch (_) {
        _deleteQuietly(target);
        rethrow;
      }
    } catch (_) {
      // Qualquer falha antes da confirmação apaga o temporário:
      // upload recusado não deixa órfão em disco.
      if (staged != null) _deleteQuietly(staged.tempFile);
      rethrow;
    }
  }

  Future<void> _drain(Stream<List<int>> part) async {
    await for (final _ in part) {}
  }

  String _requireField(Map<String, String> fields, String name, String label) {
    final value = fields[name]?.trim();
    if (value == null) {
      throw UploadError(400, '$label é obrigatório');
    }
    if (value.isEmpty) {
      throw UploadError(400, '$label não pode ser vazio');
    }
    return value;
  }

  String? _optionalField(Map<String, String> fields, String name) =>
      fields[name]?.trim();

  /// Data de publicação agendada, em UTC.
  ///
  /// Data inválida ou sem fuso é recusada: ignorá-la publicaria o
  /// material na hora, e supor um fuso erraria o horário em silêncio.
  DateTime? _parsePublishAt(String? value) {
    if (value == null || value.isEmpty) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null || !parsed.isUtc) {
      throw UploadError(
        400,
        'Data de publicação inválida. Informe data, hora e fuso horário, '
        'por exemplo 2027-02-01T08:00:00-03:00.',
      );
    }
    return parsed;
  }

  Future<String> _readField(FormData data) async {
    final bytes = <int>[];
    var tooLarge = false;
    await for (final chunk in data.part) {
      if (!tooLarge) {
        // Guarda só até o teto; o resto é drenado e descartado.
        bytes.addAll(chunk.take(_maxFieldBytes + 1 - bytes.length));
        tooLarge = bytes.length > _maxFieldBytes;
      }
    }
    if (tooLarge) {
      throw UploadError(400, 'Campo ${data.name} excede o tamanho máximo');
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Grava a parte do arquivo em temporário contando bytes e
  /// SHA-256 em streaming; aborta (413) ao passar do teto.
  Future<_StagedFile> _stageFile(FormData data) async {
    final originalFilename = _sanitizeFilename(data.filename ?? 'file');
    final extension = originalFilename.contains('.')
        ? originalFilename.split('.').last.toLowerCase()
        : '';
    if (!_config.allowedExtensions.contains(extension)) {
      // Drena a parte para o cliente receber o 400 em vez de um
      // reset no meio do envio (o teto da rota já limita o total).
      await _drain(data.part);
      throw UploadError(
        400,
        'Extensão não permitida. Permitidas: ${_config.allowedExtensions.join(', ')}',
      );
    }

    final tmpDir = Directory('${_config.uploadDir}/.tmp')
      ..createSync(recursive: true);
    final tempFile = File('${tmpDir.path}/${_randomHex(16)}.part');
    final sink = tempFile.openWrite();
    final digestSink = _DigestSink();
    final hashInput = sha256.startChunkedConversion(digestSink);
    final head = <int>[];
    var size = 0;
    var hasNul = false;
    try {
      await for (final chunk in data.part) {
        size += chunk.length;
        if (size > _config.maxBytes) {
          throw UploadError(
            413,
            'Arquivo excede o limite de '
            '${(_config.maxBytes / (1024 * 1024)).toStringAsFixed(0)} MB',
          );
        }
        if (head.length < 16) {
          head.addAll(chunk.take(16 - head.length));
        }
        if (!hasNul && chunk.contains(0)) hasNul = true;
        hashInput.add(chunk);
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      hashInput.close();
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      _deleteQuietly(tempFile);
      rethrow;
    }
    if (size == 0) {
      _deleteQuietly(tempFile);
      throw UploadError(400, 'Arquivo vazio');
    }
    return _StagedFile(
      tempFile: tempFile,
      originalFilename: originalFilename,
      extension: extension,
      mimeType: _mimeByExtension[extension] ?? 'application/octet-stream',
      size: size,
      sha256Hash: digestSink.digest.toString(),
      head: head,
      hasNul: hasNul,
    );
  }

  /// Confere os magic bytes contra a extensão declarada.
  void _validateMagicBytes(_StagedFile file) {
    bool startsWith(List<int> magic) {
      if (file.head.length < magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (file.head[i] != magic[i]) return false;
      }
      return true;
    }

    final ok = switch (file.extension) {
      'pdf' => startsWith(const [0x25, 0x50, 0x44, 0x46, 0x2D]), // %PDF-
      'png' => startsWith(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      ]),
      'jpg' || 'jpeg' => startsWith(const [0xFF, 0xD8, 0xFF]),
      // OLE2/CFB: .doc e .ppt legados.
      'doc' || 'ppt' => startsWith(const [
        0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1,
      ]),
      // OOXML é ZIP, mas zip qualquer renomeado não é docx/pptx:
      // exige a estrutura interna do formato.
      'docx' =>
        startsWith(const [0x50, 0x4B, 0x03, 0x04]) &&
            _zipContains(file.tempFile, const [
              '[Content_Types].xml',
              'word/document.xml',
            ]),
      'pptx' =>
        startsWith(const [0x50, 0x4B, 0x03, 0x04]) &&
            _zipContains(file.tempFile, const [
              '[Content_Types].xml',
              'ppt/presentation.xml',
            ]),
      // Texto: sem NUL em lugar nenhum e início decodificável.
      'txt' => !file.hasNul && _looksLikeText(file.head),
      _ => false,
    };
    if (!ok) {
      throw UploadError(
        400,
        'O conteúdo do arquivo não corresponde à extensão '
        '.${file.extension}. Envie o arquivo original, sem renomear.',
      );
    }
  }

  bool _zipContains(File file, List<String> requiredEntries) {
    final input = InputFileStream(file.path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      final names = archive.files.map((entry) => entry.name).toSet();
      return requiredEntries.every(names.contains);
    } catch (_) {
      return false;
    } finally {
      input.close();
    }
  }

  bool _looksLikeText(List<int> head) {
    for (final byte in head) {
      final isControl = byte < 0x20 &&
          byte != 0x09 && // tab
          byte != 0x0A && // LF
          byte != 0x0D && // CR
          byte != 0x0C; // form feed
      if (isControl || byte == 0x7F) return false;
    }
    return true;
  }

  /// Nome original só para exibição: sem caminho, sem controle.
  String _sanitizeFilename(String filename) {
    final base = filename.split(RegExp(r'[/\\]')).last.trim();
    final cleaned = base.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    return cleaned.isEmpty ? 'file' : cleaned;
  }

  String _randomHex(int bytes) {
    final buffer = StringBuffer();
    for (var i = 0; i < bytes; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Chave de armazenamento aleatória e não enumerável.
  String _generateStorageKey(String extension) {
    while (true) {
      final key = 'materials/${_randomHex(16)}.$extension';
      if (!File('${_config.uploadDir}/$key').existsSync()) return key;
    }
  }

  void _deleteQuietly(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }
}

class _StagedFile {
  const _StagedFile({
    required this.tempFile,
    required this.originalFilename,
    required this.extension,
    required this.mimeType,
    required this.size,
    required this.sha256Hash,
    required this.head,
    required this.hasNul,
  });

  final File tempFile;
  final String originalFilename;
  final String extension;
  final String mimeType;
  final int size;
  final String sha256Hash;
  final List<int> head;
  final bool hasNul;
}

class _DigestSink implements Sink<Digest> {
  Digest? _digest;
  Digest get digest => _digest!;
  @override
  void add(Digest data) => _digest = data;
  @override
  void close() {}
}

class UploadError implements Exception {
  UploadError(this.statusCode, this.message);
  final int statusCode;
  final String message;
}
