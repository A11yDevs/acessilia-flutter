import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../screens/screen_builders.dart';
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
  String? apiToken,
  String? webhookToken,
}) {
  final router = Router();
  final dataStore = store ?? AcessiliaStore();
  final effectiveApiToken =
      _configuredToken(apiToken ?? Platform.environment['SDUI_API_TOKEN']);
  final effectiveWebhookToken =
      _configuredToken(webhookToken ?? Platform.environment['SDUI_WEBHOOK_TOKEN']);

  // --- RFW SDUI Endpoints ---

  router.get('/health', (Request request) {
    const String commitHash = String.fromEnvironment('GIT_COMMIT_HASH', defaultValue: 'unknown');
    const String buildTime = String.fromEnvironment('BUILD_TIME', defaultValue: 'unknown');
    return _jsonResponse(200, <String, dynamic>{
      'status': 'ok',
      'service': 'acessilia-rfw-server',
      'commit': commitHash,
      'buildTime': buildTime,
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
        'error': 'Invalid or empty JSON object',
      });
    }

    final email = _stringValue(data, 'email')?.trim() ?? '';
    final password = _stringValue(data, 'password') ?? '';

    if (email.isEmpty || password.isEmpty || !email.contains('@')) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Informe um e-mail e uma senha válidos.',
      });
    }

    // Busca usuário pelo email para obter nome e role
    // Se não encontrar, usa fallback (compatível com testes)
    String userName = email.split('@').first;
    String userRole = 'DISCENTE';
    String userId = 'default';
    try {
      final user = dataStore.getUserByEmail(email);
      userName = user['name'] as String? ?? userName;
      userRole = user['roleCode'] as String? ?? userRole;
      userId = user['id'] as String? ?? userId;

      // Verifica senha
      final correctPassword = user['passwordHash'] == password;

      if (correctPassword) {
        return _jsonResponse(200, <String, dynamic>{
          'ok': true,
          'email': email,
          'userId': userId,
          'userName': userName,
          'role': userRole,
          'message': 'Autenticação bem-sucedida.',
        });
      } else {
        return _jsonResponse(401, <String, dynamic>{
          'ok': false,
          'message': 'E-mail ou senha inválidos.',
        });
      }
    } on Exception {
      // Usuário não encontrado — retorna 401 (nunca 500)
      return _jsonResponse(401, <String, dynamic>{
        'ok': false,
        'message': 'E-mail ou senha inválidos.',
      });
    }
  });

  // --- Acessilia Backend Endpoints (espelhando acessilia-ufg) ---

  // Autenticação e usuários

  router.post('/api/v1/auth/login', (Request request) async {
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }

    final email = _stringValue(data, 'email')?.trim() ?? '';
    final password = _stringValue(data, 'password') ?? '';

    if (email.isEmpty || password.isEmpty || !email.contains('@')) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Informe um e-mail e uma senha válidos.',
      });
    }

    // Busca usuário pelo email
    try {
      final user = dataStore.getUserByEmail(email);
      // Verifica se a senha corresponde
      final correctPassword = user['passwordHash'] == password;

      if (correctPassword) {
        final userName = user['name'] as String? ?? email.split('@').first;
        return _jsonResponse(200, <String, dynamic>{
          'ok': true,
          'userId': user['id'],
          'email': email,
          'userName': userName,
          'role': user['roleCode'],
          'message': 'Autenticação bem-sucedida.',
        });
      } else {
        return _jsonResponse(401, <String, dynamic>{
          'ok': false,
          'message': 'E-mail ou senha inválidos.',
        });
      }
    } on Exception {
      // Usuário não encontrado ou senha incorreta — retorna 401 (nunca 500)
      return _jsonResponse(401, <String, dynamic>{
        'ok': false,
        'message': 'E-mail ou senha inválidos.',
      });
    }
  });

  router.get('/api/v1/auth/me', (Request request) async {
    final userId = request.url.queryParameters['userId'] ?? 'default';
    final user = dataStore.getUser(userId);
    return _jsonResponse(200, <String, dynamic>{
      'userId': userId,
      'name': user['name'],
      'email': user['email'],
      'role': user['roleCode'],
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
  router.post('/api/v1/reviews/:reviewId/concluir', (Request request) async {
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
    final reviewId = request.pathParameters['reviewId'] as String?;
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Invalid or empty JSON object',
      });
    }
    try {
      final status = data['status'] as String? ?? 'APROVADO';
      dataStore.createReview(
        reviewId ?? '',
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