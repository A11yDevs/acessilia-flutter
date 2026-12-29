part of 'sdui_routes.dart';

// Rotas admin (atualização/remoção e vínculos).
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas admin (atualização/remoção e vínculos).
void _registerAdminRoutes(_SduiContext c) {
  final router = c.router;
  final users = c.users;
  final audit = c.audit;
  final hasher = c.hasher;
  final sessions = c.sessions;
  final academic = c.academic;
  final admin = c.admin;
  final passwordRejection = c.passwordRejection;
  final preHashedRejection = c.preHashedRejection;
  final unknownRoleCodes = c.unknownRoleCodes;
  final unknownRolesRejection = c.unknownRolesRejection;
  final parseBrDate = c.parseBrDate;
  final resolveNamedId = c.resolveNamedId;
  final unauthorizedResponse = c.unauthorizedResponse;

  // ==================== PHASE 3: ADMIN ROUTES ====================

  // Institutions (Admin)

  router.put('/api/v1/admin/institutions/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'instituicoes.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final instId = int.tryParse(id);
    if (instId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updateInstitution(
      instId,
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      isActive: data['isActive'] as bool?,
      status: _stringValue(data, 'status'),
      tradeName: _stringValue(data, 'tradeName'),
      cnpj: _stringValue(data, 'cnpj'),
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/institutions/<id>', (
    Request request,
    String id,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'instituicoes.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final instId = int.tryParse(id);
    if (instId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.deleteInstitution(instId);
    return _jsonResponse(200, {'success': true});
  });

  // Campuses (Admin)

  router.put('/api/v1/admin/campuses/<id>', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'campuses.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final campusId = int.tryParse(id);
    if (campusId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updateCampus(
      campusId,
      institutionId:
          resolveNamedId('institutions', data['institutionName']) ??
          _intValue(data, 'institutionId'),
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      city: _stringValue(data, 'city'),
      state: _stringValue(data, 'state'),
      isActive: data['isActive'] as bool?,
      status: _stringValue(data, 'status'),
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/campuses/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('campuses.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar campi',
      });
    }
    final campusId = int.tryParse(id);
    if (campusId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.deleteCampus(campusId);
    return _jsonResponse(200, {'success': true});
  });

  // Departments (Admin)

  router.put('/api/v1/admin/departments/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'departamentos.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final deptId = int.tryParse(id);
    if (deptId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updateDepartment(
      deptId,
      campusId:
          resolveNamedId('campuses', data['campusName']) ??
          _intValue(data, 'campusId'),
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      isActive: data['isActive'] as bool?,
      status: _stringValue(data, 'status'),
    );
    return _jsonResponse(200, {'success': true});
  });

  // Academic Periods (Admin) — the edit form submits here via PUT;
  // only POST existed before, so editing a period could never save.
  router.put('/api/v1/admin/academic-periods/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'cursos.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final periodId = int.tryParse(id);
    if (periodId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    // Mesma validação de datas do POST: data presente mas
    // inexistente/malformada é recusada (antes virava null e a
    // edição "salvava" mantendo a data antiga em silêncio), e
    // término antes do início também — comparando com as datas
    // já salvas quando só uma das duas vem na edição.
    final startRaw = _stringValue(data, 'startDate');
    final endRaw = _stringValue(data, 'endDate');
    final startDate = parseBrDate(startRaw);
    final endDate = parseBrDate(endRaw);
    if ((startRaw != null && startRaw.trim().isNotEmpty && startDate == null) ||
        (endRaw != null && endRaw.trim().isNotEmpty && endDate == null)) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'Informe as datas no formato dia/mês/ano.',
      });
    }
    final current = academic.findPeriodById(periodId);
    final effectiveStart = startDate ?? current?.startDate;
    final effectiveEnd = endDate ?? current?.endDate;
    if (effectiveStart != null &&
        effectiveEnd != null &&
        effectiveEnd.isBefore(effectiveStart)) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error':
            'A data de término é anterior à data de início. '
            'Corrija a data de término.',
      });
    }
    academic.updatePeriod(
      periodId,
      institutionId:
          resolveNamedId('institutions', data['institutionName']) ??
          _intValue(data, 'institutionId'),
      code: _stringValue(data, 'code'),
      startDate: startDate,
      endDate: endDate,
      isActive: data['isActive'] as bool?,
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/departments/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('departamentos.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar departamentos',
      });
    }
    final deptId = int.tryParse(id);
    if (deptId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.deleteDepartment(deptId);
    return _jsonResponse(200, {'success': true});
  });

  // Roles & Permissions (Admin)

  router.post('/api/v1/admin/roles', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final code = _stringValue(data, 'code')?.trim() ?? '';
    final name = _stringValue(data, 'name')?.trim() ?? '';
    if (code.isEmpty || name.isEmpty) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'code e name são obrigatórios',
      });
    }
    final id = admin.createRole(
      code: code,
      name: name,
      description: _stringValue(data, 'description') ?? '',
      isSystem: data['isSystem'] as bool? ?? false,
    );
    return _jsonResponse(201, {'success': true, 'id': id});
  });

  router.put('/api/v1/admin/roles/<id>', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final roleId = int.tryParse(id);
    if (roleId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updateRole(
      roleId,
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      description: _stringValue(data, 'description'),
      isSystem: data['isSystem'] as bool?,
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/roles/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final roleId = int.tryParse(id);
    if (roleId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    try {
      admin.deleteRole(roleId);
      return _jsonResponse(200, {'success': true});
    } on StateError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    }
  });

  router.post('/api/v1/admin/permissions', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final code = _stringValue(data, 'code')?.trim() ?? '';
    final name = _stringValue(data, 'name')?.trim() ?? '';
    if (code.isEmpty || name.isEmpty) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'code e name são obrigatórios',
      });
    }
    // Schema groups by `module`; accept the old `resource` name and
    // fall back to the code prefix ("usuarios.criar" -> "usuarios").
    final module =
        _stringValue(data, 'module') ??
        _stringValue(data, 'resource') ??
        code.split('.').first;
    final id = admin.createPermission(
      code: code,
      name: name,
      description: _stringValue(data, 'description') ?? '',
      module: module,
    );
    return _jsonResponse(201, {'success': true, 'id': id});
  });

  router.put('/api/v1/admin/permissions/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final permId = int.tryParse(id);
    if (permId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updatePermission(
      permId,
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      description: _stringValue(data, 'description'),
      module: _stringValue(data, 'module') ?? _stringValue(data, 'resource'),
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/permissions/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('usuarios.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar permissões',
      });
    }
    final permId = int.tryParse(id);
    if (permId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.deletePermission(permId);
    return _jsonResponse(200, {'success': true});
  });

  // Role Permissions assignment
  router.post('/api/v1/admin/roles/<roleId>/permissions/<permId>', (
    Request request,
    String roleId,
    String permId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final rid = int.tryParse(roleId);
    final pid = int.tryParse(permId);
    if (rid == null || pid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.assignPermissionToRole(rid, pid);
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/roles/<roleId>/permissions/<permId>', (
    Request request,
    String roleId,
    String permId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final rid = int.tryParse(roleId);
    final pid = int.tryParse(permId);
    if (rid == null || pid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.removePermissionFromRole(rid, pid);
    return _jsonResponse(200, {'success': true});
  });

  // Users (Admin)

  router.get('/api/v1/admin/users/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(id);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final user = admin.findUserById(uid);
    if (user == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Usuário não encontrado',
      });
    }
    return _jsonResponse(200, {'success': true, 'user': user.toJson()});
  });

  router.put('/api/v1/admin/users/<id>', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.editar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(id);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final target = users.findById(uid);
    if (target == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Usuário não encontrado.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final preHashed = preHashedRejection(data);
    if (preHashed != null) return preHashed;
    // Valida tudo antes de gravar: senha fraca ou função fantasma
    // não pode deixar nome/e-mail já alterados pela metade.
    final plainPassword = _stringValue(data, 'password') ?? '';
    if (plainPassword.isNotEmpty) {
      final weak = passwordRejection(
        plainPassword,
        email: _stringValue(data, 'email') ?? target.email,
        name: _stringValue(data, 'name') ?? target.name,
      );
      if (weak != null) return weak;
    }
    List<String>? roleCodes;
    if (data.containsKey('roleCodes')) {
      roleCodes = _roleCodesValue(data);
      final unknown = unknownRoleCodes(roleCodes);
      if (unknown.isNotEmpty) return unknownRolesRejection(unknown);
    }
    try {
      admin.updateUser(
        uid,
        name: _stringValue(data, 'name'),
        email: _stringValue(data, 'email')?.trim().toLowerCase(),
        status: _stringValue(data, 'status'),
      );
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } catch (_) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Não foi possível editar o usuário. Confira os dados.',
      });
    }
    var revokedSessions = 0;
    if (plainPassword.isNotEmpty) {
      // Senha nova pelo admin = reset: cai toda sessão do alvo,
      // inclusive a do próprio admin se ele editar a si mesmo.
      users.updatePassword(uid, hasher.hash(plainPassword));
      revokedSessions = sessions.deleteForUser(uid);
      audit.add(
        userId: identity.user.id,
        action: 'PASSWORD_RESET_BY_ADMIN',
        resource: 'users',
        resourceId: uid,
        ipAddress: clientIp(request),
        userAgent: request.headers['user-agent'],
        details: {'revokedSessions': revokedSessions, 'via': 'edit_user'},
      );
    }
    if (roleCodes != null) {
      admin.setUserRoles(uid, roleCodes);
    }
    return _jsonResponse(200, {
      'success': true,
      if (plainPassword.isNotEmpty) 'revokedSessions': revokedSessions,
    });
  });

  router.delete('/api/v1/admin/users/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.desativar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(id);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    try {
      admin.deleteUser(uid);
      return _jsonResponse(200, {'success': true});
    } on StateError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    }
  });

  router.post('/api/v1/admin/users/<id>/reset-password', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.editar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(id);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final target = users.findById(uid);
    if (target == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Usuário não encontrado.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final preHashed = preHashedRejection(data);
    if (preHashed != null) return preHashed;
    final plainPassword = _stringValue(data, 'password') ?? '';
    final weak = passwordRejection(
      plainPassword,
      email: target.email,
      name: target.name,
    );
    if (weak != null) return weak;
    // Reset revoga TODAS as sessões do alvo e limpa o bloqueio de
    // tentativas: senha temporária nova não convive com sessão velha.
    users.updatePassword(uid, hasher.hash(plainPassword));
    final revokedSessions = sessions.deleteForUser(uid);
    audit.add(
      userId: identity.user.id,
      action: 'PASSWORD_RESET_BY_ADMIN',
      resource: 'users',
      resourceId: uid,
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
      details: {'revokedSessions': revokedSessions, 'via': 'reset_password'},
    );
    return _jsonResponse(200, {
      'success': true,
      'message': 'Senha redefinida. As sessões do usuário foram encerradas.',
      'revokedSessions': revokedSessions,
    });
  });

  // User Roles assignment
  router.post('/api/v1/admin/users/<userId>/roles/<roleId>', (
    Request request,
    String userId,
    String roleId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.editar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(userId);
    final rid = int.tryParse(roleId);
    if (uid == null || rid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.assignRoleToUser(uid, rid);
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/users/<userId>/roles/<roleId>', (
    Request request,
    String userId,
    String roleId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.editar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(userId);
    final rid = int.tryParse(roleId);
    if (uid == null || rid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.removeRoleFromUser(uid, rid);
    return _jsonResponse(200, {'success': true});
  });

  // User permissions check
  router.get('/api/v1/admin/users/<userId>/permissions', (
    Request request,
    String userId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(userId);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final perms = admin.getUserPermissions(uid);
    return _jsonResponse(200, {'success': true, 'permissions': perms});
  });
}
