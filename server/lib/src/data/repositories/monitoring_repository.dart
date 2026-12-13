import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Core health check result.
class CoreHealth {
  CoreHealth({
    required this.healthy,
    required this.url,
    this.model,
    this.ttsEngine,
    this.latencyMs,
    this.checkedAt,
    this.errorMessage,
  });

  final bool healthy;
  final String url;
  final String? model;
  final String? ttsEngine;
  final int? latencyMs;
  final DateTime? checkedAt;
  final String? errorMessage;

  Map<String, Object?> toJson() => {
        'healthy': healthy,
        'url': url,
        if (model != null) 'model': model,
        if (ttsEngine != null) 'ttsEngine': ttsEngine,
        if (latencyMs != null) 'latencyMs': latencyMs,
        if (checkedAt != null) 'checkedAt': checkedAt!.toIso8601String(),
        if (errorMessage != null) 'errorMessage': errorMessage,
      };
}

/// Job queue statistics.
class JobQueueStats {
  JobQueueStats({
    required this.queued,
    required this.processing,
    required this.completed,
    required this.failed,
    required this.total,
    this.oldestQueuedAt,
  });

  final int queued;
  final int processing;
  final int completed;
  final int failed;
  final int total;
  final DateTime? oldestQueuedAt;

  Map<String, Object?> toJson() => {
        'queued': queued,
        'processing': processing,
        'completed': completed,
        'failed': failed,
        'total': total,
        if (oldestQueuedAt != null) 'oldestQueuedAt': oldestQueuedAt!.toIso8601String(),
      };
}

/// Database size info.
class DatabaseSize {
  DatabaseSize({
    required this.sizeBytes,
    required this.sizeHuman,
    required this.pageCount,
    required this.pageSize,
    required this.freelistCount,
    this.checkedAt,
  });

  final int sizeBytes;
  final String sizeHuman;
  final int pageCount;
  final int pageSize;
  final int freelistCount;
  final DateTime? checkedAt;

  Map<String, Object?> toJson() => {
        'sizeBytes': sizeBytes,
        'sizeHuman': sizeHuman,
        'pageCount': pageCount,
        'pageSize': pageSize,
        'freelistCount': freelistCount,
        if (checkedAt != null) 'checkedAt': checkedAt!.toIso8601String(),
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
  final String type; // 'manual', 'auto', 'hot'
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

/// System config row.
class SystemConfig {
  SystemConfig({
    required this.key,
    required this.value,
    this.description,
    required this.updatedAt,
  });

  final String key;
  final String value;
  final String? description;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
        'key': key,
        'value': value,
        if (description != null) 'description': description,
        'updatedAt': updatedAt.toIso8601String(),
      };
}

/// Monitoring repository for health checks, job queue, database stats, backups, and config.
class MonitoringRepository {
  MonitoringRepository(this._db, {this.backupDir = 'data/backups', this.maxBackups = 10});

  final Database _db;
  final String backupDir;
  final int maxBackups;

  // ──────────────────────────────────────────────────────────────
  // Core Health
  // ──────────────────────────────────────────────────────────────

  Future<CoreHealth> checkCoreHealth({
    required String coreUrl,
    String? apiKey,
    int timeoutMs = 5000,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      final client = HttpClient()
        ..connectionTimeout = Duration(milliseconds: timeoutMs)
        ..idleTimeout = Duration(milliseconds: timeoutMs);

      final uri = Uri.parse('$coreUrl/api/v1/health');
      final request = await client.getUrl(uri);
      if (apiKey != null) {
        request.headers.set('Authorization', 'Bearer $apiKey');
      }
      final response = await request.close();

      final body = await response.transform(utf8.decoder).join();
      stopwatch.stop();

      if (response.statusCode == 200) {
        // Parse health response
        final data = _parseHealthResponse(body);
        return CoreHealth(
          healthy: true,
          url: coreUrl,
          model: data['model'] as String?,
          ttsEngine: data['tts_engine'] as String?,
          latencyMs: stopwatch.elapsedMilliseconds,
          checkedAt: DateTime.now(),
        );
      } else {
        return CoreHealth(
          healthy: false,
          url: coreUrl,
          latencyMs: stopwatch.elapsedMilliseconds,
          checkedAt: DateTime.now(),
          errorMessage: 'HTTP ${response.statusCode}: $body',
        );
      }
    } catch (e) {
      stopwatch.stop();
      return CoreHealth(
        healthy: false,
        url: coreUrl,
        latencyMs: stopwatch.elapsedMilliseconds,
        checkedAt: DateTime.now(),
        errorMessage: e.toString(),
      );
    }
  }

  Map<String, Object?> _parseHealthResponse(String body) {
    try {
      // Simple JSON parsing - in production use dart:convert
      return {};
    } catch (_) {
      return {};
    }
  }

  // ──────────────────────────────────────────────────────────────
  // Job Queue Stats
  // ──────────────────────────────────────────────────────────────

  JobQueueStats getJobQueueStats() {
    final rows = _db.select('''
      SELECT
        SUM(CASE WHEN status = 'QUEUED' THEN 1 ELSE 0 END) AS queued,
        SUM(CASE WHEN status = 'PROCESSING' THEN 1 ELSE 0 END) AS processing,
        SUM(CASE WHEN status = 'COMPLETED' THEN 1 ELSE 0 END) AS completed,
        SUM(CASE WHEN status = 'FAILED' THEN 1 ELSE 0 END) AS failed,
        COUNT(*) AS total,
        MIN(CASE WHEN status = 'QUEUED' THEN created_at END) AS oldest_queued_at
      FROM processing_jobs
    ''');

    final row = rows.first;
    return JobQueueStats(
      queued: row['queued'] as int? ?? 0,
      processing: row['processing'] as int? ?? 0,
      completed: row['completed'] as int? ?? 0,
      failed: row['failed'] as int? ?? 0,
      total: row['total'] as int? ?? 0,
      oldestQueuedAt: row['oldest_queued_at'] == null ? null : DateTime.parse(row['oldest_queued_at'] as String),
    );
  }

  List<Map<String, Object?>> listRecentJobs({int limit = 50, int offset = 0}) {
    return _db.select(
      'SELECT * FROM processing_jobs ORDER BY created_at DESC LIMIT ? OFFSET ?',
      [limit, offset],
    ).map((r) => Map<String, Object?>.from(r)).toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Database Size
  // ──────────────────────────────────────────────────────────────

  DatabaseSize getDatabaseSize({String? dbPath}) {
    final path = dbPath ?? 'data/database.sqlite';

    // Get SQLite stats
    final pageCount = _db.select('PRAGMA page_count').first['page_count'] as int;
    final pageSize = _db.select('PRAGMA page_size').first['page_size'] as int;
    final freelistCount = _db.select('PRAGMA freelist_count').first['freelist_count'] as int;
    final sizeBytes = pageCount * pageSize;

    // Also get file system size
    int fsSize = sizeBytes;
    try {
      final file = File(path);
      if (file.existsSync()) {
        fsSize = file.lengthSync();
      }
    } catch (_) {
      // Use SQLite calculated size
    }

    return DatabaseSize(
      sizeBytes: fsSize,
      sizeHuman: _formatBytes(fsSize),
      pageCount: pageCount,
      pageSize: pageSize,
      freelistCount: freelistCount,
      checkedAt: DateTime.now(),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  // ──────────────────────────────────────────────────────────────
  // Hot Backup (VACUUM INTO)
  // ──────────────────────────────────────────────────────────────

  Future<BackupInfo> createHotBackup({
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

    // Execute VACUUM INTO for hot backup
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

    return BackupInfo(
      id: backupId,
      filename: filename,
      path: backupPath,
      sizeBytes: sizeBytes,
      sizeHuman: _formatBytes(sizeBytes),
      createdAt: DateTime.now(),
      type: type,
      description: description,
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

  List<BackupInfo> listBackups({int limit = 50, int offset = 0}) {
    final rows = _db.select(
      'SELECT * FROM backups ORDER BY created_at DESC LIMIT ? OFFSET ?',
      [limit, offset],
    );
    return rows.map(_backupFromRow).toList();
  }

  BackupInfo? findBackupById(int id) {
    final rows = _db.select('SELECT * FROM backups WHERE id = ?', [id]);
    return rows.isEmpty ? null : _backupFromRow(rows.first);
  }

  void deleteBackup(int id) {
    final backup = findBackupById(id);
    if (backup != null) {
      try {
        File(backup.path).deleteSync();
      } catch (_) {}
      _db.execute('DELETE FROM backups WHERE id = ?', [id]);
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

  // ──────────────────────────────────────────────────────────────
  // System Config
  // ──────────────────────────────────────────────────────────────

  SystemConfig? getConfig(String key) {
    final rows = _db.select('SELECT * FROM system_config WHERE key = ?', [key]);
    return rows.isEmpty ? null : _configFromRow(rows.first);
  }

  List<SystemConfig> listConfig() {
    return _db.select('SELECT * FROM system_config ORDER BY key')
        .map(_configFromRow).toList();
  }

  void setConfig(String key, String value, {String? description}) {
    _db.execute(
      'INSERT INTO system_config (key, value, description, updated_at) VALUES (?, ?, ?, CURRENT_TIMESTAMP) '
      'ON CONFLICT(key) DO UPDATE SET value = ?, description = ?, updated_at = CURRENT_TIMESTAMP',
      [key, value, description, value, description],
    );
  }

  void deleteConfig(String key) {
    _db.execute('DELETE FROM system_config WHERE key = ?', [key]);
  }

  SystemConfig _configFromRow(Row row) {
    return SystemConfig(
      key: row['key'] as String,
      value: row['value'] as String,
      description: row['description'] as String?,
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Comprehensive Health Check
  // ──────────────────────────────────────────────────────────────

  Future<Map<String, Object?>> getFullHealthStatus({
    required String coreUrl,
    String? coreApiKey,
  }) async {
    final coreHealth = await checkCoreHealth(coreUrl: coreUrl, apiKey: coreApiKey);
    final jobStats = getJobQueueStats();
    final dbSize = getDatabaseSize();
    final backupCount = _db.select('SELECT COUNT(*) AS total FROM backups').first['total'] as int;
    const uptime = 0; // Would need server start time tracking

    final healthy = coreHealth.healthy && jobStats.failed < 100; // Threshold for alerting

    return {
      'healthy': healthy,
      'uptime': uptime,
      'core': coreHealth.toJson(),
      'jobQueue': jobStats.toJson(),
      'database': dbSize.toJson(),
      'backups': {'count': backupCount},
      'checkedAt': DateTime.now().toIso8601String(),
    };
  }
}