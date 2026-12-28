import 'dart:io';

import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:test/test.dart';

/// Etapa 9 (persistência/deploy): migrations transacionais com
/// checksum. Banco em arquivo temporário + diretório de migrations
/// próprio, sem seed (contas demo intocadas).
void main() {
  late Directory tmp;
  late Directory migrations;
  late String dbPath;

  // Schema mínimo: tabelas que o backfill de abertura exige
  // (materials/classes/class_teachers) + pai/filho para o rebuild.
  const base = '''
CREATE TABLE classes (id INTEGER PRIMARY KEY, subject_id INTEGER);
CREATE TABLE class_teachers (class_id INTEGER, teacher_user_id INTEGER);
CREATE TABLE materials (id INTEGER PRIMARY KEY, class_id INTEGER,
  subject_id INTEGER, teacher_user_id INTEGER,
  title TEXT, updated_at TEXT);
CREATE TABLE parent (id INTEGER PRIMARY KEY, name TEXT);
CREATE TABLE child (id INTEGER PRIMARY KEY,
  parent_id INTEGER REFERENCES parent(id));
''';

  void writeMigration(String name, String sql) =>
      File('${migrations.path}/$name').writeAsStringSync(sql);

  AcessiliaDatabase open() => AcessiliaDatabase.open(
    path: dbPath,
    migrationsPath: migrations.path,
    seed: false,
  );

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('etapa9_');
    migrations = Directory('${tmp.path}/migrations')..createSync();
    dbPath = '${tmp.path}/database.sqlite';
    writeMigration('001_base.sql', base);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  test('migration nova grava checksum SHA-256 e reaplicar é no-op', () {
    var db = open();
    final row = db.db
        .select('SELECT version, checksum FROM schema_migrations')
        .single;
    expect(row['version'], '001_base.sql');
    expect(row['checksum'], AcessiliaDatabase.migrationChecksum(base));
    expect(row['checksum'], hasLength(64));
    db.close();

    db = open();
    expect(
      db.db.select('SELECT COUNT(*) AS c FROM schema_migrations').single['c'],
      1,
    );
    db.close();
  });

  test('checksum divergente de migration aplicada aborta a abertura', () {
    open().close();
    writeMigration('001_base.sql', '$base\n-- editada depois de aplicada\n');
    expect(open, throwsA(isA<StateError>()));
  });

  test('checksum NULL legado é registrado na primeira abertura', () {
    var db = open();
    db.db.execute('UPDATE schema_migrations SET checksum = NULL');
    db.close();

    db = open();
    expect(
      db.db.select('SELECT checksum FROM schema_migrations').single['checksum'],
      AcessiliaDatabase.migrationChecksum(base),
    );
    db.close();
  });

  test('migration que falha no meio sofre rollback total e pode retry', () {
    open().close();
    writeMigration(
      '002_quebrada.sql',
      'CREATE TABLE parcial (id INTEGER);\n'
          'INSERT INTO tabela_inexistente VALUES (1);\n',
    );
    expect(open, throwsA(anything));

    // Sem tabela parcial e sem registro: nada ficou meio-aplicado.
    // (Abre removendo a migration quebrada para inspecionar o banco.)
    File('${migrations.path}/002_quebrada.sql').deleteSync();
    var db = open();
    expect(
      db.db.select("SELECT name FROM sqlite_master WHERE name = 'parcial'"),
      isEmpty,
    );
    expect(
      db.db.select('SELECT COUNT(*) AS c FROM schema_migrations').single['c'],
      1,
    );
    db.close();

    // Corrigida, a mesma migration aplica inteira no próximo boot.
    writeMigration('002_quebrada.sql', 'CREATE TABLE parcial (id INTEGER);');
    db = open();
    expect(
      db.db.select("SELECT name FROM sqlite_master WHERE name = 'parcial'"),
      hasLength(1),
    );
    db.close();
  });

  test('rebuild com foreign_keys=OFF funciona com filho existente', () {
    var db = open();
    db.db.execute("INSERT INTO parent VALUES (1, 'pai')");
    db.db.execute('INSERT INTO child VALUES (1, 1)');
    db.close();

    // Mesmo padrão das migrations 004/009: pragma é no-op dentro de
    // transação, então precisa valer ao redor dela; com FK ligada o
    // DROP do pai falharia por causa do filho.
    writeMigration('002_rebuild.sql', '''
PRAGMA foreign_keys=OFF;
CREATE TABLE parent_new (id INTEGER PRIMARY KEY, name TEXT, extra TEXT);
INSERT INTO parent_new (id, name) SELECT id, name FROM parent;
DROP TABLE parent;
ALTER TABLE parent_new RENAME TO parent;
PRAGMA foreign_keys=ON;
''');
    db = open();
    expect(db.db.select('SELECT name FROM parent').single['name'], 'pai');
    expect(db.db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(
      db.db.select('PRAGMA foreign_keys').single['foreign_keys'],
      1,
      reason: 'FK volta ligada depois da migration',
    );
    db.close();
  });

  test('rebuild que deixa violação de FK sofre rollback', () {
    var db = open();
    db.db.execute("INSERT INTO parent VALUES (1, 'pai')");
    db.db.execute('INSERT INTO child VALUES (1, 1)');
    db.close();

    writeMigration('002_rebuild_ruim.sql', '''
PRAGMA foreign_keys=OFF;
CREATE TABLE parent_new (id INTEGER PRIMARY KEY, name TEXT);
INSERT INTO parent_new VALUES (2, 'outro');
DROP TABLE parent;
ALTER TABLE parent_new RENAME TO parent;
PRAGMA foreign_keys=ON;
''');
    expect(open, throwsA(isA<StateError>()));

    File('${migrations.path}/002_rebuild_ruim.sql').deleteSync();
    db = open();
    expect(db.db.select('SELECT id FROM parent').single['id'], 1);
    db.close();
  });

  test('versão no banco sem arquivo (rollback de imagem) só avisa', () {
    var db = open();
    db.db.execute(
      "INSERT INTO schema_migrations (version, checksum) "
      "VALUES ('999_futura.sql', 'abc')",
    );
    db.close();

    db = open(); // não lança
    expect(
      db.db.select('SELECT COUNT(*) AS c FROM schema_migrations').single['c'],
      2,
    );
    db.close();
  });
}
