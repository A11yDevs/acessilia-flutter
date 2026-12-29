part of 'sdui_routes.dart';

// Rotas acadêmicas: turmas, professores, matrículas, monitores, perfis e preferências.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas acadêmicas: turmas, professores, matrículas, monitores, perfis e preferências.
void _registerAcademicClassRoutes(_SduiContext c) {
  final router = c.router;
  final db = c.db;
  final academic = c.academic;
  final unauthorizedResponse = c.unauthorizedResponse;

  // Classes

  router.get('/api/v1/academic/classes/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    // O detalhe lista alunos e docentes com e-mail: só quem pode
    // ver usuários, ou docente/monitor da própria turma.
    final linkedToClass = db.db.select(
      'SELECT 1 FROM class_teachers WHERE class_id = ? AND teacher_user_id = ? '
      'UNION SELECT 1 FROM class_monitors WHERE class_id = ? '
      "AND monitor_user_id = ? AND status = 'ACTIVE'",
      [classId, identity.user.id, classId, identity.user.id],
    ).isNotEmpty;
    if (!identity.user.can('usuarios.visualizar') && !linkedToClass) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para ver os participantes desta turma',
      });
    }
    final detail = academic.getClassDetail(classId);
    if (detail == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Turma não encontrada',
      });
    }
    return _jsonResponse(200, {'success': true, 'class': detail.toJson()});
  });

  router.put('/api/v1/academic/classes/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.updateClass(
      classId,
      code: data['code'] as String?,
      location: data['location'] as String?,
      scheduleDescription: data['scheduleDescription'] as String?,
      status: data['status'] as String?,
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/academic/classes/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    academic.deleteClass(classId);
    return _jsonResponse(200, {'success': true});
  });

  // Class Teachers
  router.post('/api/v1/academic/classes/<id>/teachers', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.assignTeacherToClass(
      classId: classId,
      teacherUserId: int.tryParse(data['teacherUserId']?.toString() ?? '') ?? 0,
      roleInClass: data['roleInClass'] as String? ?? 'TITULAR',
    );
    return _jsonResponse(201, {'success': true});
  });

  router.delete('/api/v1/academic/classes/<id>/teachers/<teacherId>', (
    Request request,
    String id,
    String teacherId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.gerenciar') ||
        identity.user.can('turmas.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    final tid = int.tryParse(teacherId);
    if (classId == null || tid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    academic.removeTeacherFromClass(classId, tid);
    return _jsonResponse(200, {'success': true});
  });

  // Enrollments

  router.delete('/api/v1/academic/enroll', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final classId = int.tryParse(data['classId']?.toString() ?? '');
    final studentUserId = int.tryParse(data['studentUserId']?.toString() ?? '');
    if (classId == null || studentUserId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params'});
    }
    // Desmatricular a si mesmo é permitido; outra pessoa, só quem
    // gerencia usuários/turmas (espelha o POST /enroll).
    if (studentUserId != identity.user.id &&
        !identity.user.can('usuarios.visualizar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para desmatricular outra pessoa',
      });
    }
    academic.unenrollStudent(classId, studentUserId);
    return _jsonResponse(200, {
      'success': true,
      'message': 'Matrícula removida',
    });
  });

  // Monitors
  router.post('/api/v1/academic/classes/<id>/monitors', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.assignMonitor(
      classId: classId,
      monitorUserId: int.tryParse(data['monitorUserId']?.toString() ?? '') ?? 0,
      assignedByUserId: identity.user.id,
    );
    return _jsonResponse(201, {'success': true});
  });

  // Teacher Profiles
  router.get('/api/v1/academic/teacher-profiles', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('usuarios.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar perfis docentes',
      });
    }
    final departmentId = int.tryParse(
      request.url.queryParameters['departmentId'] ?? '',
    );
    final profiles = academic.listTeacherProfiles(departmentId: departmentId);
    return _jsonResponse(200, {
      'success': true,
      'profiles': profiles.map((p) => p.toJson()).toList(),
    });
  });

  router.get('/api/v1/academic/teacher-profiles/<userId>', (
    Request request,
    String userId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final uid = int.tryParse(userId);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    if (uid != identity.user.id && !identity.user.can('usuarios.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar perfis docentes',
      });
    }
    final profile = academic.getTeacherProfile(uid);
    if (profile == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Perfil docente não encontrado',
      });
    }
    return _jsonResponse(200, {'success': true, 'profile': profile.toJson()});
  });

  router.post('/api/v1/academic/teacher-profiles', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar perfis',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.createOrUpdateTeacherProfile(
      userId: int.tryParse(data['userId']?.toString() ?? '') ?? 0,
      departmentId: int.tryParse(data['departmentId']?.toString() ?? '') ?? 0,
      academicTitle: data['academicTitle'] as String?,
      officeLocation: data['officeLocation'] as String?,
    );
    return _jsonResponse(201, {'success': true});
  });

  // Student Profiles
  router.get('/api/v1/academic/student-profiles', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('usuarios.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar perfis de alunos',
      });
    }
    final courseId = int.tryParse(
      request.url.queryParameters['courseId'] ?? '',
    );
    final profiles = academic.listStudentProfiles(courseId: courseId);
    return _jsonResponse(200, {
      'success': true,
      'profiles': profiles.map((p) => p.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/student-profiles', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar perfis',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.createOrUpdateStudentProfile(
      userId: int.tryParse(data['userId']?.toString() ?? '') ?? 0,
      courseId: int.tryParse(data['courseId']?.toString() ?? '') ?? 0,
      entryPeriodId: int.tryParse(data['entryPeriodId']?.toString() ?? '') ?? 0,
      currentSemester:
          int.tryParse(data['currentSemester']?.toString() ?? '1') ?? 1,
    );
    return _jsonResponse(201, {'success': true});
  });

  // Accessibility Preferences
  router.get('/api/v1/academic/accessibility-preferences/<userId>', (
    Request request,
    String userId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final uid = int.tryParse(userId);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    // Preferência de acessibilidade alheia é dado sensível: só a
    // própria, ou gestor/revisor/admin com a permissão de leitura
    // (o ALUNO também tem a permissão, mas para as próprias).
    final canReadOthers =
        identity.user.can('preferencias_acessibilidade.visualizar') &&
        (identity.user.isAdmin ||
            identity.user.roles.contains('GESTOR_ACESSIBILIDADE') ||
            identity.user.roles.contains('REVISOR'));
    if (uid != identity.user.id && !canReadOthers) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para ver preferências de outra pessoa',
      });
    }
    final prefs = academic.getAccessibilityPreferences(uid);
    return _jsonResponse(200, {'success': true, 'preferences': prefs});
  });

  router.post('/api/v1/academic/accessibility-preferences/<userId>', (
    Request request,
    String userId,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final uid = int.tryParse(userId);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    // Espelha o GET: o ALUNO também tem a permissão de editar, mas
    // só as próprias. Alterar as de outra pessoa exige a permissão
    // E papel de gestão/revisão (gestor/revisor só com delegação da
    // permissão de editar, que o seed não lhes dá).
    final canEditOthers =
        identity.user.can('preferencias_acessibilidade.editar') &&
        (identity.user.isAdmin ||
            identity.user.roles.contains('GESTOR_ACESSIBILIDADE') ||
            identity.user.roles.contains('REVISOR'));
    if (uid != identity.user.id && !canEditOthers) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para alterar preferências de outra pessoa',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.saveAccessibilityPreferences(
      userId: uid,
      preferredFormat: data['preferredFormat'] as String? ?? 'html',
      neededAssistiveTech: data['neededAssistiveTech'] as String?,
      authorizedObservations: data['authorizedObservations'] as String?,
    );
    return _jsonResponse(200, {'success': true});
  });
}
