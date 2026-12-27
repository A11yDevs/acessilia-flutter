import 'dart:async';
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

/// Etapa 8 — lacunas baratas de paridade:
/// * telas dedicadas forbidden/not_found (403/404 com tela
///   renderizável, mensagem específica, saída acessível);
/// * disciplinas fora do admin com permissão + escopo da etapa 5
///   (tela `subjects` e REST com a mesma regra), e turmas no mesmo
///   vínculo/supervisão (tela `classes`, `course_detail` e REST —
///   enumerar `subjectId`/`courseId` ou listar sem filtro não vaza
///   turma de disciplina sem vínculo);
/// * SSE de notificações com filtro por usuário no servidor e
///   codificação única (antes: broadcast para todo autenticado e
///   `data: "event: ..."` duplamente codificado).
void main() {
  late AcessiliaDatabase database;
  late Handler handler;
  late int materialId;
  late int subjectAId;
  late int subjectBId;
  late int classAId;
  late int classA2Id;
  late int classBId;
  late int demoCourseId;
  final ids = <String, int>{};
  final tokens = <String, String>{};

  Future<Response> call(
    String method,
    String path, {
    String? user,
    Object? body,
  }) async {
    return handler(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        headers: {
          'content-type': 'application/json',
          if (user != null) 'authorization': 'Bearer ${tokens[user]}',
        },
        body: body == null ? null : jsonEncode(body),
      ),
    );
  }

  Future<Map<String, dynamic>> jsonBody(Response response) async =>
      jsonDecode(await response.readAsString()) as Map<String, dynamic>;

  setUpAll(() async {
    database = AcessiliaDatabase.inMemory();
    final db = database.db;
    final hash = db
        .select(
          "SELECT password_hash FROM users WHERE email = 'admin@acessilia.ufg.br'",
        )
        .first['password_hash'];
    // Usuários por papel + um aluno e um professor SEM vínculo com
    // turma nenhuma, e um usuário sem papel (sem permissão).
    const users = <String, String?>{
      'admin': 'ADMINISTRADOR',
      'gestor': 'GESTOR_ACESSIBILIDADE',
      'professor': 'PROFESSOR',
      'professorSemVinculo': 'PROFESSOR',
      'revisor': 'REVISOR',
      'monitor': 'MONITOR',
      'aluno': 'ALUNO',
      'alunoSemVinculo': 'ALUNO',
      'semPapel': null,
    };
    for (final entry in users.entries) {
      db.execute(
        "INSERT INTO users (name, email, password_hash, status) "
        "VALUES (?, ?, ?, 'ACTIVE')",
        ['Usuário ${entry.key}', '${entry.key}@etapa8.test', hash],
      );
      ids[entry.key] = db.lastInsertRowId;
      if (entry.value != null) {
        db.execute(
          'INSERT INTO user_roles (user_id, role_id, is_primary) '
          'SELECT ?, id, 1 FROM roles WHERE code = ?',
          [ids[entry.key], entry.value],
        );
      }
    }

    subjectAId =
        db.select("SELECT id FROM subjects WHERE code = 'ACESS101'").first['id']
            as int;
    final classA =
        db.select("SELECT id FROM classes WHERE code = 'DEMO-A'").first['id']
            as int;
    final courseId =
        db.select("SELECT id FROM courses WHERE code = 'CC-DEMO'").first['id']
            as int;
    classAId = classA;
    demoCourseId = courseId;
    // Segunda turma da MESMA disciplina A, sem vínculo com a matriz:
    // o escopo de turmas é o vínculo com a turma, não com a
    // disciplina — aluno/professor/monitor da DEMO-A não a enumeram.
    db.execute(
      'INSERT INTO classes (course_id, subject_id, academic_period_id, '
      "code, status) VALUES (?, ?, 1, 'ETAPA8-A2', 'ACTIVE')",
      [courseId, subjectAId],
    );
    classA2Id = db.lastInsertRowId;
    final departmentId =
        db.select('SELECT department_id FROM subjects WHERE id = ?', [
              subjectAId,
            ]).first['department_id']
            as int;
    // Disciplina B ativa, sem vínculo com professor/aluno/monitor da
    // matriz: só supervisão pode vê-la.
    db.execute(
      'INSERT INTO subjects (department_id, code, name, workload_hours, '
      "status) VALUES (?, 'ETAPA8B', 'Disciplina Sem Vínculo', 60, 'ACTIVE')",
      [departmentId],
    );
    subjectBId = db.lastInsertRowId;
    db.execute(
      'INSERT INTO classes (course_id, subject_id, academic_period_id, '
      "code, status) VALUES (?, ?, 1, 'ETAPA8-B', 'ACTIVE')",
      [courseId, subjectBId],
    );
    classBId = db.lastInsertRowId;
    // Disciplina inativa vinculada ao aluno: fora da tela (só ativas).
    db.execute(
      'INSERT INTO subjects (department_id, code, name, workload_hours, '
      "status) VALUES (?, 'ETAPA8I', 'Disciplina Encerrada', 60, 'INACTIVE')",
      [departmentId],
    );
    final subjectInactiveId = db.lastInsertRowId;
    db.execute(
      'INSERT INTO classes (course_id, subject_id, academic_period_id, '
      "code, status) VALUES (?, ?, 1, 'ETAPA8-I', 'ACTIVE')",
      [courseId, subjectInactiveId],
    );
    final classInactive = db.lastInsertRowId;

    db.execute(
      'INSERT OR IGNORE INTO class_teachers '
      "(class_id, teacher_user_id, role_in_class) VALUES (?, ?, 'TITULAR')",
      [classA, ids['professor']],
    );
    db.execute(
      'INSERT OR IGNORE INTO class_students '
      "(class_id, student_user_id, status) VALUES (?, ?, 'MATRICULADO')",
      [classA, ids['aluno']],
    );
    db.execute(
      'INSERT OR IGNORE INTO class_students '
      "(class_id, student_user_id, status) VALUES (?, ?, 'MATRICULADO')",
      [classInactive, ids['aluno']],
    );
    db.execute(
      'INSERT INTO class_monitors '
      '(class_id, monitor_user_id, assigned_by_user_id, status) '
      "VALUES (?, ?, ?, 'ACTIVE')",
      [classA, ids['monitor'], ids['admin']],
    );

    final materials = MaterialRepository(db);
    final material = materials.create(
      subjectId: subjectAId,
      classId: classA,
      teacherUserId: ids['professor']!,
      title: 'Material Etapa 8',
      category: 'APOSTILA',
    );
    materials.update(material.id, currentStatus: 'PUBLICADO');
    materialId = material.id;

    final sessions = SessionManager(db);
    handler = buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
        webhookToken: '',
      ).call,
      users: UserRepository(db),
      sessions: sessions,
      rateLimiter: RateLimiter(limit: 100000),
    );

    for (final user in users.keys) {
      final response = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/auth/login'),
          body: jsonEncode({
            'email': '$user@etapa8.test',
            'password': 'Temp@123456',
          }),
          headers: {'content-type': 'application/json'},
        ),
      );
      expect(response.statusCode, 200, reason: 'login de $user');
      tokens[user] = (await jsonBody(response))['token'] as String;
    }
  });

  tearDownAll(() => database.close());

  group('telas forbidden/not_found', () {
    test('tela desconhecida: 404 com tela not_found renderizável', () async {
      final response = await call(
        'GET',
        '/api/v1/screens/tela-que-nao-existe',
        user: 'aluno',
      );
      expect(response.statusCode, 404);
      final body = await jsonBody(response);
      expect(body['screenId'], 'not_found');
      expect(body['title'], 'Não encontrado');
      expect(body['rfwtxt'], contains('SemanticHeader'));
      expect(body['rfwtxt'], contains('Não encontrado'));
      expect(body['rfwtxt'], contains('Ir para o painel'));
      expect(body['rfwtxt'], contains('Text(text: "Voltar")'));
      // Nunca ecoa o id pedido.
      expect(jsonEncode(body), isNot(contains('tela-que-nao-existe')));
    });

    test('anônimo em tela desconhecida: saída é a página inicial', () async {
      final response = await call('GET', '/api/v1/screens/inexistente');
      expect(response.statusCode, 404);
      final body = await jsonBody(response);
      expect(body['screenId'], 'not_found');
      expect((body['initialData'] as Map)['authState'], 'anonymous');
    });

    test(
      'sem permissão: 403 com tela forbidden, sem dado da tela alvo',
      () async {
        final response = await call(
          'GET',
          '/api/v1/screens/admin_users',
          user: 'aluno',
        );
        expect(response.statusCode, 403);
        final body = await jsonBody(response);
        expect(body['screenId'], 'forbidden');
        expect(body['title'], 'Acesso não permitido');
        final data = body['initialData'] as Map;
        expect(data['errorKind'], 'forbidden');
        expect(data['errorMessage'], contains('não tem permissão'));
        expect(data['authState'], 'authenticated');
        expect(body['rfwtxt'], contains('Ir para o painel'));
        expect(body['rfwtxt'], contains('Text(text: "Voltar")'));
        // Nenhum dado de usuário vaza no payload da recusa.
        expect(jsonEncode(body), isNot(contains('@etapa8.test')));
        expect(data.containsKey('items'), isFalse);
      },
    );

    test(
      'detalhe inexistente: 404 not_found com mensagem específica',
      () async {
        final response = await call(
          'GET',
          '/api/v1/screens/course_detail?id=999999',
          user: 'aluno',
        );
        expect(response.statusCode, 404);
        final body = await jsonBody(response);
        expect(body['screenId'], 'not_found');
        expect(
          (body['initialData'] as Map)['errorMessage'],
          'Curso não encontrado.',
        );
      },
    );

    test(
      'material fora do escopo: forbidden, sem título do material',
      () async {
        final response = await call(
          'GET',
          '/api/v1/screens/material_detail?id=$materialId',
          user: 'alunoSemVinculo',
        );
        expect(response.statusCode, 403);
        final body = await jsonBody(response);
        expect(body['screenId'], 'forbidden');
        expect(jsonEncode(body), isNot(contains('Material Etapa 8')));
      },
    );

    test('anônimo em tela protegida segue no fluxo de login (200)', () async {
      final response = await call('GET', '/api/v1/screens/subjects');
      expect(response.statusCode, 200);
      final body = await jsonBody(response);
      expect(body['screenId'], 'subjects');
      expect((body['initialData'] as Map)['errorAction'], 'login');
    });

    test('forbidden/not_found diretos renderizam com saída', () async {
      for (final screenId in ['forbidden', 'not_found']) {
        final response = await call(
          'GET',
          '/api/v1/screens/$screenId',
          user: 'aluno',
        );
        expect(response.statusCode, 200, reason: screenId);
        final body = await jsonBody(response);
        expect(body['screenId'], screenId);
        expect(body['rfwtxt'], contains('SemanticHeader'));
        expect(body['rfwtxt'], contains('Text(text: "Voltar")'));
      }
    });
  });

  group('disciplinas fora do admin (permissão + escopo etapa 5)', () {
    Future<List<dynamic>> subjectItems(String user) async {
      final response = await call(
        'GET',
        '/api/v1/screens/subjects',
        user: user,
      );
      expect(response.statusCode, 200, reason: user);
      final body = await jsonBody(response);
      expect(body['screenId'], 'subjects', reason: user);
      return (body['initialData'] as Map)['items'] as List<dynamic>;
    }

    test('aluno/professor/monitor veem só a disciplina vinculada', () async {
      for (final user in ['aluno', 'professor', 'monitor']) {
        final items = await subjectItems(user);
        final itemIds = items.map((i) => (i as Map)['id']).toList();
        expect(itemIds, contains('$subjectAId'), reason: user);
        expect(itemIds, isNot(contains('$subjectBId')), reason: user);
        // Inativa vinculada não entra na tela.
        expect(
          items.map((i) => (i as Map)['name']),
          isNot(contains('Disciplina Encerrada')),
          reason: user,
        );
        final item =
            items.firstWhere((i) => (i as Map)['id'] == '$subjectAId') as Map;
        expect(item['classesLabel'], startsWith('Ver turmas de '));
        expect(item['subtitle'], contains('Código: ACESS101'));
      }
    });

    test('sem vínculo: lista vazia, nunca o catálogo inteiro', () async {
      for (final user in ['alunoSemVinculo', 'professorSemVinculo']) {
        final items = await subjectItems(user);
        expect(items, isEmpty, reason: user);
      }
    });

    test('supervisão vê o catálogo ativo inteiro', () async {
      for (final user in ['admin', 'gestor', 'revisor']) {
        final itemIds = (await subjectItems(
          user,
        )).map((i) => (i as Map)['id']).toList();
        expect(
          itemIds,
          containsAll(['$subjectAId', '$subjectBId']),
          reason: user,
        );
      }
    });

    test('sem permissão disciplinas.visualizar: forbidden', () async {
      final response = await call(
        'GET',
        '/api/v1/screens/subjects',
        user: 'semPapel',
      );
      expect(response.statusCode, 403);
      expect((await jsonBody(response))['screenId'], 'forbidden');
    });

    test('REST subjects aplica o mesmo escopo da tela', () async {
      Future<List<dynamic>> restSubjects(String user) async {
        final response = await call(
          'GET',
          '/api/v1/academic/subjects',
          user: user,
        );
        expect(response.statusCode, 200, reason: user);
        return (await jsonBody(response))['subjects'] as List<dynamic>;
      }

      final alunoIds = (await restSubjects(
        'aluno',
      )).map((s) => (s as Map)['id']).toList();
      expect(alunoIds, contains(subjectAId));
      expect(alunoIds, isNot(contains(subjectBId)));
      expect(await restSubjects('alunoSemVinculo'), isEmpty);
      final adminIds = (await restSubjects(
        'admin',
      )).map((s) => (s as Map)['id']).toList();
      expect(adminIds, containsAll([subjectAId, subjectBId]));

      final denied = await call(
        'GET',
        '/api/v1/academic/subjects',
        user: 'semPapel',
      );
      expect(denied.statusCode, 403);
    });

    test('dashboard oferece Disciplinas só com a permissão', () async {
      Future<List<dynamic>> menu(String user) async {
        final response = await call(
          'GET',
          '/api/v1/screens/dashboard',
          user: user,
        );
        final body = await jsonBody(response);
        return (body['initialData'] as Map)['menuItems'] as List<dynamic>;
      }

      expect(
        (await menu('aluno')).map((i) => (i as Map)['screenId']),
        contains('subjects'),
      );
      expect(
        (await menu('semPapel')).map((i) => (i as Map)['screenId']),
        isNot(contains('subjects')),
      );
    });

    test('turmas da disciplina pelo subjectId da tela subjects', () async {
      final response = await call(
        'GET',
        '/api/v1/screens/classes?subjectId=$subjectAId',
        user: 'aluno',
      );
      expect(response.statusCode, 200);
      final body = await jsonBody(response);
      final items = (body['initialData'] as Map)['items'] as List<dynamic>;
      expect(items, isNotEmpty);
      expect(
        items.map((i) => (i as Map)['subtitle'].toString()),
        everyElement(contains('Turma')),
      );
    });
  });

  group('turmas SDUI+REST no mesmo vínculo/supervisão', () {
    Future<List<dynamic>> screenClasses(
      String user, [
      String query = '',
    ]) async {
      final response = await call(
        'GET',
        '/api/v1/screens/classes$query',
        user: user,
      );
      expect(response.statusCode, 200, reason: '$user $query');
      final body = await jsonBody(response);
      expect(body['screenId'], 'classes', reason: '$user $query');
      // Nem nome nem código da disciplina/turma sem vínculo vazam.
      expect(
        jsonEncode(body),
        isNot(contains('Disciplina Sem Vínculo')),
        reason: '$user $query',
      );
      expect(
        jsonEncode(body),
        isNot(contains('ETAPA8-B')),
        reason: '$user $query',
      );
      return (body['initialData'] as Map)['items'] as List<dynamic>;
    }

    Future<List<dynamic>> restClasses(String user, [String query = '']) async {
      final response = await call(
        'GET',
        '/api/v1/academic/classes$query',
        user: user,
      );
      expect(response.statusCode, 200, reason: '$user $query');
      final body = await jsonBody(response);
      expect(
        jsonEncode(body),
        isNot(contains('Disciplina Sem Vínculo')),
        reason: '$user $query',
      );
      expect(
        jsonEncode(body),
        isNot(contains('ETAPA8-B')),
        reason: '$user $query',
      );
      return body['classes'] as List<dynamic>;
    }

    List<Object?> screenIds(List<dynamic> items) =>
        items.map((i) => (i as Map)['id']).toList();
    List<Object?> restIds(List<dynamic> classes) =>
        classes.map((c) => (c as Map)['id']).toList();

    test(
      'aluno sem vínculo na disciplina B: vazia na tela e no REST',
      () async {
        // Aluno vinculado à A e aluno sem vínculo nenhum: nenhum dos
        // dois enumera a B pelo subjectId.
        for (final user in ['aluno', 'alunoSemVinculo']) {
          expect(
            await screenClasses(user, '?subjectId=$subjectBId'),
            isEmpty,
            reason: user,
          );
          expect(
            await restClasses(user, '?subjectId=$subjectBId'),
            isEmpty,
            reason: user,
          );
        }
      },
    );

    test(
      'vinculado vê a própria turma da disciplina A (tela e REST)',
      () async {
        for (final user in ['aluno', 'professor', 'monitor']) {
          final items = await screenClasses(user, '?subjectId=$subjectAId');
          expect(screenIds(items), contains('$classAId'), reason: user);
          // Turma A2 da mesma disciplina, sem vínculo, não entra.
          expect(screenIds(items), isNot(contains('$classA2Id')), reason: user);
          final classes = await restClasses(user, '?subjectId=$subjectAId');
          expect(restIds(classes), contains(classAId), reason: user);
          expect(restIds(classes), isNot(contains(classA2Id)), reason: user);
          expect(
            classes.map((c) => (c as Map)['subjectId']),
            everyElement(subjectAId),
            reason: user,
          );
        }
      },
    );

    test('listagem sem filtro também é escopada', () async {
      for (final user in ['alunoSemVinculo', 'professorSemVinculo']) {
        expect(await screenClasses(user), isEmpty, reason: user);
        expect(await restClasses(user), isEmpty, reason: user);
      }
      for (final user in ['aluno', 'professor', 'monitor']) {
        final items = await screenClasses(user);
        expect(screenIds(items), contains('$classAId'), reason: user);
        expect(screenIds(items), isNot(contains('$classBId')), reason: user);
        expect(screenIds(items), isNot(contains('$classA2Id')), reason: user);
        final classes = await restClasses(user);
        expect(restIds(classes), contains(classAId), reason: user);
        expect(restIds(classes), isNot(contains(classBId)), reason: user);
        expect(restIds(classes), isNot(contains(classA2Id)), reason: user);
      }
    });

    test('enumerar courseId não vaza turma sem vínculo', () async {
      final items = await screenClasses('aluno', '?courseId=$demoCourseId');
      expect(screenIds(items), contains('$classAId'));
      expect(screenIds(items), isNot(contains('$classBId')));
      final classes = await restClasses('aluno', '?courseId=$demoCourseId');
      expect(restIds(classes), isNot(contains(classBId)));
      expect(
        await screenClasses('alunoSemVinculo', '?courseId=$demoCourseId'),
        isEmpty,
      );
      expect(
        await restClasses('alunoSemVinculo', '?courseId=$demoCourseId'),
        isEmpty,
      );

      // Itens de course_detail seguem o mesmo escopo.
      Future<List<dynamic>> courseItems(String user) async {
        final response = await call(
          'GET',
          '/api/v1/screens/course_detail?id=$demoCourseId',
          user: user,
        );
        expect(response.statusCode, 200, reason: user);
        final body = await jsonBody(response);
        expect(jsonEncode(body), isNot(contains('ETAPA8-B')), reason: user);
        return (body['initialData'] as Map)['items'] as List<dynamic>;
      }

      final alunoItems = await courseItems('aluno');
      expect(screenIds(alunoItems), contains('$classAId'));
      expect(screenIds(alunoItems), isNot(contains('$classBId')));
      expect(screenIds(alunoItems), isNot(contains('$classA2Id')));
      expect(await courseItems('alunoSemVinculo'), isEmpty);
    });

    test('supervisão vê as turmas da disciplina B e sem filtro', () async {
      for (final user in ['admin', 'gestor', 'revisor']) {
        // Helpers acima barram vazamento de B: aqui B é legítima,
        // então chama direto sem aquela asserção.
        final screen = await call(
          'GET',
          '/api/v1/screens/classes?subjectId=$subjectBId',
          user: user,
        );
        expect(screen.statusCode, 200, reason: user);
        final items =
            ((await jsonBody(screen))['initialData'] as Map)['items']
                as List<dynamic>;
        expect(screenIds(items), contains('$classBId'), reason: user);

        final rest = await call(
          'GET',
          '/api/v1/academic/classes?subjectId=$subjectBId',
          user: user,
        );
        expect(rest.statusCode, 200, reason: user);
        final classes = (await jsonBody(rest))['classes'] as List<dynamic>;
        expect(restIds(classes), contains(classBId), reason: user);

        final all = await call('GET', '/api/v1/academic/classes', user: user);
        final allIds = restIds(
          (await jsonBody(all))['classes'] as List<dynamic>,
        );
        expect(allIds, containsAll([classAId, classBId]), reason: user);
      }
    });

    test(
      'sem permissão turmas.visualizar: forbidden na tela e no REST',
      () async {
        final screen = await call(
          'GET',
          '/api/v1/screens/classes?subjectId=$subjectAId',
          user: 'semPapel',
        );
        expect(screen.statusCode, 403);
        expect((await jsonBody(screen))['screenId'], 'forbidden');
        final rest = await call(
          'GET',
          '/api/v1/academic/classes?subjectId=$subjectAId',
          user: 'semPapel',
        );
        expect(rest.statusCode, 403);
      },
    );
  });

  group('SSE de notificações', () {
    test('anônimo não abre o stream', () async {
      final response = await call('GET', '/api/v1/notifications/stream');
      expect(response.statusCode, 401);
    });

    test('filtro por usuário + codificação única: gestor recebe, '
        'aluno solicitante e terceiro não', () async {
      // Abre o stream do gestor (destinatário), do aluno
      // solicitante e de um terceiro sem relação.
      final streams = <String, StringBuffer>{};
      final subscriptions = <StreamSubscription<List<int>>>[];
      for (final user in ['gestor', 'aluno', 'alunoSemVinculo']) {
        final response = await call(
          'GET',
          '/api/v1/notifications/stream',
          user: user,
        );
        expect(response.statusCode, 200, reason: user);
        expect(response.headers['content-type'], contains('text/event-stream'));
        final buffer = StringBuffer();
        streams[user] = buffer;
        subscriptions.add(
          response.read().listen((bytes) => buffer.write(utf8.decode(bytes))),
        );
      }
      addTearDown(() async {
        for (final sub in subscriptions) {
          await sub.cancel();
        }
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));
      // CONNECTED com codificação única em todos.
      for (final entry in streams.entries) {
        expect(
          entry.value.toString(),
          contains('event: CONNECTED'),
          reason: entry.key,
        );
        expect(
          entry.value.toString(),
          contains('data: {"id":'),
          reason: '${entry.key}: data é JSON direto, não string escapada',
        );
        expect(
          entry.value.toString(),
          isNot(contains(r'data: "event:')),
          reason: '${entry.key}: sem dupla codificação',
        );
      }

      // Aluno cria solicitação: gestors/revisores são notificados.
      final created = await call(
        'POST',
        '/api/v1/accessibility-requests',
        user: 'aluno',
        body: {'materialId': materialId, 'description': 'Audiodescrição'},
      );
      expect(created.statusCode, 201);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      final gestorText = streams['gestor']!.toString();
      expect(gestorText, contains('event: notification'));
      // Payload decodificável de uma vez (codificação única).
      final dataLine = gestorText
          .split('\n')
          .firstWhere(
            (line) =>
                line.startsWith('data: {') && line.contains('Nova solicitação'),
          );
      final payload = jsonDecode(dataLine.substring(6)) as Map<String, dynamic>;
      expect(payload['type'], 'notification');
      expect(payload['title'], 'Nova solicitação de acessibilidade');
      expect(payload['message'], contains('solicitou melhorias'));
      expect(payload['id'], isNotNull);

      // Solicitante não recebe eco; terceiro não recebe nada.
      expect(streams['aluno']!.toString(), isNot(contains('Nova solicitação')));
      expect(
        streams['alunoSemVinculo']!.toString(),
        isNot(contains('Nova solicitação')),
      );
      expect(
        streams['alunoSemVinculo']!.toString(),
        isNot(contains('event: notification')),
      );
    });

    test('status da solicitação vai só para o solicitante', () async {
      final created = await call(
        'POST',
        '/api/v1/accessibility-requests',
        user: 'aluno',
        body: {'materialId': materialId, 'description': 'Texto alternativo'},
      );
      expect(created.statusCode, 201);
      final requestId =
          (await jsonBody(created))['id'] ??
          ((await call(
                    'GET',
                    '/api/v1/accessibility-requests',
                    user: 'aluno',
                  ).then(jsonBody))['accessibilityRequests']
                  as List)
              .last['id'];

      final buffers = <String, StringBuffer>{};
      final subscriptions = <StreamSubscription<List<int>>>[];
      for (final user in ['aluno', 'gestor', 'alunoSemVinculo']) {
        final response = await call(
          'GET',
          '/api/v1/notifications/stream',
          user: user,
        );
        final buffer = StringBuffer();
        buffers[user] = buffer;
        subscriptions.add(
          response.read().listen((bytes) => buffer.write(utf8.decode(bytes))),
        );
      }
      addTearDown(() async {
        for (final sub in subscriptions) {
          await sub.cancel();
        }
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final updated = await call(
        'POST',
        '/api/v1/solicitacoes/status?id=$requestId&status=EM_ATENDIMENTO',
        user: 'gestor',
        body: <String, Object?>{},
      );
      expect(updated.statusCode, anyOf(200, 201));
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(
        buffers['aluno']!.toString(),
        contains('event: accessibility_request.status'),
      );
      expect(buffers['aluno']!.toString(), contains('Solicitação atualizada'));
      // Quem fez a ação e terceiro não recebem o evento do aluno.
      expect(
        buffers['gestor']!.toString(),
        isNot(contains('accessibility_request.status')),
      );
      expect(
        buffers['alunoSemVinculo']!.toString(),
        isNot(contains('accessibility_request.status')),
      );
    });
  });
}
