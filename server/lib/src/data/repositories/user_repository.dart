import 'package:sqlite3/sqlite3.dart';

/// A user row joined with its role and permission codes.
class AppUser {
  AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.status,
    required this.passwordHash,
    this.socialName,
    this.registrationNumber,
    this.phone,
    this.failedLoginAttempts = 0,
    this.lockedUntil,
    this.lastLoginAt,
    this.createdAt,
    List<String>? roles,
    List<String>? permissions,
  })  : roles = roles ?? const [],
        permissions = permissions ?? const [];

  final int id;
  final String name;
  final String? socialName;
  final String email;
  final String? registrationNumber;
  final String? phone;
  final String status;
  final String passwordHash;
  final int failedLoginAttempts;
  final DateTime? lockedUntil;
  final DateTime? lastLoginAt;
  final DateTime? createdAt;
  final List<String> roles;
  final List<String> permissions;

  bool get isActive => status == 'ACTIVE';

  bool get isLocked {
    final until = lockedUntil;
    return until != null && until.isAfter(DateTime.now().toUtc());
  }

  bool get isAdmin => roles.contains('ADMINISTRADOR');

  String get displayName => (socialName?.trim().isNotEmpty ?? false)
      ? socialName!.trim()
      : name;

  bool can(String permission) => isAdmin || permissions.contains(permission);

  Map<String, Object?> toJson({bool includeSensitive = false}) => {
        'id': id,
        'name': name,
        'socialName': socialName,
        'email': email,
        'registrationNumber': registrationNumber,
        'phone': phone,
        'status': status,
        'lastLoginAt': lastLoginAt?.toIso8601String(),
        'createdAt': createdAt?.toIso8601String(),
        'roles': roles,
        'permissions': permissions,
        if (includeSensitive) 'failedLoginAttempts': failedLoginAttempts,
        if (includeSensitive) 'lockedUntil': lockedUntil?.toIso8601String(),
      };
}

/// Typed access to `users`, `user_roles`, `roles`, `role_permissions` and
/// `permissions`, including login lockout bookkeeping and the last-admin rule.
class UserRepository {
  UserRepository(this._db);

  final Database _db;

  static const int maxFailedLoginAttempts = 5;
  static const Duration lockoutDuration = Duration(minutes: 15);

  AppUser? findByEmail(String email) {
    final rows = _db.select(
      'SELECT * FROM users WHERE lower(email) = lower(?) LIMIT 1',
      [email.trim()],
    );
    return rows.isEmpty ? null : _hydrate(rows.first);
  }

  AppUser? findById(int id) {
    final rows = _db.select('SELECT * FROM users WHERE id = ?', [id]);
    return rows.isEmpty ? null : _hydrate(rows.first);
  }

  List<AppUser> list({String? query, String? status, int limit = 200}) {
    final where = <String>[];
    final params = <Object?>[];
    if (query != null && query.trim().isNotEmpty) {
      where.add('(name LIKE ? OR email LIKE ? OR registration_number LIKE ?)');
      final like = '%${query.trim()}%';
      params..add(like)..add(like)..add(like);
    }
    if (status != null && status.isNotEmpty) {
      where.add('status = ?');
      params.add(status);
    }
    params.add(limit);
    final rows = _db.select(
      'SELECT * FROM users '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY name LIMIT ?',
      params,
    );
    return rows.map(_hydrate).toList();
  }

  int count() => _db.select('SELECT COUNT(*) AS total FROM users').first['total'] as int;

  int create({
    required String name,
    required String email,
    required String passwordHash,
    String? socialName,
    String? registrationNumber,
    String? phone,
    String status = 'ACTIVE',
    List<String> roles = const [],
  }) {
    _db.execute(
      'INSERT INTO users (name, social_name, email, registration_number, phone, '
      'password_hash, status) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [name, socialName, email.trim().toLowerCase(), registrationNumber, phone, passwordHash, status],
    );
    final id = _db.lastInsertRowId;
    if (roles.isNotEmpty) {
      setRoles(id, roles);
    }
    return id;
  }

  void update(
    int id, {
    String? name,
    String? socialName,
    String? email,
    String? registrationNumber,
    String? phone,
    String? status,
    String? passwordHash,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) {
        return;
      }
      sets.add('$column = ?');
      params.add(value);
    }

    add('name', name);
    add('social_name', socialName);
    add('email', email?.trim().toLowerCase());
    add('registration_number', registrationNumber);
    add('phone', phone);
    add('status', status);
    add('password_hash', passwordHash);
    if (sets.isEmpty) {
      return;
    }
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE users SET ${sets.join(', ')} WHERE id = ?', params);
  }

  /// Updates the password and clears the lockout state.
  void updatePassword(int id, String passwordHash) {
    _db.execute(
      'UPDATE users SET password_hash = ?, failed_login_attempts = 0, '
      'locked_until = NULL, updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [passwordHash, id],
    );
  }

  void recordSuccessfulLogin(int id) {
    _db.execute(
      'UPDATE users SET failed_login_attempts = 0, locked_until = NULL, '
      'last_login_at = CURRENT_TIMESTAMP, updated_at = CURRENT_TIMESTAMP '
      'WHERE id = ?',
      [id],
    );
  }

  /// Registers a failed attempt and locks the account after
  /// [maxFailedLoginAttempts] consecutive failures.
  DateTime? recordFailedLogin(int id) {
    _db.execute(
      'UPDATE users SET failed_login_attempts = failed_login_attempts + 1, '
      'updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [id],
    );
    final attempts = _db
        .select('SELECT failed_login_attempts FROM users WHERE id = ?', [id])
        .first['failed_login_attempts'] as int;
    if (attempts >= maxFailedLoginAttempts) {
      final until = DateTime.now().toUtc().add(lockoutDuration);
      _db.execute(
        'UPDATE users SET locked_until = ?, updated_at = CURRENT_TIMESTAMP '
        'WHERE id = ?',
        [until.toIso8601String(), id],
      );
      return until;
    }
    return null;
  }

  void clearLockout(int id) {
    _db.execute(
      'UPDATE users SET failed_login_attempts = 0, locked_until = NULL, '
      'updated_at = CURRENT_TIMESTAMP WHERE id = ?',
      [id],
    );
  }

  void delete(int id) {
    _db.execute('DELETE FROM users WHERE id = ?', [id]);
  }

  List<String> rolesFor(int userId) => _db
      .select(
        'SELECT r.code FROM user_roles ur JOIN roles r ON r.id = ur.role_id '
        'WHERE ur.user_id = ? ORDER BY ur.is_primary DESC, r.code',
        [userId],
      )
      .map((row) => row['code'] as String)
      .toList();

  List<String> permissionsFor(int userId) => _db
      .select(
        'SELECT DISTINCT p.code FROM user_roles ur '
        'JOIN role_permissions rp ON rp.role_id = ur.role_id '
        'JOIN permissions p ON p.id = rp.permission_id '
        'WHERE ur.user_id = ? ORDER BY p.code',
        [userId],
      )
      .map((row) => row['code'] as String)
      .toList();

  bool hasPermission(int userId, String permission) {
    final user = findById(userId);
    if (user == null || !user.isActive) {
      return false;
    }
    return user.can(permission);
  }

  void setRoles(int userId, List<String> roleCodes) {
    final ids = <int>[];
    for (final code in roleCodes) {
      final rows = _db.select('SELECT id FROM roles WHERE code = ?', [code]);
      if (rows.isNotEmpty) {
        ids.add(rows.first['id'] as int);
      }
    }
    _db.execute('DELETE FROM user_roles WHERE user_id = ?', [userId]);
    for (var i = 0; i < ids.length; i++) {
      _db.execute(
        'INSERT OR IGNORE INTO user_roles (user_id, role_id, is_primary) '
        'VALUES (?, ?, ?)',
        [userId, ids[i], i == 0 ? 1 : 0],
      );
    }
  }

  int activeAdminCount() => _db.select(
        'SELECT COUNT(DISTINCT u.id) AS total FROM users u '
        'JOIN user_roles ur ON ur.user_id = u.id '
        'JOIN roles r ON r.id = ur.role_id '
        "WHERE r.code = 'ADMINISTRADOR' AND u.status = 'ACTIVE'",
      ).first['total'] as int;

  /// True when [userId] is the only active administrator, so the caller can
  /// block deletion, deactivation or removal of the admin role.
  bool isLastActiveAdmin(int userId) {
    final user = findById(userId);
    if (user == null || !user.isAdmin || !user.isActive) {
      return false;
    }
    return activeAdminCount() <= 1;
  }

  /// Get UI preferences for a user from the user_ui_preferences table.
  Map<String, dynamic> getPreferences(int userId) {
    final rows = _db.select(
      'SELECT contrast_mode, font_size, dyslexia_font, '
      'preferred_download_format, reading_ruler '
      'FROM user_ui_preferences WHERE user_id = ?',
      [userId],
    );
    if (rows.isEmpty) {
      return {
        'contrastMode': 'normal',
        'highContrast': false,
        'fontSize': 16,
        'dyslexiaFont': false,
        'readingRuler': false,
        'preferredDownloadFormat': 'HTML',
      };
    }
    final row = rows.first;
    // Convert font_size string back to integer for API response
    final fontSizeStr = row['font_size'] as String;
    int fontSize;
    switch (fontSizeStr) {
      case 'normal':
        fontSize = 16;
        break;
      case 'font-lg':
        fontSize = 20;
        break;
      case 'font-xl':
        fontSize = 24;
        break;
      default:
        fontSize = 16;
    }
    final contrastMode = row['contrast_mode'] as String;
    return {
      'contrastMode': contrastMode,
      'highContrast': contrastMode == 'high',
      'fontSize': fontSize,
      'dyslexiaFont': (row['dyslexia_font'] as int) == 1,
      'readingRuler': ((row['reading_ruler'] as int?) ?? 0) == 1,
      'preferredDownloadFormat': row['preferred_download_format'] as String,
    };
  }

  /// Save UI preferences for a user to the user_ui_preferences table.
  void savePreferences(int userId, Map<String, dynamic> data) {
    // The preferences screen's switch emits `highContrast: bool`; the
    // persisted/API form is `contrastMode: 'high' | 'normal'`. Accept
    // either, with an explicit contrastMode taking precedence, and
    // never let an out-of-domain value hit the CHECK constraint.
    final rawContrastMode = data['contrastMode'] as String?;
    final contrastMode = switch (rawContrastMode) {
      'high' || 'normal' => rawContrastMode!,
      _ => data['highContrast'] == true ? 'high' : 'normal',
    };
    final fontSizeInput = data['fontSize'];
    // Convert fontSize to the expected string format for the DB constraint
    // DB expects: 'normal' (16px), 'font-lg' (20px), 'font-xl' (24px)
    String fontSize;
    if (fontSizeInput is num) {
      if (fontSizeInput <= 16) {
        fontSize = 'normal';
      } else if (fontSizeInput <= 20) {
        fontSize = 'font-lg';
      } else {
        fontSize = 'font-xl';
      }
    } else if (fontSizeInput is String &&
        const {'normal', 'font-lg', 'font-xl'}.contains(fontSizeInput)) {
      fontSize = fontSizeInput;
    } else {
      fontSize = 'normal';
    }
    final dyslexiaFont = data['dyslexiaFont'] == true ? 1 : 0;
    final readingRuler = data['readingRuler'] == true ? 1 : 0;
    final preferredDownloadFormatInput =
        data['preferredDownloadFormat'] as String? ?? 'HTML';
    // DB expects lowercase: 'html', 'pdf_ua', 'docx', 'txt', 'mp3', 'zip'.
    // The preferences screen lists the options in pt-BR, so accept
    // those spellings too ("PDF acessível", "texto", "áudio").
    const formatAliases = <String, String>{
      'html': 'html',
      'pdf_ua': 'pdf_ua',
      'pdf': 'pdf_ua',
      'pdf acessível': 'pdf_ua',
      'pdf acessivel': 'pdf_ua',
      'docx': 'docx',
      'txt': 'txt',
      'texto': 'txt',
      'mp3': 'mp3',
      'áudio': 'mp3',
      'audio': 'mp3',
      'zip': 'zip',
    };
    final preferredDownloadFormat =
        formatAliases[preferredDownloadFormatInput.trim().toLowerCase()] ??
        'html';

    _db.execute(
      '''INSERT INTO user_ui_preferences (user_id, contrast_mode, font_size, dyslexia_font, preferred_download_format, reading_ruler, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
         ON CONFLICT(user_id) DO UPDATE SET
           contrast_mode = excluded.contrast_mode,
           font_size = excluded.font_size,
           dyslexia_font = excluded.dyslexia_font,
           preferred_download_format = excluded.preferred_download_format,
           reading_ruler = excluded.reading_ruler,
           updated_at = CURRENT_TIMESTAMP''',
      [
        userId,
        contrastMode,
        fontSize,
        dyslexiaFont,
        preferredDownloadFormat,
        readingRuler,
      ],
    );
  }

  AppUser _hydrate(Row row) {
    final id = row['id'] as int;
    return AppUser(
      id: id,
      name: row['name'] as String,
      socialName: row['social_name'] as String?,
      email: row['email'] as String,
      registrationNumber: row['registration_number'] as String?,
      phone: row['phone'] as String?,
      status: row['status'] as String,
      passwordHash: row['password_hash'] as String,
      failedLoginAttempts: (row['failed_login_attempts'] as int?) ?? 0,
      lockedUntil: _parseDate(row['locked_until'] as String?),
      lastLoginAt: _parseDate(row['last_login_at'] as String?),
      createdAt: _parseDate(row['created_at'] as String?),
      roles: rolesFor(id),
      permissions: permissionsFor(id),
    );
  }

  static DateTime? _parseDate(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return DateTime.tryParse(raw.replaceFirst(' ', 'T'));
  }
}
