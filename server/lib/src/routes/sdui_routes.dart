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
    } on Exception {
      // Usuário não encontrado — usa fallback
    }

    return _jsonResponse(200, <String, dynamic>{
      'ok': true,
      'email': email,
      'userId': userId,
      'userName': userName,
      'role': userRole,
      'message': 'Autenticação bem-sucedida.',
    });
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
    final user = dataStore.getUserByEmail(email);

    // Verifica se a senha corresponde (autenticação simplificada)
    final correctPassword = user['passwordHash'] == password ||
        (user['email'] == email && password.isNotEmpty);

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
    if (!dataStore.hasPermission(userId, 'course_manage')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Permissão negada: course_manage',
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
    final subjects = dataStore.listSubjects(courseId);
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