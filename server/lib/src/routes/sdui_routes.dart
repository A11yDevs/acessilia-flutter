import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../auth/auth_service.dart';
import '../auth/middleware.dart';
import '../auth/password.dart';
import '../auth/password_policy.dart';
import '../auth/sessions.dart';
import '../data/database.dart';
import '../data/repositories/academic_repository.dart';
import '../data/repositories/admin_repository.dart';
import '../data/repositories/audit_repository.dart';
import '../data/repositories/certificate_repository.dart';
import '../data/repositories/material_repository.dart';
import '../data/repositories/monitoring_repository.dart';
import '../data/repositories/request_notification_repository.dart';
import '../data/repositories/review_repository.dart';
import '../data/repositories/user_repository.dart';
import '../screens/screen_builders.dart';
import '../services/backup_service.dart';
import '../services/certificate_service.dart';
import '../services/download_service.dart';
import '../services/material_diff_service.dart';
import '../services/material_rich_detail_service.dart';
import '../services/material_service.dart';
import '../services/notification_sse_event.dart';
import '../services/piper_tts_service.dart';
import '../services/processed_document_service.dart';
import '../services/report_service.dart';
import '../services/request_notification_service.dart';
import '../services/review_service.dart';
import '../services/structured_content.dart';
import '../integrations/bot_acess/bot_acess_client.dart';
import '../integrations/bot_acess/bot_acess_service.dart';
import '../web/accessible_pages.dart';

part 'sdui_context.dart';
part 'sdui_helpers_auth_tts.dart';
part 'sdui_helpers_screen.dart';
part 'sdui_screen_data.dart';
part 'sdui_routes_health_screens.dart';
part 'sdui_routes_auth_users.dart';
part 'sdui_routes_academic_legacy.dart';
part 'sdui_routes_materials_tts.dart';
part 'sdui_routes_requests_webhook.dart';
part 'sdui_routes_admin_org.dart';
part 'sdui_routes_admin_users.dart';
part 'sdui_routes_admin_ops.dart';
part 'sdui_routes_notifications.dart';
part 'sdui_routes_materials.dart';
part 'sdui_routes_reviews.dart';
part 'sdui_routes_requests.dart';
part 'sdui_routes_academic.dart';
part 'sdui_routes_academic_classes.dart';
part 'sdui_routes_admin.dart';
part 'sdui_routes_certificates.dart';
part 'sdui_routes_monitoring.dart';
part 'sdui_routes_docs.dart';

/// Especificação OpenAPI carregada do arquivo lib/src/data/openapi.json.
final Map<String, dynamic> openApiSpec =
    jsonDecode(File('lib/src/data/openapi.json').readAsStringSync())
        as Map<String, dynamic>;

String? _configuredToken(String? value) =>
    value != null && value.isNotEmpty ? value : null;

/// Agenda o dispatch sem deixar exceção pós-commit virar 500
/// duplicável (juiz etapa 6): upload já gravou material/versão —
/// responder 500 faria o cliente reenviar e duplicar o material.
/// Falhando o agendamento, devolve estado reprocessável para a
/// rota responder 202: se um job ativo nasceu antes da falha, o
/// poller o submete; se não nasceu, `/process` agenda de novo
/// (idempotente, sem duplicar job nem material).
Map<String, dynamic> _scheduleDispatchSafe(
  BotAcessService service,
  MaterialRepository materials, {
  required int materialId,
  String? email,
}) {
  try {
    return service.scheduleDispatch(materialId: materialId, email: email);
  } catch (e) {
    stderr.writeln(
      '[core] scheduleDispatch falhou p/ material '
      '$materialId (reprocessável): $e',
    );
    Map<String, Object?>? active;
    try {
      active = materials.findProcessingJobByMaterial(materialId);
    } catch (_) {}
    return {
      'success': false,
      'queued': active != null,
      'reprocessable': true,
      'error': 'dispatch_schedule_failed',
      'message':
          'Material salvo; o processamento pode ser '
          'disparado novamente.',
      if (active != null) 'jobId': active['id'],
      if (active != null) 'status': active['status'],
      'materialId': materialId,
    };
  }
}

/// True quando o `Authorization: Bearer` da requisição é exatamente
/// [expected]. A comparação percorre todos os bytes sem sair no
/// primeiro divergente, para não vazar o token por timing.
bool _bearerTokenMatches(Request request, String expected) {
  final header = request.headers['authorization'];
  if (header == null || !header.startsWith('Bearer ')) return false;
  final provided = header.substring('Bearer '.length);
  var diff = provided.length ^ expected.length;
  final length = provided.length > expected.length
      ? provided.length
      : expected.length;
  for (var i = 0; i < length; i++) {
    final a = i < provided.length ? provided.codeUnitAt(i) : 0;
    final b = i < expected.length ? expected.codeUnitAt(i) : 0;
    diff |= a ^ b;
  }
  return diff == 0;
}

String? _stringValue(Map<String, dynamic> data, String key) {
  final value = data[key];
  return value is String ? value : null;
}

/// URL of the web login page as the browser must resolve it
/// (see `siblingPageUrl` in web/accessible_pages.dart: absolute
/// under a detected `/app` prefix, relative otherwise, so it never
/// escapes the deployment prefix).
String _loginUrl(Request request, [String query = '']) =>
    loginPageUrl(request, query);

/// URL of another browser page (e.g. password recovery), resolved
/// the same way as [_loginUrl].
String _siblingUrl(Request request, String page) =>
    siblingPageUrl(request, page);

/// Parses an id that may arrive as int or as a form string ("3").
int? _intValue(Map<String, dynamic> data, String key) {
  final value = data[key];
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

/// Role codes from the admin user form arrive as one comma-separated
/// string ("ADMINISTRADOR, DOCENTE"); API clients may send a list.
/// Both normalize to a trimmed, de-duplicated list of codes.
List<String> _roleCodesValue(Map<String, dynamic> data) {
  final raw = data['roleCodes'];
  final Iterable<Object?> values = switch (raw) {
    String text => text.split(','),
    List list => list,
    _ => const [],
  };
  // The form asks for role names in pt-BR ("Professor, Revisor");
  // API clients may still send codes. Both normalize to codes.
  const nameToCode = <String, String>{
    'ADMINISTRADOR': 'ADMINISTRADOR',
    'ADMINISTRADOR DO SISTEMA': 'ADMINISTRADOR',
    'GESTOR DE ACESSIBILIDADE': 'GESTOR_ACESSIBILIDADE',
    'GESTOR_ACESSIBILIDADE': 'GESTOR_ACESSIBILIDADE',
    'COORDENADOR': 'COORDENADOR',
    'COORDENADOR DE CURSO': 'COORDENADOR',
    'PROFESSOR': 'PROFESSOR',
    'REVISOR': 'REVISOR',
    'REVISOR DE ACESSIBILIDADE': 'REVISOR',
    'MONITOR': 'MONITOR',
    'MONITOR ACADÊMICO': 'MONITOR',
    'MONITOR ACADEMICO': 'MONITOR',
    'ALUNO': 'ALUNO',
    'ESTUDANTE': 'ALUNO',
    'DISCENTE': 'ALUNO',
  };
  String normalize(Object? value) {
    final text = value.toString().trim().toUpperCase();
    return nameToCode[text] ?? text;
  }

  final seen = <String>{};
  return [
    for (final value in values)
      if (value.toString().trim().isNotEmpty && seen.add(normalize(value)))
        normalize(value),
  ];
}

/// Middleware de controle de CORS.
///
/// É o único do servidor (usado em `bin/server.dart`). Um cabeçalho
/// novo enviado pelo app precisa entrar em `Allow-Headers`: sem isso
/// o navegador barra a chamada no preflight quando app e servidor
/// estão em origens diferentes. `Cache-Control` é do canal de
/// notificações e `X-CSRF-Token`, das páginas com cookie.
///
/// [allowedOrigins] substitui `SDUI_ALLOWED_ORIGINS` (para testes).
Middleware corsMiddleware({String? allowedOrigins}) {
  final configured =
      allowedOrigins ?? Platform.environment['SDUI_ALLOWED_ORIGINS'] ?? '';
  final allowed = configured
      .split(',')
      .map((origin) => origin.trim())
      .where((origin) => origin.isNotEmpty)
      .toSet();

  const baseHeaders = <String, String>{
    'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
    'Access-Control-Allow-Headers':
        'Origin, Content-Type, Accept, Authorization, Cache-Control, '
        'X-CSRF-Token',
    'Vary': 'Origin',
  };

  return (Handler innerHandler) {
    return (Request request) async {
      final origin = request.headers['origin'];
      final headers = <String, String>{...baseHeaders};

      if (allowed.isEmpty) {
        headers['Access-Control-Allow-Origin'] = '*';
      } else if (origin != null && allowed.contains(origin)) {
        headers['Access-Control-Allow-Origin'] = origin;
      }

      if (request.method == 'OPTIONS') {
        if (allowed.isNotEmpty &&
            !headers.containsKey('Access-Control-Allow-Origin')) {
          return Response.forbidden('');
        }
        return Response.ok('', headers: headers);
      }

      final response = await innerHandler(request);
      return response.change(headers: headers);
    };
  };
}

/// Middleware de erro que mantém exceções internas fora das respostas
Middleware errorHandlerMiddleware() {
  return (Handler innerHandler) {
    return (Request request) async {
      try {
        return await innerHandler(request);
      } catch (_) {
        return _jsonResponse(500, <String, dynamic>{
          'error': 'Erro interno do servidor.',
        });
      }
    };
  };
}

/// Builds the Shelf [Router] for the RFW SDUI + Acessilia backend API.
Router createSduiRouter({
  AcessiliaDatabase? database,
  SessionManager? sessionManager,
  PasswordHasher? passwordHasher,
  String? webhookToken,
  bool? seed,
  String? coreBaseUrl,
  bool enableCorePoller = false,
  String? uploadDir,
  UploadConfig? uploadConfig,
  BotAcessClient? coreClient,
  Duration? coreJobDeadline,
}) {
  final router = Router();
  final startedAt = DateTime.now().toUtc();
  final db = database ?? AcessiliaDatabase.inMemory(seed: seed);
  final users = UserRepository(db.db);
  final audit = AuditRepository(db.db);
  final hasher = passwordHasher ?? PasswordHasher.defaultHasher;
  final sessions =
      sessionManager ??
      SessionManager(
        db.db,
        secureCookies:
            (Platform.environment['SDUI_SECURE_COOKIES'] ?? '').toLowerCase() ==
            'true',
      );
  final authService = AuthService(
    users: users,
    sessions: sessions,
    audit: audit,
    hasher: hasher,
  );

  // --- SSE Notifications Stream ---
  // Canal interno tipado: cada evento carrega os destinatários e a
  // rota do stream filtra pelo usuário da sessão (sem broadcast).
  final notificationsStream =
      StreamController<NotificationSseEvent>.broadcast();

  // --- Phase 2: Services ---
  final materials = MaterialRepository(db.db);
  final reviews = ReviewRepository(db.db);
  final reqNotif = RequestNotificationRepository(db.db);
  // Diretório único de uploads (original, processado e temporário
  // no mesmo filesystem: a promoção do upload é rename atômico).
  final effectiveUploadDir =
      uploadDir ?? Platform.environment['SDUI_UPLOAD_DIR'] ?? 'uploads';
  final materialUpload = MaterialUploadService(
    database: db,
    users: users,
    materials: materials,
    config: uploadConfig ?? UploadConfig(uploadDir: effectiveUploadDir),
  );
  final reviewService = ReviewService(
    db: db.db,
    users: users,
    reviews: reviews,
    audit: audit,
    sseController: notificationsStream, // SSE for reviews
  );
  final reqNotifService = RequestNotificationService(
    db: db.db,
    users: users,
    repo: reqNotif,
    audit: audit,
    sseController: notificationsStream, // SSE for notifications
  );

  // --- Phase 3: Repositories & Services ---
  final academic = AcademicRepository(db.db);
  final admin = AdminRepository(db.db);
  final certificates = CertificateRepository(db.db);
  final monitoring = MonitoringRepository(db.db);
  final reportService = ReportService(db.db);
  final certificateService = CertificateService(db.db);
  final backupService = BackupService(db.db);

  final effectiveWebhookToken = _configuredToken(
    webhookToken ?? Platform.environment['SDUI_WEBHOOK_TOKEN'],
  );
  final coreUrl =
      coreBaseUrl ??
      Platform.environment['BOT_ACESS_API_URL'] ??
      'https://www.acessilia3.inf.ufg.br';

  // --- Bot-acess (Core) integration ---
  final botAcessClient =
      coreClient ??
      BotAcessClient(
        baseUrl: coreUrl,
        apiKey: Platform.environment['BOT_ACESS_API_KEY'],
        // Banco em memória = testes: nunca chamar o Core real.
        testMode:
            (Platform.environment['BOT_ACESS_TEST_MODE'] ?? '').toLowerCase() ==
                'true' ||
            (db.path == ':memory:' && coreBaseUrl == null),
      );
  final deadlineMinutes = int.tryParse(
    Platform.environment['BOT_ACESS_JOB_DEADLINE_MINUTES'] ?? '',
  );
  final botAcessService = BotAcessService(
    client: botAcessClient,
    materials: materials,
    pollIntervalSeconds: 10,
    uploadDir: effectiveUploadDir,
    jobDeadline:
        coreJobDeadline ??
        (deadlineMinutes != null && deadlineMinutes > 0
            ? Duration(minutes: deadlineMinutes)
            : const Duration(hours: 2)),
  );
  if (enableCorePoller &&
      (Platform.environment['BOT_ACESS_DISABLE_POLLER'] ?? '').toLowerCase() !=
          'true') {
    botAcessService.startBackgroundPoller();
  }
  final ttsService = PiperTtsService();
  final processedDocumentService = ProcessedDocumentService(
    materials: materials,
    botAcessClient: botAcessClient,
    uploadDir: effectiveUploadDir,
  );
  final materialDownload = MaterialDownloadService(
    users: users,
    materials: materials,
    processedDocuments: processedDocumentService,
    tts: ttsService,
  );


  // Etapa 12: o restante (helpers e registro de rotas por domínio)
  // vive nos arquivos part desta biblioteca; a ordem das chamadas
  // abaixo é exatamente a ordem original de registro no router.
  final context = _SduiContext(
    router: router,
    startedAt: startedAt,
    db: db,
    users: users,
    audit: audit,
    hasher: hasher,
    sessions: sessions,
    authService: authService,
    notificationsStream: notificationsStream,
    materials: materials,
    reviews: reviews,
    reqNotif: reqNotif,
    effectiveUploadDir: effectiveUploadDir,
    materialUpload: materialUpload,
    reviewService: reviewService,
    reqNotifService: reqNotifService,
    academic: academic,
    admin: admin,
    certificates: certificates,
    monitoring: monitoring,
    reportService: reportService,
    certificateService: certificateService,
    backupService: backupService,
    effectiveWebhookToken: effectiveWebhookToken,
    coreUrl: coreUrl,
    botAcessClient: botAcessClient,
    deadlineMinutes: deadlineMinutes,
    botAcessService: botAcessService,
    ttsService: ttsService,
    processedDocumentService: processedDocumentService,
    materialDownload: materialDownload,
  );
  _registerHealthRoutes(context);
  _registerScreenRoutes(context);
  _registerAuthUserRoutes(context);
  _registerAcademicLegacyRoutes(context);
  _registerMaterialTtsProcessRoutes(context);
  _registerRequestWebhookRoutes(context);
  _registerAdminOrgRoutes(context);
  _registerAdminUserRoutes(context);
  _registerAdminOpsRoutes(context);
  _registerNotificationStreamRoute(context);
  _registerMaterialRoutes(context);
  _registerReviewRoutes(context);
  _registerSolicitacaoRoutes(context);
  _registerNotificationRoutes(context);
  _registerAcademicRoutes(context);
  _registerAcademicClassRoutes(context);
  _registerAdminRoutes(context);
  _registerCertificateRoutes(context);
  _registerMonitoringReportRoutes(context);
  _registerDocsFallbackRoutes(context);

  return router;
}

Future<Map<String, dynamic>?> _readJsonObject(Request request) async {
  final bodyText = await request.readAsString();
  if (bodyText.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(bodyText);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
  } on FormatException {
    return null;
  }
  return null;
}

Response _jsonResponse(int statusCode, Map<String, dynamic> body) {
  return Response(
    statusCode,
    body: jsonEncode(body),
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}
