import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'repositories/material_repository.dart';
import 'seed.dart';

/// Owns the SQLite connection used by the server, applying PRAGMAs and the
/// migrations ported from `acessilia-ufg`. The database is the single
/// source of truth (the legacy JSON store was removed in etapa 9).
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
    try {
      database.migrate(directory: migrationsPath);
      database._maybeSeed(seed: seed);
    } catch (_) {
      // Não vaza a conexão (lock do arquivo) quando uma migration
      // aborta a abertura, ex.: checksum divergente.
      db.close();
      rethrow;
    }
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

  /// SHA-256 (hex) of a migration's normalized SQL (BOM stripped).
  static String migrationChecksum(String sql) =>
      sha256.convert(utf8.encode(sql)).toString();

  /// Applies every `.sql` file in the migrations directory exactly once,
  /// tracked by the `schema_migrations` table with a SHA-256 checksum.
  ///
  /// Safety properties (etapa 9):
  /// * Each migration runs in its own transaction together with its
  ///   `schema_migrations` row: a failure rolls back both, so the
  ///   database never sits half-migrated and the migration is retried
  ///   whole on the next boot.
  /// * An already-applied migration whose file content changed
  ///   (checksum mismatch) aborts startup instead of silently drifting
  ///   from the schema production actually has. Rows applied before
  ///   checksums existed (`checksum IS NULL`) are backfilled on first
  ///   sight (trust-on-first-use: the file on disk is assumed to be the
  ///   one that ran).
  /// * Migrations that rebuild a table declare `PRAGMA foreign_keys=OFF`
  ///   (SQLite's documented table-rebuild procedure). That pragma is a
  ///   no-op inside a transaction, so it is honored *around* the
  ///   transaction and `PRAGMA foreign_key_check` must pass before the
  ///   commit, otherwise everything rolls back.
  /// * A version recorded in the database but missing from disk only
  ///   warns: rolling back to an older image (fewer migration files)
  ///   must keep working against a newer database.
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
        applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        checksum TEXT
      );
    ''');
    // Databases created before etapa 9 lack the checksum column.
    final columns = db
        .select('PRAGMA table_info(schema_migrations)')
        .map((row) => row['name'] as String)
        .toSet();
    if (!columns.contains('checksum')) {
      db.execute('ALTER TABLE schema_migrations ADD COLUMN checksum TEXT');
    }

    final applied = <String, String?>{
      for (final row
          in db.select('SELECT version, checksum FROM schema_migrations'))
        row['version'] as String: row['checksum'] as String?,
    };

    final files = Directory(dirPath)
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.sql'))
        .toList()
      ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    final onDisk = files.map((file) => p.basename(file.path)).toSet();
    for (final version in applied.keys) {
      if (!onDisk.contains(version)) {
        stderr.writeln(
          '[db] aviso: migration $version consta no banco mas não existe '
          'em $dirPath (rollback de imagem?); seguindo sem ela.',
        );
      }
    }

    for (final file in files) {
      final version = p.basename(file.path);
      var sql = file.readAsStringSync();
      if (sql.startsWith('\uFEFF')) {
        sql = sql.substring(1);
      }
      final checksum = migrationChecksum(sql);

      if (applied.containsKey(version)) {
        final stored = applied[version];
        if (stored == null) {
          db.execute(
            'UPDATE schema_migrations SET checksum = ? WHERE version = ?',
            [checksum, version],
          );
          stdout.writeln('[db] migration checksum registrado: $version');
        } else if (stored != checksum) {
          throw StateError(
            'Migration $version já aplicada, mas o arquivo mudou '
            '(checksum do banco: $stored; do arquivo: $checksum). '
            'Nunca edite uma migration aplicada: crie uma nova. '
            'Startup abortado para não divergir do schema de produção.',
          );
        }
        continue;
      }

      _applyMigration(version, sql, checksum);
      stdout.writeln('[db] migration applied: $version');
    }
  }

  void _applyMigration(String version, String sql, String checksum) {
    final rebuildsTable = RegExp(
      r'PRAGMA\s+foreign_keys\s*=\s*OFF',
      caseSensitive: false,
    ).hasMatch(sql);
    if (rebuildsTable) {
      // No-op inside a transaction: must be set before BEGIN.
      db.execute('PRAGMA foreign_keys = OFF');
    }
    try {
      db.execute('BEGIN IMMEDIATE');
      try {
        db.execute(sql);
        if (rebuildsTable) {
          final violations = db.select('PRAGMA foreign_key_check');
          if (violations.isNotEmpty) {
            throw StateError(
              'Migration $version deixou ${violations.length} violação(ões) '
              'de chave estrangeira; rollback aplicado.',
            );
          }
        }
        db.execute(
          'INSERT INTO schema_migrations (version, checksum) VALUES (?, ?)',
          [version, checksum],
        );
        db.execute('COMMIT');
      } catch (_) {
        try {
          db.execute('ROLLBACK');
        } catch (_) {
          // Transaction may already be gone (e.g. COMMIT itself failed);
          // the original error is the one that matters.
        }
        rethrow;
      }
    } finally {
      if (rebuildsTable) {
        db.execute('PRAGMA foreign_keys = ON');
      }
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
