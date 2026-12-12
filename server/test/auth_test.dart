import 'dart:convert';

import 'package:acessilia_sdui_server/src/auth/password.dart';
import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/audit_repository.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:acessilia_sdui_server/src/store/acessilia_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late AcessiliaDatabase database;
  late UserRepository users;
  late SessionManager sessions;
  late Handler handler;

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    users = UserRepository(database.db);
    sessions = SessionManager(database.db);
    final router = createSduiRouter(
      store: AcessiliaStore(enablePersistence: false),
      database: database,
      sessionManager: sessions,
    );
    handler = buildAcessiliaPipeline(
      inner: router.call,
      users: users,
      sessions: sessions,
    );
  });

  tearDown(() => database.close());

  Future<Response> post(String path, Map<String, Object?> body,
      {Map<String, String>? headers}) async {
    return handler(Request(
      'POST',
      Uri.parse('http://localhost$path'),
      body: jsonEncode(body),
      headers: {
        'content-type': 'application/json',
        ...?headers,
      },
    ));
  }

  Future<Map<String, dynamic>> json(Response response) async =>
      jsonDecode(await response.readAsString()) as Map<String, dynamic>;

  test('migrations create the 28-table schema and seed demo data', () {
    final applied = database.db
        .select('SELECT version FROM schema_migrations ORDER BY version')
        .map((row) => row['version'])
        .toList();
    expect(applied, hasLength(5));

    final tables = database.db
        .select("SELECT name FROM sqlite_master WHERE type = 'table'")
        .map((row) => row['name'])
        .toSet();
    expect(
      tables,
      containsAll([
        'users',
        'roles',
        'permissions',
        'materials',
        'material_versions',
        'processing_jobs',
        'reviews',
        'audit_logs',
        'notifications',
        'sessions',
      ]),
    );

    expect(users.count(), 4);
    final admin = users.findByEmail('admin@acessilia.ufg.br')!;
    expect(admin.roles, contains('ADMINISTRADOR'));
    expect(admin.can('instituicoes.gerenciar'), isTrue);
    expect(admin.passwordHash, startsWith(r'$argon2id$v=19$'));
  });

  test('migrations are idempotent', () {
    database.migrate();
    final count = database.db
        .select('SELECT COUNT(*) AS total FROM schema_migrations')
        .first['total'] as int;
    expect(count, 5);
  });

  test('Argon2id hashes and verifies passwords with PHC strings', () {
    const hasher = PasswordHasher();
    final hash = hasher.hash('Temp@123456');
    expect(hash, startsWith(r'$argon2id$v=19$m=65536,t=3,p=1$'));
    expect(hasher.verify('Temp@123456', hash), isTrue);
    expect(hasher.verify('wrong', hash), isFalse);
    expect(hasher.verify('Temp@123456', 'not-a-hash'), isFalse);
    expect(hasher.needsRehash(hash), isFalse);
    expect(
      hasher.needsRehash(
        r'$argon2id$v=19$m=1024,t=1,p=1$c2FsdHNhbHRzYWx0c2E$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhh',
      ),
      isTrue,
    );
  });

  test('bearer login returns token, roles and no password material', () async {
    final response = await post('/api/v1/auth/login', {
      'email': 'admin@acessilia.ufg.br',
      'password': 'Temp@123456',
    });
    expect(response.statusCode, 200);
    final body = await json(response);
    expect(body['ok'], isTrue);
    expect(body['token'], isA<String>());
    expect((body['token'] as String).length, greaterThan(32));
    expect(body['email'], 'admin@acessilia.ufg.br');
    expect(body['role'], 'ADMINISTRADOR');
    expect(body['csrfToken'], isA<String>());
    final user = body['user'] as Map<String, dynamic>;
    expect(user['roles'], contains('ADMINISTRADOR'));
    expect(jsonEncode(body), isNot(contains(r'$argon2id$')));
  });

  test('wrong password returns 401 and increments failed attempts', () async {
    final response = await post('/api/v1/auth/login', {
      'email': 'admin@acessilia.ufg.br',
      'password': 'wrong-password',
    });
    expect(response.statusCode, 401);
    final body = await json(response);
    expect(body['ok'], isFalse);

    final admin = users.findByEmail('admin@acessilia.ufg.br')!;
    expect(admin.failedLoginAttempts, 1);
    expect(admin.isLocked, isFalse);

    final audit = AuditRepository(database.db);
    expect(
      audit.list(action: 'LOGIN_FAILED').first['details'],
      containsPair('reason', 'invalid_password'),
    );
  });

  test('five failures lock the account for 15 minutes', () async {
    for (var attempt = 1; attempt <= 4; attempt++) {
      final response = await post('/api/v1/auth/login', {
        'email': 'admin@acessilia.ufg.br',
        'password': 'wrong-password',
      });
      expect(response.statusCode, 401, reason: 'attempt $attempt');
    }
    final lockResponse = await post('/api/v1/auth/login', {
      'email': 'admin@acessilia.ufg.br',
      'password': 'wrong-password',
    });
    expect(lockResponse.statusCode, 423);
    expect((await json(lockResponse))['error'], 'account_locked');

    final locked = users.findByEmail('admin@acessilia.ufg.br')!;
    expect(locked.isLocked, isTrue);

    // Even the correct password is rejected while locked.
    final correct = await post('/api/v1/auth/login', {
      'email': 'admin@acessilia.ufg.br',
      'password': 'Temp@123456',
    });
    expect(correct.statusCode, 423);
  });

  test('inactive accounts cannot authenticate', () async {
    final admin = users.findByEmail('admin@acessilia.ufg.br')!;
    users.update(admin.id, status: 'BLOCKED');
    final response = await post('/api/v1/auth/login', {
      'email': 'admin@acessilia.ufg.br',
      'password': 'Temp@123456',
    });
    expect(response.statusCode, 403);
    expect((await json(response))['error'], 'account_inactive');
  });

  test('cookie login issues session + CSRF and protects mutations', () async {
    final response = await post('/login', {
      'email': 'admin@acessilia.ufg.br',
      'password': 'Temp@123456',
    });
    expect(response.statusCode, 200);
    final setCookie = response.headers['set-cookie']!;
    expect(setCookie, contains('acessilia_session='));
    expect(setCookie, contains('HttpOnly'));
    expect(setCookie, contains('SameSite=Lax'));
    final csrf = response.headers['x-csrf-token']!;

    final cookie = setCookie.split(';').first;

    final me = await handler(Request(
      'GET',
      Uri.parse('http://localhost/api/v1/auth/me'),
      headers: {'cookie': cookie},
    ));
    expect(me.statusCode, 200);
    expect((await json(me))['email'], 'admin@acessilia.ufg.br');

    final withoutCsrf = await handler(Request(
      'POST',
      Uri.parse('http://localhost/api/v1/actions/submit'),
      body: jsonEncode({'name': 'Ana', 'message': 'oi'}),
      headers: {'cookie': cookie},
    ));
    expect(withoutCsrf.statusCode, 403);
    expect((await json(withoutCsrf))['error'], 'csrf_invalid');

    final withCsrf = await handler(Request(
      'POST',
      Uri.parse('http://localhost/api/v1/actions/submit'),
      body: jsonEncode({'name': 'Ana', 'message': 'oi'}),
      headers: {'cookie': cookie, 'x-csrf-token': csrf},
    ));
    expect(withCsrf.statusCode, 200);
  });

  test('GET /login renders an accessible form', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/login')),
    );
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], contains('text/html'));
    final html = await response.readAsString();
    expect(html, contains('Entrar na sua conta'));
    expect(html, contains('name="email"'));
    expect(html, contains('name="password"'));
  });

  test('logout revokes the bearer token', () async {
    final login = await post('/api/v1/auth/login', {
      'email': 'admin@acessilia.ufg.br',
      'password': 'Temp@123456',
    });
    final token = (await json(login))['token'] as String;

    final logout = await post(
      '/api/v1/auth/logout',
      const {},
      headers: {'authorization': 'Bearer $token'},
    );
    expect(logout.statusCode, 200);

    final me = await handler(Request(
      'GET',
      Uri.parse('http://localhost/api/v1/auth/me'),
      headers: {'authorization': 'Bearer $token'},
    ));
    expect(me.statusCode, 401);
  });

  test('anonymous /auth/me and /healthz behave correctly', () async {
    final me = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/auth/me')),
    );
    expect(me.statusCode, 401);

    final health = await handler(
      Request('GET', Uri.parse('http://localhost/healthz')),
    );
    expect(health.statusCode, 200);
    final body = await json(health);
    expect(body['status'], 'ok');
    expect((body['database'] as Map)['driver'], 'sqlite');
  });

  test('last active administrator cannot be removed', () {
    final admin = users.findByEmail('admin@acessilia.ufg.br')!;
    expect(users.isLastActiveAdmin(admin.id), isTrue);

    final reviewer = users.findByEmail('ana.revisora@acessilia.ufg.br')!;
    users.setRoles(reviewer.id, ['ADMINISTRADOR', 'REVISOR']);
    expect(users.isLastActiveAdmin(admin.id), isFalse);

    users.update(admin.id, status: 'INACTIVE');
    expect(users.isLastActiveAdmin(reviewer.id), isTrue);
  });

  test('security headers are added to responses', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/health')),
    );
    expect(response.headers['x-content-type-options'], 'nosniff');
    expect(response.headers['x-frame-options'], 'DENY');
    expect(response.headers['referrer-policy'], 'no-referrer');
  });
}
