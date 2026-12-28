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
    // Material da turma demo (ACESS101/DEMO-A): o aluno demo está
    // matriculado nela, então pode solicitar acessibilidade dele
    // mesmo antes da publicação.
    final subjectId = database.db
        .select("SELECT id FROM subjects WHERE code = 'ACESS101'")
        .first['id'] as int;
    final classId = database.db
        .select("SELECT id FROM classes WHERE code = 'DEMO-A'")
        .first['id'] as int;
    final teacherId = database.db
        .select(
          "SELECT id FROM users WHERE email = 'carlos.professor@acessilia.ufg.br'",
        )
        .first['id'] as int;
    materialId = MaterialRepository(database.db)
        .create(
          subjectId: subjectId,
          classId: classId,
          teacherUserId: teacherId,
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
        'subjects',
        'notifications',
        'reviews',
        'certificates',
        'accessibility_requests',
        'code_reader',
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
        'admin_lbi_report',
      ]),
    );
    expect((dashboard['initialData'] as Map)['adminMenuState'], 'ready');
  });

  test('home reconhece a sessão: logado vai ao painel, anônimo ao login',
      () async {
    // Anônimo: boas-vindas pública com "Entrar na sua conta".
    final anonResponse = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/screens/home')),
    );
    expect(anonResponse.statusCode, 200);
    final anon =
        jsonDecode(await anonResponse.readAsString()) as Map<String, dynamic>;
    expect((anon['initialData'] as Map)['authState'], 'anonymous');
    expect((anon['initialData'] as Map)['heading'], 'Bem-vindo à Acessília');

    // Logado: a home não finge deslogado; oferece o painel.
    final home = await screen(
      '/api/v1/screens/home',
      await tokenFor('lucas.aluno@acessilia.ufg.br'),
    );
    final data = home['initialData'] as Map<String, dynamic>;
    expect(data['authState'], 'authenticated');
    expect(data['heading'], startsWith('Bem-vindo, '));
    expect(home['rfwtxt'], contains('Ir para o painel'));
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
        'subjects',
        'notifications',
        'accessibility_requests',
        'code_reader',
        'preferences',
        'details',
      ]),
    );
    expect(menu, isNot(contains('reviews')));
    expect(menu, isNot(contains('certificates')));
    expect(menuScreenIds(dashboard, 'adminMenuItems'), isEmpty);
    expect((dashboard['initialData'] as Map)['adminMenuState'], 'empty');
  });

  test(
    'todas as telas navegáveis são alcançáveis a partir de home/dashboard',
    () async {
      final dashboard = await screen(
        '/api/v1/screens/dashboard',
        await tokenFor('admin@acessilia.ufg.br'),
      );
      final edges = <String, Set<String>>{};
      const screenIds = [
        'home',
        'dashboard',
        'preferences',
        'materials',
        'material_detail',
        'tts_player',
        'login',
        'details',
        'form',
        'courses',
        'course_detail',
        'classes',
        'enrollments',
        'reviews',
        'review_compare',
        'certificates',
        'certificate_detail',
        'accessibility_requests',
        'notifications',
        'subjects',
        // forbidden/not_found não são destino de navegação: são
        // alcançadas pelo roteamento de erro da rota de telas
        // (403/404 com a tela dedicada), coberto no teste da etapa 8.
        'admin_institutions',
        'admin_institutions_form',
        'admin_campuses',
        'admin_campuses_form',
        'admin_departments',
        'admin_departments_form',
        'admin_academic_periods',
        'admin_academic_periods_form',
        'admin_roles',
        'admin_roles_form',
        'admin_permissions',
        'admin_users',
        'admin_users_form',
        'admin_user_roles',
        'admin_audit_logs',
        'admin_processing_jobs',
        'admin_backups',
        'admin_system_config',
        'admin_lbi_report',
        'code_reader',
      ];
      for (final screenId in screenIds) {
        final payload = ScreenBuilders.buildScreen(screenId)!;
        edges[screenId] = RegExp(
          r'screenId: "([a-z_]+)"',
        ).allMatches(payload.rfwtxt).map((m) => m.group(1)!).toSet();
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
      expect(
        reached,
        containsAll(screenIds),
        reason: 'inalcançáveis: ${screenIds.toSet().difference(reached)}',
      );
    },
  );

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
    // Estado selecionado programático + anúncio (liveRegion).
    expect(data['selectedMaterialId'], '$materialId');
    final options = (data['materialOptions'] as List)
        .cast<Map<String, dynamic>>();
    final selected = options.where((o) => o['selected'] == true).toList();
    expect(selected, hasLength(1));
    expect(selected.single['id'], '$materialId');
    expect(selected.single['label'], contains('(selecionado)'));
    expect(
      options.where((o) => o['id'] != '$materialId'),
      everyElement(
        predicate<Map<String, dynamic>>((o) => o['selected'] == false),
      ),
    );
    expect(payload['rfwtxt'], contains('selected: option.selected'));
    expect(payload['rfwtxt'], contains('liveRegion: true'));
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
    final semMaterial = await post({
      'description': 'Preciso de audiodescrição',
    });
    expect(semMaterial.statusCode, 422);
    final comMaterial = await post({
      'materialId': '$materialId',
      'description': 'Preciso de audiodescrição',
    });
    expect(comMaterial.statusCode, 201);
  });

  test('estados SDUI roláveis, sem truncamento nem Row de botões', () {
    const screenIds = [
      'home',
      'dashboard',
      'preferences',
      'materials',
      'material_detail',
      'tts_player',
      'login',
      'details',
      'form',
      'courses',
      'course_detail',
      'classes',
      'enrollments',
      'reviews',
      'review_compare',
      'certificates',
      'certificate_detail',
      'accessibility_requests',
      'notifications',
      'admin_institutions',
      'admin_institutions_form',
      'admin_campuses',
      'admin_campuses_form',
      'admin_departments',
      'admin_departments_form',
      'admin_academic_periods',
      'admin_academic_periods_form',
      'admin_roles',
      'admin_roles_form',
      'admin_permissions',
      'admin_users',
      'admin_users_form',
      'admin_user_roles',
      'admin_audit_logs',
      'admin_processing_jobs',
      'admin_backups',
      'admin_system_config',
      'admin_lbi_report',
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
    // Foco visível com contraste >= 3:1 sobre branco (era #ffbf47, 1,64:1).
    expect(okHtml, contains('outline: 3px solid #b45309'));
    expect(okHtml, isNot(contains('#ffbf47')));
    // Sem prefixo detectável, action relativo resolve sob qualquer
    // prefixo (localhost e proxy que remove o /app).
    expect(okHtml, contains('action="login"'));

    // Erro genérico de credencial: nenhum campo é apontado como
    // inválido (não vaza se a conta existe), os dois descrevem o
    // erro e o foco vai para o resumo do erro.
    final invalid = await handler(
      Request('GET', Uri.parse('http://localhost/login?error=invalid')),
    );
    final html = await invalid.readAsString();
    expect(html, contains('id="login-error" tabindex="-1"'));
    expect(html, isNot(contains('aria-invalid')));
    expect('aria-describedby="login-error"'.allMatches(html), hasLength(2));
    expect(html, contains("getElementById('login-error').focus()"));

    // Erro de campo: aria-invalid só no campo errado.
    final emailError = await handler(
      Request('GET', Uri.parse('http://localhost/login?error=email')),
    );
    final emailHtml = await emailError.readAsString();
    expect('aria-invalid="true"'.allMatches(emailHtml), hasLength(1));
    expect(
      emailHtml,
      contains('value="" aria-invalid="true" aria-describedby="login-error">'),
    );
    // Foco único no erro: script no alerta, sem autofocus no campo.
    expect(emailHtml, isNot(contains('autofocus')));
    expect(emailHtml, contains("getElementById('login-error').focus()"));
    // Mostrar senha e recuperação visíveis no login web.
    expect(okHtml, contains('Mostrar senha'));
    expect(okHtml, contains('Esqueci minha senha'));
    final passwordError = await handler(
      Request('GET', Uri.parse('http://localhost/login?error=password')),
    );
    final passwordHtml = await passwordError.readAsString();
    expect('aria-invalid="true"'.allMatches(passwordHtml), hasLength(1));
    expect(passwordHtml, contains('autocomplete="current-password"'));
    expect(
      passwordHtml.indexOf('aria-invalid'),
      greaterThan(passwordHtml.indexOf('id="password"')),
    );
  });

  test(
    '/login sob prefixo /app: action e redirects dentro do prefixo',
    () async {
      // Como o pathPrefixRewrite entrega: requestedUri com /app,
      // url já sem o prefixo.
      Request prefixed(String method, String path, {Object? body}) => Request(
        method,
        Uri.parse('http://localhost/app$path'),
        url: Uri.parse(path.substring(1)),
        body: body,
        headers: body == null
            ? null
            : {'content-type': 'application/x-www-form-urlencoded'},
      );

      final page = await handler(prefixed('GET', '/login'));
      final html = await page.readAsString();
      expect(html, contains('action="/app/login"'));

      final badField = await handler(
        prefixed('POST', '/login', body: 'email=sem-arroba&password=x'),
      );
      expect(badField.statusCode, 302);
      expect(
        badField.headers['location'],
        '/app/login?error=email&email=sem-arroba',
      );

      final badPassword = await handler(
        prefixed(
          'POST',
          '/login',
          body: 'email=lucas.aluno%40acessilia.ufg.br&password=',
        ),
      );
      expect(
        badPassword.headers['location'],
        '/app/login?error=password&email=lucas.aluno%40acessilia.ufg.br',
      );

      final badCredentials = await handler(
        prefixed(
          'POST',
          '/login',
          body: 'email=lucas.aluno%40acessilia.ufg.br&password=errada',
        ),
      );
      expect(
        badCredentials.headers['location'],
        '/app/login?error=invalid&email=lucas.aluno%40acessilia.ufg.br',
      );

      final good = await handler(
        prefixed(
          'POST',
          '/login',
          body: 'email=lucas.aluno%40acessilia.ufg.br&password=Temp%40123456',
        ),
      );
      expect(good.statusCode, 302);
      expect(good.headers['location'], '/app/login?status=ok');

      // Proxy que remove o prefixo e informa X-Forwarded-Prefix.
      final forwarded = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/login'),
          headers: {'x-forwarded-prefix': '/app'},
        ),
      );
      expect(await forwarded.readAsString(), contains('action="/app/login"'));

      // Sem prefixo: redirects relativos, nunca "/login" absoluto.
      final local = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/login'),
          body: 'email=lucas.aluno%40acessilia.ufg.br&password=errada',
          headers: {'content-type': 'application/x-www-form-urlencoded'},
        ),
      );
      expect(
        local.headers['location'],
        'login?error=invalid&email=lucas.aluno%40acessilia.ufg.br',
      );
    },
  );
}
