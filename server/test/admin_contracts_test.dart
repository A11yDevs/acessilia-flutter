import 'dart:convert';

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/admin_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Contratos de integração cliente <-> servidor corrigidos:
/// AdminRepository nas colunas reais do schema, formulários admin
/// (POST criar / PUT editar), roleCodes como string separada por
/// vírgula e preferências (highContrast bool + readingRuler).
void main() {
  late AcessiliaDatabase database;
  late Handler handler;
  late String token;

  Future<Response> call(
    String method,
    String path, {
    Map<String, Object?>? body,
    bool auth = true,
  }) async {
    return handler(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        body: body == null ? null : jsonEncode(body),
        headers: {
          'content-type': 'application/json',
          if (auth) 'authorization': 'Bearer $token',
        },
      ),
    );
  }

  Future<Map<String, dynamic>> json(Response response) async =>
      jsonDecode(await response.readAsString()) as Map<String, dynamic>;

  setUp(() async {
    database = AcessiliaDatabase.inMemory();
    final users = UserRepository(database.db);
    final sessions = SessionManager(database.db);
    handler = buildAcessiliaPipeline(
      inner: createSduiRouter(
        database: database,
        sessionManager: sessions,
      ).call,
      users: users,
      sessions: sessions,
    );
    final login = await handler(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/auth/login'),
        body: jsonEncode({
          'email': 'admin@acessilia.ufg.br',
          'password': 'Temp@123456',
        }),
        headers: {'content-type': 'application/json'},
      ),
    );
    token = (await json(login))['token'] as String;
  });

  tearDown(() => database.close());

  test('GET admin list endpoints respond on the real schema', () async {
    final institutions = await call('GET', '/api/v1/admin/institutions');
    expect(institutions.statusCode, 200);
    final institution =
        ((await json(institutions))['institutions'] as List).first as Map;
    expect(institution['status'], 'ACTIVE');
    expect(institution['isActive'], isTrue);

    final campuses = await call('GET', '/api/v1/admin/campuses');
    expect(campuses.statusCode, 200);
    final campus = ((await json(campuses))['campuses'] as List).first as Map;
    expect(campus['city'], 'Goiânia');
    expect(campus['state'], 'GO');

    for (final path in [
      '/api/v1/admin/departments',
      '/api/v1/admin/roles',
      '/api/v1/admin/users',
    ]) {
      final response = await call('GET', path);
      expect(response.statusCode, 200, reason: path);
      await response.readAsString();
    }

    final permissions = await call(
      'GET',
      '/api/v1/admin/permissions?module=usuarios',
    );
    expect(permissions.statusCode, 200);
    final permission =
        ((await json(permissions))['permissions'] as List).first as Map;
    expect(permission['module'], 'usuarios');
  });

  test('AdminRepository CRUD uses status/module/city/state columns', () {
    final admin = AdminRepository(database.db);
    final institutionId = admin.createInstitution(
      code: 'IFG',
      name: 'Instituto',
      isActive: false,
    );
    expect(admin.findInstitutionById(institutionId)!.status, 'INACTIVE');
    admin.updateInstitution(institutionId, isActive: true);
    expect(admin.findInstitutionById(institutionId)!.isActive, isTrue);

    final campusId = admin.createCampus(
      institutionId: institutionId,
      code: 'CENTRO',
      name: 'Campus Centro',
      city: 'Goiânia',
      state: 'GO',
    );
    expect(admin.findCampusById(campusId)!.city, 'Goiânia');
    admin.updateCampus(campusId, city: 'Anápolis');
    expect(admin.findCampusById(campusId)!.city, 'Anápolis');

    final roleId = admin.createRole(code: 'TESTE', name: 'Teste');
    admin.updateRole(roleId, description: 'desc');
    expect(admin.findRoleById(roleId)!.description, 'desc');

    final permissionId = admin.createPermission(
      code: 'teste.executar',
      name: 'Executar teste',
      module: 'teste',
    );
    expect(admin.findPermissionById(permissionId)!.module, 'teste');
    expect(admin.listPermissions(module: 'teste'), hasLength(1));
  });

  test('admin form payloads: POST creates, PUT /<id> edits', () async {
    final created = await call(
      'POST',
      '/api/v1/admin/campuses',
      body: {
        'institutionId': '1',
        'code': 'NOVO',
        'name': 'Campus Novo',
        'city': 'Rio Verde',
        'state': 'GO',
        'isActive': true,
      },
    );
    expect(created.statusCode, 201);
    final campusId = (await json(created))['id'];

    final edited = await call(
      'PUT',
      '/api/v1/admin/campuses/$campusId',
      body: {
        'institutionId': '1',
        'code': 'NOVO',
        'name': 'Campus Novo Editado',
        'city': 'Jataí',
        'state': 'GO',
        'isActive': false,
      },
    );
    expect(edited.statusCode, 200);
    await edited.readAsString();

    final campus = AdminRepository(
      database.db,
    ).findCampusById(int.parse(campusId.toString()))!;
    expect(campus.name, 'Campus Novo Editado');
    expect(campus.city, 'Jataí');
    expect(campus.status, 'INACTIVE');

    // Editing an academic period only had POST before; PUT must save.
    final period = await call(
      'PUT',
      '/api/v1/admin/academic-periods/1',
      body: {
        'institutionId': '1',
        'code': '2026.1',
        'startDate': '2026-02-02',
        'endDate': '2026-06-30',
        'isActive': true,
      },
    );
    expect(period.statusCode, 200);
    await period.readAsString();
    final row = database.db
        .select('SELECT start_date FROM academic_periods WHERE id = 1')
        .first;
    expect(row['start_date'], startsWith('2026-02-02'));
  });

  test(
    'user form: roleCodes string, ATIVO status and plain password',
    () async {
      final created = await call(
        'POST',
        '/api/v1/admin/users',
        body: {
          'name': 'Nova Usuária',
          'email': 'nova@example.com',
          // Etapa 11: a senha demo conhecida é recusada para conta
          // nova pela política de senha.
          'password': 'NovaSenha@2026',
          'status': 'ATIVO',
          'roleCodes': 'PROFESSOR, ALUNO',
        },
      );
      expect(created.statusCode, 201);
      final userId = (await json(created))['id'] as int;

      final admin = AdminRepository(database.db);
      final user = admin.findUserById(userId)!;
      expect(user.status, 'ACTIVE');
      expect(user.roles, containsAll(['PROFESSOR', 'ALUNO']));

      // The stored password is a real hash: the new user can log in.
      final login = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/auth/login'),
          body: jsonEncode({
            'email': 'nova@example.com',
            'password': 'NovaSenha@2026',
          }),
          headers: {'content-type': 'application/json'},
        ),
      );
      expect(login.statusCode, 200);
      await login.readAsString();

      // Editing replaces roles from the comma-separated string too.
      final edited = await call(
        'PUT',
        '/api/v1/admin/users/$userId',
        body: {
          'name': 'Nova Usuária',
          'email': 'nova@example.com',
          'status': 'INATIVO',
          'roleCodes': 'ALUNO',
        },
      );
      expect(edited.statusCode, 200);
      await edited.readAsString();
      final updated = admin.findUserById(userId)!;
      expect(updated.status, 'INACTIVE');
      expect(updated.roles, ['ALUNO']);
    },
  );

  test('preferences: highContrast bool + readingRuler persist', () async {
    final saved = await call(
      'POST',
      '/api/v1/usuarios/preferencias',
      body: {
        'highContrast': true,
        'fontSize': 20,
        'dyslexiaFont': false,
        'readingRuler': true,
        'preferredDownloadFormat': 'HTML',
      },
    );
    expect(saved.statusCode, 200);
    await saved.readAsString();

    final prefs = await call('GET', '/api/v1/usuarios/preferencias');
    final body = await json(prefs);
    expect(body['contrastMode'], 'high');
    expect(body['highContrast'], isTrue);
    expect(body['readingRuler'], isTrue);

    // The SDUI preferences screen reflects both switches on reopen.
    final screen = await call('GET', '/api/v1/screens/preferences');
    expect(screen.statusCode, 200);
    final form = ((await json(screen))['initialData'] as Map)['form'] as Map;
    expect(form['highContrast'], isTrue);
    expect(form['readingRuler'], isTrue);
  });

  test('protected screen needs the Bearer the client now sends', () async {
    final anonymous = await call(
      'GET',
      '/api/v1/screens/admin_institutions_form?id=1',
      auth: false,
    );
    final anonymousData =
        (await json(anonymous))['initialData'] as Map<String, dynamic>;
    expect(
      anonymousData['errorMessage'],
      contains('Você precisa entrar na sua conta para ver esta tela.'),
    );
    expect(anonymousData['errorAction'], 'login');

    final authorized = await call(
      'GET',
      '/api/v1/screens/admin_institutions_form?id=1',
    );
    final authorizedData =
        (await json(authorized))['initialData'] as Map<String, dynamic>;
    expect(authorizedData['state'], 'ready');
    expect((authorizedData['form'] as Map)['code'], 'UFG');
  });
}
