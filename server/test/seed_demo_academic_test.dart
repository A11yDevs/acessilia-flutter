import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/seed.dart';
import 'package:test/test.dart';

void main() {
  test(
    'sem contas demo, seed sem demoUsers nao cria usuarios nem disciplina',
    () {
      final db = AcessiliaDatabase.inMemory(seed: false);
      addTearDown(db.close);
      seedDatabase(db.db, demoUsers: false);
      expect(db.db.select('SELECT id FROM users'), isEmpty);
      expect(
        db.db.select("SELECT id FROM subjects WHERE code='ACESS101'"),
        isEmpty,
      );
    },
  );

  test('producao com demo preexistente e env desligada ganha vinculo', () {
    final db = AcessiliaDatabase.inMemory(seed: false);
    addTearDown(db.close);
    seedDatabase(db.db, demoUsers: false);
    for (final u in [
      [
        'Prof. Carlos Eduardo Mendonça',
        'carlos.professor@acessilia.ufg.br',
        'DOC-1020',
      ],
      [
        'Lucas Gabriel Silveira (Estudante)',
        'lucas.aluno@acessilia.ufg.br',
        'ALU-202601',
      ],
    ]) {
      db.db.execute(
        "INSERT INTO users (name,email,registration_number,password_hash,status) VALUES (?,?,?,'x','ACTIVE')",
        u,
      );
      final role = u[1].contains('professor') ? 'PROFESSOR' : 'ALUNO';
      db.db.execute(
        'INSERT INTO user_roles (user_id, role_id, is_primary) '
        'SELECT id, (SELECT id FROM roles WHERE code=?), 1 FROM users WHERE email=?',
        [role, u[1]],
      );
    }
    // Simula restart em producao: SDUI_SEED_DEMO_USERS ausente/false.
    seedDatabase(db.db, demoUsers: false);
    final linked = db.db.select('''
      SELECT s.code FROM subjects s
      JOIN classes c ON c.subject_id=s.id
      JOIN class_teachers ct ON ct.class_id=c.id
      JOIN users u ON u.id=ct.teacher_user_id
      WHERE u.email='carlos.professor@acessilia.ufg.br' ''');
    expect(linked.map((r) => r['code']), ['ACESS101']);
    // Idempotente
    seedDatabase(db.db, demoUsers: false);
    expect(
      db.db.select("SELECT id FROM subjects WHERE code='ACESS101'"),
      hasLength(1),
    );
    expect(db.db.select('SELECT class_id FROM class_teachers'), hasLength(1));
    expect(
      db.db.select('SELECT id FROM users'),
      hasLength(2),
      reason: 'nao cria contas novas',
    );
    expect(db.db.select('SELECT class_id FROM class_students'), hasLength(1));
  });

  test('professor demo inativo nao ganha vinculo', () {
    final db = AcessiliaDatabase.inMemory(seed: true);
    addTearDown(db.close);
    db.db.execute("DELETE FROM class_teachers");
    db.db.execute(
      "UPDATE users SET status='INACTIVE' WHERE email='carlos.professor@acessilia.ufg.br'",
    );
    seedDatabase(db.db, demoUsers: false);
    expect(db.db.select('SELECT class_id FROM class_teachers'), isEmpty);
  });

  test('ACESS101 real divergente nao e reutilizada', () {
    final db = AcessiliaDatabase.inMemory(seed: false);
    addTearDown(db.close);
    seedDatabase(db.db, demoUsers: true);
    db.db.execute('DELETE FROM class_teachers');
    db.db.execute('DELETE FROM class_students');
    db.db.execute('DELETE FROM classes');
    db.db.execute('DELETE FROM course_subjects');
    db.db.execute(
      "UPDATE subjects SET name='Disciplina Real' WHERE code='ACESS101'",
    );
    seedDatabase(db.db, demoUsers: false);
    expect(db.db.select('SELECT class_id FROM class_teachers'), isEmpty);
  });

  test('sem papel nao ganha vinculo nem matricula', () {
    final db = AcessiliaDatabase.inMemory(seed: true);
    addTearDown(db.close);
    db.db.execute('DELETE FROM class_teachers');
    db.db.execute('DELETE FROM class_students');
    db.db.execute(
      "DELETE FROM user_roles WHERE user_id IN (SELECT id FROM users WHERE email IN ('carlos.professor@acessilia.ufg.br','lucas.aluno@acessilia.ufg.br'))",
    );
    seedDatabase(db.db, demoUsers: false);
    expect(db.db.select('SELECT class_id FROM class_teachers'), isEmpty);
    expect(db.db.select('SELECT class_id FROM class_students'), isEmpty);
    // Professor com papel, aluno sem: vinculo volta, matricula nao.
    db.db.execute(
      'INSERT INTO user_roles (user_id, role_id, is_primary) '
      "SELECT id, (SELECT id FROM roles WHERE code='PROFESSOR'), 1 "
      "FROM users WHERE email='carlos.professor@acessilia.ufg.br'",
    );
    seedDatabase(db.db, demoUsers: false);
    expect(db.db.select('SELECT class_id FROM class_teachers'), hasLength(1));
    expect(db.db.select('SELECT class_id FROM class_students'), isEmpty);
  });

  test('CC-DEMO divergente e DEMO-A fechada abortam', () {
    final db = AcessiliaDatabase.inMemory(seed: true);
    addTearDown(db.close);
    db.db.execute('DELETE FROM class_teachers');
    db.db.execute("UPDATE courses SET name='Curso Real' WHERE code='CC-DEMO'");
    seedDatabase(db.db, demoUsers: false);
    expect(db.db.select('SELECT class_id FROM class_teachers'), isEmpty);
    db.db.execute(
      "UPDATE courses SET name='Ciência da Computação (demo)' WHERE code='CC-DEMO'",
    );
    db.db.execute("UPDATE classes SET status='CLOSED' WHERE code='DEMO-A'");
    seedDatabase(db.db, demoUsers: false);
    expect(db.db.select('SELECT class_id FROM class_teachers'), isEmpty);
  });
}
