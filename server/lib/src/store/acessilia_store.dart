import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Persistent JSON-backed store replicating the core backend domain of acessilia-ufg
/// (acessibility preferences, materials + TTS chunks, webhooks, SSE notifications).
class AcessiliaStore {
  AcessiliaStore({String? storagePath, bool enablePersistence = true})
      : _storageFile = enablePersistence
            ? File(
                storagePath ??
                    Platform.environment['DATA_FILE'] ??
                    'data/acessilia_db.json',
              )
            : null {
    _loadOrSeed();
  }

  final File? _storageFile;

  final Map<String, Map<String, dynamic>> _preferencesByUser = {};

  final List<Map<String, dynamic>> _materials = [];
  final Map<String, Map<String, dynamic>> _jobsByExternalId = {};

  final Map<String, Map<String, dynamic>> _usersById = {};
  final Map<String, Map<String, dynamic>> _rolesByCode = {};
  final Map<String, List<String>> _userRolesByUserId = {};
  final Map<String, Map<String, dynamic>> _auditLogs = {};

  final List<Map<String, dynamic>> _courses = [];
  final List<Map<String, dynamic>> _subjects = [];
  final List<Map<String, dynamic>> _classes = [];
  final List<Map<String, dynamic>> _enrollments = [];

  final List<Map<String, dynamic>> _materialVersions = [];
  final List<Map<String, dynamic>> _reviews = [];
  final List<Map<String, dynamic>> _certificates = [];
  final List<Map<String, dynamic>> _accessibilityRequests = [];

  final StreamController<Map<String, dynamic>> _notificationController =
      StreamController.broadcast();

  Stream<Map<String, dynamic>> get notificationsStream =>
      _notificationController.stream;

  void _loadOrSeed() {
    final file = _storageFile;
    var loaded = false;
    if (file != null && file.existsSync()) {
      try {
        final raw = jsonDecode(file.readAsStringSync());
        if (raw is Map<String, dynamic>) {
          loaded = true;
          final prefs = raw['preferences'];
          if (prefs is Map) {
            prefs.forEach((key, value) {
              if (value is Map) {
                _preferencesByUser[key.toString()] = Map<String, dynamic>.from(value);
              }
            });
          }
          final mats = raw['materials'];
          if (mats is List) {
            for (final item in mats) {
              if (item is Map) {
                _materials.add(Map<String, dynamic>.from(item));
              }
            }
          }
          final jobs = raw['jobs'];
          if (jobs is Map) {
            jobs.forEach((key, value) {
              if (value is Map) {
                _jobsByExternalId[key.toString()] = Map<String, dynamic>.from(value);
              }
            });
          }
          final users = raw['users'];
          if (users is Map) {
            users.forEach((key, value) {
              if (value is Map) {
                _usersById[key.toString()] = Map<String, dynamic>.from(value);
              }
            });
          }
          final roles = raw['roles'];
          if (roles is Map) {
            roles.forEach((key, value) {
              if (value is Map) {
                _rolesByCode[key.toString()] = Map<String, dynamic>.from(value);
              }
            });
          }
        }
      } catch (_) {
        loaded = false;
        _preferencesByUser.clear();
        _materials.clear();
        _jobsByExternalId.clear();
        _usersById.clear();
        _rolesByCode.clear();
        _userRolesByUserId.clear();
        _auditLogs.clear();
        _courses.clear();
        _subjects.clear();
        _classes.clear();
        _enrollments.clear();
        _materialVersions.clear();
        _reviews.clear();
        _certificates.clear();
        _accessibilityRequests.clear();
      }
    }

    if (!loaded) {
      _seedData();
    } else {
      if (!_preferencesByUser.containsKey('default')) {
        _seedPreferences();
      }
      if (_materials.isEmpty) {
        _seedMaterials();
      }
      if (_jobsByExternalId.isEmpty) {
        _seedJobs();
      }
      if (_usersById.isEmpty) {
        _seedUsers();
      }
      if (_rolesByCode.isEmpty) {
        _seedRoles();
      }
    }
    _persist();
  }

  void _persist() {
    final file = _storageFile;
    if (file == null) return;
    if (!file.parent.existsSync()) {
      file.parent.createSync(recursive: true);
    }
    final payload = <String, dynamic>{
      'preferences': _preferencesByUser,
      'materials': _materials,
      'jobs': _jobsByExternalId,
      'users': _usersById,
      'roles': _rolesByCode,
      'auditLogs': _auditLogs,
      'courses': _courses,
      'subjects': _subjects,
      'classes': _classes,
      'enrollments': _enrollments,
      'materialVersions': _materialVersions,
      'reviews': _reviews,
      'certificates': _certificates,
      'accessibilityRequests': _accessibilityRequests,
    };
    file.writeAsStringSync(jsonEncode(payload));
  }

  static const defaultPreferences = <String, Object>{
    'contrastMode': 'normal',
    'fontSize': 16,
    'dyslexiaFont': false,
    'preferredDownloadFormat': 'HTML',
  };

  void _seedData() {
    _seedPreferences();
    _seedMaterials();
    _seedJobs();
    _seedUsers();
    _seedRoles();
  }

  void _seedPreferences() {
    _preferencesByUser['default'] = Map<String, dynamic>.from(defaultPreferences);
  }

  void _seedMaterials() {
    _materials.addAll(<Map<String, dynamic>>[
      <String, dynamic>{
        'id': 1,
        'title': 'Introdução à Acessibilidade Digital',
        'description':
            'Guia prático sobre WCAG, leitores de tela e semântica.',
        'status': 'PUBLICADO',
        'htmlContent':
            '<h1>Introdução à Acessibilidade Digital</h1>\n'
            '<p>Acessibilidade garante que todas as pessoas possam navegar e compreender conteúdos digitais.</p>\n'
            '<p>O uso correto de cabeçalhos e rótulos semânticos melhora a experiência em leitores de tela.</p>',
      },
      <String, dynamic>{
        'id': 2,
        'title': 'Documentos Acessíveis na UFG',
        'description':
            'Boas práticas para conversão de PDFs e materiais acadêmicos.',
        'status': 'AGUARDANDO_REVISAO',
        'htmlContent':
            '<h1>Documentos Acessíveis na UFG</h1>\n'
            '<p>Materiais acadêmicos devem possuir texto selecionável, estrutura hierárquica e descrições alternativas.</p>',
      },
    ]);
  }

  void _seedJobs() {
    _jobsByExternalId['job-demo-1'] = <String, dynamic>{
      'externalJobId': 'job-demo-1',
      'materialId': 2,
      'status': 'PROCESSING',
    };
  }

  void _seedUsers() {
    _usersById['default'] = <String, dynamic>{
      'id': 'default',
      'name': 'Admin',
      'email': 'admin@acessilia.ufg.br',
      'passwordHash': 'hashed_admin',
      'roleCode': 'ADMIN',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _usersById['admin'] = <String, dynamic>{
      'id': 'admin',
      'name': 'Carlos Silva',
      'email': 'carlos.silva@ufg.br',
      'passwordHash': 'hashed_admin',
      'roleCode': 'ADMIN',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
  }

  void _seedRoles() {
    _rolesByCode['ADMIN'] = <String, dynamic>{
      'code': 'ADMIN',
      'description': 'Administrador do sistema',
      'permissions': [
        'user_manage',
        'course_manage',
        'material_manage',
        'review_manage',
        'certificate_manage',
        'audit_logs',
        'admin_access',
      ],
    };
    _rolesByCode['GESTOR'] = <String, dynamic>{
      'code': 'GESTOR',
      'description': 'Gestor de acessibilidade',
      'permissions': [
        'user_manage',
        'course_manage',
        'material_manage',
        'review_manage',
        'certificate_manage',
        'audit_logs',
        'user_access',
        'admin_access',
      ],
    };
    _rolesByCode['DOCENTE'] = <String, dynamic>{
      'code': 'DOCENTE',
      'description': 'Docente',
      'permissions': [
        'user_access',
        'material_access',
        'review_access',
        'certificate_access',
        'audit_logs',
      ],
    };
    _rolesByCode['REVISORA'] = <String, dynamic>{
      'code': 'REVISORA',
      'description': 'Revisora de acessibilidade',
      'permissions': [
        'user_access',
        'material_access',
        'review_access',
        'certificate_access',
        'audit_logs',
        'user_manage',
      ],
    };
    _rolesByCode['DISCENTE'] = <String, dynamic>{
      'code': 'DISCENTE',
      'description': 'Discente',
      'permissions': [
        'user_access',
        'material_access',
        'review_access',
        'certificate_access',
        'audit_logs',
      ],
    };
  }

  Map<String, dynamic> getPreferences([String userId = 'default']) {
    final prefs = _preferencesByUser[userId] ?? _preferencesByUser['default'];
    return prefs != null
        ? Map<String, dynamic>.from(prefs)
        : Map<String, dynamic>.from(defaultPreferences);
  }

  void savePreferences(
    Map<String, dynamic> prefs, {
    String userId = 'default',
  }) {
    final current = getPreferences(userId);
    if (prefs['contrastMode'] != null) {
      current['contrastMode'] = prefs['contrastMode'];
    }
    if (prefs['fontSize'] != null) {
      current['fontSize'] = prefs['fontSize'];
    }
    if (prefs['dyslexiaFont'] != null) {
      current['dyslexiaFont'] = prefs['dyslexiaFont'];
    }
    if (prefs['preferredDownloadFormat'] != null) {
      current['preferredDownloadFormat'] = prefs['preferredDownloadFormat'];
    }
    _preferencesByUser[userId] = current;
    _persist();
  }

  List<Map<String, dynamic>> listMaterials() =>
      List<Map<String, dynamic>>.unmodifiable(_materials);

  Map<String, dynamic>? findMaterialById(int id) {
    for (final material in _materials) {
      if (material['id'] == id) return material;
    }
    return null;
  }

  List<Map<String, dynamic>> createTtsChunksFromHtml(String html) {
    final stripped = html
        .replaceAll(RegExp(r'<[^>]+>'), '\n')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    return List<Map<String, dynamic>>.generate(
      stripped.length,
      (index) {
        return <String, dynamic>{
          'index': index,
          'text': stripped[index],
        };
      },
    );
  }

  List<String> getAvailableVoices() => const <String>[
        'pt_BR-faber-medium',
        'pt_BR-edresson-low',
      ];

  Map<String, dynamic>? findJob(String externalJobId) =>
      _jobsByExternalId[externalJobId];

  void completeJob(String externalJobId, String status) {
    final job = _jobsByExternalId[externalJobId];
    if (job == null) return;
    job['status'] = status;

    final materialId = job['materialId'] as int?;
    if (materialId != null) {
      final material = findMaterialById(materialId);
      if (material != null) {
        material['status'] =
            status == 'COMPLETED' ? 'AGUARDANDO_REVISAO' : 'ERRO';
      }
    }

    _persist();

    emitNotification(<String, dynamic>{
      'type': 'JOB_$status',
      'externalJobId': externalJobId,
      'materialId': materialId,
      'message': status == 'COMPLETED'
          ? 'Processamento concluído para o material $materialId.'
          : 'Falha no processamento do material $materialId.',
    });
  }

  void emitNotification(Map<String, dynamic> event) {
    if (!_notificationController.isClosed) {
      _notificationController.add(event);
    }
  }

  void dispose() {
    _notificationController.close();
  }

  void createUser(
    String userId,
    String name,
    String email,
    String passwordHash,
    String roleCode,
  ) {
    if (_usersById.containsKey(userId)) {
      throw Exception('User already exists');
    }
    final user = <String, dynamic>{
      'id': userId,
      'name': name,
      'email': email,
      'passwordHash': passwordHash,
      'roleCode': roleCode,
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _usersById[userId] = user;
    _userRolesByUserId[userId] = [roleCode];

    _auditLogs['${userId}_create_user'] = {
      'userId': userId,
      'action': 'create_user',
      'timestamp': DateTime.now().toIso8601String(),
      'details': {'name': name, 'email': email, 'role': roleCode},
    };
    _persist();
  }

  Map<String, dynamic> getUser(String userId) {
    final user = _usersById[userId];
    if (user == null) {
      throw Exception('User not found');
    }
    return Map<String, dynamic>.from(user);
  }

  Map<String, dynamic> getUserByEmail(String email) {
    final user = _usersById.values.firstWhere(
      (u) => u['email'] == email,
      orElse: () {
        throw Exception('User not found');
      },
    );
    return Map<String, dynamic>.from(user);
  }

  List<Map<String, dynamic>> getUsers([String? userId]) {
    if (userId != null) {
      return [_usersById[userId]!];
    }
    return _usersById.values.map((u) => Map<String, dynamic>.from(u)).toList();
  }

  void assignRole(String userId, String roleCode) {
    final user = _usersById[userId];
    final role = _rolesByCode[roleCode];

    if (user == null) {
      throw Exception('User not found');
    }
    if (role == null) {
      throw Exception('Role not found');
    }

    _userRolesByUserId[userId] = [role['code'] ?? ''];

    _auditLogs['${userId}_assign_role'] = {
      'userId': userId,
      'action': 'assign_role',
      'timestamp': DateTime.now().toIso8601String(),
      'details': {'new_role': roleCode},
    };

    _persist();
  }

  List<String> getUserRoles(String userId) {
    return _userRolesByUserId[userId] ?? [];
  }

  String getUserRoleCode(String userId) {
    final roles = _userRolesByUserId[userId] ?? [];
    if (roles.isNotEmpty) {
      return roles.first;
    }
    return 'UNKNOWN';
  }

  bool hasPermission(String userId, String permission) {
    final user = _usersById[userId];
    if (user == null) {
      return false;
    }
    final roleCode = user['roleCode'] as String;
    final role = _rolesByCode[roleCode];
    if (role == null) {
      return false;
    }
    return role['permissions']?.contains(permission) ?? false;
  }

  void createCourse(
    String courseId,
    String name,
    String description,
    String status,
  ) {
    _courses.add(<String, dynamic>{
      'id': courseId,
      'name': name,
      'description': description,
      'status': status,
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  Map<String, dynamic> getCourse(String courseId) {
    final course = _courses.firstWhere(
      (c) => c['id'] == courseId,
      orElse: () {
        throw Exception('Course not found');
      },
    );
    return Map<String, dynamic>.from(course);
  }

  List<Map<String, dynamic>> listCourses() =>
      _courses.map((c) => Map<String, dynamic>.from(c)).toList();

  void createSubject(
    String subjectId,
    String courseId,
    String name,
    String description,
  ) {
    _subjects.add(<String, dynamic>{
      'id': subjectId,
      'courseId': courseId,
      'name': name,
      'description': description,
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  Map<String, dynamic> getSubject(String subjectId) {
    final subject = _subjects.firstWhere(
      (s) => s['id'] == subjectId,
      orElse: () {
        throw Exception('Subject not found');
      },
    );
    return Map<String, dynamic>.from(subject);
  }

  List<Map<String, dynamic>> listSubjects(String courseId) {
    return _subjects
        .where((s) => s['courseId'] == courseId)
        .map((s) => Map<String, dynamic>.from(s))
        .toList();
  }

  void createClass(
    String classId,
    String courseId,
    String subjectId,
    String name,
    String description,
  ) {
    _classes.add(<String, dynamic>{
      'id': classId,
      'courseId': courseId,
      'subjectId': subjectId,
      'name': name,
      'description': description,
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  Map<String, dynamic> getClass(String classId) {
    final classItem = _classes.firstWhere(
      (c) => c['id'] == classId,
      orElse: () {
        throw Exception('Class not found');
      },
    );
    return Map<String, dynamic>.from(classItem);
  }

  List<Map<String, dynamic>> listClasses(String courseId, String subjectId) {
    return _classes
        .where((c) => c['courseId'] == courseId && c['subjectId'] == subjectId)
        .map((c) => Map<String, dynamic>.from(c))
        .toList();
  }

  void enrollUser(String userId, String classId) {
    _enrollments.add(<String, dynamic>{
      'userId': userId,
      'classId': classId,
      'enrolledAt': DateTime.now().toIso8601String(),
      'status': 'ACTIVE',
    });
  }

  List<Map<String, dynamic>> listEnrollments(String userId) {
    return _enrollments
        .where((e) => e['userId'] == userId)
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  void createMaterialVersion(
    int materialId,
    String versionType,
    Map<String, dynamic> metadata,
  ) {
    _materialVersions.add(<String, dynamic>{
      'id': DateTime.now().millisecondsSinceEpoch,
      'materialId': materialId,
      'versionType': versionType,
      'metadata': metadata,
      'createdAt': DateTime.now().toIso8601String(),
    });
  }

  void createReview(
    String materialId,
    String userId,
    String comment,
    String rating,
  ) {
    _reviews.add(<String, dynamic>{
      'id': DateTime.now().millisecondsSinceEpoch,
      'materialId': materialId,
      'userId': userId,
      'comment': comment,
      'rating': int.parse(rating),
      'createdAt': DateTime.now().toIso8601String(),
    });
  }

  void createCertificate(
    String userId,
    String materialId,
    String certificateId,
    String issuedAt,
    String expiresAt,
  ) {
    _certificates.add(<String, dynamic>{
      'id': DateTime.now().millisecondsSinceEpoch,
      'userId': userId,
      'materialId': materialId,
      'certificateId': certificateId,
      'issuedAt': issuedAt,
      'expiresAt': expiresAt,
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
    });
  }

  void createAccessibilityRequest(
    String userId,
    String materialId,
    String requestType,
    String description,
  ) {
    _accessibilityRequests.add(<String, dynamic>{
      'id': DateTime.now().millisecondsSinceEpoch,
      'userId': userId,
      'materialId': materialId,
      'requestType': requestType,
      'description': description,
      'status': 'PENDING',
      'createdAt': DateTime.now().toIso8601String(),
    });
  }

  void emitAuditLog(
    String userId,
    String action,
    Map<String, dynamic> details,
  ) {
    _auditLogs['${userId}_$action'] = {
      'userId': userId,
      'action': action,
      'timestamp': DateTime.now().toIso8601String(),
      'details': details,
    };
    _persist();
  }
}