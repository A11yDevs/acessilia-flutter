import 'dart:convert';

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Etapa 2 — solicitações 403: `solicitacoes.visualizar` no seed e
/// nos papéis gestor/professor/revisor/aluno, GETs escopados
/// (gerenciar vê tudo, demais só as próprias), alias
/// accessibility-requests com lista real e sessão (sem exigir
/// SDUI_API_TOKEN junto), formulário/botão Solicitar só para quem
/// cria e fila com botões de status só para quem gerencia.
void main() {
  late AcessiliaDatabase database;
  late Handler handler;
  late int materialId;
  late int alunoRequestId;
  late int professorRequestId;
  final ids = <String, int>{};

  const emails = <String, String>{
    'admin': 'admin@acessilia.ufg.br',
    'professor': 'carlos.professor@acessilia.ufg.br',
    'revisor': 'ana.revisora@acessilia.ufg.br',
    'aluno': 'lucas.aluno@acessilia.ufg.br',
    'gestor': 'gestor@teste.br',
    'coordenador': 'coordenador@teste.br',
    'monitor': 'monitor@teste.br',
  };

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    final db = database.db;
    // Papéis sem usuário demo: mesma senha dos demo (hash copiado).
    final hash = db.select('SELECT password_hash FROM users WHERE email = ?', [
      emails['admin'],
    ]).first['password_hash'];
    for (final (key, role) in [
      ('gestor', 'GESTOR_ACESSIBILIDADE'),
      ('coordenador', 'COORDENADOR'),
      ('monitor', 'MONITOR'),
    ]) {
      db.execute(
        'INSERT INTO users (name, email, registration_number, '
        "password_hash, status) VALUES (?, ?, ?, ?, 'ACTIVE')",
        [key, emails[key], 'TST-$key', hash],
      );
      final userId = db.lastInsertRowId;
      final roleId = db.select('SELECT id FROM roles WHERE code = ?', [
        role,
      ]).first['id'];
      db.execute(
        'INSERT INTO user_roles (user_id, role_id, is_primary) '
        'VALUES (?, ?, 1)',
        [userId, roleId],
      );
    }
    for (final entry in emails.entries) {
      ids[entry.key] =
          db.select('SELECT id FROM users WHERE email = ?', [
                entry.value,
              ]).first['id']
              as int;
    }

    db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, "
      "status) VALUES (1, 'DISC', 'Disciplina', 60, 'ACTIVE')",
    );
    materialId = MaterialRepository(db)
        .create(
          subjectId: db.lastInsertRowId,
          teacherUserId: ids['professor']!,
          title: 'Material de Teste',
          description: 'Conteúdo do material para teste.',
          category: 'APOSTILA',
        )
        .id;
    // Aluno só abre detalhe de material publicado da turma dele.
    final subjectId = db
        .select("SELECT id FROM subjects WHERE code = 'DISC'")
        .first['id'];
    final courseId = db
        .select("SELECT id FROM courses WHERE code = 'CC-DEMO'")
        .first['id'];
    db.execute(
      'INSERT INTO classes (course_id, subject_id, academic_period_id, '
      "code, status) VALUES (?, ?, 1, 'TST-A', 'ACTIVE')",
      [courseId, subjectId],
    );
    final classId = db.lastInsertRowId;
    db.execute(
      'INSERT INTO class_students (class_id, student_user_id, status) '
      "VALUES (?, ?, 'MATRICULADO')",
      [classId, ids['aluno']],
    );
    db.execute(
      "UPDATE materials SET class_id = ?, current_status = 'PUBLICADO' "
      'WHERE id = ?',
      [classId, materialId],
    );
    int request(int requesterId, String notes) {
      db.execute(
        'INSERT INTO accessibility_requests (material_id, '
        'requester_user_id, priority, status, specific_notes) '
        "VALUES (?, ?, 'NORMAL', 'SOLICITADA', ?)",
        [materialId, requesterId, notes],
      );
      return db.lastInsertRowId;
    }

    alunoRequestId = request(ids['aluno']!, 'do aluno');
    professorRequestId = request(ids['professor']!, 'do professor');

    final users = UserRepository(db);
    final sessions = SessionManager(db);
    handler = buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
        // Token de serviço configurado: a sessão do app tem de
        // continuar valendo nas rotas de solicitações.
        apiToken: 'token-de-servico',
      ).call,
      users: users,
      sessions: sessions,
    );
  });

  tearDown(() => database.close());

  Future<String> tokenFor(String key) async {
    final response = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/auth/login'),
        body: jsonEncode({'email': emails[key], 'password': 'Temp@123456'}),
        headers: {'content-type': 'application/json'},
      ),
    );
    expect(response.statusCode, 200, reason: 'login de $key');
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    return body['token'] as String;
  }

  Future<Response> call(
    String method,
    String path, {
    String? token,
    Map<String, Object?>? body,
  }) async => handler(
    Request(
      method,
      Uri.parse('http://localhost$path'),
      body: body == null ? null : jsonEncode(body),
      headers: {
        'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
      },
    ),
  );

  Future<Map<String, dynamic>> jsonBody(Response response) async =>
      jsonDecode(await response.readAsString()) as Map<String, dynamic>;

  test('seed: visualizar existe e está nos quatro papéis (+ admin)', () {
    final rows = database.db.select(
      'SELECT r.code AS role FROM roles r '
      'JOIN role_permissions rp ON rp.role_id = r.id '
      'JOIN permissions p ON p.id = rp.permission_id '
      "WHERE p.code = 'solicitacoes.visualizar' ORDER BY r.code",
    );
    expect(rows.map((r) => r['role']).toList(), [
      'ADMINISTRADOR',
      'ALUNO',
      'GESTOR_ACESSIBILIDADE',
      'PROFESSOR',
      'REVISOR',
    ]);
  });

  test(
    'matriz GET: gerenciar vê tudo, demais só próprias, resto 403',
    () async {
      // papel -> ids esperados nas duas rotas de listagem
      final matrix = <String, List<int>?>{
        'admin': [alunoRequestId, professorRequestId],
        'gestor': [alunoRequestId, professorRequestId],
        'professor': [alunoRequestId, professorRequestId],
        'revisor': [alunoRequestId, professorRequestId],
        'aluno': [alunoRequestId],
        'coordenador': null, // 403
        'monitor': null, // 403
      };
      for (final entry in matrix.entries) {
        final token = await tokenFor(entry.key);
        for (final (path, key) in [
          ('/api/v1/solicitacoes', 'requests'),
          ('/api/v1/accessibility-requests', 'accessibilityRequests'),
        ]) {
          final response = await call('GET', path, token: token);
          if (entry.value == null) {
            expect(response.statusCode, 403, reason: '${entry.key} $path');
            continue;
          }
          expect(response.statusCode, 200, reason: '${entry.key} $path');
          final list = (await jsonBody(response))[key] as List;
          expect(
            list.map((r) => (r as Map)['id']).toSet(),
            entry.value!.toSet(),
            reason: '${entry.key} $path',
          );
        }
      }
      // Anônimo: 401 nas duas.
      for (final path in [
        '/api/v1/solicitacoes',
        '/api/v1/accessibility-requests',
      ]) {
        expect((await call('GET', path)).statusCode, 401, reason: path);
      }
    },
  );

  test('aluno não escapa do escopo pedindo outro requesterId', () async {
    final token = await tokenFor('aluno');
    for (final (path, key) in [
      ('/api/v1/solicitacoes', 'requests'),
      ('/api/v1/accessibility-requests', 'accessibilityRequests'),
    ]) {
      final response = await call(
        'GET',
        '$path?requesterId=${ids['professor']}',
        token: token,
      );
      expect(response.statusCode, 200, reason: path);
      final list = (await jsonBody(response))[key] as List;
      expect(list.map((r) => (r as Map)['id']).toList(), [
        alunoRequestId,
      ], reason: path);
    }
    // Quem gerencia pode filtrar por solicitante.
    final revisor = await tokenFor('revisor');
    final filtered = await call(
      'GET',
      '/api/v1/solicitacoes?requesterId=${ids['aluno']}',
      token: revisor,
    );
    final list = (await jsonBody(filtered))['requests'] as List;
    expect(list.map((r) => (r as Map)['id']).toList(), [alunoRequestId]);
  });

  test(
    'POST: sessão vale com SDUI_API_TOKEN configurado; criar é gate',
    () async {
      final aluno = await tokenFor('aluno');
      final created = await call(
        'POST',
        '/api/v1/accessibility-requests',
        token: aluno,
        body: {'materialId': '$materialId', 'description': 'Audiodescrição'},
      );
      expect(created.statusCode, 201);
      // E aparece na lista real do alias (não mais [] fixo).
      final list = await call(
        'GET',
        '/api/v1/accessibility-requests',
        token: aluno,
      );
      final requests = (await jsonBody(list))['accessibilityRequests'] as List;
      expect(requests, hasLength(2));

      // Revisor/professor gerenciam, mas não criam.
      for (final key in ['revisor', 'professor']) {
        final token = await tokenFor(key);
        for (final path in [
          '/api/v1/accessibility-requests',
          '/api/v1/solicitacoes',
        ]) {
          final response = await call(
            'POST',
            path,
            token: token,
            body: {'materialId': materialId, 'description': 'x'},
          );
          expect(response.statusCode, 403, reason: '$key $path');
        }
      }
      // Gestor cria; anônimo não.
      final gestor = await tokenFor('gestor');
      expect(
        (await call(
          'POST',
          '/api/v1/solicitacoes',
          token: gestor,
          body: {'materialId': materialId},
        )).statusCode,
        201,
      );
      expect(
        (await call(
          'POST',
          '/api/v1/accessibility-requests',
          body: {'materialId': materialId},
        )).statusCode,
        401,
      );
    },
  );

  test('status: só gerenciar, status válido, 404 inexistente', () async {
    final revisor = await tokenFor('revisor');
    final aluno = await tokenFor('aluno');

    expect(
      (await call(
        'POST',
        '/api/v1/solicitacoes/$alunoRequestId/status',
        token: aluno,
        body: {'status': 'CONCLUIDA'},
      )).statusCode,
      403,
    );
    // Rota do botão da fila (query pré-composta + corpo id/status).
    final viaButton = await call(
      'POST',
      '/api/v1/solicitacoes/status?id=$alunoRequestId&status=EM_ATENDIMENTO',
      token: revisor,
      body: {'id': alunoRequestId, 'status': 'EM_ATENDIMENTO'},
    );
    expect(viaButton.statusCode, 200);
    final viaPath = await call(
      'POST',
      '/api/v1/solicitacoes/$alunoRequestId/status',
      token: revisor,
      body: {'status': 'CONCLUIDA'},
    );
    expect(viaPath.statusCode, 200);
    final status = database.db.select(
      'SELECT status FROM accessibility_requests WHERE id = ?',
      [alunoRequestId],
    ).first['status'];
    expect(status, 'CONCLUIDA');

    expect(
      (await call(
        'POST',
        '/api/v1/solicitacoes/$alunoRequestId/status',
        token: revisor,
        body: {'status': 'INVENTADO'},
      )).statusCode,
      400,
    );
    expect(
      (await call(
        'POST',
        '/api/v1/solicitacoes/999999/status',
        token: revisor,
        body: {'status': 'CONCLUIDA'},
      )).statusCode,
      404,
    );
  });

  test('tela: formulário só quem cria, fila/botões só quem gerencia', () async {
    Future<Map<String, dynamic>> screenData(String key, String path) async {
      final response = await call('GET', path, token: await tokenFor(key));
      expect(response.statusCode, 200, reason: '$key $path');
      return (await jsonBody(response))['initialData'] as Map<String, dynamic>;
    }

    // Aluno: formulário, só as próprias, sem botões de status.
    final aluno = await screenData(
      'aluno',
      '/api/v1/screens/accessibility_requests',
    );
    expect(aluno['canCreateState'], 'ready');
    expect(aluno['canManageState'], 'none');
    expect(aluno['heading'], 'Solicitações enviadas');
    final alunoItems = aluno['items'] as List;
    expect(alunoItems.map((i) => (i as Map)['id']).toList(), [
      '$alunoRequestId',
    ]);
    expect((alunoItems.single as Map)['statusActions'], isEmpty);

    // Revisor: fila inteira com solicitante e botões, sem formulário.
    final revisor = await screenData(
      'revisor',
      '/api/v1/screens/accessibility_requests',
    );
    expect(revisor['canCreateState'], 'none');
    expect(revisor['canManageState'], 'ready');
    expect(revisor['heading'], contains('Fila'));
    final revisorItems = (revisor['items'] as List)
        .cast<Map<String, dynamic>>();
    expect(revisorItems.map((i) => i['id']).toSet(), {
      '$alunoRequestId',
      '$professorRequestId',
    });
    for (final item in revisorItems) {
      expect(item['subtitle'], contains(' por '), reason: '${item['id']}');
      final actions = (item['statusActions'] as List)
          .cast<Map<String, dynamic>>();
      expect(actions, isNotEmpty, reason: '${item['id']}');
      for (final action in actions) {
        expect(
          action['endpoint'],
          startsWith('/api/v1/solicitacoes/status?id=${item['id']}&status='),
        );
        expect(action['label'], contains('Marcar solicitação de '));
      }
    }

    // Gestor: cria e gerencia. Professor: gerencia, não cria.
    final gestor = await screenData(
      'gestor',
      '/api/v1/screens/accessibility_requests',
    );
    expect(gestor['canCreateState'], 'ready');
    expect(gestor['canManageState'], 'ready');
    final professor = await screenData(
      'professor',
      '/api/v1/screens/accessibility_requests',
    );
    expect(professor['canCreateState'], 'none');
    expect(professor['canManageState'], 'ready');

    // Botão Solicitar em materiais/detalhe só para quem cria.
    for (final (key, expected) in [
      ('aluno', 'ready'),
      ('gestor', 'ready'),
      ('revisor', 'none'),
      ('professor', 'none'),
    ]) {
      final materials = await screenData(key, '/api/v1/screens/materials');
      expect(materials['canRequestState'], expected, reason: key);
      final detail = await screenData(
        key,
        '/api/v1/screens/material_detail?id=$materialId',
      );
      expect(detail['canRequestState'], expected, reason: '$key detalhe');
    }
  });
}
