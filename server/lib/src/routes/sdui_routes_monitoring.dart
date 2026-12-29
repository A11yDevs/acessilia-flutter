part of 'sdui_routes.dart';

// Rotas de monitoramento, backups, config e relatórios.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas de monitoramento, backups, config e relatórios.
void _registerMonitoringReportRoutes(_SduiContext c) {
  final router = c.router;
  final admin = c.admin;
  final monitoring = c.monitoring;
  final reportService = c.reportService;
  final backupService = c.backupService;
  final unauthorizedResponse = c.unauthorizedResponse;

  // ==================== PHASE 3: MONITORING & BACKUP ROUTES ====================

  // Full health status
  router.get('/api/v1/monitoring/health', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'auditoria.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final coreUrl =
        Platform.environment['BOT_ACESS_API_URL'] ??
        'https://www.acessilia3.inf.ufg.br';
    final coreApiKey = Platform.environment['BOT_ACESS_API_KEY'];
    final health = await monitoring.getFullHealthStatus(
      coreUrl: coreUrl,
      coreApiKey: coreApiKey,
    );
    final isHealthy = health['healthy'] as bool? ?? false;
    return _jsonResponse(isHealthy ? 200 : 503, {'success': true, ...health});
  });

  // Job queue stats
  router.get('/api/v1/monitoring/jobs/stats', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('processing_jobs.gerenciar') ||
        identity.user.can('auditoria.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar processamentos',
      });
    }
    final stats = monitoring.getJobQueueStats();
    return _jsonResponse(200, {'success': true, 'stats': stats.toJson()});
  });

  // Database size
  router.get('/api/v1/monitoring/database/size', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('backups.gerenciar') ||
        identity.user.can('auditoria.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar o monitoramento',
      });
    }
    final size = monitoring.getDatabaseSize();
    return _jsonResponse(200, {'success': true, 'database': size.toJson()});
  });

  // List backups
  router.get('/api/v1/monitoring/backups', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('backups.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar backups',
      });
    }
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '50') ?? 50;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final backups = monitoring.listBackups(limit: limit, offset: offset);
    return _jsonResponse(200, {
      'success': true,
      'backups': backups.map((b) => b.toJson()).toList(),
    });
  });

  // Create hot backup
  router.post('/api/v1/monitoring/backups', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'backups.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final data = await _readJsonObject(request);
    final type = data?['type'] as String? ?? 'manual';
    final description = data?['description'] as String?;
    try {
      final result = await backupService.createHotBackup(
        description: description,
        type: type,
      );
      if (result.success) {
        return _jsonResponse(201, {
          'success': true,
          'backup': result.backup!.toJson(),
        });
      } else {
        return _jsonResponse(500, {
          'success': false,
          'error': 'backup_failed',
          'message': result.error,
        });
      }
    } catch (e) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message': 'Erro ao criar backup: $e',
      });
    }
  });

  // Delete backup
  router.delete('/api/v1/monitoring/backups/<id>', (
    Request request,
    String id,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('backups.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para excluir backups',
      });
    }
    final backupId = int.tryParse(id);
    if (backupId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final result = backupService.deleteBackup(backupId);
    if (result.success) {
      return _jsonResponse(200, {'success': true});
    } else {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': result.error,
      });
    }
  });

  // Backup stats
  router.get('/api/v1/monitoring/backups/stats', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('backups.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar backups',
      });
    }
    final stats = backupService.getBackupStats();
    return _jsonResponse(200, {'success': true, 'stats': stats});
  });

  // System config
  router.get('/api/v1/monitoring/config', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'configuracoes.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final config = monitoring.listConfig();
    return _jsonResponse(200, {
      'success': true,
      'config': config.map((c) => c.toJson()).toList(),
    });
  });

  router.post('/api/v1/monitoring/config', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'configuracoes.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final key = data['key'] as String?;
    final value = data['value'] as String?;
    final description = data['description'] as String?;
    if (key == null || value == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'key e value são obrigatórios',
      });
    }
    monitoring.setConfig(key, value, description: description);
    return _jsonResponse(200, {'success': true});
  });

  // ==================== PHASE 3: REPORTS ROUTES ====================

  // Audit CSV export
  router.get('/api/v1/reports/auditoria.csv', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'auditoria.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final from = DateTime.tryParse(request.url.queryParameters['from'] ?? '');
    final to = DateTime.tryParse(request.url.queryParameters['to'] ?? '');
    final csv = reportService.generateAuditCsv(from: from, to: to);
    final filename =
        'auditoria_${DateTime.now().toIso8601String().substring(0, 10)}.csv';
    return Response.ok(
      csv,
      headers: <String, String>{
        'content-type': 'text/csv; charset=utf-8',
        'content-disposition': 'attachment; filename="$filename"',
      },
    );
  });

  // Materials CSV export
  router.get('/api/v1/reports/materiais.csv', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'auditoria.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final csv = reportService.generateMaterialsCsv();
    final filename =
        'materiais_${DateTime.now().toIso8601String().substring(0, 10)}.csv';
    return Response.ok(
      csv,
      headers: <String, String>{
        'content-type': 'text/csv; charset=utf-8',
        'content-disposition': 'attachment; filename="$filename"',
      },
    );
  });

  // LBI Compliance HTML report
  router.get('/api/v1/reports/conformidade-lbi.html', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'auditoria.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final from = DateTime.tryParse(request.url.queryParameters['from'] ?? '');
    final to = DateTime.tryParse(request.url.queryParameters['to'] ?? '');
    final institutionId = int.tryParse(
      request.url.queryParameters['institutionId'] ?? '',
    );
    final html = reportService.generateLbiComplianceHtml(
      periodStart: from,
      periodEnd: to,
      institutionId: institutionId,
    );
    return Response.ok(
      html,
      headers: const <String, String>{
        'content-type': 'text/html; charset=utf-8',
      },
    );
  });
}
