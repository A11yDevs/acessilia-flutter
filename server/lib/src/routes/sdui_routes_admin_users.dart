part of 'sdui_routes.dart';

// Rotas admin legadas: funções, permissões, usuários e vínculos.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas admin legadas: funções, permissões, usuários e vínculos.
void _registerAdminUserRoutes(_SduiContext c) {
  final router = c.router;
  final users = c.users;
  final audit = c.audit;
  final hasher = c.hasher;
  final admin = c.admin;
  final passwordRejection = c.passwordRejection;
  final preHashedRejection = c.preHashedRejection;
  final plausibleEmail = c.plausibleEmail;
  final unknownRoleCodes = c.unknownRoleCodes;
  final unknownRolesRejection = c.unknownRolesRejection;
  final resolveNamedId = c.resolveNamedId;

  // Roles & Permissions
  router.get('/api/v1/admin/roles', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'roles': admin.listRoles().map((r) => r.toJson()).toList(),
    });
  });

  router.get('/api/v1/admin/permissions', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final module =
        request.url.queryParameters['resource'] ??
        request.url.queryParameters['module'];
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'permissions': admin
          .listPermissions(module: module)
          .map((p) => p.toJson())
          .toList(),
    });
  });

  router.get('/api/v1/admin/role-permissions', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final roleId = int.tryParse(request.url.queryParameters['roleId'] ?? '');
    if (roleId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Informe a função.',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'permissions': admin.getPermissionsForRole(roleId),
    });
  });

  router.post('/api/v1/admin/role-permissions', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.gerenciar') != true) {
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
    final roleId = _intValue(data, 'roleId') ?? 0;
    final permissionId = _intValue(data, 'permissionId') ?? 0;
    if (roleId == 0 || permissionId == 0) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Informe a função e a permissão.',
      });
    }
    admin.assignPermissionToRole(roleId, permissionId);
    return _jsonResponse(200, <String, dynamic>{'success': true});
  });

  router.delete('/api/v1/admin/role-permissions', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final roleId = int.tryParse(request.url.queryParameters['roleId'] ?? '');
    final permissionId = int.tryParse(
      request.url.queryParameters['permissionId'] ?? '',
    );
    if (roleId == null || permissionId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Informe a função e a permissão.',
      });
    }
    admin.removePermissionFromRole(roleId, permissionId);
    return _jsonResponse(200, <String, dynamic>{'success': true});
  });

  // Users & User Roles
  router.get('/api/v1/admin/users', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final users = admin.listUsers(
      status: request.url.queryParameters['status'],
      query: request.url.queryParameters['q'],
      limit: int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 200,
      offset: int.tryParse(request.url.queryParameters['offset'] ?? '') ?? 0,
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'users': users.map((u) => u.toJson()).toList(),
    });
  });

  router.post('/api/v1/admin/users', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.criar') != true) {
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
    final preHashed = preHashedRejection(data);
    if (preHashed != null) return preHashed;
    final name = (_stringValue(data, 'name') ?? '').trim();
    final email = (_stringValue(data, 'email') ?? '').trim().toLowerCase();
    final plainPassword = _stringValue(data, 'password') ?? '';
    final roleCodes = _roleCodesValue(data);
    if (name.isEmpty || !plausibleEmail(email)) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': name.isEmpty
            ? 'Informe o nome do usuário.'
            : 'Informe um e-mail válido.',
        'field': name.isEmpty ? 'name' : 'email',
      });
    }
    final unknown = unknownRoleCodes(roleCodes);
    if (unknown.isNotEmpty) return unknownRolesRejection(unknown);
    final weak = passwordRejection(plainPassword, email: email, name: name);
    if (weak != null) return weak;
    if (users.findByEmail(email) != null) {
      return _jsonResponse(409, <String, dynamic>{
        'success': false,
        'error': 'email_already_exists',
        'message': 'Já existe um usuário com esse e-mail.',
        'field': 'email',
      });
    }
    try {
      final userId = admin.createUser(
        name: name,
        email: email,
        passwordHash: hasher.hash(plainPassword),
        status: _stringValue(data, 'status') ?? 'ACTIVE',
      );
      admin.setUserRoles(userId, roleCodes);
      audit.add(
        userId: identity!.user.id,
        action: 'USER_CREATED',
        resource: 'users',
        resourceId: userId,
        ipAddress: clientIp(request),
        userAgent: request.headers['user-agent'],
        details: {'roles': roleCodes},
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'id': userId,
        'userId': userId.toString(),
      });
    } on ArgumentError catch (e) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': e.message?.toString() ?? 'Dados inválidos.',
      });
    } catch (_) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': 'Não foi possível criar o usuário. Confira os dados.',
      });
    }
  });

  router.get('/api/v1/admin/user-roles', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final targetUserId = int.tryParse(
      request.url.queryParameters['targetUserId'] ?? '',
    );
    if (targetUserId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Informe o usuário.',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'roles': admin.findUserById(targetUserId)?.roles ?? [],
    });
  });

  router.post('/api/v1/admin/user-roles', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.editar') != true) {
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
    final targetUserId = _intValue(data, 'targetUserId') ?? 0;
    final roleId =
        _intValue(data, 'roleId') ??
        resolveNamedId('roles', data['roleCode']) ??
        0;
    if (targetUserId == 0 || roleId == 0) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Informe o usuário e o código da função.',
      });
    }
    admin.assignRoleToUser(targetUserId, roleId);
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'message': 'Função adicionada ao usuário.',
    });
  });

  // SDUI add/remove: the screen submits these (form values for add,
  // precomposed endpoint with query for remove). Same permission as
  // the REST endpoints above.
  Future<Response> userRoleAction(
    Request request, {
    required bool assign,
  }) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'error': 'Você precisa entrar na sua conta.',
      });
    }
    if (!identity.user.can('usuarios.editar')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para alterar funções.',
      });
    }
    final data = await _readJsonObject(request) ?? const {};
    final query = request.url.queryParameters;
    final targetUserId =
        _intValue(data, 'targetUserId') ??
        int.tryParse(query['targetUserId'] ?? '');
    final roleId =
        _intValue(data, 'roleId') ??
        resolveNamedId('roles', data['roleCode'] ?? query['roleCode']);
    if (targetUserId == null || roleId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Informe o usuário e o código da função.',
      });
    }
    if (assign) {
      admin.assignRoleToUser(targetUserId, roleId);
    } else {
      admin.removeRoleFromUser(targetUserId, roleId);
    }
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'message': assign
          ? 'Função adicionada ao usuário.'
          : 'Função removida do usuário.',
    });
  }

  router.post(
    '/api/v1/admin/user-roles/add',
    (Request request) => userRoleAction(request, assign: true),
  );
  router.post(
    '/api/v1/admin/user-roles/remove',
    (Request request) => userRoleAction(request, assign: false),
  );

  router.delete('/api/v1/admin/user-roles', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.editar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final targetUserId = int.tryParse(
      request.url.queryParameters['targetUserId'] ?? '',
    );
    final roleId = int.tryParse(request.url.queryParameters['roleId'] ?? '');
    if (targetUserId == null || roleId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Informe o usuário e a função.',
      });
    }
    admin.removeRoleFromUser(targetUserId, roleId);
    return _jsonResponse(200, <String, dynamic>{'success': true});
  });
}
