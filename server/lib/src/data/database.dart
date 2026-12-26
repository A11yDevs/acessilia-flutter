import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'repositories/material_repository.dart';
import 'seed.dart';

/// Owns the SQLite connection used by the server, applying PRAGMAs and the
/// migrations ported from `acessilia-ufg`.
///
/// The database is the source of truth for the port; the legacy JSON store is
/// still available while the remaining routes are migrated (phases 2 and 3).
class AcessiliaDatabase {
  AcessiliaDatabase._(this.db, this.path);

  final Database db;

  /// File path, or `:memory:` for in-memory databases (tests).
  final String path;

  /// Opens (or creates) the database at [path] and applies migrations.
  ///
  /// Defaults to `DATABASE_PATH` or `data/database.sqlite`.
  factory AcessiliaDatabase.open({
    String? path,
    String? migrationsPath,
    bool? seed,
  }) {
    final resolved = path ?? defaultDatabasePath();
    final file = File(resolved);
    if (file.path != ':memory:') {
      file.parent.createSync(recursive: true);
    }
    final db = sqlite3.open(resolved);
    _configure(db, isFile: resolved != ':memory:');
    final database = AcessiliaDatabase._(db, resolved);
    database.migrate(directory: migrationsPath);
    database._maybeSeed(seed: seed);
    // Depois do seed (que pode criar o vínculo professor/turma):
    // materiais legados sem turma ganham a turma única do professor
    // na disciplina, para o aluno matriculado conseguir acessá-los.
    // Idempotente; sem turma única, nada muda.
    MaterialRepository(db).backfillUniqueClassIds();
    return database;
  }

  /// Creates a throwaway in-memory database (used by tests).
  factory AcessiliaDatabase.inMemory({
    String? migrationsPath,
    bool? seed,
  }) =>
      AcessiliaDatabase.open(
        path: ':memory:',
        migrationsPath: migrationsPath,
        seed: seed,
      );

  static String defaultDatabasePath() =>
      Platform.environment['DATABASE_PATH'] ??
      p.join('data', 'database.sqlite');

  static String? _resolveMigrationsDir({String? directory}) {
    final candidates = <String>[
      if (directory != null) directory,
      if (Platform.environment['MIGRATIONS_DIR'] != null)
        Platform.environment['MIGRATIONS_DIR']!,
      'migrations',
      p.join('server', 'migrations'),
      p.join(p.dirname(Platform.resolvedExecutable), 'migrations'),
    ];
    for (final candidate in candidates) {
      final dir = Directory(candidate);
      if (dir.existsSync()) {
        return dir.path;
      }
    }
    return null;
  }

  static void _configure(Database db, {required bool isFile}) {
    db.execute('PRAGMA foreign_keys = ON;');
    db.execute('PRAGMA busy_timeout = 5000;');
    if (isFile) {
      // WAL keeps readers (health checks, SSE) unblocked while writes happen.
      db.execute('PRAGMA journal_mode = WAL;');
      db.execute('PRAGMA synchronous = NORMAL;');
    }
  }

  void _maybeSeed({bool? seed}) {
    final shouldSeed = seed ??
        (Platform.environment['SDUI_SEED'] ?? 'true').toLowerCase() != 'false';
    if (shouldSeed) {
      // Demo accounts with a known password: only in throwaway
      // in-memory databases (tests) or explicit opt-in. A file
      // database (production) seeds structure/roles/permissions only.
      final demoUsers = path == ':memory:' ||
          (Platform.environment['SDUI_SEED_DEMO_USERS'] ?? '')
                  .toLowerCase() ==
              'true';
      seedDatabase(db, demoUsers: demoUsers);
    }
  }

  /// Applies every `.sql` file in the migrations directory exactly once,
  /// tracked by the `schema_migrations` table.
  void migrate({String? directory}) {
    final dirPath = _resolveMigrationsDir(directory: directory);
    if (dirPath == null) {
      throw StateError(
        'Migrations directory not found. Set MIGRATIONS_DIR or run the server '
        'from the server/ directory (expected ./migrations).',
      );
    }

    db.execute('''
      CREATE TABLE IF NOT EXISTS schema_migrations (
        version TEXT PRIMARY KEY,
        applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      );
    ''');

    final applied = db
        .select('SELECT version FROM schema_migrations')
        .map((row) => row['version'] as String)
        .toSet();

    final files = Directory(dirPath)
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.sql'))
        .toList()
      ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));

    for (final file in files) {
      final version = p.basename(file.path);
      if (applied.contains(version)) {
        continue;
      }
      var sql = file.readAsStringSync();
      if (sql.startsWith('﻿')) {
        sql = sql.substring(1);
      }
      db.execute(sql);
      db.execute(
        'INSERT INTO schema_migrations (version) VALUES (?)',
        [version],
      );
      stdout.writeln('[db] migration applied: $version');
    }
  }

  /// Runs [action] inside a transaction, rolling back on any error.
  T transaction<T>(T Function() action) {
    db.execute('BEGIN');
    try {
      final result = action();
      db.execute('COMMIT');
      return result;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void close() => db.close();
}
