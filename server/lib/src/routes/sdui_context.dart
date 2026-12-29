part of 'sdui_routes.dart';

// Contexto compartilhado das rotas SDUI: repositórios, serviços e
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// sessões criados uma vez em createSduiRouter e usados pelos
// registradores de rota por domínio (sdui_routes_*.dart) e pelos
// helpers (sdui_helpers*.dart). Antes eram variáveis locais do
// fechamento de createSduiRouter.

class _SduiContext {
  _SduiContext({
    required this.router,
    required this.startedAt,
    required this.db,
    required this.users,
    required this.audit,
    required this.hasher,
    required this.sessions,
    required this.authService,
    required this.notificationsStream,
    required this.materials,
    required this.reviews,
    required this.reqNotif,
    required this.effectiveUploadDir,
    required this.materialUpload,
    required this.reviewService,
    required this.reqNotifService,
    required this.academic,
    required this.admin,
    required this.certificates,
    required this.monitoring,
    required this.reportService,
    required this.certificateService,
    required this.backupService,
    required this.effectiveWebhookToken,
    required this.coreUrl,
    required this.botAcessClient,
    required this.deadlineMinutes,
    required this.botAcessService,
    required this.ttsService,
    required this.processedDocumentService,
    required this.materialDownload,
  });

  final Router router;
  final DateTime startedAt;
  final AcessiliaDatabase db;
  final UserRepository users;
  final AuditRepository audit;
  final PasswordHasher hasher;
  final SessionManager sessions;
  final AuthService authService;
  final StreamController<NotificationSseEvent> notificationsStream;
  final MaterialRepository materials;
  final ReviewRepository reviews;
  final RequestNotificationRepository reqNotif;
  final String effectiveUploadDir;
  final MaterialUploadService materialUpload;
  final ReviewService reviewService;
  final RequestNotificationService reqNotifService;
  final AcademicRepository academic;
  final AdminRepository admin;
  final CertificateRepository certificates;
  final MonitoringRepository monitoring;
  final ReportService reportService;
  final CertificateService certificateService;
  final BackupService backupService;
  final String? effectiveWebhookToken;
  final String coreUrl;
  final BotAcessClient botAcessClient;
  final int? deadlineMinutes;
  final BotAcessService botAcessService;
  final PiperTtsService ttsService;
  final ProcessedDocumentService processedDocumentService;
  final MaterialDownloadService materialDownload;
}
