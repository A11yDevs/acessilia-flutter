part of 'sdui_routes.dart';

// Rotas acadêmicas: instituições, departamentos, cursos, disciplinas e períodos.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas acadêmicas: instituições, departamentos, cursos, disciplinas e períodos.
void _registerAcademicRoutes(_SduiContext c) {
  final router = c.router;
  final db = c.db;
  final academic = c.academic;
  final admin = c.admin;
  final unauthorizedResponse = c.unauthorizedResponse;

  // ==================== PHASE 3: ACADEMIC ROUTES ====================

  // Institutions
  router.get('/api/v1/academic/institutions', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.visualizar') ||
        identity.user.can('instituicoes.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar instituições',
      });
    }
    final institutions = academic.listInstitutions();
    return _jsonResponse(200, {'success': true, 'institutions': institutions});
  });

  router.post('/api/v1/academic/institutions', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('instituicoes.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar instituições',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    // Etapa 11: esta rota criava um CURSO (cópia da rota de cursos,
    // com cast direto que virava 500 em corpo inválido). Instituição
    // é code/name (+ tradeName/cnpj/status opcionais), como no admin.
    final code = (_stringValue(data, 'code') ?? '').trim();
    final name = (_stringValue(data, 'name') ?? '').trim();
    if (code.isEmpty || name.isEmpty) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe o código e o nome da instituição.',
        'field': code.isEmpty ? 'code' : 'name',
      });
    }
    final status = _stringValue(data, 'status')?.trim().toUpperCase();
    if (status != null &&
        status.isNotEmpty &&
        status != 'ACTIVE' &&
        status != 'INACTIVE' &&
        status != 'ATIVO' &&
        status != 'INATIVO') {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Status inválido. Use ACTIVE ou INACTIVE.',
        'field': 'status',
      });
    }
    final duplicate = db.db.select(
      'SELECT id FROM institutions WHERE code = ?',
      [code],
    );
    if (duplicate.isNotEmpty) {
      return _jsonResponse(409, {
        'success': false,
        'error': 'code_already_exists',
        'message': 'Já existe uma instituição com esse código.',
        'field': 'code',
      });
    }
    try {
      final id = admin.createInstitution(
        code: code,
        name: name,
        isActive: data['isActive'] is bool ? data['isActive'] as bool : true,
        status: (status == null || status.isEmpty) ? null : status,
        tradeName: _stringValue(data, 'tradeName'),
        cnpj: _stringValue(data, 'cnpj'),
      );
      return _jsonResponse(201, {'success': true, 'id': id});
    } catch (_) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message':
            'Não foi possível criar a instituição. Confira os dados.',
      });
    }
  });

  // Departments
  router.get('/api/v1/academic/departments', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('disciplinas.visualizar') ||
        identity.user.can('departamentos.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar departamentos',
      });
    }
    final campusId = int.tryParse(
      request.url.queryParameters['campusId'] ?? '',
    );
    final departments = academic.listDepartments(campusId: campusId);
    return _jsonResponse(200, {'success': true, 'departments': departments});
  });

  // Courses

  router.get('/api/v1/academic/courses/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.visualizar') ||
        identity.user.can('materiais.visualizar') ||
        identity.user.can('usuarios.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar cursos',
      });
    }
    final courseId = int.tryParse(id);
    if (courseId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final course = academic.findCourseById(courseId);
    if (course == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Curso não encontrado',
      });
    }
    return _jsonResponse(200, {'success': true, 'course': course.toJson()});
  });

  router.put('/api/v1/academic/courses/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar cursos',
      });
    }
    final courseId = int.tryParse(id);
    if (courseId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.updateCourse(
      courseId,
      code: data['code'] as String?,
      name: data['name'] as String?,
      modality: data['modality'] as String?,
      durationSemesters: int.tryParse(
        data['durationSemesters']?.toString() ?? '',
      ),
      status: data['status'] as String?,
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/academic/courses/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar cursos',
      });
    }
    final courseId = int.tryParse(id);
    if (courseId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    academic.deleteCourse(courseId);
    return _jsonResponse(200, {'success': true});
  });

  // Subjects

  // Curriculum Matrix
  router.get('/api/v1/academic/course-subjects', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.visualizar') ||
        identity.user.can('disciplinas.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar a matriz curricular',
      });
    }
    final courseId = int.tryParse(
      request.url.queryParameters['courseId'] ?? '',
    );
    final subjectId = int.tryParse(
      request.url.queryParameters['subjectId'] ?? '',
    );
    final items = academic.listCourseSubjects(
      courseId: courseId,
      subjectId: subjectId,
    );
    return _jsonResponse(200, {
      'success': true,
      'items': items.map((i) => i.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/course-subjects', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar matriz curricular',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final id = academic.addCourseSubject(
      courseId: int.tryParse(data['courseId']?.toString() ?? '') ?? 0,
      subjectId: int.tryParse(data['subjectId']?.toString() ?? '') ?? 0,
      recommendedSemester:
          int.tryParse(data['recommendedSemester']?.toString() ?? '1') ?? 1,
      isMandatory: data['isMandatory'] as bool? ?? true,
    );
    return _jsonResponse(201, {'success': true, 'id': id});
  });

  // Academic Periods
  router.get('/api/v1/academic/periods', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar períodos',
      });
    }
    final institutionId = int.tryParse(
      request.url.queryParameters['institutionId'] ?? '',
    );
    final isActiveStr = request.url.queryParameters['isActive'];
    final isActive = isActiveStr == null ? null : isActiveStr == 'true';
    final periods = academic.listPeriods(
      institutionId: institutionId,
      isActive: isActive,
    );
    return _jsonResponse(200, {
      'success': true,
      'periods': periods.map((p) => p.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/periods', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar períodos',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final id = academic.createPeriod(
      institutionId: int.tryParse(data['institutionId']?.toString() ?? '') ?? 0,
      code: data['code'] as String,
      startDate:
          DateTime.tryParse(data['startDate'] as String? ?? '') ??
          DateTime.now(),
      endDate:
          DateTime.tryParse(data['endDate'] as String? ?? '') ??
          DateTime.now().add(const Duration(days: 180)),
      isActive: data['isActive'] as bool? ?? false,
    );
    return _jsonResponse(201, {'success': true, 'id': id});
  });
}
