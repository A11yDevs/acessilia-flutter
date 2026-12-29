part of 'sdui_routes.dart';

// Rotas acadêmicas legadas (cursos, disciplinas, turmas, matrículas).
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas acadêmicas legadas (cursos, disciplinas, turmas, matrículas).
void _registerAcademicLegacyRoutes(_SduiContext c) {
  final router = c.router;
  final academic = c.academic;
  final scopedSubjects = c.scopedSubjects;
  final scopedClasses = c.scopedClasses;

  // Academics

  router.get('/api/v1/academic/courses', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    final user = identity?.user;
    if (user?.can('cursos.visualizar') != true &&
        user?.can('materiais.visualizar') != true &&
        user?.can('usuarios.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final courses = academic.listCourses(
      departmentId: int.tryParse(
        request.url.queryParameters['departmentId'] ?? '',
      ),
      status: request.url.queryParameters['status'],
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'courses': courses.map((c) => c.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/courses', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('cursos.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }

    try {
      final courseId = academic.createCourse(
        departmentId: int.tryParse(data['departmentId']?.toString() ?? '') ?? 1,
        code:
            _stringValue(data, 'code') ?? _stringValue(data, 'courseId') ?? '',
        name: _stringValue(data, 'name') ?? '',
        modality: _stringValue(data, 'modality') ?? 'PRESENCIAL',
        durationSemesters:
            int.tryParse(data['durationSemesters']?.toString() ?? '') ?? 8,
        status: _stringValue(data, 'status') ?? 'ACTIVE',
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'id': courseId,
        'courseId': courseId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  router.get('/api/v1/academic/subjects', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('disciplinas.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final departmentId = int.tryParse(
      request.url.queryParameters['departmentId'] ?? '',
    );
    // Mesmo escopo da tela subjects: permissão sozinha não entrega o
    // catálogo inteiro a aluno/professor sem vínculo.
    final subjects = scopedSubjects(
      identity!.user,
      departmentId: departmentId,
      status: request.url.queryParameters['status'],
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'subjects': subjects.map((s) => s.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/subjects', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('disciplinas.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }

    try {
      final subjectId = academic.createSubject(
        departmentId: int.tryParse(data['departmentId']?.toString() ?? '') ?? 1,
        code:
            _stringValue(data, 'code') ?? _stringValue(data, 'subjectId') ?? '',
        name: _stringValue(data, 'name') ?? '',
        description: _stringValue(data, 'description'),
        workloadHours:
            int.tryParse(data['workloadHours']?.toString() ?? '') ?? 60,
        status: _stringValue(data, 'status') ?? 'ACTIVE',
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'id': subjectId,
        'subjectId': subjectId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  // Classes

  router.get('/api/v1/academic/classes', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('turmas.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final courseId = int.tryParse(
      request.url.queryParameters['courseId'] ?? '',
    );
    final subjectId = int.tryParse(
      request.url.queryParameters['subjectId'] ?? '',
    );
    final academicPeriodId = int.tryParse(
      request.url.queryParameters['academicPeriodId'] ?? '',
    );
    // Mesmo escopo da tela classes/disciplinas: permissão sozinha
    // não enumera turma alheia por subjectId/courseId, nem sem filtro.
    final classes = scopedClasses(
      identity!.user,
      courseId: courseId,
      subjectId: subjectId,
      academicPeriodId: academicPeriodId,
      status: request.url.queryParameters['status'],
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'classes': classes.map((c) => c.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/classes', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('turmas.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }

    try {
      final classId = academic.createClass(
        courseId: int.tryParse(data['courseId']?.toString() ?? '') ?? 1,
        subjectId: int.tryParse(data['subjectId']?.toString() ?? '') ?? 1,
        academicPeriodId:
            int.tryParse(data['academicPeriodId']?.toString() ?? '') ?? 1,
        code: _stringValue(data, 'code') ?? _stringValue(data, 'classId') ?? '',
        location: _stringValue(data, 'location'),
        scheduleDescription:
            _stringValue(data, 'scheduleDescription') ??
            _stringValue(data, 'description'),
        status: _stringValue(data, 'status') ?? 'ACTIVE',
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'id': classId,
        'classId': classId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  router.post('/api/v1/academic/enroll', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }
    final studentUserId =
        int.tryParse(
          (data['studentUserId'] ?? data['userId'])?.toString() ?? '',
        ) ??
        identity.user.id;
    // Matrícula própria é permitida; matricular outra pessoa exige permissão.
    if (studentUserId != identity.user.id &&
        !identity.user.can('usuarios.visualizar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }

    try {
      final enrollmentId = academic.enrollStudent(
        classId: int.tryParse(data['classId']?.toString() ?? '') ?? 0,
        studentUserId: studentUserId,
      );
      return _jsonResponse(200, <String, dynamic>{
        'success': true,
        'message': 'Matrícula realizada com sucesso.',
        'id': enrollmentId,
        'enrollmentId': enrollmentId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  router.get('/api/v1/academic/enrollments', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
    }
    final requestedUserId = int.tryParse(
      request.url.queryParameters['studentUserId'] ?? '',
    );
    if (requestedUserId != null &&
        requestedUserId != identity.user.id &&
        !identity.user.can('usuarios.visualizar')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final classId = int.tryParse(request.url.queryParameters['classId'] ?? '');
    final enrollments = academic.listEnrollments(
      studentUserId: requestedUserId ?? identity.user.id,
      classId: classId,
      status: request.url.queryParameters['status'],
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'enrollments': enrollments.map((e) => e.toJson()).toList(),
    });
  });

  // Materials (expansão)
}
