import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Backup service for hot backups using VACUUM INTO with rotation.
class BackupService {
  BackupService(this._db, {
    this.backupDir = 'data/backups',
    this.maxBackups = 10,
    this.dbPath = 'data/database.sqlite',
  });

  final Database _db;
  final String backupDir;
  final int maxBackups;
  final String dbPath;

  // ──────────────────────────────────────────────────────────────
  // Backup Operations
  // ──────────────────────────────────────────────────────────────

  /// Create a hot backup using VACUUM INTO.
  Future<BackupResult> createHotBackup({
    String? description,
    String type = 'manual',
  }) async {
    // Ensure backup directory exists
    final dir = Directory(backupDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    // Generate filename with timestamp
    final timestamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-').replaceAll('.', '-');
    final filename = 'acessilia_backup_$timestamp.sqlite';
    final backupPath = '$backupDir/$filename';

    try {
      // Execute VACUUM INTO for hot backup (doesn't lock the database)
      _db.execute("VACUUM INTO '$backupPath'");

      // Get file size
      int sizeBytes = 0;
      try {
        sizeBytes = File(backupPath).lengthSync();
      } catch (_) {}

      // Record in backups table
      _db.execute(
        'INSERT INTO backups (filename, path, size_bytes, type, description, created_at) VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)',
        [filename, backupPath, sizeBytes, type, description],
      );
      final backupId = _db.lastInsertRowId;

      // Rotate old backups
      await _rotateBackups();

      return BackupResult(
        success: true,
        backup: BackupInfo(
          id: backupId,
          filename: filename,
          path: backupPath,
          sizeBytes: sizeBytes,
          sizeHuman: _formatBytes(sizeBytes),
          createdAt: DateTime.now(),
          type: type,
          description: description,
        ),
      );
    } catch (e) {
      return BackupResult(
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Create an automatic scheduled backup.
  Future<BackupResult> createAutoBackup() async {
    return createHotBackup(
      description: 'Backup automático agendado',
      type: 'auto',
    );
  }

  Future<void> _rotateBackups() async {
    final rows = _db.select(
      'SELECT id, path FROM backups ORDER BY created_at DESC LIMIT -1 OFFSET ?',
      [maxBackups],
    );

    for (final row in rows) {
      final id = row['id'] as int;
      final path = row['path'] as String;
      try {
        final file = File(path);
        if (file.existsSync()) {
          file.deleteSync();
        }
      } catch (_) {}
      _db.execute('DELETE FROM backups WHERE id = ?', [id]);
    }
  }

  /// List all backups.
  List<BackupInfo> listBackups({int limit = 50, int offset = 0}) {
    final rows = _db.select(
      'SELECT * FROM backups ORDER BY created_at DESC LIMIT ? OFFSET ?',
      [limit, offset],
    );
    return rows.map(_backupFromRow).toList();
  }

  /// Get backup by ID.
  BackupInfo? findBackupById(int id) {
    final rows = _db.select('SELECT * FROM backups WHERE id = ?', [id]);
    return rows.isEmpty ? null : _backupFromRow(rows.first);
  }

  /// Delete a backup.
  BackupResult deleteBackup(int id) {
    final backup = findBackupById(id);
    if (backup == null) {
      return BackupResult(success: false, error: 'Backup não encontrado');
    }

    try {
      final file = File(backup.path);
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (e) {
      return BackupResult(success: false, error: 'Erro ao deletar arquivo: $e');
    }

    _db.execute('DELETE FROM backups WHERE id = ?', [id]);
    return BackupResult(success: true);
  }

  /// Download backup file (returns file path for serving).
  String? getBackupPath(int id) {
    final backup = findBackupById(id);
    if (backup == null) return null;
    final file = File(backup.path);
    return file.existsSync() ? backup.path : null;
  }

  /// Get backup statistics.
  Map<String, Object?> getBackupStats() {
    final total = _db.select('SELECT COUNT(*) AS total FROM backups').first['total'] as int;
    final totalSize = _db.select('SELECT COALESCE(SUM(size_bytes), 0) AS total FROM backups').first['total'] as int;
    final latest = _db.select('SELECT * FROM backups ORDER BY created_at DESC LIMIT 1');

    return {
      'totalBackups': total,
      'totalSizeBytes': totalSize,
      'totalSizeHuman': _formatBytes(totalSize),
      'maxBackups': maxBackups,
      'backupDir': backupDir,
      'latestBackup': latest.isNotEmpty ? _backupFromRow(latest.first).toJson() : null,
    };
  }

  // ──────────────────────────────────────────────────────────────
  // Restore (for disaster recovery)
  // ──────────────────────────────────────────────────────────────

  /// Restore database from backup (requires database to be closed first).
  /// This is a destructive operation - use with caution.
  BackupResult restoreFromBackup(int backupId, {required String targetDbPath}) {
    final backup = findBackupById(backupId);
    if (backup == null) {
      return BackupResult(success: false, error: 'Backup não encontrado');
    }

    final sourceFile = File(backup.path);
    if (!sourceFile.existsSync()) {
      return BackupResult(success: false, error: 'Arquivo de backup não encontrado no disco');
    }

    try {
      // Copy backup to target location
      sourceFile.copySync(targetDbPath);
      return BackupResult(
        success: true,
        backup: backup,
      );
    } catch (e) {
      return BackupResult(success: false, error: 'Erro ao restaurar: $e');
    }
  }

  BackupInfo _backupFromRow(Row row) {
    return BackupInfo(
      id: row['id'] as int,
      filename: row['filename'] as String,
      path: row['path'] as String,
      sizeBytes: row['size_bytes'] as int,
      sizeHuman: _formatBytes(row['size_bytes'] as int),
      createdAt: DateTime.parse(row['created_at'] as String),
      type: row['type'] as String,
      description: row['description'] as String?,
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

/// Backup operation result.
class BackupResult {
  BackupResult({
    required this.success,
    this.backup,
    this.error,
  });

  final bool success;
  final BackupInfo? backup;
  final String? error;

  Map<String, Object?> toJson() => {
        'success': success,
        if (backup != null) 'backup': backup!.toJson(),
        if (error != null) 'error': error,
      };
}

/// Backup info.
class BackupInfo {
  BackupInfo({
    required this.id,
    required this.filename,
    required this.path,
    required this.sizeBytes,
    required this.sizeHuman,
    required this.createdAt,
    required this.type,
    this.description,
  });

  final int id;
  final String filename;
  final String path;
  final int sizeBytes;
  final String sizeHuman;
  final DateTime createdAt;
  final String type;
  final String? description;

  Map<String, Object?> toJson() => {
        'id': id,
        'filename': filename,
        'path': path,
        'sizeBytes': sizeBytes,
        'sizeHuman': sizeHuman,
        'createdAt': createdAt.toIso8601String(),
        'type': type,
        if (description != null) 'description': description,
      };
}