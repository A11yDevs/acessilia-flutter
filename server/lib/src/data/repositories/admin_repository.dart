import 'package:sqlite3/sqlite3.dart';

/// Admin repository for institutional, RBAC, and user management.
///
/// Every query below targets the columns that actually exist in the
/// migrated schema (`server/migrations/001_initial_schema.sql`):
///
/// - `institutions` / `campuses` / `departments` have
///   `status IN ('ACTIVE', 'INACTIVE')`, not `is_active`; campuses also
///   have NOT NULL `city`/`state`.
/// - `roles` has no `updated_at` and `description` is nullable.
/// - `permissions` has `module`, not `resource`/`action`.
/// - `users` has no `institution_id`/`campus_id`/`department_id`, and
///   `status IN ('ACTIVE', 'INACTIVE', 'SUSPENDED', 'BLOCKED')`.
///
/// The SDUI admin screens read the same real columns directly (see
/// `screenData` in sdui_routes.dart); the JSON shapes here keep the
/// derived `isActive` flag the screens/forms already use.

DateTime _parseDate(Object? value) =>
    DateTime.tryParse(value as String? ?? '') ??
    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

String _statusFromIsActive(bool? isActive, String? status) {
  if (status != null && status.isNotEmpty) {
    final normalized = status.trim().toUpperCase();
    if (normalized == 'ACTIVE' || normalized == 'ATIVO') return 'ACTIVE';
    if (normalized == 'INACTIVE' || normalized == 'INATIVO') {
      return 'INACTIVE';
    }
    throw ArgumentError.value(status, 'status', 'Status inválido');
  }
  return (isActive ?? true) ? 'ACTIVE' : 'INACTIVE';
}

/// Normalizes a user status coming from the admin form (which uses the
/// Portuguese labels ATIVO/INATIVO/BLOQUEADO) to the schema values.
String normalizeUserStatus(String? status) {
  final normalized = (status ?? 'ACTIVE').trim().toUpperCase();
  return switch (normalized) {
    'ACTIVE' || 'ATIVO' => 'ACTIVE',
    'INACTIVE' || 'INATIVO' => 'INACTIVE',
    'SUSPENDED' || 'SUSPENSO' => 'SUSPENDED',
    'BLOCKED' || 'BLOQUEADO' => 'BLOCKED',
    _ => throw ArgumentError.value(status, 'status', 'Status inválido'),
  };
}

/// Institution row.
class Institution {
  Institution({
    required this.id,
    required this.code,
    required this.name,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.tradeName,
    this.cnpj,
  });

  final int id;
  final String code;
  final String name;
  final String? tradeName;
  final String? cnpj;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isActive => status == 'ACTIVE';

  Map<String, Object?> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    if (tradeName != null) 'tradeName': tradeName,
    if (cnpj != null) 'cnpj': cnpj,
    'status': status,
    'isActive': isActive,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };
}

/// Campus row with institution info.
class Campus {
  Campus({
    required this.id,
    required this.institutionId,
    required this.code,
    required this.name,
    required this.city,
    required this.state,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.institutionName,
  });

  final int id;
  final int institutionId;
  final String code;
  final String name;
  final String city;
  final String state;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? institutionName;

  bool get isActive => status == 'ACTIVE';

  Map<String, Object?> toJson() => {
    'id': id,
    'institutionId': institutionId,
    'code': code,
    'name': name,
    'city': city,
    'state': state,
    'status': status,
    'isActive': isActive,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    if (institutionName != null) 'institutionName': institutionName,
  };
}

/// Department row with campus info.
class Department {
  Department({
    required this.id,
    required this.campusId,
    required this.code,
    required this.name,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.campusName,
  });

  final int id;
  final int campusId;
  final String code;
  final String name;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? campusName;

  bool get isActive => status == 'ACTIVE';

  Map<String, Object?> toJson() => {
    'id': id,
    'campusId': campusId,
    'code': code,
    'name': name,
    'status': status,
    'isActive': isActive,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    if (campusName != null) 'campusName': campusName,
  };
}

/// Role row with permissions. The schema has no `roles.updated_at`.
class Role {
  Role({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.isSystem,
    required this.createdAt,
    this.permissions = const [],
  });

  final int id;
  final String code;
  final String name;
  final String description;
  final bool isSystem;
  final DateTime createdAt;
  List<String> permissions;

  Map<String, Object?> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'description': description,
    'isSystem': isSystem,
    'createdAt': createdAt.toIso8601String(),
    'permissions': permissions,
  };
}

/// User summary for admin listings. The schema has no
/// institution/campus/department columns on `users`.
class AdminUserSummary {
  AdminUserSummary({
    required this.id,
    required this.name,
    required this.email,
    required this.status,
    required this.lastLoginAt,
    required this.createdAt,
    required this.updatedAt,
    this.roles = const [],
  });

  final int id;
  final String name;
  final String email;
  final String status;
  final DateTime? lastLoginAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  List<String> roles;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'status': status,
    'lastLoginAt': lastLoginAt?.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'roles': roles,
  };
}

/// Permission row. The schema groups permissions by `module`
/// (there is no `resource`/`action` pair).
class Permission {
  Permission({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.module,
    required this.createdAt,
  });

  final int id;
  final String code;
  final String name;
  final String description;
  final String module;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'description': description,
    'module': module,
    // Back-compat for clients that read the old (never persisted)
    // `resource` field: it always meant the module grouping.
    'resource': module,
    'createdAt': createdAt.toIso8601String(),
  };
}

class AdminRepository {
  AdminRepository(this._db);

  final Database _db;

  // ──────────────────────────────────────────────────────────────
  // Institutions
  // ──────────────────────────────────────────────────────────────

  Institution? findInstitutionById(int id) {
    final rows = _db.select('SELECT * FROM institutions WHERE id = ?', [id]);
    return rows.isEmpty ? null : _institutionFromRow(rows.first);
  }

  List<Institution> listInstitutions({
    bool? isActive,
    int limit = 200,
    int offset = 0,
  }) {
    final where = isActive != null ? 'WHERE status = ?' : '';
    final params = <Object?>[
      if (isActive != null) isActive ? 'ACTIVE' : 'INACTIVE',
      limit,
      offset,
    ];
    final rows = _db.select(
      'SELECT * FROM institutions $where ORDER BY name LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_institutionFromRow).toList();
  }

  int countInstitutions({bool? isActive}) {
    final where = isActive != null ? 'WHERE status = ?' : '';
    final params = isActive != null ? [isActive ? 'ACTIVE' : 'INACTIVE'] : [];
    return _db
            .select('SELECT COUNT(*) AS total FROM institutions $where', params)
            .first['total']
        as int;
  }

  int createInstitution({
    required String code,
    required String name,
    bool isActive = true,
    String? status,
    String? tradeName,
    String? cnpj,
  }) {
    _db.execute(
      'INSERT INTO institutions (code, name, trade_name, cnpj, status) '
      'VALUES (?, ?, ?, ?, ?)',
      [code, name, tradeName, cnpj, _statusFromIsActive(isActive, status)],
    );
    return _db.lastInsertRowId;
  }

  void updateInstitution(
    int id, {
    String? code,
    String? name,
    bool? isActive,
    String? status,
    String? tradeName,
    String? cnpj,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }

    add('code', code);
    add('name', name);
    add('trade_name', tradeName);
    add('cnpj', cnpj);
    if (isActive != null || status != null) {
      add('status', _statusFromIsActive(isActive, status));
    }
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute(
      'UPDATE institutions SET ${sets.join(', ')} WHERE id = ?',
      params,
    );
  }

  void deleteInstitution(int id) {
    _db.execute('DELETE FROM institutions WHERE id = ?', [id]);
  }

  Institution _institutionFromRow(Row row) {
    return Institution(
      id: row['id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      tradeName: row['trade_name'] as String?,
      cnpj: row['cnpj'] as String?,
      status: row['status'] as String? ?? 'ACTIVE',
      createdAt: _parseDate(row['created_at']),
      updatedAt: _parseDate(row['updated_at']),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Campuses
  // ──────────────────────────────────────────────────────────────

  Campus? findCampusById(int id) {
    final rows = _db.select(
      'SELECT c.*, i.name AS institution_name FROM campuses c '
      'JOIN institutions i ON i.id = c.institution_id WHERE c.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _campusFromRow(rows.first);
  }

  List<Campus> listCampuses({
    int? institutionId,
    bool? isActive,
    int limit = 200,
    int offset = 0,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (institutionId != null) {
      where.add('c.institution_id = ?');
      params.add(institutionId);
    }
    if (isActive != null) {
      where.add('c.status = ?');
      params.add(isActive ? 'ACTIVE' : 'INACTIVE');
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT c.*, i.name AS institution_name FROM campuses c '
      'JOIN institutions i ON i.id = c.institution_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY c.name LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_campusFromRow).toList();
  }

  int countCampuses({int? institutionId, bool? isActive}) {
    final where = <String>[];
    final params = <Object?>[];
    if (institutionId != null) {
      where.add('institution_id = ?');
      params.add(institutionId);
    }
    if (isActive != null) {
      where.add('status = ?');
      params.add(isActive ? 'ACTIVE' : 'INACTIVE');
    }
    return _db
            .select(
              'SELECT COUNT(*) AS total FROM campuses '
              '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
              params,
            )
            .first['total']
        as int;
  }

  int createCampus({
    required int institutionId,
    required String code,
    required String name,
    String city = '',
    String state = '',
    bool isActive = true,
    String? status,
  }) {
    _db.execute(
      'INSERT INTO campuses (institution_id, code, name, city, state, status) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        institutionId,
        code,
        name,
        city,
        state,
        _statusFromIsActive(isActive, status),
      ],
    );
    return _db.lastInsertRowId;
  }

  void updateCampus(
    int id, {
    int? institutionId,
    String? code,
    String? name,
    String? city,
    String? state,
    bool? isActive,
    String? status,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }

    add('institution_id', institutionId);
    add('code', code);
    add('name', name);
    add('city', city);
    add('state', state);
    if (isActive != null || status != null) {
      add('status', _statusFromIsActive(isActive, status));
    }
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE campuses SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteCampus(int id) {
    _db.execute('DELETE FROM campuses WHERE id = ?', [id]);
  }

  Campus _campusFromRow(Row row) {
    return Campus(
      id: row['id'] as int,
      institutionId: row['institution_id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      city: row['city'] as String? ?? '',
      state: row['state'] as String? ?? '',
      status: row['status'] as String? ?? 'ACTIVE',
      createdAt: _parseDate(row['created_at']),
      updatedAt: _parseDate(row['updated_at']),
      institutionName: row['institution_name'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Departments
  // ──────────────────────────────────────────────────────────────

  Department? findDepartmentById(int id) {
    final rows = _db.select(
      'SELECT d.*, c.name AS campus_name FROM departments d '
      'JOIN campuses c ON c.id = d.campus_id WHERE d.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _departmentFromRow(rows.first);
  }

  List<Department> listDepartments({
    int? campusId,
    bool? isActive,
    int limit = 200,
    int offset = 0,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (campusId != null) {
      where.add('d.campus_id = ?');
      params.add(campusId);
    }
    if (isActive != null) {
      where.add('d.status = ?');
      params.add(isActive ? 'ACTIVE' : 'INACTIVE');
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT d.*, c.name AS campus_name FROM departments d '
      'JOIN campuses c ON c.id = d.campus_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY d.name LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_departmentFromRow).toList();
  }

  int countDepartments({int? campusId, bool? isActive}) {
    final where = <String>[];
    final params = <Object?>[];
    if (campusId != null) {
      where.add('campus_id = ?');
      params.add(campusId);
    }
    if (isActive != null) {
      where.add('status = ?');
      params.add(isActive ? 'ACTIVE' : 'INACTIVE');
    }
    return _db
            .select(
              'SELECT COUNT(*) AS total FROM departments '
              '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
              params,
            )
            .first['total']
        as int;
  }

  int createDepartment({
    required int campusId,
    required String code,
    required String name,
    bool isActive = true,
    String? status,
  }) {
    _db.execute(
      'INSERT INTO departments (campus_id, code, name, status) '
      'VALUES (?, ?, ?, ?)',
      [campusId, code, name, _statusFromIsActive(isActive, status)],
    );
    return _db.lastInsertRowId;
  }

  void updateDepartment(
    int id, {
    int? campusId,
    String? code,
    String? name,
    bool? isActive,
    String? status,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }

    add('campus_id', campusId);
    add('code', code);
    add('name', name);
    if (isActive != null || status != null) {
      add('status', _statusFromIsActive(isActive, status));
    }
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute(
      'UPDATE departments SET ${sets.join(', ')} WHERE id = ?',
      params,
    );
  }

  void deleteDepartment(int id) {
    _db.execute('DELETE FROM departments WHERE id = ?', [id]);
  }

  Department _departmentFromRow(Row row) {
    return Department(
      id: row['id'] as int,
      campusId: row['campus_id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      status: row['status'] as String? ?? 'ACTIVE',
      createdAt: _parseDate(row['created_at']),
      updatedAt: _parseDate(row['updated_at']),
      campusName: row['campus_name'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Roles & Permissions
  // ──────────────────────────────────────────────────────────────

  Role? findRoleById(int id) {
    final rows = _db.select('SELECT * FROM roles WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    final role = _roleFromRow(rows.first);
    role.permissions = getPermissionsForRole(id);
    return role;
  }

  List<Role> listRoles({int limit = 200, int offset = 0}) {
    final rows = _db.select(
      'SELECT * FROM roles ORDER BY code LIMIT ? OFFSET ?',
      [limit, offset],
    );
    final roles = rows.map(_roleFromRow).toList();
    for (final role in roles) {
      role.permissions = getPermissionsForRole(role.id);
    }
    return roles;
  }

  int countRoles() {
    return _db.select('SELECT COUNT(*) AS total FROM roles').first['total']
        as int;
  }

  int createRole({
    required String code,
    required String name,
    String description = '',
    bool isSystem = false,
  }) {
    _db.execute(
      'INSERT INTO roles (code, name, description, is_system) '
      'VALUES (?, ?, ?, ?)',
      [code, name, description, isSystem ? 1 : 0],
    );
    return _db.lastInsertRowId;
  }

  void updateRole(
    int id, {
    String? code,
    String? name,
    String? description,
    bool? isSystem,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }

    add('code', code);
    add('name', name);
    add('description', description);
    add('is_system', isSystem == null ? null : (isSystem ? 1 : 0));
    if (sets.isEmpty) return;
    // roles has no updated_at column in the migrated schema.
    params.add(id);
    _db.execute('UPDATE roles SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteRole(int id) {
    final rows = _db.select('SELECT is_system FROM roles WHERE id = ?', [id]);
    if (rows.isNotEmpty && (rows.first['is_system'] as int) == 1) {
      throw StateError('Cannot delete system role');
    }
    _db.execute('DELETE FROM roles WHERE id = ?', [id]);
  }

  List<String> getPermissionsForRole(int roleId) {
    final rows = _db.select(
      'SELECT p.code FROM permissions p '
      'JOIN role_permissions rp ON rp.permission_id = p.id '
      'WHERE rp.role_id = ? ORDER BY p.module, p.code',
      [roleId],
    );
    return rows.map((r) => r['code'] as String).toList();
  }

  void assignPermissionToRole(int roleId, int permissionId) {
    _db.execute(
      'INSERT OR IGNORE INTO role_permissions (role_id, permission_id) '
      'VALUES (?, ?)',
      [roleId, permissionId],
    );
  }

  void removePermissionFromRole(int roleId, int permissionId) {
    _db.execute(
      'DELETE FROM role_permissions WHERE role_id = ? AND permission_id = ?',
      [roleId, permissionId],
    );
  }

  Role _roleFromRow(Row row) {
    return Role(
      id: row['id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      description: row['description'] as String? ?? '',
      isSystem: (row['is_system'] as int? ?? 0) == 1,
      createdAt: _parseDate(row['created_at']),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Permissions
  // ──────────────────────────────────────────────────────────────

  Permission? findPermissionById(int id) {
    final rows = _db.select('SELECT * FROM permissions WHERE id = ?', [id]);
    return rows.isEmpty ? null : _permissionFromRow(rows.first);
  }

  /// [resource] is accepted as a deprecated alias of [module] (the old
  /// repository filtered on a `resource` column that never existed).
  List<Permission> listPermissions({
    String? module,
    String? resource,
    int limit = 500,
    int offset = 0,
  }) {
    final effectiveModule = module ?? resource;
    final where = effectiveModule != null ? 'WHERE module = ?' : '';
    final params = <Object?>[
      if (effectiveModule != null) effectiveModule,
      limit,
      offset,
    ];
    final rows = _db.select(
      'SELECT * FROM permissions $where ORDER BY module, code LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_permissionFromRow).toList();
  }

  int countPermissions({String? module, String? resource}) {
    final effectiveModule = module ?? resource;
    final where = effectiveModule != null ? 'WHERE module = ?' : '';
    final params = effectiveModule != null ? [effectiveModule] : [];
    return _db
            .select('SELECT COUNT(*) AS total FROM permissions $where', params)
            .first['total']
        as int;
  }

  int createPermission({
    required String code,
    required String name,
    String description = '',
    required String module,
  }) {
    _db.execute(
      'INSERT INTO permissions (code, name, description, module) '
      'VALUES (?, ?, ?, ?)',
      [code, name, description, module],
    );
    return _db.lastInsertRowId;
  }

  void updatePermission(
    int id, {
    String? code,
    String? name,
    String? description,
    String? module,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }

    add('code', code);
    add('name', name);
    add('description', description);
    add('module', module);
    if (sets.isEmpty) return;
    params.add(id);
    _db.execute(
      'UPDATE permissions SET ${sets.join(', ')} WHERE id = ?',
      params,
    );
  }

  void deletePermission(int id) {
    _db.execute('DELETE FROM permissions WHERE id = ?', [id]);
  }

  Permission _permissionFromRow(Row row) {
    return Permission(
      id: row['id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      description: row['description'] as String? ?? '',
      module: row['module'] as String? ?? '',
      createdAt: _parseDate(row['created_at']),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Users (Admin view)
  // ──────────────────────────────────────────────────────────────

  AdminUserSummary? findUserById(int id) {
    final rows = _db.select('SELECT * FROM users WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    final user = _userSummaryFromRow(rows.first);
    user.roles = _getUserRoles(id);
    return user;
  }

  List<AdminUserSummary> listUsers({
    String? status,
    String? query,
    int limit = 200,
    int offset = 0,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('status = ?');
      params.add(normalizeUserStatus(status));
    }
    if (query != null && query.isNotEmpty) {
      where.add('(name LIKE ? OR email LIKE ?)');
      params.add('%$query%');
      params.add('%$query%');
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT * FROM users '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY name LIMIT ? OFFSET ?',
      params,
    );
    final users = rows.map(_userSummaryFromRow).toList();
    for (final user in users) {
      user.roles = _getUserRoles(user.id);
    }
    return users;
  }

  int countUsers({String? status, String? query}) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('status = ?');
      params.add(normalizeUserStatus(status));
    }
    if (query != null && query.isNotEmpty) {
      where.add('(name LIKE ? OR email LIKE ?)');
      params.add('%$query%');
      params.add('%$query%');
    }
    return _db
            .select(
              'SELECT COUNT(*) AS total FROM users '
              '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
              params,
            )
            .first['total']
        as int;
  }

  int createUser({
    required String name,
    required String email,
    required String passwordHash,
    String status = 'ACTIVE',
  }) {
    _db.execute(
      'INSERT INTO users (name, email, password_hash, status) '
      'VALUES (?, ?, ?, ?)',
      [name, email, passwordHash, normalizeUserStatus(status)],
    );
    return _db.lastInsertRowId;
  }

  void updateUser(int id, {String? name, String? email, String? status}) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }

    add('name', name);
    add('email', email);
    add('status', status == null ? null : normalizeUserStatus(status));
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE users SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteUser(int id) {
    final adminRole = _db.select('SELECT id FROM roles WHERE code = ?', [
      'ADMINISTRADOR',
    ]);
    if (adminRole.isNotEmpty) {
      final adminRoleId = adminRole.first['id'] as int;
      final adminCount =
          _db.select(
                'SELECT COUNT(*) AS total FROM user_roles WHERE role_id = ?',
                [adminRoleId],
              ).first['total']
              as int;
      final hasAdminRole = _db.select(
        'SELECT 1 FROM user_roles WHERE user_id = ? AND role_id = ?',
        [id, adminRoleId],
      ).isNotEmpty;
      if (hasAdminRole && adminCount <= 1) {
        throw StateError('Cannot delete the last administrator');
      }
    }
    _db.execute('DELETE FROM users WHERE id = ?', [id]);
  }

  void resetUserPassword(int id, String newPasswordHash) {
    _db.execute(
      'UPDATE users SET password_hash = ?, updated_at = CURRENT_TIMESTAMP '
      'WHERE id = ?',
      [newPasswordHash, id],
    );
  }

  List<String> _getUserRoles(int userId) {
    final rows = _db.select(
      'SELECT r.code FROM roles r JOIN user_roles ur ON ur.role_id = r.id '
      'WHERE ur.user_id = ? ORDER BY r.code',
      [userId],
    );
    return rows.map((r) => r['code'] as String).toList();
  }

  void assignRoleToUser(int userId, int roleId) {
    _db.execute(
      'INSERT OR IGNORE INTO user_roles (user_id, role_id) VALUES (?, ?)',
      [userId, roleId],
    );
  }

  void removeRoleFromUser(int userId, int roleId) {
    _db.execute('DELETE FROM user_roles WHERE user_id = ? AND role_id = ?', [
      userId,
      roleId,
    ]);
  }

  /// Replaces the user's roles with [roleCodes] (unknown codes are
  /// ignored, matching the create-user endpoint's previous behavior).
  void setUserRoles(int userId, List<String> roleCodes) {
    _db.execute('DELETE FROM user_roles WHERE user_id = ?', [userId]);
    for (final code in roleCodes) {
      final rows = _db.select('SELECT id FROM roles WHERE code = ?', [
        code.trim(),
      ]);
      if (rows.isNotEmpty) {
        assignRoleToUser(userId, rows.first['id'] as int);
      }
    }
  }

  AdminUserSummary _userSummaryFromRow(Row row) {
    return AdminUserSummary(
      id: row['id'] as int,
      name: row['name'] as String,
      email: row['email'] as String,
      status: row['status'] as String? ?? 'ACTIVE',
      lastLoginAt: row['last_login_at'] == null
          ? null
          : DateTime.tryParse(row['last_login_at'] as String),
      createdAt: _parseDate(row['created_at']),
      updatedAt: _parseDate(row['updated_at']),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // User Roles & Permissions (from UserRepository)
  // ──────────────────────────────────────────────────────────────

  bool hasPermission(int userId, String permissionCode) {
    final adminRole = _db.select('SELECT id FROM roles WHERE code = ?', [
      'ADMINISTRADOR',
    ]);
    if (adminRole.isNotEmpty) {
      final adminRoleId = adminRole.first['id'] as int;
      final isAdmin = _db.select(
        'SELECT 1 FROM user_roles WHERE user_id = ? AND role_id = ?',
        [userId, adminRoleId],
      ).isNotEmpty;
      if (isAdmin) return true;
    }
    final perm = _db.select('SELECT id FROM permissions WHERE code = ?', [
      permissionCode,
    ]);
    if (perm.isEmpty) return false;
    final permId = perm.first['id'] as int;
    return _db.select(
      'SELECT 1 FROM user_roles ur '
      'JOIN role_permissions rp ON rp.role_id = ur.role_id '
      'WHERE ur.user_id = ? AND rp.permission_id = ?',
      [userId, permId],
    ).isNotEmpty;
  }

  List<String> getUserPermissions(int userId) {
    final rows = _db.select(
      'SELECT p.code FROM permissions p '
      'JOIN role_permissions rp ON rp.permission_id = p.id '
      'JOIN user_roles ur ON ur.role_id = rp.role_id '
      'WHERE ur.user_id = ? ORDER BY p.module, p.code',
      [userId],
    );
    return rows.map((r) => r['code'] as String).toList();
  }
}
