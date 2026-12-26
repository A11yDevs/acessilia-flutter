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
  final List<Map<String, dynamic>> _courseSubjects = [];

  final List<Map<String, dynamic>> _materialVersions = [];
  final List<Map<String, dynamic>> _materialAltTexts = [];
  final List<Map<String, dynamic>> _materialFeedbacks = [];
  final List<Map<String, dynamic>> _reviews = [];
  final List<Map<String, dynamic>> _certificates = [];
  final List<Map<String, dynamic>> _accessibilityRequests = [];

  // Admin: Instituições, Campi, Departamentos
  final List<Map<String, dynamic>> _institutions = [];
  final List<Map<String, dynamic>> _campuses = [];
  final List<Map<String, dynamic>> _departments = [];

  // Admin: Períodos acadêmicos
  final List<Map<String, dynamic>> _academicPeriods = [];

  // Admin: Roles e Permissões (granulares)
  final Map<String, Map<String, dynamic>> _roles = {};
  final Map<String, Map<String, dynamic>> _permissions = {};
  final Map<String, List<String>> _rolePermissions = {};

  // Admin: Usuários e Roles (sistema granular)
  final Map<String, Map<String, dynamic>> _users = {};
  final Map<String, List<String>> _userRoles = {};

  // Admin: Audit logs (lista para paginação)
  final List<Map<String, dynamic>> _auditLogsList = [];

  // Admin: Processing jobs (bot-acess webhook)
  final Map<String, Map<String, dynamic>> _processingJobs = {};

  // Admin: Backups
  final List<Map<String, dynamic>> _backups = [];

  // Admin: Configurações do sistema
  final Map<String, dynamic> _systemConfig = {};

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

          // Load new entities from old schema
          final courseSubjectsRaw = raw['course_subjects'];
          if (courseSubjectsRaw is List) {
            for (final item in courseSubjectsRaw) {
              if (item is Map) {
                _courseSubjects.add(Map<String, dynamic>.from(item));
              }
            }
          }

          final altTextsRaw = raw['material_alt_texts'];
          if (altTextsRaw is List) {
            for (final item in altTextsRaw) {
              if (item is Map) {
                _materialAltTexts.add(Map<String, dynamic>.from(item));
              }
            }
          }

          final feedbacksRaw = raw['material_feedbacks'];
          if (feedbacksRaw is List) {
            for (final item in feedbacksRaw) {
              if (item is Map) {
                _materialFeedbacks.add(Map<String, dynamic>.from(item));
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

          // Load admin data
          final adminAuditLogs = raw['auditLogs'];
          if (adminAuditLogs is List) {
            for (final item in adminAuditLogs) {
              if (item is Map) {
                _auditLogsList.add(Map<String, dynamic>.from(item));
              }
            }
          }

          final institutions = raw['institutions'];
          if (institutions is List) {
            for (final item in institutions) {
              if (item is Map) {
                _institutions.add(Map<String, dynamic>.from(item));
              }
            }
          }

          final campuses = raw['campuses'];
          if (campuses is List) {
            for (final item in campuses) {
              if (item is Map) {
                _campuses.add(Map<String, dynamic>.from(item));
              }
            }
          }

          final departments = raw['departments'];
          if (departments is List) {
            for (final item in departments) {
              if (item is Map) {
                _departments.add(Map<String, dynamic>.from(item));
              }
            }
          }

          final academicPeriods = raw['academicPeriods'];
          if (academicPeriods is List) {
            for (final item in academicPeriods) {
              if (item is Map) {
                _academicPeriods.add(Map<String, dynamic>.from(item));
              }
            }
          }

          final rolesAdmin = raw['adminRoles'];
          if (rolesAdmin is Map) {
            rolesAdmin.forEach((key, value) {
              if (value is Map) {
                _roles[key.toString()] = Map<String, dynamic>.from(value);
              }
            });
          }

          final usersAdmin = raw['adminUsers'];
          if (usersAdmin is Map) {
            usersAdmin.forEach((key, value) {
              if (value is Map) {
                _users[key.toString()] = Map<String, dynamic>.from(value);
              }
            });
          }

          final userRoles = raw['userRoles'];
          if (userRoles is Map) {
            userRoles.forEach((key, value) {
              if (value is List) {
                _userRoles[key.toString()] = List<String>.from(value);
              }
            });
          }

          final adminAuditLogsList = raw['adminAuditLogs'];
          if (adminAuditLogsList is List) {
            for (final item in adminAuditLogsList) {
              if (item is Map) {
                _auditLogsList.add(Map<String, dynamic>.from(item));
              }
            }
          }

          final permissions = raw['permissions'];
          if (permissions is Map) {
            permissions.forEach((key, value) {
              if (value is Map) {
                _permissions[key.toString()] = Map<String, dynamic>.from(value);
              }
            });
          }

          final rolePermissions = raw['rolePermissions'];
          if (rolePermissions is Map) {
            rolePermissions.forEach((key, value) {
              if (value is List) {
                _rolePermissions[key.toString()] = List<String>.from(value);
              }
            });
          }

          final processingJobs = raw['processingJobs'];
          if (processingJobs is Map) {
            processingJobs.forEach((key, value) {
              if (value is Map) {
                _processingJobs[key.toString()] = Map<String, dynamic>.from(value);
              }
            });
          }

          final backups = raw['backups'];
          if (backups is List) {
            for (final item in backups) {
              if (item is Map) {
                _backups.add(Map<String, dynamic>.from(item));
              }
            }
          }

          final systemConfig = raw['systemConfig'];
          if (systemConfig is Map) {
            _systemConfig.addAll(Map<String, dynamic>.from(systemConfig));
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
      'course_subjects': _courseSubjects,
      'materialVersions': _materialVersions,
      'materialAltTexts': _materialAltTexts,
      'materialFeedbacks': _materialFeedbacks,
      'reviews': _reviews,
      'certificates': _certificates,
      'accessibilityRequests': _accessibilityRequests,
      // Admin data
      'institutions': _institutions,
      'campuses': _campuses,
      'departments': _departments,
      'academicPeriods': _academicPeriods,
      'adminRoles': _roles,
      'permissions': _permissions,
      'rolePermissions': _rolePermissions,
      'adminUsers': _users,
      'userRoles': _userRoles,
      'adminAuditLogs': _auditLogsList,
      'processingJobs': _processingJobs,
      'backups': _backups,
      'systemConfig': _systemConfig,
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
    _seedAdminData();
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
        'user_access',
        'material_access',
        'review_access',
        'certificate_access',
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
        'material_access',
        'review_access',
        'certificate_access',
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

  void _seedAdminData() {
    _seedInstitutions();
    _seedCampuses();
    _seedDepartments();
    _seedAcademicPeriods();
    _seedRolesAndPermissions();
    _seedUsersWithRoles();
  }

  void _seedInstitutions() {
    _institutions.add(<String, dynamic>{
      'id': 1,
      'code': 'UFG',
      'name': 'Universidade Federal de Goiás',
      'tradeName': 'UFG',
      'cnpj': '01.567.601/0001-43',
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  void _seedCampuses() {
    _campuses.add(<String, dynamic>{
      'id': 1,
      'institutionId': 1,
      'code': 'SAMAMBAIA',
      'name': 'Campus Samambaia',
      'city': 'Goiânia',
      'state': 'GO',
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  void _seedDepartments() {
    _departments.add(<String, dynamic>{
      'id': 1,
      'campusId': 1,
      'code': 'INF',
      'name': 'Instituto de Informática',
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  void _seedAcademicPeriods() {
    _academicPeriods.add(<String, dynamic>{
      'id': 1,
      'institutionId': 1,
      'code': '2026.1',
      'startDate': '2026-02-01',
      'endDate': '2026-06-30',
      'isActive': 1,
      'createdAt': DateTime.now().toIso8601String(),
    });
  }

  void _seedRolesAndPermissions() {
    // Permissions
    final permissions = [
      // Institucional
      {'code': 'instituicoes.gerenciar', 'name': 'Gerenciar Instituições', 'module': 'institucional'},
      {'code': 'campuses.gerenciar', 'name': 'Gerenciar Campi', 'module': 'institucional'},
      {'code': 'departamentos.gerenciar', 'name': 'Gerenciar Departamentos', 'module': 'institucional'},
      // Acadêmico
      {'code': 'cursos.visualizar', 'name': 'Visualizar Cursos', 'module': 'academico'},
      {'code': 'cursos.gerenciar', 'name': 'Gerenciar Cursos', 'module': 'academico'},
      {'code': 'disciplinas.visualizar', 'name': 'Visualizar Disciplinas', 'module': 'academico'},
      {'code': 'disciplinas.gerenciar', 'name': 'Gerenciar Disciplinas', 'module': 'academico'},
      {'code': 'turmas.visualizar', 'name': 'Visualizar Turmas', 'module': 'academico'},
      {'code': 'turmas.gerenciar', 'name': 'Gerenciar Turmas', 'module': 'academico'},
      // Usuários & RBAC
      {'code': 'usuarios.visualizar', 'name': 'Visualizar Usuários', 'module': 'usuarios'},
      {'code': 'usuarios.criar', 'name': 'Criar Usuários', 'module': 'usuarios'},
      {'code': 'usuarios.editar', 'name': 'Editar Usuários', 'module': 'usuarios'},
      {'code': 'usuarios.desativar', 'name': 'Desativar Usuários', 'module': 'usuarios'},
      {'code': 'preferencias_acessibilidade.visualizar', 'name': 'Visualizar Preferências de Acessibilidade', 'module': 'acessibilidade'},
      {'code': 'preferencias_acessibilidade.editar', 'name': 'Editar Preferências de Acessibilidade', 'module': 'acessibilidade'},
      // Materiais
      {'code': 'materiais.visualizar', 'name': 'Visualizar Materiais', 'module': 'materiais'},
      {'code': 'materiais.baixar', 'name': 'Baixar Materiais', 'module': 'materiais'},
      {'code': 'materiais.enviar', 'name': 'Enviar Novos Materiais', 'module': 'materiais'},
      {'code': 'materiais.editar', 'name': 'Editar Materiais', 'module': 'materiais'},
      {'code': 'materiais.excluir', 'name': 'Excluir Materiais', 'module': 'materiais'},
      // Jobs & Integração bot-acess
      {'code': 'processing_jobs.gerenciar', 'name': 'Gerenciar Jobs de Processamento', 'module': 'jobs'},
      // Revisões
      {'code': 'revisoes.visualizar', 'name': 'Visualizar Revisões', 'module': 'revisoes'},
      {'code': 'revisoes.avaliar', 'name': 'Avaliar e Revisar Materiais', 'module': 'revisoes'},
      {'code': 'revisoes.aprovar', 'name': 'Aprovar ou Reprovar Materiais', 'module': 'revisoes'},
      // Solicitações
      {'code': 'solicitacoes.visualizar', 'name': 'Visualizar Solicitações de Acessibilidade', 'module': 'solicitacoes'},
      {'code': 'solicitacoes.criar', 'name': 'Criar Solicitação de Acessibilidade', 'module': 'solicitacoes'},
      {'code': 'solicitacoes.gerenciar', 'name': 'Gerenciar Solicitações de Acessibilidade', 'module': 'solicitacoes'},
      // Auditoria & Configurações
      {'code': 'auditoria.visualizar', 'name': 'Visualizar Logs de Auditoria', 'module': 'auditoria'},
      {'code': 'configuracoes.gerenciar', 'name': 'Gerenciar Configurações do Sistema', 'module': 'configuracoes'},
    ];

    for (final p in permissions) {
      _permissions[p['code'] as String] = {
        'code': p['code'],
        'name': p['name'],
        'description': p['description'] ?? '',
        'module': p['module'],
        'createdAt': DateTime.now().toIso8601String(),
      };
    }

    // Roles
    _roles['ADMINISTRADOR'] = {
      'code': 'ADMINISTRADOR',
      'name': 'Administrador do Sistema',
      'description': 'Gestão total do painel e parâmetros globais',
      'isSystem': 1,
      'createdAt': DateTime.now().toIso8601String(),
    };
    _roles['GESTOR_ACESSIBILIDADE'] = {
      'code': 'GESTOR_ACESSIBILIDADE',
      'name': 'Gestor de Acessibilidade',
      'description': 'Supervisão de materiais, fluxos de revisão e estatísticas',
      'isSystem': 1,
      'createdAt': DateTime.now().toIso8601String(),
    };
    _roles['COORDENADOR'] = {
      'code': 'COORDENADOR',
      'name': 'Coordenador de Curso',
      'description': 'Gestão de matrizes curriculares, turmas e professores',
      'isSystem': 1,
      'createdAt': DateTime.now().toIso8601String(),
    };
    _roles['PROFESSOR'] = {
      'code': 'PROFESSOR',
      'name': 'Professor',
      'description': 'Envio de materiais e gestão das suas turmas e disciplinas',
      'isSystem': 1,
      'createdAt': DateTime.now().toIso8601String(),
    };
    _roles['REVISOR'] = {
      'code': 'REVISOR',
      'name': 'Revisor de Acessibilidade',
      'description': 'Revisão humana, correções técnicas e aprovação de materiais',
      'isSystem': 1,
      'createdAt': DateTime.now().toIso8601String(),
    };
    _roles['MONITOR'] = {
      'code': 'MONITOR',
      'name': 'Monitor Acadêmico',
      'description': 'Apoio a turmas e envio assistido de materiais',
      'isSystem': 1,
      'createdAt': DateTime.now().toIso8601String(),
    };
    _roles['ALUNO'] = {
      'code': 'ALUNO',
      'name': 'Estudante',
      'description': 'Acesso a materiais acessíveis da sua turma e solicitações de acessibilidade',
      'isSystem': 1,
      'createdAt': DateTime.now().toIso8601String(),
    };

    // Role permissions
    final allPermCodes = _permissions.keys.toList();

    _rolePermissions['ADMINISTRADOR'] = allPermCodes;
    _rolePermissions['GESTOR_ACESSIBILIDADE'] = [
      'cursos.visualizar', 'disciplinas.visualizar', 'turmas.visualizar',
      'usuarios.visualizar', 'preferencias_acessibilidade.visualizar',
      'materiais.visualizar', 'materiais.baixar', 'materiais.enviar', 'materiais.editar',
      'processing_jobs.gerenciar', 'revisoes.visualizar', 'revisoes.avaliar', 'revisoes.aprovar',
      'solicitacoes.visualizar', 'solicitacoes.criar', 'solicitacoes.gerenciar', 'auditoria.visualizar',
    ];
    _rolePermissions['COORDENADOR'] = [
      'cursos.visualizar', 'cursos.gerenciar', 'disciplinas.visualizar', 'disciplinas.gerenciar',
      'turmas.visualizar', 'turmas.gerenciar',
      'usuarios.visualizar', 'materiais.visualizar', 'materiais.baixar', 'materiais.enviar', 'materiais.editar',
      'revisoes.visualizar', 'solicitacoes.gerenciar',
    ];
    _rolePermissions['PROFESSOR'] = [
      'cursos.visualizar', 'disciplinas.visualizar', 'turmas.visualizar',
      'materiais.visualizar', 'materiais.baixar', 'materiais.enviar', 'materiais.editar',
      'revisoes.visualizar', 'solicitacoes.visualizar', 'solicitacoes.criar',
    ];
    _rolePermissions['REVISOR'] = [
      'cursos.visualizar', 'disciplinas.visualizar', 'turmas.visualizar',
      'preferencias_acessibilidade.visualizar',
      'materiais.visualizar', 'materiais.baixar',
      'processing_jobs.gerenciar', 'revisoes.visualizar', 'revisoes.avaliar', 'revisoes.aprovar',
      'solicitacoes.visualizar', 'solicitacoes.gerenciar',
    ];
    _rolePermissions['MONITOR'] = [
      'cursos.visualizar', 'disciplinas.visualizar', 'turmas.visualizar',
      'materiais.visualizar', 'materiais.baixar', 'materiais.enviar',
      'solicitacoes.criar',
    ];
    _rolePermissions['ALUNO'] = [
      'cursos.visualizar', 'disciplinas.visualizar', 'turmas.visualizar',
      'preferencias_acessibilidade.visualizar', 'preferencias_acessibilidade.editar',
      'materiais.visualizar', 'materiais.baixar',
      'solicitacoes.visualizar', 'solicitacoes.criar',
    ];
  }

  void _seedUsersWithRoles() {
    // Admin user
    _users['admin'] = {
      'id': 'admin',
      'name': 'Administrador Central',
      'email': 'admin@acessilia.ufg.br',
      'passwordHash': 'hashed_admin',
      'registrationNumber': 'ADM-001',
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _userRoles['admin'] = ['ADMINISTRADOR'];

    // Professor
    _users['professor'] = {
      'id': 'professor',
      'name': 'Prof. Carlos Eduardo Mendonça',
      'email': 'carlos.professor@acessilia.ufg.br',
      'passwordHash': 'hashed_professor',
      'registrationNumber': 'DOC-1020',
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _userRoles['professor'] = ['PROFESSOR'];

    // Revisor
    _users['revisora'] = {
      'id': 'revisora',
      'name': 'Ana Beatriz Souza (Revisora)',
      'email': 'ana.revisora@acessilia.ufg.br',
      'passwordHash': 'hashed_revisora',
      'registrationNumber': 'REV-3040',
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _userRoles['revisora'] = ['REVISOR'];

    // Aluno
    _users['aluno'] = {
      'id': 'aluno',
      'name': 'Lucas Gabriel Silveira (Estudante)',
      'email': 'lucas.aluno@acessilia.ufg.br',
      'passwordHash': 'hashed_aluno',
      'registrationNumber': 'ALU-202601',
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _userRoles['aluno'] = ['ALUNO'];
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

  List<Map<String, dynamic>> listMaterials() => _materials;

  /// Returns all course subject mappings (course_id -> subject_id)
  List<Map<String, dynamic>> listCourseSubjects() {
    return _courseSubjects.map((c) => Map<String, dynamic>.from(c)).toList();
  }

  /// Returns alt text entries grouped by material version id
  List<Map<String, dynamic>> listMaterialAltTextsByVersionId(int versionId) {
    final result = _materialAltTexts.where((a) => a['material_version_id'] == versionId);
    if (result.isEmpty) return [];
    return result.map((a) => Map<String, dynamic>.from(a)).toList();
  }

  /// Returns feedback entries grouped by material id
  List<Map<String, dynamic>> listMaterialFeedbacks() => _materialFeedbacks.map((f) => Map<String, dynamic>.from(f)).toList();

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

  List<Map<String, dynamic>> listSubjects({String? courseId}) {
    return _subjects
        .where((s) => s['courseId'] == courseId)
        .map((s) => Map<String, dynamic>.from(s))
        .toList();
  }

  /// Returns all subjects (all courses)
  List<Map<String, dynamic>> listAllSubjects() => _subjects;

  /// Returns subject records filtered by courseId
  List<Map<String, dynamic>> listSubjectsByCourse(int courseId) {
    final result = _subjects.where((s) => s['courseId'] == courseId).toList();
    if (result.isEmpty) return [];
    return result.map((s) => Map<String, dynamic>.from(s)).toList();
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

  // ==================== ADMIN CRUD METHODS ====================

  // Institutions
  List<Map<String, dynamic>> listInstitutions() =>
      _institutions.map((i) => Map<String, dynamic>.from(i)).toList();

  Map<String, dynamic>? getInstitution(int id) {
    for (final i in _institutions) {
      if (i['id'] == id) return Map<String, dynamic>.from(i);
    }
    return null;
  }

  void createInstitution(Map<String, dynamic> data) {
    data['id'] = _institutions.isEmpty ? 1 : _institutions.map((i) => i['id'] as int).reduce((a, b) => a > b ? a : b) + 1;
    data['createdAt'] = DateTime.now().toIso8601String();
    data['updatedAt'] = DateTime.now().toIso8601String();
    _institutions.add(Map<String, dynamic>.from(data));
    _persist();
  }

  void updateInstitution(int id, Map<String, dynamic> data) {
    final idx = _institutions.indexWhere((i) => i['id'] == id);
    if (idx >= 0) {
      data['id'] = id;
      data['updatedAt'] = DateTime.now().toIso8601String();
      _institutions[idx] = Map<String, dynamic>.from(data);
      _persist();
    }
  }

  void deleteInstitution(int id) {
    _institutions.removeWhere((i) => i['id'] == id);
    _persist();
  }

  // Campuses
  List<Map<String, dynamic>> listCampuses({int? institutionId}) {
    var result = _campuses.map((c) => Map<String, dynamic>.from(c)).toList();
    if (institutionId != null) {
      result = result.where((c) => c['institutionId'] == institutionId).toList();
    }
    return result;
  }

  void createCampus(Map<String, dynamic> data) {
    data['id'] = _campuses.isEmpty ? 1 : _campuses.map((c) => c['id'] as int).reduce((a, b) => a > b ? a : b) + 1;
    data['createdAt'] = DateTime.now().toIso8601String();
    data['updatedAt'] = DateTime.now().toIso8601String();
    _campuses.add(Map<String, dynamic>.from(data));
    _persist();
  }

  // Departments
  List<Map<String, dynamic>> listDepartments({int? campusId}) {
    var result = _departments.map((d) => Map<String, dynamic>.from(d)).toList();
    if (campusId != null) {
      result = result.where((d) => d['campusId'] == campusId).toList();
    }
    return result;
  }

  void createDepartment(Map<String, dynamic> data) {
    data['id'] = _departments.isEmpty ? 1 : _departments.map((d) => d['id'] as int).reduce((a, b) => a > b ? a : b) + 1;
    data['createdAt'] = DateTime.now().toIso8601String();
    data['updatedAt'] = DateTime.now().toIso8601String();
    _departments.add(Map<String, dynamic>.from(data));
    _persist();
  }

  // Academic Periods
  List<Map<String, dynamic>> listAcademicPeriods({int? institutionId}) {
    var result = _academicPeriods.map((p) => Map<String, dynamic>.from(p)).toList();
    if (institutionId != null) {
      result = result.where((p) => p['institutionId'] == institutionId).toList();
    }
    return result;
  }

  void createAcademicPeriod(Map<String, dynamic> data) {
    data['id'] = _academicPeriods.isEmpty ? 1 : _academicPeriods.map((p) => p['id'] as int).reduce((a, b) => a > b ? a : b) + 1;
    data['createdAt'] = DateTime.now().toIso8601String();
    data['updatedAt'] = DateTime.now().toIso8601String();
    _academicPeriods.add(Map<String, dynamic>.from(data));
    _persist();
  }

  // Roles
  List<Map<String, dynamic>> listRoles() =>
      _roles.values.map((r) => Map<String, dynamic>.from(r)).toList();

  Map<String, dynamic>? getRole(String code) => _roles[code] != null ? Map<String, dynamic>.from(_roles[code]!) : null;

  // Permissions
  List<Map<String, dynamic>> listPermissions({String? module}) {
    var result = _permissions.values.map((p) => Map<String, dynamic>.from(p)).toList();
    if (module != null) {
      result = result.where((p) => p['module'] == module).toList();
    }
    return result;
  }

  // Role Permissions
  List<String> getRolePermissions(String roleCode) =>
      _rolePermissions[roleCode] ?? [];

  void assignPermissionToRole(String roleCode, String permissionCode) {
    final perms = _rolePermissions[roleCode] ?? [];
    if (!perms.contains(permissionCode)) {
      perms.add(permissionCode);
      _rolePermissions[roleCode] = perms;
      _persist();
    }
  }

  void revokePermissionFromRole(String roleCode, String permissionCode) {
    final perms = _rolePermissions[roleCode] ?? [];
    perms.remove(permissionCode);
    _rolePermissions[roleCode] = perms;
    _persist();
  }

  // Users & User Roles
  List<Map<String, dynamic>> listUsers() =>
      _users.values.map((u) => Map<String, dynamic>.from(u)).toList();

  Map<String, dynamic>? getAdminUser(String userId) => _users[userId] != null ? Map<String, dynamic>.from(_users[userId]!) : null;

  void createUserWithRoles({
    required String userId,
    required String name,
    required String email,
    required String passwordHash,
    required String registrationNumber,
    required List<String> roleCodes,
  }) {
    _users[userId] = {
      'id': userId,
      'name': name,
      'email': email,
      'passwordHash': passwordHash,
      'registrationNumber': registrationNumber,
      'status': 'ACTIVE',
      'createdAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _userRoles[userId] = roleCodes;
    _persist();
  }

  void updateUser(String userId, Map<String, dynamic> data) {
    if (_users.containsKey(userId)) {
      data['id'] = userId;
      data['updatedAt'] = DateTime.now().toIso8601String();
      _users[userId] = Map<String, dynamic>.from(data);
      _persist();
    }
  }

  List<String> getAdminUserRoles(String userId) => _userRoles[userId] ?? [];

  void assignRoleToUser(String userId, String roleCode) {
    final roles = _userRoles[userId] ?? [];
    if (!roles.contains(roleCode)) {
      roles.add(roleCode);
      _userRoles[userId] = roles;
      _persist();
    }
  }

  void revokeRoleFromUser(String userId, String roleCode) {
    final roles = _userRoles[userId] ?? [];
    roles.remove(roleCode);
    _userRoles[userId] = roles;
    _persist();
  }

  // Audit Logs
  List<Map<String, dynamic>> listAuditLogs({int limit = 100, int offset = 0}) {
    final all = _auditLogsList.reversed.toList();
    final start = offset.clamp(0, all.length);
    final end = (start + limit).clamp(0, all.length);
    return all.sublist(start, end);
  }

  // Processing Jobs
  List<Map<String, dynamic>> listProcessingJobs() =>
      _processingJobs.values.map((j) => Map<String, dynamic>.from(j)).toList();

  void addProcessingJob(String externalJobId, Map<String, dynamic> data) {
    _processingJobs[externalJobId] = Map<String, dynamic>.from(data);
    _persist();
  }

  void updateProcessingJob(String externalJobId, Map<String, dynamic> data) {
    if (_processingJobs.containsKey(externalJobId)) {
      _processingJobs[externalJobId] = Map<String, dynamic>.from(data);
      _persist();
    }
  }

  // Backups
  List<Map<String, dynamic>> listBackups() =>
      _backups.map((b) => Map<String, dynamic>.from(b)).toList();

  void addBackup(String fileName, int sizeBytes) {
    _backups.add({
      'name': fileName,
      'size': '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB',
      'sizeBytes': sizeBytes,
      'createdAt': DateTime.now().toIso8601String(),
    });
    _persist();
  }

  Map<String, dynamic>? getBackup(String fileName) {
    for (final b in _backups) {
      if (b['name'] == fileName) return Map<String, dynamic>.from(b);
    }
    return null;
  }

  // System Config
  Map<String, dynamic> getSystemConfig() => Map<String, dynamic>.from(_systemConfig);
  void updateSystemConfig(Map<String, dynamic> config) {
    _systemConfig.addAll(config);
    _persist();
  }

  // Public getters for easier access
  List<Map<String, dynamic>> get classes => _classes;
  List<Map<String, dynamic>> get enrollments => _enrollments;
  List<Map<String, dynamic>> get courseSubjects => _courseSubjects;
  List<Map<String, dynamic>> get materialsList => _materials;
  List<Map<String, dynamic>> get materialVersionsList => _materialVersions;
  List<Map<String, dynamic>> get altTextsList => _materialAltTexts;
  List<Map<String, dynamic>> get materialFeedbacksList => _materialFeedbacks;
  List<Map<String, dynamic>> get reviewsList => _reviews;
  List<Map<String, dynamic>> get certificatesList => _certificates;
  List<Map<String, dynamic>> get accessibilityRequestsList => _accessibilityRequests;
  List<Map<String, dynamic>> get processingJobsList => _processingJobs.values.map((j) => j).toList();
  List<Map<String, dynamic>> get auditLogsList => _auditLogsList;
  List<Map<String, dynamic>> get backupsList => _backups;
  Map<String, dynamic> get systemConfig => _systemConfig;

  // Public persist method
  void persist() => _persist();
}