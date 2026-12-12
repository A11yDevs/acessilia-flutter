import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../auth/auth_service.dart';
import '../auth/middleware.dart';
import '../auth/password.dart';
import '../auth/sessions.dart';
import '../data/database.dart';
import '../data/repositories/audit_repository.dart';
import '../data/repositories/material_repository.dart';
import '../data/repositories/request_notification_repository.dart';
import '../data/repositories/review_repository.dart';
import '../data/repositories/user_repository.dart';
import '../screens/screen_builders.dart';
import '../services/download_service.dart';
import '../services/material_service.dart';
import '../services/request_notification_service.dart';
import '../services/review_service.dart';
import '../store/acessilia_store.dart';

String? _configuredToken(String? value) =>
    value != null && value.isNotEmpty ? value : null;

String? _stringValue(Map<String, dynamic> data, String key) {
  final value = data[key];
  return value is String ? value : null;
}

/// Middleware de controle de CORS
Middleware corsMiddleware() {
  final configured = Platform.environment['SDUI_ALLOWED_ORIGINS'] ?? '';
  final allowed = configured
      .split(',')
      .map((origin) => origin.trim())
      .where((origin) => origin.isNotEmpty)
      .toSet();

  const baseHeaders = <String, String>{
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers':
        'Origin, Content-Type, Accept, Authorization',
    'Vary': 'Origin',
  };

  return (Handler innerHandler) {
    return (Request request) async {
      final origin = request.headers['origin'];
      final headers = <String, String>{...baseHeaders};

      if (allowed.isEmpty) {
        headers['Access-Control-Allow-Origin'] = '*';
      } else if (origin != null && allowed.contains(origin)) {
        headers['Access-Control-Allow-Origin'] = origin;
      }

      if (request.method == 'OPTIONS') {
        if (allowed.isNotEmpty &&
            !headers.containsKey('Access-Control-Allow-Origin')) {
          return Response.forbidden('');
        }
        return Response.ok('', headers: headers);
      }

      final response = await innerHandler(request);
      return response.change(headers: headers);
    };
  };
}

/// Middleware de erro que mantém exceções internas fora das respostas
Middleware errorHandlerMiddleware() {
  return (Handler innerHandler) {
    return (Request request) async {
      try {
        return await innerHandler(request);
      } catch (_) {
        return _jsonResponse(500, <String, dynamic>{
          'error': 'Erro interno do servidor.',
        });
      }
    };
  };
}

/// Builds the Shelf [Router] for the RFW SDUI + Acessilia backend API.
Router createSduiRouter({
  AcessiliaStore? store,
  AcessiliaDatabase? database,
  SessionManager? sessionManager,
  PasswordHasher? passwordHasher,
  String? apiToken,
  String? webhookToken,
  bool? seed,
}) {
  final router = Router();
  final startedAt = DateTime.now().toUtc();
  final dataStore = store ?? AcessiliaStore();
  final db = database ?? AcessiliaDatabase.inMemory(seed: seed);
  final users = UserRepository(db.db);
  final audit = AuditRepository(db.db);
  final hasher = passwordHasher ?? PasswordHasher.defaultHasher;
  final sessions = sessionManager ??
      SessionManager(
        db.db,
        secureCookies: (Platform.environment['SDUI_SECURE_COOKIES'] ?? '')
            .toLowerCase() ==
            'true',
      );
  final authService = AuthService(
    users: users,
    sessions: sessions,
    audit: audit,
    hasher: hasher,
  );

  // --- Phase 2: Services ---
  final materials = MaterialRepository(db.db);
  final reviews = ReviewRepository(db.db);
  final reqNotif = RequestNotificationRepository(db.db);
  final materialUpload = MaterialUploadService(
    database: db,
    users: users,
    materials: materials,
  );
  final materialDownload = MaterialDownloadService(
    db: db.db,
    users: users,
    materials: materials,
  );
  final reviewService = ReviewService(
    db: db.db,
    users: users,
    reviews: reviews,
    audit: audit,
    sseController: null, // TODO: wire SSE in Fase 4
  );
  final reqNotifService = RequestNotificationService(
    db: db.db,
    users: users,
    repo: reqNotif,
    audit: audit,
    sseController: null, // TODO: wire SSE in Fase 4
  );

  final effectiveApiToken =
      _configuredToken(apiToken ?? Platform.environment['SDUI_API_TOKEN']);
  final effectiveWebhookToken =
      _configuredToken(webhookToken ?? Platform.environment['SDUI_WEBHOOK_TOKEN']);
  final coreUrl = Platform.environment['BOT_ACESS_API_URL'];

  Response authResponse(AuthOutcome outcome, {bool clearCookie = false}) {
    final body = <String, dynamic>{...outcome.body};
    final user = outcome.user;
    if (outcome.isSuccess && user != null) {
      body['ok'] = true;
      body['userId'] = user.id.toString();
      body['userName'] = user.name;
      body['email'] = user.email;
      body['role'] = user.roles.isNotEmpty ? user.roles.first : 'ALUNO';
      body['message'] ??= 'Autenticação bem-sucedida.';
    } else {
      body['ok'] = false;
      body['message'] ??= body['error'];
    }
    final headers = <String, String>{
      'cache-control': 'no-store',
      if (outcome.session != null)
        SessionManager.csrfHeader: outcome.session!.csrfToken,
    };
    if (outcome.cookie != null) {
      headers['set-cookie'] = outcome.cookie!;
    }
    if (clearCookie) {
      headers['set-cookie'] = sessions.clearCookieHeader();
    }
    return _jsonResponse(outcome.status, body).change(headers: headers);
  }

  AuthOutcome performLogin(Request request, Map<String, dynamic> data,
      {required bool useCookie}) {
    final email = _stringValue(data, 'email')?.trim() ?? '';
    final password = _stringValue(data, 'password') ?? '';
    return authService.login(
      email: email,
      password: password,
      useCookie: useCookie,
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
    );
  }

  // --- Health & SDUI ---

  router.get('/health', (Request request) {
    const String commitHash =
        String.fromEnvironment('GIT_COMMIT_HASH', defaultValue: 'unknown');
    const String buildTime =
        String.fromEnvironment('BUILD_TIME', defaultValue: 'unknown');
    return _jsonResponse(200, <String, dynamic>{
      'status': 'ok',
      'service': 'acessilia-rfw-server',
      'commit': commitHash,
      'buildTime': buildTime,
    });
  });

  router.get('/healthz', (Request request) {
    var databaseStatus = 'ok';
    try {
      db.db.select('SELECT 1');
    } catch (_) {
      databaseStatus = 'error';
    }
    final uptime = DateTime.now().toUtc().difference(startedAt);
    final healthy = databaseStatus == 'ok';
    return _jsonResponse(healthy ? 200 : 503, <String, dynamic>{
      'status': healthy ? 'ok' : 'degraded',
      'service': 'acessilia-rfw-server',
      'uptimeSeconds': uptime.inSeconds,
      'database': {
        'status': databaseStatus,
        'driver': 'sqlite',
        'path': db.path,
      },
      'core': {
        'status': coreUrl == null ? 'not_configured' : 'configured',
        'url': coreUrl,
      },
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    });
  });

  router.get('/api/v1/screens/<screenId>', (Request request, String screenId) {
    final screen = ScreenBuilders.buildScreen(
      screenId,
      queryParams: request.url.queryParameters,
    );

    if (screen == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Screen not found',
        'screenId': screenId,
      });
    }

    return _jsonResponse(200, screen.toJson());
  });

  router.post('/api/v1/actions/submit', (Request request) async {
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    final name = _stringValue(data, 'name')?.trim() ?? '';
    final message = _stringValue(data, 'message')?.trim() ?? '';

    if (name.isEmpty || message.isEmpty) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Preencha seu nome e mensagem antes de enviar.',
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'ok': true,
      'received': <String, Object>{
        'name': name,
        'message': message,
        if (data['highContrast'] is bool)
          'highContrast': data['highContrast'] as bool,
      },
      'message': 'Obrigado, $name! Feedback recebido pelo servidor.',
    });
  });

  router.post('/api/v1/actions/login', (Request request) async {
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'ok': false,
        'error': 'Invalid or empty JSON object',
      });
    }

    final email = _stringValue(data, 'email')?.trim() ?? '';
    if (email.isEmpty || !email.contains('@') || (_stringValue(data, 'password') ?? '').isEmpty) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Informe um e-mail e uma senha válidos.',
      });
    }

    return authResponse(performLogin(request, data, useCookie: false));
  });

  // --- Acessilia Backend Endpoints (espelhando acessilia-ufg) ---

  // Autenticação e usuários

  router.post('/api/v1/auth/login', (Request request) async {
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'ok': false,
        'error': 'Invalid or empty JSON object',
      });
    }

    final email = _stringValue(data, 'email')?.trim() ?? '';
    if (email.isEmpty || !email.contains('@') || (_stringValue(data, 'password') ?? '').isEmpty) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Informe um e-mail e uma senha válidos.',
      });
    }

    return authResponse(performLogin(request, data, useCookie: false));
  });

  router.post('/api/v1/auth/logout', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Sessão não encontrada.',
      });
    }
    final body = authService.logout(
      identity.session,
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
    );
    return _jsonResponse(200, body);
  });

  // Web login/logout used by the browser-facing shell (cookie session + CSRF).

  router.get('/login', (Request request) {
    final status = request.url.queryParameters['status'];
    final error = request.url.queryParameters['error'];
    final message = status == 'ok'
        ? '<p role="status">Login realizado. O aplicativo Flutter continua a '
            'navegação via SDUI.</p>'
        : error == 'invalid'
            ? '<p role="alert">E-mail ou senha inválidos.</p>'
            : '';
    return Response.ok(
      '''<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Entrar — Acessilia</title>
  <style>
    body { font-family: system-ui, sans-serif; background: #f7f7f5; color: #1b1b1b;
      display: grid; place-items: center; min-height: 100vh; margin: 0; }
    main { background: #fff; padding: 2rem; border-radius: .75rem; max-width: 26rem;
      width: 100%; box-shadow: 0 4px 24px rgba(0,0,0,.08); }
    label, input, button { display: block; width: 100%; font-size: 1rem; }
    input { padding: .65rem; margin: .35rem 0 1rem; border: 1px solid #767676;
      border-radius: .4rem; box-sizing: border-box; }
    button { padding: .75rem; border: 0; border-radius: .4rem; background: #0b5cad;
      color: #fff; font-weight: 600; cursor: pointer; }
    button:focus-visible, input:focus-visible { outline: 3px solid #ffbf47;
      outline-offset: 2px; }
    .hint { font-size: .9rem; color: #4a4a4a; }
  </style>
</head>
<body>
  <main>
    <h1>Entrar na sua conta</h1>
    $message
    <form method="post" action="/login">
      <label for="email">E-mail institucional</label>
      <input id="email" name="email" type="email" autocomplete="username" required>
      <label for="password">Senha</label>
      <input id="password" name="password" type="password"
        autocomplete="current-password" required>
      <button type="submit">Entrar</button>
    </form>
    <p class="hint">Usuários de demonstração: admin@acessilia.ufg.br — senha
      Temp@123456.</p>
  </main>
</body>
</html>''',
      headers: const {
        'content-type': 'text/html; charset=utf-8',
        'cache-control': 'no-store',
      },
    );
  });

  router.post('/login', (Request request) async {
    final isForm = (request.headers['content-type'] ?? '')
        .toLowerCase()
        .contains('application/x-www-form-urlencoded');
    Map<String, dynamic> data;
    if (isForm) {
      final raw = await request.readAsString();
      data = Map<String, dynamic>.from(Uri.splitQueryString(raw));
    } else {
      data = await _readJsonObject(request) ?? const {};
    }

    final outcome = performLogin(request, data, useCookie: true);
    if (!isForm) {
      return authResponse(outcome);
    }
    if (!outcome.isSuccess) {
      return Response.found('/login?error=invalid', headers: {
        if (outcome.cookie != null) 'set-cookie': outcome.cookie!,
      });
    }
    return Response.found('/login?status=ok', headers: {
      if (outcome.cookie != null) 'set-cookie': outcome.cookie!,
    });
  });

  router.post('/logout', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity != null) {
      authService.logout(
        identity.session,
        ipAddress: clientIp(request),
        userAgent: request.headers['user-agent'],
      );
    }
    final wantsHtml = (request.headers['accept'] ?? '').contains('text/html');
    if (wantsHtml) {
      return Response.found('/login', headers: {
        'set-cookie': sessions.clearCookieHeader(),
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'message': 'Sessão encerrada.',
    }).change(headers: {'set-cookie': sessions.clearCookieHeader()});
  });

  router.get('/api/v1/auth/me', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    final user = identity.user;
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'userId': user.id.toString(),
      'name': user.name,
      'email': user.email,
      'role': user.roles.isNotEmpty ? user.roles.first : 'ALUNO',
      'csrfToken': identity.session.csrfToken,
      'user': user.toJson(),
    });
  });

  router.get('/api/v1/usuarios', (Request request) async {
    // Auth check inline
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'user_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: user_manage',
      });
    }
    final users = dataStore.getUsers();
    return _jsonResponse(200, <String, dynamic>{
      'users': users,
    });
  });

  router.post('/api/v1/usuarios', (Request request) async {
    // Auth check inline
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'user_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: user_manage',
      });
    }

    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    final newUserId = data['userId'] as String? ?? 'default';
    final name = _stringValue(data, 'name') ?? '';
    final email = _stringValue(data, 'email') ?? '';
    final roleCode = _stringValue(data, 'roleCode') ?? 'DISCENTE';

    try {
      dataStore.createUser(newUserId, name, email, 'hashed_password', roleCode);
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'userId': newUserId,
        'name': name,
        'email': email,
        'role': roleCode,
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  // Preferências

  router.get('/api/v1/usuarios/preferencias', (Request request) async {
    // Apenas auth por token, sem check de papel para preferências do próprio usuário
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    return _jsonResponse(200, dataStore.getPreferences(userId));
  });

  router.post('/api/v1/usuarios/preferencias', (Request request) async {
    // Apenas auth por token, sem check de papel para preferências do próprio usuário
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }
    dataStore.savePreferences(data, userId: userId);
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'preferences': dataStore.getPreferences(userId),
    });
  });

  // Academics

  router.get('/api/v1/academic/courses', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'course_manage') &&
        !dataStore.hasPermission(userId, 'material_access') &&
        !dataStore.hasPermission(userId, 'user_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: course_manage ou material_access ou user_access',
      });
    }
    final courses = dataStore.listCourses();
    return _jsonResponse(200, <String, dynamic>{
      'courses': courses,
    });
  });

  router.post('/api/v1/academic/courses', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'course_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: course_manage',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    try {
      dataStore.createCourse(
        data['courseId'] as String,
        data['name'] as String,
        data['description'] as String,
        data['status'] as String,
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'courseId': data['courseId'],
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  router.get('/api/v1/academic/subjects', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'course_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: course_manage',
      });
    }
    final courseId = request.url.queryParameters['courseId'] ?? '';
    final subjects = dataStore.listSubjects(courseId: courseId);
    return _jsonResponse(200, <String, dynamic>{
      'subjects': subjects,
    });
  });

  router.post('/api/v1/academic/subjects', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'course_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: course_manage',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    try {
      dataStore.createSubject(
        data['subjectId'] as String,
        data['courseId'] as String,
        data['name'] as String,
        data['description'] as String,
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'subjectId': data['subjectId'],
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  // Classes

  router.get('/api/v1/academic/classes', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'course_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: course_manage',
      });
    }
    final courseId = request.url.queryParameters['courseId'] ?? '';
    final subjectId = request.url.queryParameters['subjectId'] ?? '';
    final classes = dataStore.listClasses(courseId, subjectId);
    return _jsonResponse(200, <String, dynamic>{
      'classes': classes,
    });
  });

  router.post('/api/v1/academic/classes', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'course_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: course_manage',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    try {
      dataStore.createClass(
        data['classId'] as String,
        data['courseId'] as String,
        data['subjectId'] as String,
        data['name'] as String,
        data['description'] as String,
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'classId': data['classId'],
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  router.post('/api/v1/academic/enroll', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'user_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: user_access',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    try {
      dataStore.enrollUser(data['userId'] as String, data['classId'] as String);
      return _jsonResponse(200, <String, dynamic>{
        'success': true,
        'message': 'Matrícula realizada com sucesso.',
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  router.get('/api/v1/academic/enrollments', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'user_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: user_access',
      });
    }
    final enrollments = dataStore.listEnrollments(userId);
    return _jsonResponse(200, <String, dynamic>{
      'enrollments': enrollments,
    });
  });

  // Materials (expansão)

  router.get('/api/v1/materials', (Request request) {
    // Endpoint sem auth para compatibilidade RFW
    return _jsonResponse(200, <String, dynamic>{
      'materials': dataStore.listMaterials(),
    });
  });

  router.get('/api/v1/materials/<id>/tts/chunks', (Request request, String id) {
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'ID de material inválido.',
      });
    }

    final material = dataStore.findMaterialById(materialId);
    if (material == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Material não encontrado.',
      });
    }

    final html = material['htmlContent'] as String? ?? '';
    final chunks = dataStore.createTtsChunksFromHtml(html);

    return _jsonResponse(200, <String, dynamic>{
      'materialId': materialId,
      'totalChunks': chunks.length,
      'chunks': chunks,
      'voices': dataStore.getAvailableVoices(),
    });
  });

  router.get('/api/v1/materials/<id>', (Request request, String id) {
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'ID de material inválido.',
      });
    }

    final material = dataStore.findMaterialById(materialId);
    if (material == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Material não encontrado.',
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'materialId': materialId,
      'title': material['title'],
      'description': material['description'],
      'status': material['status'],
      'htmlContent': material['htmlContent'] ?? '',
    });
  });

  // Download do material acessível
  router.get('/api/v1/materials/<id>/download', (Request request, String id) async {
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'ID de material inválido.',
      });
    }

    final material = dataStore.findMaterialById(materialId);
    if (material == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Material não encontrado.',
      });
    }

    final format = request.url.queryParameters['format'] ?? 'html';

    return _jsonResponse(200, <String, dynamic>{
      'materialId': materialId,
      'format': format,
      'contentType': format == 'html'
          ? 'text/html'
          : 'application/octet-stream',
      'body': material['htmlContent'] as String? ?? '',
    });
  });

  router.post('/api/v1/materials', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'material_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: material_manage',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    try {
      // Cria versão do material
      dataStore.createMaterialVersion(
        (data['id'] as int?) ?? 0,
        data['versionType'] as String,
        data['metadata'] as Map<String, dynamic>,
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'materialId': data['id'],
        'versionType': data['versionType'],
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  router.get('/api/v1/materials/<id>/versions', (Request request, String id) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'material_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: material_access',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'ID de material inválido.',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'materialId': materialId,
      'versions': [],
    });
  });

  // Reviews

  router.post('/api/v1/reviews', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'review_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: review_access',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    try {
      dataStore.createReview(
        data['materialId'] as String,
        data['userId'] as String,
        data['comment'] as String,
        data['rating'] as String,
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'message': 'Avaliação submetida com sucesso.',
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  router.get('/api/v1/reviews', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'review_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: review_access',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'reviews': [],
    });
  });

  // Iniciar Revisão de uma Versão
  router.post('/api/v1/reviews/iniciar', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'review_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: review_access',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }
    try {
      final materialVersionId = data['materialVersionId'] as String?;
      if (materialVersionId == null || materialVersionId.isEmpty) {
        return _jsonResponse(400, <String, dynamic>{
          'error': 'materialVersionId é obrigatório',
        });
      }
      dataStore.createReview(
        materialVersionId,
        userId,
        'Revisão iniciada',
        'EM_ANDAMENTO',
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'message': 'Revisão iniciada com sucesso.',
        'status': 'EM_ANDAMENTO',
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  // Concluir Revisão (Aprovar / Reprovar / Solicitar Correção)
  router.post('/api/v1/reviews/<reviewId>/concluir', (Request request, String reviewId) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'review_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: review_access',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }
    try {
      final status = data['status'] as String? ?? 'APROVADO';
      dataStore.createReview(
        reviewId,
        userId,
        data['notes'] as String? ?? '',
        status,
      );
      return _jsonResponse(200, <String, dynamic>{
        'success': true,
        'message': 'Revisão concluída com status: $status.',
        'status': status,
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  // Certificates

  router.post('/api/v1/certificates', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'certificate_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: certificate_manage',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    try {
      dataStore.createCertificate(
        data['userId'] as String,
        data['materialId'] as String,
        data['certificateId'] as String,
        data['issuedAt'] as String,
        data['expiresAt'] as String,
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'certificateId': data['certificateId'],
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  router.get('/api/v1/certificates', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'certificate_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: certificate_access',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'certificates': [],
    });
  });

  // Accessibility requests

  router.post('/api/v1/accessibility-requests', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'user_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: user_manage',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    try {
      dataStore.createAccessibilityRequest(
        data['userId'] as String,
        data['materialId'] as String,
        data['requestType'] as String,
        data['description'] as String,
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'message': 'Solicitação de acessibilidade submetida.',
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'error': e.toString(),
      });
    }
  });

  router.get('/api/v1/accessibility-requests', (Request request) async {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final userId = request.url.queryParameters['userId'] ?? 'default';
    if (!dataStore.hasPermission(userId, 'user_access')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: user_access',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'accessibilityRequests': [],
    });
  });

  // Webhooks

  router.post('/api/v1/webhooks/bot-acess', (Request request) async {
    if (effectiveWebhookToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveWebhookToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    final externalJobId = _stringValue(data, 'externalJobId');
    final status = _stringValue(data, 'status');

    if (externalJobId == null ||
        externalJobId.isEmpty ||
        status == null ||
        status.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'externalJobId e status são obrigatórios',
      });
    }

    if (status != 'COMPLETED' && status != 'FAILED') {
      return _jsonResponse(400, <String, dynamic>{
        'error':
            'Status desconhecido ($status). Permitidos: COMPLETED, FAILED.',
      });
    }

    final job = dataStore.findJob(externalJobId);
    if (job == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Job externo não localizado',
      });
    }

    if (job['status'] == 'COMPLETED') {
      return _jsonResponse(200, <String, dynamic>{
        'success': true,
        'message': 'Job já concluído anteriormente; nenhuma alteração feita.',
      });
    }

    dataStore.completeJob(externalJobId, status);
    return _jsonResponse(200, <String, dynamic>{
        'success': true,
        'externalJobId': externalJobId,
        'status': status,
      });
    });

    // ==================== ADMIN ROUTES ====================

    // Institutions
    router.get('/api/v1/admin/institutions', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'instituicoes.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: instituicoes.gerenciar'});
      }
      return _jsonResponse(200, <String, dynamic>{'institutions': dataStore.listInstitutions()});
    });

    router.post('/api/v1/admin/institutions', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'instituicoes.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: instituicoes.gerenciar'});
      }
      final data = await _readJsonObject(request);
      if (data == null) {
        return _jsonResponse(400, <String, dynamic>{'error': 'Invalid or empty JSON object'});
      }
      dataStore.createInstitution(data);
      return _jsonResponse(201, <String, dynamic>{'success': true, 'id': data['id']});
    });

    // Campuses
    router.get('/api/v1/admin/campuses', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'campuses.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: campuses.gerenciar'});
      }
      final institutionId = int.tryParse(request.url.queryParameters['institutionId'] ?? '');
      return _jsonResponse(200, <String, dynamic>{'campuses': dataStore.listCampuses(institutionId: institutionId)});
    });

    router.post('/api/v1/admin/campuses', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'campuses.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: campuses.gerenciar'});
      }
      final data = await _readJsonObject(request);
      if (data == null) {
        return _jsonResponse(400, <String, dynamic>{'error': 'Invalid or empty JSON object'});
      }
      dataStore.createCampus(data);
      return _jsonResponse(201, <String, dynamic>{'success': true, 'id': data['id']});
    });

    // Departments
    router.get('/api/v1/admin/departments', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'departamentos.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: departamentos.gerenciar'});
      }
      final campusId = int.tryParse(request.url.queryParameters['campusId'] ?? '');
      return _jsonResponse(200, <String, dynamic>{'departments': dataStore.listDepartments(campusId: campusId)});
    });

    router.post('/api/v1/admin/departments', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'departamentos.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: departamentos.gerenciar'});
      }
      final data = await _readJsonObject(request);
      if (data == null) {
        return _jsonResponse(400, <String, dynamic>{'error': 'Invalid or empty JSON object'});
      }
      dataStore.createDepartment(data);
      return _jsonResponse(201, <String, dynamic>{'success': true, 'id': data['id']});
    });

    // Academic Periods
    router.get('/api/v1/admin/academic-periods', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'cursos.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: cursos.gerenciar'});
      }
      final institutionId = int.tryParse(request.url.queryParameters['institutionId'] ?? '');
      return _jsonResponse(200, <String, dynamic>{'academicPeriods': dataStore.listAcademicPeriods(institutionId: institutionId)});
    });

    router.post('/api/v1/admin/academic-periods', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'cursos.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: cursos.gerenciar'});
      }
      final data = await _readJsonObject(request);
      if (data == null) {
        return _jsonResponse(400, <String, dynamic>{'error': 'Invalid or empty JSON object'});
      }
      dataStore.createAcademicPeriod(data);
      return _jsonResponse(201, <String, dynamic>{'success': true, 'id': data['id']});
    });

    // Roles & Permissions
    router.get('/api/v1/admin/roles', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.gerenciar'});
      }
      return _jsonResponse(200, <String, dynamic>{'roles': dataStore.listRoles()});
    });

    router.get('/api/v1/admin/permissions', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.gerenciar'});
      }
      final module = request.url.queryParameters['module'];
      return _jsonResponse(200, <String, dynamic>{'permissions': dataStore.listPermissions(module: module)});
    });

    router.get('/api/v1/admin/role-permissions', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.gerenciar'});
      }
      final roleCode = request.url.queryParameters['roleCode'] ?? '';
      if (roleCode.isEmpty) {
        return _jsonResponse(400, <String, dynamic>{'error': 'roleCode é obrigatório'});
      }
      return _jsonResponse(200, <String, dynamic>{'permissions': dataStore.getRolePermissions(roleCode)});
    });

    router.post('/api/v1/admin/role-permissions', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.gerenciar'});
      }
      final data = await _readJsonObject(request);
      if (data == null) {
        return _jsonResponse(400, <String, dynamic>{'error': 'Invalid or empty JSON object'});
      }
      final roleCode = _stringValue(data, 'roleCode') ?? '';
      final permissionCode = _stringValue(data, 'permissionCode') ?? '';
      if (roleCode.isEmpty || permissionCode.isEmpty) {
        return _jsonResponse(400, <String, dynamic>{'error': 'roleCode e permissionCode são obrigatórios'});
      }
      dataStore.assignPermissionToRole(roleCode, permissionCode);
      return _jsonResponse(200, <String, dynamic>{'success': true});
    });

    router.delete('/api/v1/admin/role-permissions', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.gerenciar'});
      }
      final roleCode = request.url.queryParameters['roleCode'] ?? '';
      final permissionCode = request.url.queryParameters['permissionCode'] ?? '';
      if (roleCode.isEmpty || permissionCode.isEmpty) {
        return _jsonResponse(400, <String, dynamic>{'error': 'roleCode e permissionCode são obrigatórios'});
      }
      dataStore.revokePermissionFromRole(roleCode, permissionCode);
      return _jsonResponse(200, <String, dynamic>{'success': true});
    });

    // Users & User Roles
    router.get('/api/v1/admin/users', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.visualizar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.visualizar'});
      }
      return _jsonResponse(200, <String, dynamic>{'users': dataStore.listUsers()});
    });

    router.post('/api/v1/admin/users', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.criar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.criar'});
      }
      final data = await _readJsonObject(request);
      if (data == null) {
        return _jsonResponse(400, <String, dynamic>{'error': 'Invalid or empty JSON object'});
      }
      try {
        dataStore.createUserWithRoles(
          userId: _stringValue(data, 'userId') ?? 'default',
          name: _stringValue(data, 'name') ?? '',
          email: _stringValue(data, 'email') ?? '',
          passwordHash: _stringValue(data, 'passwordHash') ?? 'hashed_password',
          registrationNumber: _stringValue(data, 'registrationNumber') ?? '',
          roleCodes: (data['roleCodes'] as List?)?.cast<String>() ?? ['ALUNO'],
        );
        return _jsonResponse(201, <String, dynamic>{'success': true, 'userId': data['userId']});
      } catch (e) {
        return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
      }
    });

    router.get('/api/v1/admin/user-roles', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.visualizar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.visualizar'});
      }
      final targetUserId = request.url.queryParameters['targetUserId'] ?? '';
      if (targetUserId.isEmpty) {
        return _jsonResponse(400, <String, dynamic>{'error': 'targetUserId é obrigatório'});
      }
      return _jsonResponse(200, <String, dynamic>{'roles': dataStore.getAdminUserRoles(targetUserId)});
    });

    router.post('/api/v1/admin/user-roles', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.editar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.editar'});
      }
      final data = await _readJsonObject(request);
      if (data == null) {
        return _jsonResponse(400, <String, dynamic>{'error': 'Invalid or empty JSON object'});
      }
      final targetUserId = _stringValue(data, 'targetUserId') ?? '';
      final roleCode = _stringValue(data, 'roleCode') ?? '';
      if (targetUserId.isEmpty || roleCode.isEmpty) {
        return _jsonResponse(400, <String, dynamic>{'error': 'targetUserId e roleCode são obrigatórios'});
      }
      dataStore.assignRoleToUser(targetUserId, roleCode);
      return _jsonResponse(200, <String, dynamic>{'success': true});
    });

    router.delete('/api/v1/admin/user-roles', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'usuarios.editar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: usuarios.editar'});
      }
      final targetUserId = request.url.queryParameters['targetUserId'] ?? '';
      final roleCode = request.url.queryParameters['roleCode'] ?? '';
      if (targetUserId.isEmpty || roleCode.isEmpty) {
        return _jsonResponse(400, <String, dynamic>{'error': 'targetUserId e roleCode são obrigatórios'});
      }
      dataStore.revokeRoleFromUser(targetUserId, roleCode);
      return _jsonResponse(200, <String, dynamic>{'success': true});
    });

    // Audit Logs
    router.get('/api/v1/admin/audit-logs', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'auditoria.visualizar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: auditoria.visualizar'});
      }
      final limit = int.tryParse(request.url.queryParameters['limit'] ?? '100') ?? 100;
      final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
      return _jsonResponse(200, <String, dynamic>{'logs': dataStore.listAuditLogs(limit: limit, offset: offset)});
    });

    // Logs gerais (todos os logs de auditoria)
    router.get('/api/v1/logs', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'auditoria.visualizar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: auditoria.visualizar'});
      }
      return _jsonResponse(200, <String, dynamic>{
        'logs': dataStore.listAuditLogs(),
      });
    });

    // Export CSV de auditoria (LBI)
    router.get('/api/v1/admin/auditoria.csv', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'auditoria.visualizar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: auditoria.visualizar'});
      }
      final limit = int.tryParse(request.url.queryParameters['limit'] ?? '1000') ?? 1000;
      final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
      final logs = dataStore.listAuditLogs(limit: limit, offset: offset);
      final buffer = StringBuffer('userId;action;timestamp;details\n');
      for (final log in logs) {
        final details = (log['details'] as Map?)?.entries
                .map((e) => '${e.key}=${e.value}')
                .join(', ') ??
            '';
        buffer.writeln(
            '${log['userId'] ?? ''};${log['action'] ?? ''};${log['timestamp'] ?? ''};$details');
      }
      final filename = 'relatorio_auditoria_${DateTime.now().toIso8601String().substring(0, 10)}.csv';
      return Response.ok(
        buffer.toString(),
        headers: <String, String>{
          'content-type': 'text/csv; charset=utf-8',
          'content-disposition': 'attachment; filename="$filename"',
        },
      );
    });

    // Export CSV de materiais (reporte de acessibilidade/materiais)
    router.get('/api/v1/admin/materiais.csv', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'materiais.visualizar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: materiais.visualizar'});
      }
      final materials = dataStore.materialsList;
      final subjects = dataStore.listAllSubjects();
      final subjectsMap = <String, String>{};
      for (final s in subjects) {
        subjectsMap['${s['id']}'] = s['name'] as String;
      }
      final usersById = <String, Map<String, dynamic>>{};
      for (final u in dataStore.listUsers()) {
        usersById[u['id'].toString()] = u;
      }
      final allVersions = dataStore.materialVersionsList;
      final versionsCount = <String, int>{};
      for (final v in allVersions) {
        final matId = v['materialId']?.toString() ?? '';
        versionsCount[matId] = (versionsCount[matId] ?? 0) + 1;
      }
      final buffer = StringBuffer('id;title;subject;category;teacher;status;total_versions;created_at\n');
      for (final m in materials) {
        final id = m['id'].toString();
        final title = (m['title'] as String? ?? '').replaceAll(';', ' ');
        final subjectId = m['subject_id']?.toString();
        final subjectName = subjectId == null ? '' : (subjectsMap[subjectId] ?? '');
        final category = m['category'] as String? ?? 'OUTRO';
        final teacherId = m['teacher_user_id']?.toString();
        final teacherName = teacherId == null ? '' : (usersById[teacherId]?['name'] ?? '');
        final status = m['current_status'] as String? ?? 'AGUARDANDO_PROCESSAMENTO';
        final totalVersions = versionsCount[id] ?? 0;
        final createdAt = m['created_at'] as String? ?? '';
        buffer.writeln('$id;$title;$subjectName;$category;$teacherName;$status;$totalVersions;$createdAt');
      }
      final filename = 'relatorio_acessibilidade_materiais.csv';
      return Response.ok(
        buffer.toString(),
        headers: <String, String>{
          'content-type': 'text/csv; charset=utf-8',
          'content-disposition': 'attachment; filename="$filename"',
        },
      );
    });

    // Relatório de Conformidade Legal (LBI) - HTML
    router.get('/api/v1/admin/conformidade-lbi.html', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'auditoria.visualizar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: auditoria.visualizar'});
      }
      final totalMaterials = dataStore.materialsList.length;
      final approvedCount = dataStore.materialsList
          .where((m) => (m['current_status'] as String?) == 'APROVADO' || (m['current_status'] as String?) == 'PUBLICADO')
          .length;
      final totalSubjectsCovered = dataStore.listCourseSubjects().length;
      final totalRequests = dataStore.accessibilityRequestsList.length;
      final sampleMaterials = dataStore.materialsList
          .where((m) => (m['current_status'] as String?) == 'APROVADO' || (m['current_status'] as String?) == 'PUBLICADO' || (m['current_status'] as String?) == 'AGUARDANDO_REVISAO')
          .take(20)
          .toList();
      final html = StringBuffer();
      html.writeln('<html><head><title>Conformidade LBI</title></head><body>');
      html.writeln('<h1>Relatório de Conformidade com a Lei Brasileira de Inclusão (LBI)</h1>');
      html.writeln('<p>Data: ${DateTime.now().toIso8601String()}</p>');
      html.writeln('<ul>');
      html.writeln('<li>Total de materiais: $totalMaterials</li>');
      html.writeln('<li>Materiais aprovados/publicados: $approvedCount</li>');
      html.writeln('<li>Disciplinas cobertas: $totalSubjectsCovered</li>');
      html.writeln('<li>Total de solicitações de acessibilidade: $totalRequests</li>');
      html.writeln('</ul>');
      html.writeln('<h2>Materiais em destaque</h2>');
      html.writeln('<ul>');
      for (final m in sampleMaterials) {
        html.writeln('<li>${m['id']} - ${m['title']} (status: ${m['current_status']})</li>');
      }
      html.writeln('</ul>');
      html.writeln('</body></html>');
      return _jsonResponse(200, <String, dynamic>{
        'htmlReport': html.toString(),
      });
    });

    // Processing Jobs (bot-acess monitoring)
    router.get('/api/v1/admin/processing-jobs', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'processing_jobs.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: processing_jobs.gerenciar'});
      }
      return _jsonResponse(200, <String, dynamic>{'jobs': dataStore.listProcessingJobs()});
    });

    // Backups
    router.get('/api/v1/admin/backups', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'auditoria.visualizar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: auditoria.visualizar'});
      }
      return _jsonResponse(200, <String, dynamic>{'backups': dataStore.listBackups()});
    });

    router.post('/api/v1/admin/backups', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'auditoria.visualizar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: auditoria.visualizar'});
      }
      // Trigger backup via backup service
      dataStore.addBackup('manual_backup_${DateTime.now().millisecondsSinceEpoch}.sqlite', 1024 * 1024 * 50);
      return _jsonResponse(201, <String, dynamic>{'success': true, 'message': 'Backup iniciado'});
    });

    // System Config
    router.get('/api/v1/admin/system-config', (Request request) {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'configuracoes.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: configuracoes.gerenciar'});
      }
      return _jsonResponse(200, dataStore.getSystemConfig());
    });

    router.post('/api/v1/admin/system-config', (Request request) async {
      if (effectiveApiToken != null) {
        final authToken = request.headers['authorization'];
        if (authToken != 'Bearer $effectiveApiToken') {
          return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
        }
      }
      final userId = request.url.queryParameters['userId'] ?? 'default';
      if (!dataStore.hasPermission(userId, 'configuracoes.gerenciar')) {
        return _jsonResponse(403, <String, dynamic>{'error': 'Permissão negada: configuracoes.gerenciar'});
      }
      final data = await _readJsonObject(request);
      if (data == null) {
        return _jsonResponse(400, <String, dynamic>{'error': 'Invalid or empty JSON object'});
      }
      dataStore.updateSystemConfig(data);
      return _jsonResponse(200, <String, dynamic>{'success': true, 'config': dataStore.getSystemConfig()});
    });

    // ==================== ADMIN ROUTES END ====================

    // Notifications stream

    router.get('/api/v1/notifications/stream', (Request request) {
    if (effectiveApiToken != null) {
      final authToken = request.headers['authorization'];
      if (authToken != 'Bearer $effectiveApiToken') {
        return _jsonResponse(401, <String, dynamic>{
          'error': 'Não autorizado.',
        });
      }
    }

    final controller = StreamController<List<int>>();
    late final StreamSubscription<Map<String, dynamic>> sub;
    late final Timer heartbeat;

    controller.add(
      utf8.encode(
        'data: ${jsonEncode(<String, dynamic>{'type': 'CONNECTED', 'message': 'Canal de notificações conectado'})}\n\n',
      ),
    );

    sub = dataStore.notificationsStream.listen(
      (event) {
        if (!controller.isClosed) {
          controller.add(utf8.encode('data: ${jsonEncode(event)}\n\n'));
        }
      },
      onDone: () {
        heartbeat.cancel();
        if (!controller.isClosed) controller.close();
      },
    );

    heartbeat = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (controller.isClosed) {
        timer.cancel();
        return;
      }
      controller.add(utf8.encode(': keep-alive\n\n'));
    });

    controller.onCancel = () {
      heartbeat.cancel();
      sub.cancel();
    };

    return Response.ok(
      controller.stream,
      headers: const <String, String>{
        'content-type': 'text/event-stream; charset=utf-8',
        'cache-control': 'no-cache',
        'connection': 'keep-alive',
      },
    );
  });

  // ==================== PHASE 2: MATERIALS ROUTES ====================

  // Helper for unauthorized response
  Map<String, dynamic> unauthorizedResponse() => {
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      };

  // POST /api/v1/materials - Upload material (multipart/form-data)
  router.post('/api/v1/materials', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.enviar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para enviar materiais'});
    }
    try {
      final result = await materialUpload.handleUpload(request, identity);
      audit.add(
        userId: identity.user.id,
        action: 'MATERIAL_UPLOADED',
        resource: 'material',
        resourceId: result.material.id.toString(),
        details: {
          'title': result.material.title,
          'category': result.material.category,
          'version': result.version.versionNumber,
          'sha256': result.version.sha256Hash,
        },
      );
      return _jsonResponse(201, {
        'success': true,
        'material': result.material.toJson(),
        'version': result.version.toJson(),
      });
    } on UploadError catch (e) {
      return _jsonResponse(e.statusCode, {'success': false, 'error': 'upload_error', 'message': e.message});
    } catch (e) {
      return _jsonResponse(500, {'success': false, 'error': 'internal_error', 'message': 'Erro ao processar upload: $e'});
    }
  });

  // GET /api/v1/materials - List materials with filters
  router.get('/api/v1/materials', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para visualizar materiais'});
    }
    final status = request.url.queryParameters['status'];
    final subjectId = int.tryParse(request.url.queryParameters['subjectId'] ?? '');
    final classId = int.tryParse(request.url.queryParameters['classId'] ?? '');
    final teacherId = int.tryParse(request.url.queryParameters['teacherId'] ?? '');
    final limit = int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final items = materials.list(
      status: status,
      subjectId: subjectId,
      classId: classId,
      teacherUserId: teacherId,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'materials': items.map((m) => m.toJson()).toList(),
    });
  });

  // GET /api/v1/materials/<id> - Get material detail with scope check
  router.get('/api/v1/materials/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: identity.user.roles.contains('ALUNO'),
    );
    if (!check.allowed) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': check.reason ?? 'Sem acesso a este material'});
    }
    return _jsonResponse(200, {
      'success': true,
      'material': check.material!.toJson(includeContent: true),
    });
  });

  // GET /api/v1/materials/<id>/versions - List material versions
  router.get('/api/v1/materials/<id>/versions', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: false,
    );
    if (!check.allowed) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': check.reason ?? 'Sem acesso a este material'});
    }
    final versions = materials.versions(materialId);
    return _jsonResponse(200, {
      'success': true,
      'versions': versions.map((v) => v.toJson()).toList(),
    });
  });

  // GET /api/v1/materials/<id>/diff - Diff between versions (placeholder)
  router.get('/api/v1/materials/<id>/diff', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final v1 = int.tryParse(request.url.queryParameters['v1'] ?? '');
    final v2 = int.tryParse(request.url.queryParameters['v2'] ?? '');
    if (v1 == null || v2 == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'v1 e v2 são obrigatórios'});
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: false,
    );
    if (!check.allowed) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': check.reason ?? 'Sem acesso a este material'});
    }
    // TODO: Implement actual diff logic
    return _jsonResponse(200, {
      'success': true,
      'materialId': materialId,
      'v1': v1,
      'v2': v2,
      'diff': 'Diff functionality to be implemented',
    });
  });

  // POST /api/v1/materials/<id>/alt-texts/<versionId> - Update alt-text
  router.post('/api/v1/materials/<id>/alt-texts/<versionId>', (Request request, String id, String versionId) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.alt_texts')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para gerenciar alt-texts'});
    }
    final materialId = int.tryParse(id);
    final vid = int.tryParse(versionId);
    if (materialId == null || vid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body', 'message': 'Corpo inválido'});
    }
    final altTextId = int.tryParse(data['altTextId']?.toString() ?? '');
    final humanAlt = data['humanReviewedAlt'] as String?;
    final status = data['status'] as String?;
    if (altTextId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'altTextId é obrigatório'});
    }
    materials.updateAltText(
      altTextId: altTextId,
      humanReviewedAlt: humanAlt,
      status: status,
      reviewedByUserId: identity.user.id,
    );
    return _jsonResponse(200, {'success': true, 'message': 'Alt-text atualizado'});
  });

  // POST /api/v1/materials/<id>/feedback - Add feedback
  router.post('/api/v1/materials/<id>/feedback', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.roles.contains('ALUNO')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Apenas alunos podem enviar feedback'});
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: true,
    );
    if (!check.allowed) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': check.reason ?? 'Sem acesso a este material'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body', 'message': 'Corpo inválido'});
    }
    final issueType = data['issueType'] as String?;
    final description = data['description'] as String?;
    if (issueType == null || description == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'issueType e description são obrigatórios'});
    }
    final feedbackId = materials.addFeedback(
      materialId: materialId,
      studentUserId: identity.user.id,
      issueType: issueType,
      description: description,
    );
    audit.add(
      userId: identity.user.id,
      action: 'FEEDBACK_CREATED',
      resource: 'material_feedback',
      resourceId: feedbackId.toString(),
      details: {'materialId': materialId, 'issueType': issueType},
    );
    return _jsonResponse(201, {'success': true, 'feedbackId': feedbackId});
  });

  // POST /api/v1/materials/feedbacks/<feedbackId>/status - Update feedback status
  router.post('/api/v1/materials/feedbacks/<feedbackId>/status', (Request request, String feedbackId) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.feedbacks')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para gerenciar feedbacks'});
    }
    final fid = int.tryParse(feedbackId);
    if (fid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body', 'message': 'Corpo inválido'});
    }
    final status = data['status'] as String?;
    if (status == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'status é obrigatório'});
    }
    materials.updateFeedbackStatus(fid, status);
    return _jsonResponse(200, {'success': true, 'message': 'Status do feedback atualizado'});
  });

  // POST /api/v1/materials/bulk - Bulk actions on materials
  router.post('/api/v1/materials/bulk', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.bulk')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para ações em lote'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body', 'message': 'Corpo inválido'});
    }
    final materialIds = (data['materialIds'] as List?)?.map((e) => int.tryParse(e.toString()) ?? 0).where((e) => e > 0).toList() ?? [];
    final action = data['action'] as String?;
    if (materialIds.isEmpty || action == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'materialIds e action são obrigatórios'});
    }
    final affected = materials.bulkAction(
      materialIds: materialIds,
      action: action,
      actorId: identity.user.id,
    );
    audit.add(
      userId: identity.user.id,
      action: 'MATERIAL_BULK_${action.toUpperCase()}',
      resource: 'material',
      details: {'materialIds': materialIds, 'action': action, 'affected': affected},
    );
    return _jsonResponse(200, {'success': true, 'affected': affected});
  });

  // GET /api/v1/materials/<id>/download - Multi-format download
  router.get('/api/v1/materials/<id>/download', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final formatStr = request.url.queryParameters['format']?.toLowerCase() ?? 'html';
    final format = parseDownloadFormat(formatStr);
    if (format == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_format', 'message': 'Formato inválido. Use: html, txt, docx, pdf, pdf_ua, mp3, zip'});
    }
    final check = materialDownload.checkDownloadScope(
      materialId: materialId,
      userId: identity.user.id,
      format: format,
    );
    if (!check.allowed) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': check.reason ?? 'Sem acesso a este material'});
    }
    try {
      final (bytes, filename) = await materialDownload.generateDownload(materialId, format);
      return Response.ok(
        bytes,
        headers: {
          'content-type': format.contentType,
          'content-disposition': 'attachment; filename="$filename"',
        },
      );
    } on UnsupportedError catch (e) {
      return _jsonResponse(501, {'success': false, 'error': 'not_implemented', 'message': e.message});
    } catch (e) {
      return _jsonResponse(500, {'success': false, 'error': 'internal_error', 'message': 'Erro ao gerar download: $e'});
    }
  });

  // ==================== PHASE 2: REVIEWS ROUTES ====================

  // POST /api/v1/reviews/iniciar - Start a review
  router.post('/api/v1/reviews/iniciar', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para iniciar revisão'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body', 'message': 'Corpo inválido'});
    }
    final materialVersionId = int.tryParse(data['materialVersionId']?.toString() ?? '');
    final notes = data['notes'] as String?;
    if (materialVersionId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'materialVersionId é obrigatório'});
    }
    try {
      final review = reviewService.startReview(
        materialVersionId: materialVersionId,
        reviewerUserId: identity.user.id,
        notes: notes,
      );
      return _jsonResponse(201, {'success': true, 'review': review.toJson()});
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': e.message});
    } on StateError catch (e) {
      return _jsonResponse(409, {'success': false, 'error': 'conflict', 'message': e.message});
    } catch (e) {
      return _jsonResponse(500, {'success': false, 'error': 'internal_error', 'message': 'Erro ao iniciar revisão: $e'});
    }
  });

  // POST /api/v1/reviews/<id>/concluir - Conclude a review
  router.post('/api/v1/reviews/<id>/concluir', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para concluir revisão'});
    }
    final reviewId = int.tryParse(id);
    if (reviewId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body', 'message': 'Corpo inválido'});
    }
    final statusStr = data['status'] as String?;
    final notes = data['notes'] as String?;
    if (statusStr == null || notes == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'status e notes são obrigatórios'});
    }
    final status = ReviewStatus.fromString(statusStr);
    if (status == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_status', 'message': 'Status inválido. Use: EM_ANDAMENTO, APROVADO, REPROVADO, CORRECAO_SOLICITADA'});
    }
    try {
      final review = reviewService.concludeReview(
        reviewId: reviewId,
        status: status,
        notes: notes,
        actorId: identity.user.id,
      );
      return _jsonResponse(200, {'success': true, 'review': review.toJson()});
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': e.message});
    } on StateError catch (e) {
      return _jsonResponse(409, {'success': false, 'error': 'conflict', 'message': e.message});
    } catch (e) {
      return _jsonResponse(500, {'success': false, 'error': 'internal_error', 'message': 'Erro ao concluir revisão: $e'});
    }
  });

  // GET /api/v1/reviews - List reviews (queue/history)
  router.get('/api/v1/reviews', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para visualizar revisões'});
    }
    final status = request.url.queryParameters['status'];
    final reviewerId = int.tryParse(request.url.queryParameters['reviewerId'] ?? '');
    final limit = int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final reviewsList = reviewService.listReviews(
      status: status,
      reviewerId: reviewerId,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'reviews': reviewsList.map((r) => r.toJson()).toList(),
    });
  });

  // GET /api/v1/reviews/<id>/comentarios - List review comments
  router.get('/api/v1/reviews/<id>/comentarios', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para visualizar comentários'});
    }
    final reviewId = int.tryParse(id);
    if (reviewId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final comments = reviewService.listComments(reviewId);
    return _jsonResponse(200, {
      'success': true,
      'comments': comments.map((c) => c.toJson()).toList(),
    });
  });

  // POST /api/v1/reviews/<id>/comentarios - Add comment to review
  router.post('/api/v1/reviews/<id>/comentarios', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para comentar revisão'});
    }
    final reviewId = int.tryParse(id);
    if (reviewId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body', 'message': 'Corpo inválido'});
    }
    final pageOrSection = data['pageOrSection'] as String?;
    final comment = data['comment'] as String?;
    final severity = data['severity'] as String? ?? 'OBSERVACAO';
    if (comment == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'comment é obrigatório'});
    }
    reviewService.addComment(
      reviewId: reviewId,
      userId: identity.user.id,
      pageOrSection: pageOrSection,
      comment: comment,
      severity: severity,
    );
    return _jsonResponse(201, {'success': true, 'message': 'Comentário adicionado'});
  });

  // ==================== PHASE 2: ACCESSIBILITY REQUESTS ROUTES ====================

  // POST /api/v1/solicitacoes - Create accessibility request
  router.post('/api/v1/solicitacoes', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('solicitacoes.criar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para criar solicitações'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body', 'message': 'Corpo inválido'});
    }
    final materialId = int.tryParse(data['materialId']?.toString() ?? '');
    final priority = data['priority'] as String? ?? 'NORMAL';
    final specificNotes = data['specificNotes'] as String?;
    if (materialId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'materialId é obrigatório'});
    }
    try {
      final requestObj = reqNotifService.createRequest(
        materialId: materialId,
        requesterUserId: identity.user.id,
        priority: priority,
        specificNotes: specificNotes,
      );
      return _jsonResponse(201, {'success': true, 'request': requestObj.toJson()});
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': e.message});
    } catch (e) {
      return _jsonResponse(500, {'success': false, 'error': 'internal_error', 'message': 'Erro ao criar solicitação: $e'});
    }
  });

  // GET /api/v1/solicitacoes - List accessibility requests
  router.get('/api/v1/solicitacoes', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('solicitacoes.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para visualizar solicitações'});
    }
    final status = request.url.queryParameters['status'];
    final priority = request.url.queryParameters['priority'];
    final requesterId = int.tryParse(request.url.queryParameters['requesterId'] ?? '');
    final limit = int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final requests = reqNotifService.listRequests(
      status: status,
      priority: priority,
      requesterId: requesterId,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'requests': requests.map((r) => r.toJson()).toList(),
    });
  });

  // POST /api/v1/solicitacoes/<id>/status - Update request status
  router.post('/api/v1/solicitacoes/<id>/status', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('solicitacoes.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden', 'message': 'Sem permissão para gerenciar solicitações'});
    }
    final reqId = int.tryParse(id);
    if (reqId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body', 'message': 'Corpo inválido'});
    }
    final status = data['status'] as String?;
    final notes = data['notes'] as String?;
    if (status == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params', 'message': 'status é obrigatório'});
    }
    reqNotifService.updateRequestStatus(
      id: reqId,
      status: status,
      notes: notes,
    );
    return _jsonResponse(200, {'success': true, 'message': 'Status da solicitação atualizado'});
  });

  // ==================== PHASE 2: NOTIFICATIONS ROUTES ====================

  // GET /api/v1/notificacoes - List user notifications
  router.get('/api/v1/notificacoes', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final unreadOnly = request.url.queryParameters['unread'] == 'true';
    final limit = int.tryParse(request.url.queryParameters['limit'] ?? '50') ?? 50;
    final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final notifications = reqNotifService.listNotifications(
      userId: identity.user.id,
      unreadOnly: unreadOnly,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'notifications': notifications.map((n) => n.toJson()).toList(),
    });
  });

  // GET /api/v1/notificacoes/nao-lidas - Count unread notifications
  router.get('/api/v1/notificacoes/nao-lidas', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final count = reqNotifService.countUnread(identity.user.id);
    return _jsonResponse(200, {'success': true, 'unreadCount': count});
  });

  // POST /api/v1/notificacoes/<id>/ler - Mark notification as read
  router.post('/api/v1/notificacoes/<id>/ler', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final notificationId = int.tryParse(id);
    if (notificationId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id', 'message': 'ID inválido'});
    }
    reqNotifService.markAsRead(notificationId);
    return _jsonResponse(200, {'success': true, 'message': 'Marcada como lida'});
  });

  // POST /api/v1/notificacoes/ler-todas - Mark all as read
  router.post('/api/v1/notificacoes/ler-todas', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    reqNotifService.markAllAsRead(identity.user.id);
    return _jsonResponse(200, {'success': true, 'message': 'Todas marcadas como lidas'});
  });

  return router;
}

Future<Map<String, dynamic>?> _readJsonObject(Request request) async {
  final bodyText = await request.readAsString();
  if (bodyText.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(bodyText);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
  } on FormatException {
    return null;
  }
  return null;
}

Response _jsonResponse(int statusCode, Map<String, dynamic> body) {
  return Response(
    statusCode,
    body: jsonEncode(body),
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}