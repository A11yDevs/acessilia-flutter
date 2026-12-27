import 'package:sqlite3/sqlite3.dart';

import '../auth/password.dart';

/// Idempotent seed ported from `acessilia-ufg/database/seed.js`.
///
/// Creates the institutional skeleton, roles, granular permissions and
/// role bindings. The four development accounts (known demo password,
/// hashed with Argon2id) are only created when [demoUsers] is true —
/// tests and throwaway in-memory databases; a file database
/// (production) never gets them unless explicitly opted in. Existing
/// deployments that already seeded them must rotate/disable those
/// accounts; removing the seed does not delete existing rows.
void seedDatabase(
  Database db, {
  PasswordHasher hasher = PasswordHasher.defaultHasher,
  bool demoUsers = false,
}) {
  _seedInstitutionalStructure(db);
  final roleIds = _seedRoles(db);
  final permissionIds = _seedPermissions(db);
  _linkRolePermissions(db, roleIds, permissionIds);
  if (demoUsers) {
    _seedDemoUsers(db, roleIds, hasher);
  }
  // Repair existing deployments: demo accounts may already exist while
  // SDUI_SEED_DEMO_USERS is off (production). Never creates accounts;
  // only links an already-existing ACTIVE demo professor (with role).
  // Kill switch: deactivate that account or SDUI_SEED=false;
  // while it stays ACTIVE, removing the demo link is undone on restart.
  _seedDemoAcademic(db);
}

class _RoleSeed {
  const _RoleSeed(this.code, this.name, this.description);

  final String code;
  final String name;
  final String description;
}

const List<_RoleSeed> _roles = [
  _RoleSeed('ADMINISTRADOR', 'Administrador do Sistema',
      'Gestão total do painel e parâmetros globais'),
  _RoleSeed('GESTOR_ACESSIBILIDADE', 'Gestor de Acessibilidade',
      'Supervisão de materiais, fluxos de revisão e estatísticas'),
  _RoleSeed('COORDENADOR', 'Coordenador de Curso',
      'Gestão de matrizes curriculares, turmas e professores'),
  _RoleSeed('PROFESSOR', 'Professor',
      'Envio de materiais e gestão das suas turmas e disciplinas'),
  _RoleSeed('REVISOR', 'Revisor de Acessibilidade',
      'Revisão humana, correções técnicas e aprovação de materiais'),
  _RoleSeed('MONITOR', 'Monitor Acadêmico',
      'Apoio a turmas e envio assistido de materiais'),
  _RoleSeed('ALUNO', 'Estudante',
      'Acesso a materiais acessíveis da sua turma e solicitações de acessibilidade'),
];

class _PermissionSeed {
  const _PermissionSeed(this.code, this.name, this.module);

  final String code;
  final String name;
  final String module;
}

const List<_PermissionSeed> _permissions = [
  _PermissionSeed('instituicoes.gerenciar', 'Gerenciar Instituições', 'institucional'),
  _PermissionSeed('campuses.gerenciar', 'Gerenciar Campi', 'institucional'),
  _PermissionSeed('departamentos.gerenciar', 'Gerenciar Departamentos', 'institucional'),
  _PermissionSeed('cursos.visualizar', 'Visualizar Cursos', 'academico'),
  _PermissionSeed('cursos.gerenciar', 'Gerenciar Cursos', 'academico'),
  _PermissionSeed('disciplinas.visualizar', 'Visualizar Disciplinas', 'academico'),
  _PermissionSeed('disciplinas.gerenciar', 'Gerenciar Disciplinas', 'academico'),
  _PermissionSeed('turmas.visualizar', 'Visualizar Turmas', 'academico'),
  _PermissionSeed('turmas.gerenciar', 'Gerenciar Turmas', 'academico'),
  _PermissionSeed('usuarios.visualizar', 'Visualizar Usuários', 'usuarios'),
  _PermissionSeed('usuarios.criar', 'Criar Usuários', 'usuarios'),
  _PermissionSeed('usuarios.editar', 'Editar Usuários', 'usuarios'),
  _PermissionSeed('usuarios.desativar', 'Desativar Usuários', 'usuarios'),
  // Antes "fantasma": exigidas nas rotas/telas mas nunca semeadas, o
  // que as tornava admin-only sem delegação possível. Semeadas aqui,
  // o ADMINISTRADOR recebe todas (link abaixo) e os papéis recebem
  // só o que é do seu trabalho (ver _rolePermissionCodes).
  _PermissionSeed('usuarios.gerenciar', 'Gerenciar Funções e Permissões', 'usuarios'),
  _PermissionSeed('preferencias_acessibilidade.visualizar',
      'Visualizar Preferências de Acessibilidade', 'acessibilidade'),
  _PermissionSeed('preferencias_acessibilidade.editar',
      'Editar Preferências de Acessibilidade', 'acessibilidade'),
  _PermissionSeed('materiais.visualizar', 'Visualizar Materiais', 'materiais'),
  _PermissionSeed('materiais.baixar', 'Baixar Materiais', 'materiais'),
  _PermissionSeed('materiais.enviar', 'Enviar Novos Materiais', 'materiais'),
  _PermissionSeed('materiais.editar', 'Editar Materiais', 'materiais'),
  _PermissionSeed('materiais.excluir', 'Excluir Materiais', 'materiais'),
  _PermissionSeed('materiais.alt_texts', 'Revisar Textos Alternativos', 'materiais'),
  _PermissionSeed('materiais.feedbacks', 'Gerenciar Feedbacks de Materiais', 'materiais'),
  _PermissionSeed('materiais.bulk', 'Ações em Lote em Materiais', 'materiais'),
  _PermissionSeed('processing_jobs.gerenciar', 'Gerenciar Jobs de Processamento', 'jobs'),
  _PermissionSeed('revisoes.visualizar', 'Visualizar Revisões', 'revisoes'),
  _PermissionSeed('revisoes.avaliar', 'Avaliar e Revisar Materiais', 'revisoes'),
  _PermissionSeed('revisoes.aprovar', 'Aprovar ou Reprovar Materiais', 'revisoes'),
  _PermissionSeed('solicitacoes.visualizar', 'Visualizar Solicitações de Acessibilidade', 'solicitacoes'),
  _PermissionSeed('solicitacoes.criar', 'Criar Solicitação de Acessibilidade', 'solicitacoes'),
  _PermissionSeed('solicitacoes.gerenciar', 'Gerenciar Solicitações de Acessibilidade', 'solicitacoes'),
  _PermissionSeed('auditoria.visualizar', 'Visualizar Logs de Auditoria', 'auditoria'),
  _PermissionSeed('configuracoes.gerenciar', 'Gerenciar Configurações do Sistema', 'configuracoes'),
  // Backup é o banco inteiro (hashes e sessões): permissão própria,
  // só do ADMINISTRADOR por padrão — quem lê auditoria não baixa o
  // banco. Delegável pela tela de permissões se a operação decidir.
  _PermissionSeed('backups.gerenciar', 'Gerenciar e Baixar Backups', 'sistema'),
  _PermissionSeed('certificate_access', 'Visualizar Certificados', 'certificados'),
  _PermissionSeed('certificate_manage', 'Emitir e Revogar Certificados', 'certificados'),
];

const Map<String, List<String>> _rolePermissionCodes = {
  'ADMINISTRADOR': [], // receives every permission below
  'GESTOR_ACESSIBILIDADE': [
    'cursos.visualizar',
    'disciplinas.visualizar',
    'turmas.visualizar',
    'usuarios.visualizar',
    'preferencias_acessibilidade.visualizar',
    'materiais.visualizar',
    'materiais.baixar',
    'materiais.enviar',
    'materiais.editar',
    'processing_jobs.gerenciar',
    'revisoes.visualizar',
    'revisoes.avaliar',
    'revisoes.aprovar',
    'solicitacoes.visualizar',
    'solicitacoes.criar',
    'solicitacoes.gerenciar',
    'auditoria.visualizar',
    'materiais.alt_texts',
    'materiais.feedbacks',
    'materiais.bulk',
    'certificate_access',
    'certificate_manage',
  ],
  'PROFESSOR': [
    'cursos.visualizar',
    'disciplinas.visualizar',
    'turmas.visualizar',
    'materiais.visualizar',
    'materiais.baixar',
    'materiais.enviar',
    'materiais.editar',
    'revisoes.visualizar',
    'solicitacoes.visualizar',
    'solicitacoes.gerenciar',
  ],
  'COORDENADOR': [
    'cursos.visualizar',
    'cursos.gerenciar',
    'disciplinas.visualizar',
    'disciplinas.gerenciar',
    'turmas.visualizar',
    'turmas.gerenciar',
    'usuarios.visualizar',
    'materiais.visualizar',
    'materiais.baixar',
  ],
  'REVISOR': [
    'cursos.visualizar',
    'disciplinas.visualizar',
    'turmas.visualizar',
    'preferencias_acessibilidade.visualizar',
    'materiais.visualizar',
    'materiais.baixar',
    'processing_jobs.gerenciar',
    'revisoes.visualizar',
    'revisoes.avaliar',
    'revisoes.aprovar',
    'solicitacoes.visualizar',
    'solicitacoes.gerenciar',
    'materiais.alt_texts',
    'certificate_access',
    'certificate_manage',
  ],
  'MONITOR': [
    'cursos.visualizar',
    'disciplinas.visualizar',
    'turmas.visualizar',
    'materiais.visualizar',
    'materiais.baixar',
  ],
  'ALUNO': [
    'cursos.visualizar',
    'disciplinas.visualizar',
    'turmas.visualizar',
    'preferencias_acessibilidade.visualizar',
    'preferencias_acessibilidade.editar',
    'materiais.visualizar',
    'materiais.baixar',
    'solicitacoes.visualizar',
    'solicitacoes.criar',
  ],
};

class _UserSeed {
  const _UserSeed(this.name, this.email, this.registration);

  final String name;
  final String email;
  final String registration;
}

const List<_UserSeed> _demoUsers = [
  _UserSeed('Administrador Central', 'admin@acessilia.ufg.br', 'ADM-001'),
  _UserSeed('Prof. Carlos Eduardo Mendonça', 'carlos.professor@acessilia.ufg.br', 'DOC-1020'),
  _UserSeed('Ana Beatriz Souza (Revisora)', 'ana.revisora@acessilia.ufg.br', 'REV-3040'),
  _UserSeed('Lucas Gabriel Silveira (Estudante)', 'lucas.aluno@acessilia.ufg.br', 'ALU-202601'),
];

const List<String> _demoRoles = [
  'ADMINISTRADOR',
  'PROFESSOR',
  'REVISOR',
  'ALUNO',
];

const String demoPassword = 'Temp@123456';

void _seedInstitutionalStructure(Database db) {
  db.execute('''
    INSERT OR IGNORE INTO institutions (id, code, name, trade_name, cnpj, status)
    VALUES (1, 'UFG', 'Universidade Federal de Goiás', 'UFG', '01.567.601/0001-43', 'ACTIVE');
  ''');
  db.execute('''
    INSERT OR IGNORE INTO campuses (id, institution_id, code, name, city, state, status)
    VALUES (1, 1, 'SAMAMBAIA', 'Campus Samambaia', 'Goiânia', 'GO', 'ACTIVE');
  ''');
  db.execute('''
    INSERT OR IGNORE INTO departments (id, campus_id, code, name, status)
    VALUES (1, 1, 'INF', 'Instituto de Informática', 'ACTIVE');
  ''');
  db.execute('''
    INSERT OR IGNORE INTO academic_periods
      (id, institution_id, code, start_date, end_date, is_active)
    VALUES (1, 1, '2026.1', '2026-02-01', '2026-06-30', 1);
  ''');
}

Map<String, int> _seedRoles(Database db) {
  for (final role in _roles) {
    db.execute(
      'INSERT OR IGNORE INTO roles (code, name, description, is_system) '
      'VALUES (?, ?, ?, 1)',
      [role.code, role.name, role.description],
    );
  }
  return {
    for (final row in db.select('SELECT id, code FROM roles'))
      row['code'] as String: row['id'] as int,
  };
}

Map<String, int> _seedPermissions(Database db) {
  for (final permission in _permissions) {
    db.execute(
      'INSERT OR IGNORE INTO permissions (code, name, module) VALUES (?, ?, ?)',
      [permission.code, permission.name, permission.module],
    );
  }
  return {
    for (final row in db.select('SELECT id, code FROM permissions'))
      row['code'] as String: row['id'] as int,
  };
}

void _linkRolePermissions(
  Database db,
  Map<String, int> roleIds,
  Map<String, int> permissionIds,
) {
  void link(String roleCode, Iterable<String> codes) {
    final roleId = roleIds[roleCode];
    if (roleId == null) {
      return;
    }
    for (final code in codes) {
      final permissionId = permissionIds[code];
      if (permissionId == null) {
        continue;
      }
      db.execute(
        'INSERT OR IGNORE INTO role_permissions (role_id, permission_id) '
        'VALUES (?, ?)',
        [roleId, permissionId],
      );
    }
  }

  link('ADMINISTRADOR', permissionIds.keys);
  _rolePermissionCodes.forEach(link);
}

String? _cachedDemoHash;

void _seedDemoUsers(
  Database db,
  Map<String, int> roleIds,
  PasswordHasher hasher,
) {
  final existing = db.select(
    'SELECT COUNT(*) AS total FROM users WHERE email IN (?, ?, ?, ?)',
    _demoUsers.map((user) => user.email).toList(),
  ).first['total'] as int;
  if (existing == _demoUsers.length) {
    return;
  }

  final hash = _cachedDemoHash ??= hasher.hash(demoPassword);

  for (var i = 0; i < _demoUsers.length; i++) {
    final user = _demoUsers[i];
    db.execute(
      'INSERT OR IGNORE INTO users (name, email, registration_number, '
      'password_hash, status) VALUES (?, ?, ?, ?, \'ACTIVE\')',
      [user.name, user.email, user.registration, hash],
    );
    final row = db.select('SELECT id FROM users WHERE email = ?', [user.email]);
    if (row.isEmpty) {
      continue;
    }
    final roleId = roleIds[_demoRoles[i]];
    if (roleId == null) {
      continue;
    }
    db.execute(
      'INSERT OR IGNORE INTO user_roles (user_id, role_id, is_primary) '
      'VALUES (?, ?, 1)',
      [row.first['id'], roleId],
    );
  }
}

/// Demo academic link so the demo Professor can actually upload:
/// course + subject + class, professor as teacher, demo student enrolled.
/// Idempotent; runs even without demo-user seeding, but only when the
/// ACTIVE demo professor (with PROFESSOR role) already exists. Rows are resolved by
/// their demo codes (institutional ids 1 are fixed by the skeleton seed)
/// so a populated database neither
/// grants the demo users scope over real classes nor crashes on FK.
void _seedDemoAcademic(Database db) {
  int? userId(String email, String role) {
    final rows = db.select(
        'SELECT u.id FROM users u JOIN user_roles ur ON ur.user_id = u.id '
        'JOIN roles r ON r.id = ur.role_id '
        "WHERE u.email = ? AND u.status = 'ACTIVE' AND r.code = ?",
        [email, role]);
    return rows.isEmpty ? null : rows.first['id'] as int;
  }

  int ensure(String selectSql, List<Object?> selectArgs, String insertSql,
      List<Object?> insertArgs) {
    final rows = db.select(selectSql, selectArgs);
    if (rows.isNotEmpty) return rows.first['id'] as int;
    db.execute(insertSql, insertArgs);
    return db.lastInsertRowId;
  }

  final professorId = userId('carlos.professor@acessilia.ufg.br', 'PROFESSOR');
  final studentId = userId('lucas.aluno@acessilia.ufg.br', 'ALUNO');
  if (professorId == null) return;

  bool divergent(String sql) => db.select(sql).isNotEmpty;
  if (divergent("SELECT id FROM subjects WHERE code = 'ACESS101' AND "
          "(department_id != 1 OR status != 'ACTIVE' OR "
          "name != 'Acessibilidade Digital' OR description IS NULL OR description != 'Disciplina de demonstração' OR workload_hours != 64)") ||
      divergent("SELECT id FROM courses WHERE code = 'CC-DEMO' AND "
          "(department_id != 1 OR status != 'ACTIVE' OR "
          "name != 'Ciência da Computação (demo)')")) {
    return;
  }
  if (divergent("SELECT c.id FROM classes c JOIN courses co ON co.id=c.course_id "
      "JOIN subjects su ON su.id=c.subject_id WHERE co.code='CC-DEMO' AND "
      "su.code='ACESS101' AND c.academic_period_id=1 AND c.code='DEMO-A' "
      "AND c.status != 'ACTIVE'")) {
    return;
  }
  final courseId = ensure(
    "SELECT id FROM courses WHERE department_id = 1 AND code = 'CC-DEMO'",
    const [],
    "INSERT INTO courses (department_id, code, name, modality, duration_semesters, status) "
        "VALUES (1, 'CC-DEMO', 'Ciência da Computação (demo)', 'PRESENCIAL', 8, 'ACTIVE')",
    const [],
  );
  final subjectId = ensure(
    "SELECT id FROM subjects WHERE code = 'ACESS101'",
    const [],
    "INSERT INTO subjects (department_id, code, name, description, workload_hours, status) "
        "VALUES (1, 'ACESS101', 'Acessibilidade Digital', 'Disciplina de demonstração', 64, 'ACTIVE')",
    const [],
  );
  db.execute(
    'INSERT OR IGNORE INTO course_subjects (course_id, subject_id, recommended_semester, is_mandatory) VALUES (?, ?, 1, 1)',
    [courseId, subjectId],
  );
  final classId = ensure(
    "SELECT id FROM classes WHERE course_id = ? AND subject_id = ? AND academic_period_id = 1 AND code = 'DEMO-A'",
    [courseId, subjectId],
    "INSERT INTO classes (course_id, subject_id, academic_period_id, code, status) "
        "VALUES (?, ?, 1, 'DEMO-A', 'ACTIVE')",
    [courseId, subjectId],
  );
  db.execute(
    "INSERT OR IGNORE INTO class_teachers (class_id, teacher_user_id, role_in_class) VALUES (?, ?, 'TITULAR')",
    [classId, professorId],
  );
  if (studentId != null) {
    db.execute(
      "INSERT OR IGNORE INTO class_students (class_id, student_user_id, status) VALUES (?, ?, 'MATRICULADO')",
      [classId, studentId],
    );
  }
}
