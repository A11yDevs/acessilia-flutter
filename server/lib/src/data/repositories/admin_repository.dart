import 'package:sqlite3/sqlite3.dart';

/// Institution row.
class Institution {
  Institution({
    required this.id,
    required this.code,
    required this.name,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String code;
  final String name;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'code': code,
        'name': name,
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
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
    this.institutionName,
  });

  final int id;
  final int institutionId;
  final String code;
  final String name;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? institutionName;

  Map<String, Object?> toJson() => {
        'id': id,
        'institutionId': institutionId,
        'code': code,
        'name': name,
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
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
    this.campusName,
  });

  final int id;
  final int campusId;
  final String code;
  final String name;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? campusName;

  Map<String, Object?> toJson() => {
        'id': id,
        'campusId': campusId,
        'code': code,
        'name': name,
        'isActive': isActive,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (campusName != null) 'campusName': campusName,
      };
}

/// Role row with permissions.
class Role {
  Role({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.isSystem,
    required this.createdAt,
    required this.updatedAt,
    this.permissions = const [],
  });

  final int id;
  final String code;
  final String name;
  final String description;
  final bool isSystem;
  final DateTime createdAt;
  final DateTime updatedAt;
  List<String> permissions;

  Map<String, Object?> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'description': description,
        'isSystem': isSystem,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'permissions': permissions,
      };
}

/// User summary for admin listings.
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
    this.institutionName,
    this.campusName,
    this.departmentName,
  });

  final int id;
  final String name;
  final String email;
  final String status;
  final DateTime? lastLoginAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  List<String> roles;
  final String? institutionName;
  final String? campusName;
  final String? departmentName;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'status': status,
        'lastLoginAt': lastLoginAt?.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'roles': roles,
        if (institutionName != null) 'institutionName': institutionName,
        if (campusName != null) 'campusName': campusName,
        if (departmentName != null) 'departmentName': departmentName,
      };
}

/// Permission row.
class Permission {
  Permission({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.resource,
    required this.action,
    required this.createdAt,
  });

  final int id;
  final String code;
  final String name;
  final String description;
  final String resource;
  final String action;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'description': description,
        'resource': resource,
        'action': action,
        'createdAt': createdAt.toIso8601String(),
      };
}

/// Admin repository for institutional, RBAC, and user management.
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

  List<Institution> listInstitutions({bool? isActive, int limit = 200, int offset = 0}) {
    final where = isActive != null ? 'WHERE is_active = ?' : '';
    final params = isActive != null ? [isActive ? 1 : 0] : [];
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT * FROM institutions $where ORDER BY name LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_institutionFromRow).toList();
  }

  int countInstitutions({bool? isActive}) {
    final where = isActive != null ? 'WHERE is_active = ?' : '';
    final params = isActive != null ? [isActive ? 1 : 0] : [];
    return _db.select('SELECT COUNT(*) AS total FROM institutions $where', params).first['total'] as int;
  }

  int createInstitution({
    required String code,
    required String name,
    bool isActive = true,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO institutions (code, name, is_active, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
      [code, name, isActive ? 1 : 0, now, now],
    );
    return _db.lastInsertRowId;
  }

  void updateInstitution(int id, {
    String? code,
    String? name,
    bool? isActive,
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
    add('is_active', isActive == null ? null : (isActive ? 1 : 0));
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE institutions SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteInstitution(int id) {
    _db.execute('DELETE FROM institutions WHERE id = ?', [id]);
  }

  Institution _institutionFromRow(Row row) {
    return Institution(
      id: row['id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      isActive: (row['is_active'] as int) == 1,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Campuses
  // ──────────────────────────────────────────────────────────────

  Campus? findCampusById(int id) {
    final rows = _db.select(
      'SELECT c.*, i.name AS institution_name FROM campuses c JOIN institutions i ON i.id = c.institution_id WHERE c.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _campusFromRow(rows.first);
  }

  List<Campus> listCampuses({int? institutionId, bool? isActive, int limit = 200, int offset = 0}) {
    final where = <String>[];
    final params = <Object?>[];
    if (institutionId != null) {
      where.add('c.institution_id = ?');
      params.add(institutionId);
    }
    if (isActive != null) {
      where.add('c.is_active = ?');
      params.add(isActive ? 1 : 0);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT c.*, i.name AS institution_name FROM campuses c JOIN institutions i ON i.id = c.institution_id ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY c.name LIMIT ? OFFSET ?',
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
      where.add('is_active = ?');
      params.add(isActive ? 1 : 0);
    }
    return _db.select('SELECT COUNT(*) AS total FROM campuses ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}', params).first['total'] as int;
  }

  int createCampus({
    required int institutionId,
    required String code,
    required String name,
    bool isActive = true,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO campuses (institution_id, code, name, is_active, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
      [institutionId, code, name, isActive ? 1 : 0, now, now],
    );
    return _db.lastInsertRowId;
  }

  void updateCampus(int id, {
    String? code,
    String? name,
    bool? isActive,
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
    add('is_active', isActive == null ? null : (isActive ? 1 : 0));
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
      isActive: (row['is_active'] as int) == 1,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      institutionName: row['institution_name'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Departments
  // ──────────────────────────────────────────────────────────────

  Department? findDepartmentById(int id) {
    final rows = _db.select(
      'SELECT d.*, c.name AS campus_name FROM departments d JOIN campuses c ON c.id = d.campus_id WHERE d.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _departmentFromRow(rows.first);
  }

  List<Department> listDepartments({int? campusId, bool? isActive, int limit = 200, int offset = 0}) {
    final where = <String>[];
    final params = <Object?>[];
    if (campusId != null) {
      where.add('d.campus_id = ?');
      params.add(campusId);
    }
    if (isActive != null) {
      where.add('d.is_active = ?');
      params.add(isActive ? 1 : 0);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT d.*, c.name AS campus_name FROM departments d JOIN campuses c ON c.id = d.campus_id ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY d.name LIMIT ? OFFSET ?',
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
      where.add('is_active = ?');
      params.add(isActive ? 1 : 0);
    }
    return _db.select('SELECT COUNT(*) AS total FROM departments ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}', params).first['total'] as int;
  }

  int createDepartment({
    required int campusId,
    required String code,
    required String name,
    bool isActive = true,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO departments (campus_id, code, name, is_active, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
      [campusId, code, name, isActive ? 1 : 0, now, now],
    );
    return _db.lastInsertRowId;
  }

  void updateDepartment(int id, {
    String? code,
    String? name,
    bool? isActive,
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
    add('is_active', isActive == null ? null : (isActive ? 1 : 0));
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE departments SET ${sets.join(', ')} WHERE id = ?', params);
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
      isActive: (row['is_active'] as int) == 1,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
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
    final rows = _db.select('SELECT * FROM roles ORDER BY code LIMIT ? OFFSET ?', [limit, offset]);
    final roles = rows.map(_roleFromRow).toList();
    for (final role in roles) {
      role.permissions = getPermissionsForRole(role.id);
    }
    return roles;
  }

  int countRoles() {
    return _db.select('SELECT COUNT(*) AS total FROM roles').first['total'] as int;
  }

  int createRole({
    required String code,
    required String name,
    required String description,
    bool isSystem = false,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO roles (code, name, description, is_system, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
      [code, name, description, isSystem ? 1 : 0, now, now],
    );
    return _db.lastInsertRowId;
  }

  void updateRole(int id, {
    String? code,
    String? name,
    String? description,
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
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE roles SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteRole(int id) {
    // Check if system role
    final rows = _db.select('SELECT is_system FROM roles WHERE id = ?', [id]);
    if (rows.isNotEmpty && (rows.first['is_system'] as int) == 1) {
      throw StateError('Cannot delete system role');
    }
    _db.execute('DELETE FROM roles WHERE id = ?', [id]);
  }

  List<String> getPermissionsForRole(int roleId) {
    final rows = _db.select(
      'SELECT p.code FROM permissions p JOIN role_permissions rp ON rp.permission_id = p.id WHERE rp.role_id = ? ORDER BY p.resource, p.action',
      [roleId],
    );
    return rows.map((r) => r['code'] as String).toList();
  }

  void assignPermissionToRole(int roleId, int permissionId) {
    _db.execute('INSERT OR IGNORE INTO role_permissions (role_id, permission_id) VALUES (?, ?)', [roleId, permissionId]);
  }

  void removePermissionFromRole(int roleId, int permissionId) {
    _db.execute('DELETE FROM role_permissions WHERE role_id = ? AND permission_id = ?', [roleId, permissionId]);
  }

  Role _roleFromRow(Row row) {
    return Role(
      id: row['id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      description: row['description'] as String,
      isSystem: (row['is_system'] as int) == 1,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Permissions
  // ──────────────────────────────────────────────────────────────

  Permission? findPermissionById(int id) {
    final rows = _db.select('SELECT * FROM permissions WHERE id = ?', [id]);
    return rows.isEmpty ? null : _permissionFromRow(rows.first);
  }

  List<Permission> listPermissions({String? resource, int limit = 500, int offset = 0}) {
    final where = resource != null ? 'WHERE resource = ?' : '';
    final params = resource != null ? [resource] : [];
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT * FROM permissions $where ORDER BY resource, action LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_permissionFromRow).toList();
  }

  int countPermissions({String? resource}) {
    final where = resource != null ? 'WHERE resource = ?' : '';
    final params = resource != null ? [resource] : [];
    return _db.select('SELECT COUNT(*) AS total FROM permissions $where', params).first['total'] as int;
  }

  int createPermission({
    required String code,
    required String name,
    required String description,
    required String resource,
    required String action,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO permissions (code, name, description, resource, action, created_at) VALUES (?, ?, ?, ?, ?, ?)',
      [code, name, description, resource, action, now],
    );
    return _db.lastInsertRowId;
  }

  void updatePermission(int id, {
    String? code,
    String? name,
    String? description,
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
    if (sets.isEmpty) return;
    params.add(id);
    _db.execute('UPDATE permissions SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deletePermission(int id) {
    _db.execute('DELETE FROM permissions WHERE id = ?', [id]);
  }

  Permission _permissionFromRow(Row row) {
    return Permission(
      id: row['id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      description: row['description'] as String,
      resource: row['resource'] as String,
      action: row['action'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Users (Admin view)
  // ──────────────────────────────────────────────────────────────

  AdminUserSummary? findUserById(int id) {
    final rows = _db.select(
      'SELECT u.*, i.name AS institution_name, c.name AS campus_name, d.name AS department_name '
      'FROM users u '
      'LEFT JOIN institutions i ON i.id = u.institution_id '
      'LEFT JOIN campuses c ON c.id = u.campus_id '
      'LEFT JOIN departments d ON d.id = u.department_id '
      'WHERE u.id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    final user = _userSummaryFromRow(rows.first);
    user.roles = _getUserRoles(id);
    return user;
  }

  List<AdminUserSummary> listUsers({
    String? status,
    String? query,
    int? institutionId,
    int limit = 200,
    int offset = 0,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('u.status = ?');
      params.add(status);
    }
    if (query != null && query.isNotEmpty) {
      where.add('(u.name LIKE ? OR u.email LIKE ?)');
      params.add('%$query%');
      params.add('%$query%');
    }
    if (institutionId != null) {
      where.add('u.institution_id = ?');
      params.add(institutionId);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT u.*, i.name AS institution_name, c.name AS campus_name, d.name AS department_name '
      'FROM users u '
      'LEFT JOIN institutions i ON i.id = u.institution_id '
      'LEFT JOIN campuses c ON c.id = u.campus_id '
      'LEFT JOIN departments d ON d.id = u.department_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY u.name LIMIT ? OFFSET ?',
      params,
    );
    final users = rows.map(_userSummaryFromRow).toList();
    for (final user in users) {
      user.roles = _getUserRoles(user.id);
    }
    return users;
  }

  int countUsers({String? status, String? query, int? institutionId}) {
    final where = <String>[];
    final params = <Object?>[];
    if (status != null) {
      where.add('status = ?');
      params.add(status);
    }
    if (query != null && query.isNotEmpty) {
      where.add('(name LIKE ? OR email LIKE ?)');
      params.add('%$query%');
      params.add('%$query%');
    }
    if (institutionId != null) {
      where.add('institution_id = ?');
      params.add(institutionId);
    }
    return _db.select('SELECT COUNT(*) AS total FROM users ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}', params).first['total'] as int;
  }

  int createUser({
    required String name,
    required String email,
    required String passwordHash,
    String status = 'ATIVO',
    int? institutionId,
    int? campusId,
    int? departmentId,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO users (name, email, password_hash, status, institution_id, campus_id, department_id, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [name, email, passwordHash, status, institutionId, campusId, departmentId, now, now],
    );
    return _db.lastInsertRowId;
  }

  void updateUser(int id, {
    String? name,
    String? email,
    String? status,
    int? institutionId,
    int? campusId,
    int? departmentId,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }
    add('name', name);
    add('email', email);
    add('status', status);
    add('institution_id', institutionId);
    add('campus_id', campusId);
    add('department_id', departmentId);
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE users SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteUser(int id) {
    // Check if this is the last admin
    final adminRole = _db.select('SELECT id FROM roles WHERE code = ?', ['ADMINISTRADOR']);
    if (adminRole.isNotEmpty) {
      final adminRoleId = adminRole.first['id'] as int;
      final adminCount = _db.select(
        'SELECT COUNT(*) AS total FROM user_roles WHERE role_id = ?',
        [adminRoleId],
      ).first['total'] as int;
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
      'UPDATE users SET password_hash = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [newPasswordHash, id],
    );
  }

  List<String> _getUserRoles(int userId) {
    final rows = _db.select(
      'SELECT r.code FROM roles r JOIN user_roles ur ON ur.role_id = r.id WHERE ur.user_id = ?',
      [userId],
    );
    return rows.map((r) => r['code'] as String).toList();
  }

  void assignRoleToUser(int userId, int roleId) {
    _db.execute('INSERT OR IGNORE INTO user_roles (user_id, role_id) VALUES (?, ?)', [userId, roleId]);
  }

  void removeRoleFromUser(int userId, int roleId) {
    _db.execute('DELETE FROM user_roles WHERE user_id = ? AND role_id = ?', [userId, roleId]);
  }

  AdminUserSummary _userSummaryFromRow(Row row) {
    return AdminUserSummary(
      id: row['id'] as int,
      name: row['name'] as String,
      email: row['email'] as String,
      status: row['status'] as String,
      lastLoginAt: row['last_login_at'] == null ? null : DateTime.parse(row['last_login_at'] as String),
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      institutionName: row['institution_name'] as String?,
      campusName: row['campus_name'] as String?,
      departmentName: row['department_name'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // User Roles & Permissions (from UserRepository)
  // ──────────────────────────────────────────────────────────────

  bool hasPermission(int userId, String permissionCode) {
    // ADMINISTRADOR bypass
    final adminRole = _db.select('SELECT id FROM roles WHERE code = ?', ['ADMINISTRADOR']);
    if (adminRole.isNotEmpty) {
      final adminRoleId = adminRole.first['id'] as int;
      final isAdmin = _db.select(
        'SELECT 1 FROM user_roles WHERE user_id = ? AND role_id = ?',
        [userId, adminRoleId],
      ).isNotEmpty;
      if (isAdmin) return true;
    }
    final perm = _db.select('SELECT id FROM permissions WHERE code = ?', [permissionCode]);
    if (perm.isEmpty) return false;
    final permId = perm.first['id'] as int;
    return _db.select(
      'SELECT 1 FROM user_roles ur JOIN role_permissions rp ON rp.role_id = ur.role_id WHERE ur.user_id = ? AND rp.permission_id = ?',
      [userId, permId],
    ).isNotEmpty;
  }

  List<String> getUserPermissions(int userId) {
    final rows = _db.select(
      'SELECT p.code FROM permissions p '
      'JOIN role_permissions rp ON rp.permission_id = p.id '
      'JOIN user_roles ur ON ur.role_id = rp.role_id '
      'WHERE ur.user_id = ?',
      [userId],
    );
    return rows.map((r) => r['code'] as String).toList();
  }
}