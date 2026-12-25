import 'dart:convert';

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:acessilia_sdui_server/src/screens/screen_builders.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Regressões do re-julgamento 65/100: navegação alcançável a partir
/// do dashboard (respeitando permissões), solicitação de
/// acessibilidade com material visível/selecionável, reflow dos
/// estados SDUI e /login HTML acessível.
void main() {
  late AcessiliaDatabase database;
  late Handler handler;
  late int materialId;

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    final users = UserRepository(database.db);
    final sessions = SessionManager(database.db);
    database.db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, status) "
      "VALUES (1, 'DISC', 'Disciplina', 60, 'ACTIVE')",
    );
    final subjectId = database.db.lastInsertRowId;
    materialId = MaterialRepository(database.db)
        .create(
          subjectId: subjectId,
          teacherUserId: 2,
          title: 'Material de Teste',
          description: 'Conteúdo do material para teste.',
          category: 'APOSTILA',
        )
        .id;
    handler = buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
      ).call,
      users: users,
      sessions: sessions,
    );
  });

  tearDown(() => database.close());

  Future<String> tokenFor(String email) async {
    final response = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/auth/login'),
        body: jsonEncode({'email': email, 'password': 'Temp@123456'}),
        headers: {'content-type': 'application/json'},
      ),
    );
    expect(response.statusCode, 200, reason: 'login de $email');
    final body =
        jsonDecode(await response.readAsString()) as Map<String, dynamic>;
    return body['token'] as String;
  }

  Future<Map<String, dynamic>> screen(String path, String token) async {
    final response = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost$path'),
        headers: {'authorization': 'Bearer $token'},
      ),
    );
    expect(response.statusCode, 200, reason: path);
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  List<String> menuScreenIds(Map<String, dynamic> dashboard, String key) {
    final data = dashboard['initialData'] as Map<String, dynamic>;
    return (data[key] as List)
        .map((item) => (item as Map)['screenId'] as String)
        .toList();
  }

  test('dashboard do administrador oferece menu completo e Admin', () async {
    final dashboard = await screen(
      '/api/v1/screens/dashboard',
      await tokenFor('admin@acessilia.ufg.br'),
    );
    expect(
      menuScreenIds(dashboard, 'menuItems'),
      containsAll([
        'materials',
        'courses',
        'notifications',
        'reviews',
        'certificates',
        'accessibility_requests',
        'preferences',
        'details',
      ]),
    );
    expect(
      menuScreenIds(dashboard, 'adminMenuItems'),
      containsAll([
        'admin_institutions',
        'admin_campuses',
        'admin_departments',
        'admin_academic_periods',
        'admin_roles',
        'admin_permissions',
        'admin_users',
        'admin_audit_logs',
        'admin_processing_jobs',
        'admin_backups',
        'admin_system_config',
      ]),
    );
    expect(
      (dashboard['initialData'] as Map)['adminMenuState'],
      'ready',
    );
  });

  test('dashboard do aluno só oferece o que ele pode acessar', () async {
    final dashboard = await screen(
      '/api/v1/screens/dashboard',
      await tokenFor('lucas.aluno@acessilia.ufg.br'),
    );
    final menu = menuScreenIds(dashboard, 'menuItems');
    expect(
      menu,
      containsAll([
        'materials',
        'courses',
        'notifications',
        'accessibility_requests',
        'preferences',
        'details',
      ]),
    );
    expect(menu, isNot(contains('reviews')));
    expect(menu, isNot(contains('certificates')));
    expect(menuScreenIds(dashboard, 'adminMenuItems'), isEmpty);
    expect((dashboard['initialData'] as Map)['adminMenuState'], 'empty');
  });

  test('todas as 36 telas são alcançáveis a partir de home/dashboard',
      () async {
    final dashboard = await screen(
      '/api/v1/screens/dashboard',
      await tokenFor('admin@acessilia.ufg.br'),
    );
    final edges = <String, Set<String>>{};
    const screenIds = [
      'home', 'dashboard', 'preferences', 'materials', 'material_detail',
      'tts_player', 'login', 'details', 'form', 'courses', 'course_detail',
      'classes', 'enrollments', 'reviews', 'certificates',
      'certificate_detail', 'accessibility_requests', 'notifications',
      'admin_institutions', 'admin_institutions_form', 'admin_campuses',
      'admin_campuses_form', 'admin_departments', 'admin_departments_form',
      'admin_academic_periods', 'admin_academic_periods_form',
      'admin_roles', 'admin_roles_form', 'admin_permissions', 'admin_users',
      'admin_users_form', 'admin_user_roles', 'admin_audit_logs',
      'admin_processing_jobs', 'admin_backups', 'admin_system_config',
    ];
    for (final screenId in screenIds) {
      final payload = ScreenBuilders.buildScreen(screenId)!;
      edges[screenId] = RegExp(r'screenId: "([a-z_]+)"')
          .allMatches(payload.rfwtxt)
          .map((m) => m.group(1)!)
          .toSet();
    }
    edges['dashboard']!.addAll([
      ...menuScreenIds(dashboard, 'menuItems'),
      ...menuScreenIds(dashboard, 'adminMenuItems'),
    ]);
    final reached = <String>{'home', 'dashboard'};
    final queue = ['home', 'dashboard'];
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      for (final next in edges[current] ?? const <String>{}) {
        if (reached.add(next)) queue.add(next);
      }
    }
    expect(reached, containsAll(screenIds),
        reason: 'inalcançáveis: ${screenIds.toSet().difference(reached)}');
  });

  test('solicitação mostra material pré-selecionado e opções', () async {
    final token = await tokenFor('lucas.aluno@acessilia.ufg.br');
    final payload = await screen(
      '/api/v1/screens/accessibility_requests?materialId=$materialId',
      token,
    );
    final data = payload['initialData'] as Map<String, dynamic>;
    expect(data['state'], 'ready');
    expect(data['selectedMaterialState'], 'ready');
    expect(data['selectedMaterialLabel'], contains('Material de Teste'));
    expect((data['form'] as Map)['materialId'], '$materialId');
    expect(data['materialPickerState'], 'ready');
    expect(payload['rfwtxt'], contains('Código do material'));
    expect(payload['rfwtxt'], contains('Escolher o material'));
  });

  test('POST de solicitação exige material existente', () async {
    final token = await tokenFor('lucas.aluno@acessilia.ufg.br');
    Future<Response> post(Map<String, Object?> body) async => handler(
          Request(
            'POST',
            Uri.parse('http://localhost/api/v1/accessibility-requests'),
            body: jsonEncode(body),
            headers: {
              'content-type': 'application/json',
              'authorization': 'Bearer $token',
            },
          ),
        );
    final semMaterial = await post({'description': 'Preciso de audiodescrição'});
    expect(semMaterial.statusCode, 422);
    final comMaterial = await post({
      'materialId': '$materialId',
      'description': 'Preciso de audiodescrição',
    });
    expect(comMaterial.statusCode, 201);
  });

  test('estados SDUI roláveis, sem truncamento nem Row de botões', () {
    const screenIds = [
      'home', 'dashboard', 'preferences', 'materials', 'material_detail',
      'tts_player', 'login', 'details', 'form', 'courses', 'course_detail',
      'classes', 'enrollments', 'reviews', 'certificates',
      'certificate_detail', 'accessibility_requests', 'notifications',
      'admin_institutions', 'admin_institutions_form', 'admin_campuses',
      'admin_campuses_form', 'admin_departments', 'admin_departments_form',
      'admin_academic_periods', 'admin_academic_periods_form',
      'admin_roles', 'admin_roles_form', 'admin_permissions', 'admin_users',
      'admin_users_form', 'admin_user_roles', 'admin_audit_logs',
      'admin_processing_jobs', 'admin_backups', 'admin_system_config',
    ];
    for (final screenId in screenIds) {
      final rfwtxt = ScreenBuilders.buildScreen(screenId)!.rfwtxt;
      expect(rfwtxt, isNot(contains('Center(')), reason: screenId);
      expect(rfwtxt, isNot(contains('Row(')), reason: screenId);
      expect(rfwtxt, isNot(contains('ellipsis')), reason: screenId);
    }
    final form = ScreenBuilders.buildScreen('admin_institutions_form')!;
    expect(form.rfwtxt, contains('Wrap('));
    expect(form.initialData['submitLabel'], 'Criar instituição');
    final editForm = ScreenBuilders.buildScreen(
      'admin_users_form',
      queryParams: {'id': '7'},
    )!;
    expect(editForm.initialData['submitLabel'], 'Salvar alterações do usuário');
  });

  test('/login HTML: box-sizing, acento e aria no erro', () async {
    final ok = await handler(
      Request('GET', Uri.parse('http://localhost/login')),
    );
    final okHtml = await ok.readAsString();
    expect(okHtml, contains('Entrar — Acessília'));
    expect(okHtml, contains('box-sizing: border-box'));
    expect(okHtml, isNot(contains('aria-invalid')));

    final invalid = await handler(
      Request('GET', Uri.parse('http://localhost/login?error=invalid')),
    );
    final html = await invalid.readAsString();
    expect(html, contains('id="login-error"'));
    expect(html, contains('aria-invalid="true"'));
    expect(html, contains('aria-describedby="login-error"'));
  });
}
