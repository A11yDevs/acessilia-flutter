import 'dart:convert';

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/rate_limiter.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa 5 — matriz de autorização:
///
/// * permissão em toda mutação/leitura sensível (antes várias eram
///   só-login: DELETE de campi/departamentos/permissões, desmatricular
///   terceiro, apagar backup, perfis e preferências alheias,
///   monitoring, CSV global de materiais...);
/// * lista de materiais com o mesmo escopo do detalhe (REST e tela);
/// * permissões fantasma semeadas e delegáveis (usuarios.gerenciar,
///   materiais.alt_texts/feedbacks/bulk, certificate_*) e backup com
///   permissão própria (backups.gerenciar, só admin por padrão);
/// * teste parametrizado rota × papel como trava permanente: papel
///   fora da lista recebe 403 (anônimo 401), papel dentro nunca 403.
void main() {
  late AcessiliaDatabase database;
  late Handler handler;
  late MaterialRepository materials;

  const roles = [
    'ADMINISTRADOR',
    'GESTOR_ACESSIBILIDADE',
    'COORDENADOR',
    'PROFESSOR',
    'REVISOR',
    'MONITOR',
    'ALUNO',
    'SEM_PAPEL',
  ];
  final userIds = <String, int>{};
  final tokens = <String, String>{};

  // Materiais do cenário de escopo.
  late int mPublicadoTurmaA;
  late int mRascunhoTurmaA;
  late int mPublicadoTurmaB;
  late int mDoProfessorSemTurma;

  Future<Response> call(
    String method,
    String path, {
    String? role,
    Object? body,
  }) async {
    return handler(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        headers: {
          'content-type': 'application/json',
          if (role != null) 'authorization': 'Bearer ${tokens[role]}',
        },
        body: body == null ? null : jsonEncode(body),
      ),
    );
  }

  setUpAll(() async {
    database = AcessiliaDatabase.inMemory();
    materials = MaterialRepository(database.db);
    final db = database.db;
    final hash = db
        .select(
          "SELECT password_hash FROM users WHERE email = 'admin@acessilia.ufg.br'",
        )
        .first['password_hash'];
    for (final role in roles) {
      db.execute(
        "INSERT INTO users (name, email, password_hash, status) "
        "VALUES (?, ?, ?, 'ACTIVE')",
        ['Usuário $role', '${role.toLowerCase()}@matriz.test', hash],
      );
      final id = db.lastInsertRowId;
      userIds[role] = id;
      if (role != 'SEM_PAPEL') {
        db.execute(
          'INSERT INTO user_roles (user_id, role_id, is_primary) '
          'SELECT ?, id, 1 FROM roles WHERE code = ?',
          [id, role],
        );
      }
    }

    // Turma A = DEMO-A do seed; turma B nova, sem vínculo com os
    // usuários da matriz (professor/aluno/monitor).
    final classA =
        db.select("SELECT id FROM classes WHERE code = 'DEMO-A'").first['id']
            as int;
    final subjectId =
        db.select("SELECT id FROM subjects WHERE code = 'ACESS101'").first['id']
            as int;
    final courseId =
        db.select("SELECT id FROM courses WHERE code = 'CC-DEMO'").first['id']
            as int;
    db.execute(
      "INSERT INTO classes (course_id, subject_id, academic_period_id, code, status) "
      "VALUES (?, ?, 1, 'MATRIZ-B', 'ACTIVE')",
      [courseId, subjectId],
    );
    final classB = db.lastInsertRowId;

    db.execute(
      "INSERT OR IGNORE INTO class_teachers (class_id, teacher_user_id, role_in_class) "
      "VALUES (?, ?, 'TITULAR')",
      [classA, userIds['PROFESSOR']],
    );
    db.execute(
      "INSERT OR IGNORE INTO class_students (class_id, student_user_id, status) "
      "VALUES (?, ?, 'MATRICULADO')",
      [classA, userIds['ALUNO']],
    );
    db.execute(
      "INSERT INTO class_monitors (class_id, monitor_user_id, assigned_by_user_id, status) "
      "VALUES (?, ?, ?, 'ACTIVE')",
      [classA, userIds['MONITOR'], userIds['ADMINISTRADOR']],
    );

    int material(String title, int teacher, int? classId, String status) {
      final m = materials.create(
        subjectId: subjectId,
        teacherUserId: teacher,
        title: title,
        category: 'APOSTILA',
        classId: classId,
      );
      materials.update(m.id, currentStatus: status);
      return m.id;
    }

    // Professor também leciona outra turma da disciplina: o
    // backfill de material legado sem turma fica ambíguo e não
    // vincula mDoProfessorSemTurma à turma A.
    db.execute(
      "INSERT INTO classes (course_id, subject_id, academic_period_id, code, status) "
      "VALUES (?, ?, 1, 'MATRIZ-C', 'ACTIVE')",
      [courseId, subjectId],
    );
    db.execute(
      "INSERT INTO class_teachers (class_id, teacher_user_id, role_in_class) "
      "VALUES (?, ?, 'TITULAR')",
      [db.lastInsertRowId, userIds['PROFESSOR']],
    );

    mPublicadoTurmaA = material(
      'Publicado turma A',
      userIds['PROFESSOR']!,
      classA,
      'PUBLICADO',
    );
    mRascunhoTurmaA = material(
      'Rascunho turma A',
      userIds['PROFESSOR']!,
      classA,
      'ENVIADO',
    );
    mPublicadoTurmaB = material(
      'Publicado turma B',
      userIds['ADMINISTRADOR']!,
      classB,
      'PUBLICADO',
    );
    mDoProfessorSemTurma = material(
      'Do professor sem turma',
      userIds['PROFESSOR']!,
      null,
      'ENVIADO',
    );
    materials.createVersion(
      materialId: mPublicadoTurmaA,
      storageKey: 'segredo/chave-interna.pdf',
      storagePath: '/srv/interno/caminho-secreto.pdf',
      originalFilename: 'original.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: 10,
      sha256Hash: 'abc',
      versionType: 'ORIGINAL',
      uploadedByUserId: userIds['PROFESSOR']!,
    );

    final sessions = SessionManager(db);
    handler = buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
        webhookToken: '',
      ).call,
      users: UserRepository(db),
      sessions: sessions,
      // A matriz faz centenas de chamadas do mesmo IP.
      rateLimiter: RateLimiter(limit: 100000),
    );
    for (final role in roles) {
      final response = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/auth/login'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'email': '${role.toLowerCase()}@matriz.test',
            'password': 'Temp@123456',
          }),
        ),
      );
      expect(response.statusCode, 200, reason: 'login $role');
      tokens[role] =
          (jsonDecode(await response.readAsString()) as Map)['token'] as String;
    }
  });

  tearDownAll(() => database.close());

  group('seed: permissões fantasma e backups', () {
    Set<String> grants(String role) => database.db
        .select(
          'SELECT p.code FROM permissions p '
          'JOIN role_permissions rp ON rp.permission_id = p.id '
          'JOIN roles r ON r.id = rp.role_id WHERE r.code = ?',
          [role],
        )
        .map((r) => r['code'] as String)
        .toSet();

    test('fantasma existem e admin recebe todas', () {
      final all = database.db
          .select('SELECT code FROM permissions')
          .map((r) => r['code'] as String)
          .toSet();
      const ghost = {
        'usuarios.gerenciar',
        'materiais.alt_texts',
        'materiais.feedbacks',
        'materiais.bulk',
        'certificate_access',
        'certificate_manage',
        'backups.gerenciar',
      };
      expect(all, containsAll(ghost));
      expect(grants('ADMINISTRADOR'), containsAll(all));
    });

    test('delegação só para quem é do trabalho; backup só admin', () {
      expect(
        grants('GESTOR_ACESSIBILIDADE'),
        containsAll([
          'materiais.alt_texts',
          'materiais.feedbacks',
          'materiais.bulk',
          'certificate_access',
          'certificate_manage',
        ]),
      );
      expect(
        grants('REVISOR'),
        containsAll([
          'materiais.alt_texts',
          'certificate_access',
          'certificate_manage',
        ]),
      );
      for (final role in roles.where((r) => r != 'ADMINISTRADOR')) {
        expect(
          grants(role),
          isNot(contains('backups.gerenciar')),
          reason: role,
        );
        expect(
          grants(role),
          isNot(contains('usuarios.gerenciar')),
          reason: role,
        );
      }
      expect(grants('ALUNO'), isNot(contains('materiais.bulk')));
      expect(grants('PROFESSOR'), isNot(contains('certificate_manage')));
    });
  });

  group('matriz rota × papel', () {
    // (método, caminho, corpo, papéis permitidos)
    final matrix = <(String, String, Object?, Set<String>)>[
      (
        'GET',
        '/api/v1/admin/materiais.csv',
        null,
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE'},
      ),
      (
        'GET',
        '/api/v1/reports/materiais.csv',
        null,
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE'},
      ),
      ('GET', '/api/v1/admin/backups', null, {'ADMINISTRADOR'}),
      ('GET', '/api/v1/monitoring/backups', null, {'ADMINISTRADOR'}),
      ('GET', '/api/v1/monitoring/backups/stats', null, {'ADMINISTRADOR'}),
      ('DELETE', '/api/v1/monitoring/backups/999999', null, {'ADMINISTRADOR'}),
      (
        'GET',
        '/api/v1/monitoring/database/size',
        null,
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE'},
      ),
      (
        'GET',
        '/api/v1/monitoring/jobs/stats',
        null,
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'REVISOR'},
      ),
      ('DELETE', '/api/v1/admin/campuses/999999', null, {'ADMINISTRADOR'}),
      ('DELETE', '/api/v1/admin/departments/999999', null, {'ADMINISTRADOR'}),
      ('DELETE', '/api/v1/admin/permissions/999999', null, {'ADMINISTRADOR'}),
      ('DELETE', '/api/v1/admin/users/999999', null, {'ADMINISTRADOR'}),
      ('GET', '/api/v1/admin/roles', null, {'ADMINISTRADOR'}),
      (
        'DELETE',
        '/api/v1/academic/classes/1/teachers/999999',
        null,
        {'ADMINISTRADOR', 'COORDENADOR'},
      ),
      (
        'GET',
        '/api/v1/academic/teacher-profiles',
        null,
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'COORDENADOR'},
      ),
      (
        'GET',
        '/api/v1/academic/student-profiles',
        null,
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'COORDENADOR'},
      ),
      (
        'GET',
        '/api/v1/certificates',
        null,
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'REVISOR'},
      ),
      (
        'GET',
        '/api/v1/certificates/stats',
        null,
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'REVISOR'},
      ),
      (
        'POST',
        '/api/v1/certificates/generate',
        <String, Object?>{},
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'REVISOR'},
      ),
      (
        'POST',
        '/api/v1/materials/bulk',
        <String, Object?>{},
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE'},
      ),
      (
        'POST',
        '/api/v1/materials/feedbacks/1/status',
        <String, Object?>{},
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE'},
      ),
      (
        'POST',
        '/api/v1/materials/1/alt-texts/1',
        <String, Object?>{},
        {'ADMINISTRADOR', 'GESTOR_ACESSIBILIDADE', 'REVISOR'},
      ),
      // Leituras acadêmicas: todo papel semeado tem a permissão de
      // leitura; SEM_PAPEL e anônimo ficam fora.
      (
        'GET',
        '/api/v1/academic/institutions',
        null,
        roles.toSet()..remove('SEM_PAPEL'),
      ),
      (
        'GET',
        '/api/v1/academic/departments',
        null,
        roles.toSet()..remove('SEM_PAPEL'),
      ),
      (
        'GET',
        '/api/v1/academic/periods',
        null,
        roles.toSet()..remove('SEM_PAPEL'),
      ),
      (
        'GET',
        '/api/v1/academic/course-subjects',
        null,
        roles.toSet()..remove('SEM_PAPEL'),
      ),
    ];

    for (final (method, path, body, allowed) in matrix) {
      test('$method $path', () async {
        final anon = await call(method, path, body: body);
        expect(anon.statusCode, isIn([401, 403]), reason: 'anônimo');
        await anon.readAsString();
        for (final role in roles) {
          final response = await call(method, path, role: role, body: body);
          await response.readAsString();
          if (allowed.contains(role)) {
            expect(
              response.statusCode,
              isNot(403),
              reason: '$role deveria passar do gate',
            );
            expect(response.statusCode, isNot(401), reason: role);
          } else {
            expect(
              response.statusCode,
              403,
              reason: '$role deveria ser barrado',
            );
          }
        }
      });
    }

    test(
      'detalhe da turma expõe e-mails: só usuarios.visualizar/vínculo',
      () async {
        final classA = database.db
            .select("SELECT id FROM classes WHERE code = 'DEMO-A'")
            .first['id'];
        // Professor e monitor estão vinculados à turma A; aluno não.
        const allowed = {
          'ADMINISTRADOR',
          'GESTOR_ACESSIBILIDADE',
          'COORDENADOR',
          'PROFESSOR',
          'MONITOR',
        };
        for (final role in roles) {
          final response = await call(
            'GET',
            '/api/v1/academic/classes/$classA',
            role: role,
          );
          await response.readAsString();
          expect(
            response.statusCode,
            allowed.contains(role) ? 200 : 403,
            reason: role,
          );
        }
      },
    );

    test('preferências de acessibilidade alheias', () async {
      final alunoId = userIds['ALUNO'];
      const readers = {
        'ADMINISTRADOR',
        'GESTOR_ACESSIBILIDADE',
        'REVISOR',
        'ALUNO', // as próprias
      };
      for (final role in roles) {
        final response = await call(
          'GET',
          '/api/v1/academic/accessibility-preferences/$alunoId',
          role: role,
        );
        await response.readAsString();
        expect(
          response.statusCode,
          readers.contains(role) ? 200 : 403,
          reason: 'GET $role',
        );
      }
      const writers = {'ADMINISTRADOR', 'ALUNO'};
      for (final role in roles) {
        final response = await call(
          'POST',
          '/api/v1/academic/accessibility-preferences/$alunoId',
          role: role,
          body: {'preferredFormat': 'html'},
        );
        await response.readAsString();
        expect(
          response.statusCode,
          writers.contains(role) ? 200 : 403,
          reason: 'POST $role',
        );
      }
      // O ALUNO tem preferencias_acessibilidade.editar para as
      // PRÓPRIAS: isso não autoriza gravar nas de terceiro (IDOR).
      // Espelha o GET, em que visualizar também é só das próprias.
      final terceiroId = userIds['MONITOR'];
      final leituraAlheia = await call(
        'GET',
        '/api/v1/academic/accessibility-preferences/$terceiroId',
        role: 'ALUNO',
      );
      await leituraAlheia.readAsString();
      expect(leituraAlheia.statusCode, 403, reason: 'GET aluno→terceiro');
      final escritaAlheia = await call(
        'POST',
        '/api/v1/academic/accessibility-preferences/$terceiroId',
        role: 'ALUNO',
        body: {'preferredFormat': 'braille'},
      );
      await escritaAlheia.readAsString();
      expect(escritaAlheia.statusCode, 403, reason: 'POST aluno→terceiro');
      final persistiu = database.db.select(
        'SELECT preferred_format FROM student_accessibility_preferences '
        'WHERE user_id = ?',
        [terceiroId],
      );
      expect(persistiu, isEmpty, reason: 'POST alheio não pode persistir');
    });

    test('desmatricular terceiro exige gerência; a si mesmo pode', () async {
      final classA = database.db
          .select("SELECT id FROM classes WHERE code = 'DEMO-A'")
          .first['id'];
      for (final role in ['PROFESSOR', 'REVISOR', 'MONITOR', 'ALUNO']) {
        // ALUNO tentando desmatricular o MONITOR (terceiro).
        final response = await call(
          'DELETE',
          '/api/v1/academic/enroll',
          role: role,
          body: {'classId': classA, 'studentUserId': userIds['COORDENADOR']},
        );
        await response.readAsString();
        expect(response.statusCode, 403, reason: role);
      }
      final self = await call(
        'DELETE',
        '/api/v1/academic/enroll',
        role: 'SEM_PAPEL',
        body: {'classId': classA, 'studentUserId': userIds['SEM_PAPEL']},
      );
      await self.readAsString();
      expect(self.statusCode, 200, reason: 'desmatrícula própria');
    });
  });

  group('escopo da lista de materiais = escopo do detalhe', () {
    final expected = <String, Set<int>>{};

    setUpAll(() {
      final all = {
        mPublicadoTurmaA,
        mRascunhoTurmaA,
        mPublicadoTurmaB,
        mDoProfessorSemTurma,
      };
      expected.addAll({
        'ADMINISTRADOR': all,
        'GESTOR_ACESSIBILIDADE': all,
        'REVISOR': all,
        'COORDENADOR': all,
        'PROFESSOR': {mPublicadoTurmaA, mRascunhoTurmaA, mDoProfessorSemTurma},
        'MONITOR': {mPublicadoTurmaA, mRascunhoTurmaA},
        'ALUNO': {mPublicadoTurmaA},
      });
    });

    test('GET /materials por papel', () async {
      for (final entry in expected.entries) {
        final response = await call(
          'GET',
          '/api/v1/materials',
          role: entry.key,
        );
        expect(response.statusCode, 200, reason: entry.key);
        final body = jsonDecode(await response.readAsString()) as Map;
        final ids = (body['materials'] as List)
            .map((m) => (m as Map)['id'] as int)
            .toSet()
            .intersection({
              mPublicadoTurmaA,
              mRascunhoTurmaA,
              mPublicadoTurmaB,
              mDoProfessorSemTurma,
            });
        expect(ids, entry.value, reason: entry.key);
      }
      final semPapel = await call(
        'GET',
        '/api/v1/materials',
        role: 'SEM_PAPEL',
      );
      await semPapel.readAsString();
      expect(semPapel.statusCode, 403);
      final anon = await call('GET', '/api/v1/materials');
      await anon.readAsString();
      expect(anon.statusCode, 401);
    });

    test('detalhe segue a mesma matriz', () async {
      for (final entry in expected.entries) {
        for (final id in [
          mPublicadoTurmaA,
          mRascunhoTurmaA,
          mPublicadoTurmaB,
          mDoProfessorSemTurma,
        ]) {
          final response = await call(
            'GET',
            '/api/v1/materials/$id',
            role: entry.key,
          );
          await response.readAsString();
          expect(
            response.statusCode,
            entry.value.contains(id) ? 200 : 403,
            reason: '${entry.key} material $id',
          );
        }
      }
    });

    test('tela materials não vaza título fora do escopo', () async {
      final response = await call(
        'GET',
        '/api/v1/screens/materials',
        role: 'ALUNO',
      );
      final body = await response.readAsString();
      expect(body, contains('Publicado turma A'));
      expect(body, isNot(contains('Publicado turma B')));
      expect(body, isNot(contains('Rascunho turma A')));
    });

    test('versions não expõe caminho interno', () async {
      final response = await call(
        'GET',
        '/api/v1/materials/$mPublicadoTurmaA/versions',
        role: 'ALUNO',
      );
      expect(response.statusCode, 200);
      final body = await response.readAsString();
      expect(body, isNot(contains('storagePath')));
      expect(body, isNot(contains('caminho-secreto')));
      expect(body, isNot(contains('chave-interna')));
    });

    test('solicitar material fora do escopo é 403', () async {
      final fora = await call(
        'POST',
        '/api/v1/solicitacoes',
        role: 'ALUNO',
        body: {'materialId': mPublicadoTurmaB},
      );
      await fora.readAsString();
      expect(fora.statusCode, 403);
      final dentro = await call(
        'POST',
        '/api/v1/solicitacoes',
        role: 'ALUNO',
        body: {'materialId': mPublicadoTurmaA},
      );
      await dentro.readAsString();
      expect(dentro.statusCode, 201);
      // Rascunho da própria turma também: solicitar é o caminho
      // para o material ainda não acessível.
      final rascunho = await call(
        'POST',
        '/api/v1/solicitacoes',
        role: 'ALUNO',
        body: {'materialId': mRascunhoTurmaA},
      );
      await rascunho.readAsString();
      expect(rascunho.statusCode, 201);
    });
  });

  group('notificação alheia', () {
    test('marcar lida só a própria (404 sem confirmar existência)', () async {
      database.db.execute(
        'INSERT INTO notifications (user_id, title, message, '
        "target_resource, target_resource_id, is_read) "
        "VALUES (?, 'Oi', 'Mensagem', 'material', 1, 0)",
        [userIds['ALUNO']],
      );
      final notificationId = database.db.lastInsertRowId;
      final alheia = await call(
        'POST',
        '/api/v1/notificacoes/$notificationId/ler',
        role: 'PROFESSOR',
      );
      await alheia.readAsString();
      expect(alheia.statusCode, 404);
      final aindaNaoLida = database.db.select(
        'SELECT is_read FROM notifications WHERE id = ?',
        [notificationId],
      ).first['is_read'];
      expect(aindaNaoLida, 0);
      final propria = await call(
        'POST',
        '/api/v1/notificacoes/$notificationId/ler',
        role: 'ALUNO',
      );
      await propria.readAsString();
      expect(propria.statusCode, 200);
    });
  });
}
