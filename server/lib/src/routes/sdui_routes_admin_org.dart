part of 'sdui_routes.dart';

// Rotas admin legadas: instituições, campi, departamentos e períodos.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas admin legadas: instituições, campi, departamentos e períodos.
void _registerAdminOrgRoutes(_SduiContext c) {
  final router = c.router;
  final academic = c.academic;
  final admin = c.admin;
  final parseBrDate = c.parseBrDate;
  final resolveNamedId = c.resolveNamedId;

  // ==================== ADMIN ROUTES ====================

  // Institutions
  router.get('/api/v1/admin/institutions', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('instituicoes.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final isActiveStr = request.url.queryParameters['isActive'];
    final isActive = isActiveStr == null ? null : isActiveStr == 'true';
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'institutions': admin
          .listInstitutions(isActive: isActive)
          .map((i) => i.toJson())
          .toList(),
    });
  });

  router.post('/api/v1/admin/institutions', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('instituicoes.gerenciar') != true) {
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
    final id = admin.createInstitution(
      code: _stringValue(data, 'code') ?? '',
      name: _stringValue(data, 'name') ?? '',
      isActive: data['isActive'] as bool? ?? true,
      status: _stringValue(data, 'status'),
      tradeName: _stringValue(data, 'tradeName'),
      cnpj: _stringValue(data, 'cnpj'),
    );
    return _jsonResponse(201, <String, dynamic>{
      'success': true,
      'id': id.toString(),
    });
  });

  // Campuses
  router.get('/api/v1/admin/campuses', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('campuses.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final institutionId = int.tryParse(
      request.url.queryParameters['institutionId'] ?? '',
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'campuses': admin
          .listCampuses(institutionId: institutionId)
          .map((c) => c.toJson())
          .toList(),
    });
  });

  router.post('/api/v1/admin/campuses', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('campuses.gerenciar') != true) {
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
    final institutionId =
        resolveNamedId('institutions', data['institutionName']) ??
        _intValue(data, 'institutionId');
    if (institutionId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Instituição não encontrada. Confira o nome ou código.',
      });
    }
    final id = admin.createCampus(
      institutionId: institutionId,
      code: _stringValue(data, 'code') ?? '',
      name: _stringValue(data, 'name') ?? '',
      city: _stringValue(data, 'city') ?? '',
      state: _stringValue(data, 'state') ?? '',
      isActive: data['isActive'] as bool? ?? true,
      status: _stringValue(data, 'status'),
    );
    return _jsonResponse(201, <String, dynamic>{
      'success': true,
      'id': id.toString(),
    });
  });

  // Departments
  router.get('/api/v1/admin/departments', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('departamentos.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final campusId = int.tryParse(
      request.url.queryParameters['campusId'] ?? '',
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'departments': admin
          .listDepartments(campusId: campusId)
          .map((d) => d.toJson())
          .toList(),
    });
  });

  router.post('/api/v1/admin/departments', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('departamentos.gerenciar') != true) {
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
    final campusId =
        resolveNamedId('campuses', data['campusName']) ??
        _intValue(data, 'campusId');
    if (campusId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Campus não encontrado. Confira o nome ou código.',
      });
    }
    final id = admin.createDepartment(
      campusId: campusId,
      code: _stringValue(data, 'code') ?? '',
      name: _stringValue(data, 'name') ?? '',
      isActive: data['isActive'] as bool? ?? true,
      status: _stringValue(data, 'status'),
    );
    return _jsonResponse(201, <String, dynamic>{
      'success': true,
      'id': id.toString(),
    });
  });

  // Academic Periods
  router.get('/api/v1/admin/academic-periods', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('cursos.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final institutionId = int.tryParse(
      request.url.queryParameters['institutionId'] ?? '',
    );
    return _jsonResponse(200, <String, dynamic>{
      'academicPeriods': academic
          .listPeriods(institutionId: institutionId)
          .map((p) => p.toJson())
          .toList(),
    });
  });

  router.post('/api/v1/admin/academic-periods', (Request request) async {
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
    final institutionId =
        resolveNamedId('institutions', data['institutionName']) ??
        _intValue(data, 'institutionId');
    if (institutionId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Instituição não encontrada. Confira o nome ou código.',
      });
    }
    final startDate = parseBrDate(data['startDate']?.toString());
    final endDate = parseBrDate(data['endDate']?.toString());
    if (startDate == null || endDate == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Informe as datas no formato dia/mês/ano.',
      });
    }
    if (endDate.isBefore(startDate)) {
      return _jsonResponse(400, <String, dynamic>{
        'error':
            'A data de término é anterior à data de início. '
            'Corrija a data de término.',
      });
    }
    final id = academic.createPeriod(
      institutionId: institutionId,
      code: _stringValue(data, 'code') ?? '',
      startDate: startDate,
      endDate: endDate,
      isActive: data['isActive'] as bool? ?? false,
    );
    return _jsonResponse(201, <String, dynamic>{
      'success': true,
      'id': id.toString(),
    });
  });
}
