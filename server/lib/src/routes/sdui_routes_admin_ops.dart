part of 'sdui_routes.dart';

// Rotas admin legadas: auditoria, relatórios, jobs, backups e config.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas admin legadas: auditoria, relatórios, jobs, backups e config.
void _registerAdminOpsRoutes(_SduiContext c) {
  final router = c.router;
  final audit = c.audit;
  final materials = c.materials;
  final reqNotif = c.reqNotif;
  final academic = c.academic;
  final admin = c.admin;
  final monitoring = c.monitoring;
  final backupService = c.backupService;

  // Audit Logs
  router.get('/api/v1/admin/audit-logs', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('auditoria.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '100') ?? 100;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'logs': audit.list(limit: limit, offset: offset),
    });
  });

  // Logs gerais (todos os logs de auditoria)
  router.get('/api/v1/logs', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('auditoria.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'logs': audit.list(limit: 1000),
    });
  });

  // Export CSV de auditoria (LBI)
  router.get('/api/v1/admin/auditoria.csv', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('auditoria.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '1000') ?? 1000;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final logs = audit.list(limit: limit, offset: offset);
    final buffer = StringBuffer('userId;action;timestamp;details\n');
    for (final log in logs) {
      final details = (log['details_json'] as String?) ?? '';
      buffer.writeln(
        '${log['userId'] ?? ''};${log['action'] ?? ''};${log['id'] ?? ''};$details',
      );
    }
    final filename =
        'relatorio_auditoria_${DateTime.now().toIso8601String().substring(0, 10)}.csv';
    return Response.ok(
      buffer.toString(),
      headers: <String, String>{
        'content-type': 'text/csv; charset=utf-8',
        'content-disposition': 'attachment; filename="$filename"',
      },
    );
  });

  // Export CSV de materiais (reporte de acessibilidade/materiais)
  router.get('/api/v1/admin/materiais.csv', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    // CSV com todos os materiais é relatório global: auditoria,
    // não o materiais.visualizar que todo papel tem.
    if (identity?.user.can('auditoria.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final allMaterials = materials.list();
    final allSubjects = academic.listSubjects(limit: 1000);
    final subjectsMap = <int, String>{};
    for (final s in allSubjects) {
      subjectsMap[s.id] = s.name;
    }
    final usersById = <int, String>{};
    final allUsers = admin.listUsers(limit: 1000);
    for (final u in allUsers) {
      usersById[u.id] = u.name;
    }
    final versionsCount = <int, int>{};
    for (final m in allMaterials) {
      final vers = materials.versions(m.id);
      versionsCount[m.id] = vers.length;
    }
    final buffer = StringBuffer(
      'id;title;subject;category;teacher;status;total_versions;created_at\n',
    );
    for (final m in allMaterials) {
      final id = m.id.toString();
      final title = m.title.replaceAll(';', ' ');
      final subjectName = subjectsMap[m.subjectId] ?? '';
      final category = m.category;
      final teacherName = usersById[m.teacherUserId] ?? '';
      final status = m.currentStatus;
      final totalVersions = versionsCount[m.id] ?? 0;
      final createdAt = m.createdAt.toIso8601String();
      buffer.writeln(
        '$id;$title;$subjectName;$category;$teacherName;$status;$totalVersions;$createdAt',
      );
    }
    final filename = 'relatorio_acessibilidade_materiais.csv';
    return Response.ok(
      buffer.toString(),
      headers: <String, String>{
        'content-type': 'text/csv; charset=utf-8',
        'content-disposition': 'attachment; filename="$filename"',
      },
    );
  });

  // Relatório de Conformidade Legal (LBI) - HTML
  router.get('/api/v1/admin/conformidade-lbi.html', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('auditoria.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final allMaterials = materials.list();
    final totalMaterials = allMaterials.length;
    final approvedCount = allMaterials
        .where(
          (m) =>
              m.currentStatus == 'APROVADO' || m.currentStatus == 'PUBLICADO',
        )
        .length;
    final allSubjects = academic.listSubjects(limit: 1000);
    final totalSubjectsCovered = allSubjects.length;
    final allRequests = reqNotif.listRequests(limit: 1000);
    final totalRequests = allRequests.length;
    final sampleMaterials = allMaterials
        .where(
          (m) =>
              m.currentStatus == 'APROVADO' ||
              m.currentStatus == 'PUBLICADO' ||
              m.currentStatus == 'AGUARDANDO_REVISAO',
        )
        .take(20)
        .toList();
    final html = StringBuffer();
    html.writeln('<html><head><title>Conformidade LBI</title></head><body>');
    html.writeln(
      '<h1>Relatório de Conformidade com a Lei Brasileira de Inclusão (LBI)</h1>',
    );
    html.writeln('<p>Data: ${DateTime.now().toIso8601String()}</p>');
    html.writeln('<ul>');
    html.writeln('<li>Total de materiais: $totalMaterials</li>');
    html.writeln('<li>Materiais aprovados/publicados: $approvedCount</li>');
    html.writeln('<li>Disciplinas cobertas: $totalSubjectsCovered</li>');
    html.writeln(
      '<li>Total de solicitações de acessibilidade: $totalRequests</li>',
    );
    html.writeln('</ul>');
    html.writeln('<h2>Materiais em destaque</h2>');
    html.writeln('<ul>');
    for (final m in sampleMaterials) {
      html.writeln(
        '<li>${m.id} - ${m.title} (status: ${m.currentStatus})</li>',
      );
    }
    html.writeln('</ul>');
    html.writeln('</body></html>');
    return _jsonResponse(200, <String, dynamic>{'htmlReport': html.toString()});
  });

  // Processing Jobs (bot-acess monitoring)
  router.get('/api/v1/admin/processing-jobs', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('processing_jobs.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'jobs': monitoring.listRecentJobs(),
    });
  });

  // Backups
  router.get('/api/v1/admin/backups', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('backups.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'backups': monitoring.listBackups().map((b) => b.toJson()).toList(),
    });
  });

  router.post('/api/v1/admin/backups', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('backups.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    // Trigger backup via monitoring service
    final backup = await monitoring.createHotBackup(
      description: 'Manual backup',
      type: 'manual',
    );
    return _jsonResponse(201, <String, dynamic>{
      'success': true,
      'message': 'Backup iniciado',
      'backup': backup.toJson(),
    });
  });

  router.get('/api/v1/admin/backups/<id>/download', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'error': 'Você precisa entrar na sua conta.',
      });
    }
    if (!identity.user.can('backups.gerenciar')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para baixar backups.',
      });
    }
    final backupId = int.tryParse(id);
    final info = backupId == null
        ? null
        : backupService.findBackupById(backupId);
    final path = backupId == null
        ? null
        : backupService.getBackupPath(backupId);
    if (info == null || path == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Backup não encontrado.',
      });
    }
    final bytes = await File(path).readAsBytes();
    return Response.ok(
      bytes,
      headers: <String, String>{
        'content-type': 'application/octet-stream',
        'content-disposition': 'attachment; filename="${info.filename}"',
        'cache-control': 'no-store',
      },
    );
  });

  // System Config
  router.get('/api/v1/admin/system-config', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('configuracoes.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    return _jsonResponse(200, <String, dynamic>{
      'config': monitoring.listConfig().map((c) => c.toJson()).toList(),
    });
  });

  router.post('/api/v1/admin/system-config', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('configuracoes.gerenciar') != true) {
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
    // Update each config key
    data.forEach((key, value) {
      monitoring.setConfig(key.toString(), value.toString());
    });
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'config': monitoring.listConfig().map((c) => c.toJson()).toList(),
    });
  });

  // ==================== ADMIN ROUTES END ====================
}
