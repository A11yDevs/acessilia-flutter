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

/// Middleware de controle de CORS
Middleware corsMiddleware() {
  final configured = Platform.environment['SDUI_ALLOWED_ORIGINS'] ?? '';
  final allowed = configured
      .split(',')
      .map((origin) => origin.trim())
      .where((origin) => origin.isNotEmpty)
      .toSet();

  const baseHeaders = <String, String>{
    'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
    'Access-Control-Allow-Headers':
        'Origin, Content-Type, Accept, Authorization',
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

  // --- Etapa 11: contrato e senha ---
  // Toda definição de senha passa pela mesma política, e hash
  // pré-calculado pelo cliente nunca é aceito: quem define a senha
  // manda a senha (TLS), o servidor hasheia com Argon2id. Aceitar
  // `passwordHash` permitia plantar hash com parâmetros absurdos
  // (DoS no login) ou hash de senha conhecida.
  Response? passwordRejection(
    String password, {
    String? email,
    String? name,
    String field = 'password',
  }) {
    final errors = const PasswordPolicy().validate(
      password,
      email: email,
      name: name,
    );
    if (errors.isEmpty) return null;
    return _jsonResponse(400, <String, dynamic>{
      'success': false,
      'error': 'weak_password',
      'message': errors.first,
      'field': field,
      'errors': errors,
      'policy': PasswordPolicy.description,
    });
  }

  Response? preHashedRejection(Map<String, dynamic> data) {
    if (!data.containsKey('passwordHash')) return null;
    return _jsonResponse(400, <String, dynamic>{
      'success': false,
      'error': 'password_hash_not_accepted',
      'message':
          'Envie a senha no campo password. Hash pré-calculado '
          'não é aceito.',
      'field': 'password',
    });
  }

  bool plausibleEmail(String email) =>
      email.length <= 254 &&
      RegExp(r'^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$').hasMatch(email);

  /// Códigos de função que não existem no banco. Criar usuário com
  /// função fantasma gerava conta que entra sem permissão nenhuma
  /// (o bug do `DISCENTE` literal); agora é erro de contrato.
  List<String> unknownRoleCodes(List<String> codes) {
    if (codes.isEmpty) return const [];
    final known = db.db
        .select('SELECT code FROM roles')
        .map((row) => row['code'] as String)
        .toSet();
    return codes.where((code) => !known.contains(code)).toList();
  }

  Response unknownRolesRejection(List<String> unknown) =>
      _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'unknown_role',
        'message':
            'Função não encontrada: ${unknown.join(', ')}. '
            'Confira o código da função.',
        'field': 'roleCodes',
        'unknownRoles': unknown,
      });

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

  /// Helper para dividir HTML em chunks de texto para TTS (portado do JSON store).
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

    return List<Map<String, dynamic>>.generate(stripped.length, (index) {
      return <String, dynamic>{'index': index, 'text': stripped[index]};
    });
  }

  /// Helper: retorna as vozes Piper disponíveis (para compatibilidade RFW).
  List<String> getAvailableVoices() => const <String>[
    'pt_BR-cadu-medium',
    'pt_BR-faber-medium',
  ];

  /// Gate das rotas TTS: síntese consome CPU e o áudio/chunks de um
  /// material expõem o conteúdo dele — nada disso é público.
  /// Retorna a resposta de erro (401 sem sessão, 403 fora do
  /// escopo, 404 material inexistente) ou null se pode seguir.
  /// Com [materialId], aplica o mesmo escopo do detalhe do
  /// material (aluno só em material publicado da turma dele).
  Response? ttsAccessError(Request request, {int? materialId}) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, <String, dynamic>{
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    if (materialId == null) return null;
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: identity.user.roles.contains('ALUNO'),
    );
    if (check.allowed) return null;
    if (materials.findById(materialId) == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Material não encontrado.',
      });
    }
    return _jsonResponse(403, <String, dynamic>{
      'success': false,
      'error': 'forbidden',
      'message': check.reason ?? 'Sem acesso a este material',
    });
  }

  /// Handler compartilhado para síntese de fala (GET e POST).
  Future<Response> handleTtsSynthesize(Request request) async {
    final accessError = ttsAccessError(request);
    if (accessError != null) return accessError;
    String? text;
    String voice = 'pt_BR-cadu-medium';
    double rate = 1.0;

    if (request.method == 'POST') {
      final data = await _readJsonObject(request);
      if (data != null) {
        text = _stringValue(data, 'text');
        voice = _stringValue(data, 'voice') ?? voice;
        rate = double.tryParse(_stringValue(data, 'rate') ?? '1.0') ?? 1.0;
      }
    }
    text ??= request.url.queryParameters['text'];
    voice = request.url.queryParameters['voice'] ?? voice;
    rate =
        double.tryParse(request.url.queryParameters['rate'] ?? '1.0') ?? rate;

    final rawText = (text ?? '').trim();
    if (rawText.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Nenhum texto fornecido para síntese.',
      });
    }

    try {
      final wav = await ttsService.synthesizeChunk(
        rawText,
        voice: voice,
        rate: rate,
      );
      return Response(
        200,
        body: wav as List<int>,
        headers: <String, String>{
          'content-type': 'audio/wav',
          'cache-control': 'no-cache',
        },
      );
    } on ArgumentError catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.message});
    } on StateError catch (e) {
      // Mensagens do serviço de TTS são pt-BR e seguras (sem caminho).
      return _jsonResponse(503, <String, dynamic>{'error': e.message});
    } catch (_) {
      return _jsonResponse(500, <String, dynamic>{
        'error': 'Não foi possível sintetizar o áudio agora.',
      });
    }
  }

  Response authResponse(AuthOutcome outcome, {bool clearCookie = false}) {
    final body = <String, dynamic>{...outcome.body};
    final user = outcome.user;
    if (outcome.isSuccess && user != null) {
      body['ok'] = true;
      body['userId'] = user.id.toString();
      body['userName'] = user.name;
      body['email'] = user.email;
      body['role'] = user.roles.isNotEmpty ? user.roles.first : 'ALUNO';
      body['message'] ??= 'Autenticação bem-sucedida.';
    } else {
      body['ok'] = false;
      body['message'] ??= body['error'];
    }
    final headers = <String, String>{
      'cache-control': 'no-store',
      if (outcome.session != null)
        SessionManager.csrfHeader: outcome.session!.csrfToken,
    };
    if (outcome.cookie != null) {
      headers['set-cookie'] = outcome.cookie!;
    }
    if (clearCookie) {
      headers['set-cookie'] = sessions.clearCookieHeader();
    }
    return _jsonResponse(outcome.status, body).change(headers: headers);
  }

  AuthOutcome performLogin(
    Request request,
    Map<String, dynamic> data, {
    required bool useCookie,
  }) {
    final email = _stringValue(data, 'email')?.trim() ?? '';
    final password = _stringValue(data, 'password') ?? '';
    return authService.login(
      email: email,
      password: password,
      useCookie: useCookie,
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
    );
  }

  // --- Health & SDUI ---

  // O OpenAPI documenta /api/v1/health e /api/v1/healthz; as rotas
  // históricas são /health e /healthz. Registrar os dois caminhos.
  Response healthHandler(Request request) {
    // Etapa 9: `dart build cli` (bundle com native assets do sqlite3)
    // não aceita --define, então commit/build chegam por variável de
    // ambiente (ENV da imagem, a partir dos build args do compose).
    // O --define continua como fallback para `dart run --define=...`
    // em desenvolvimento.
    const String definedCommit = String.fromEnvironment(
      'GIT_COMMIT_HASH',
      defaultValue: 'unknown',
    );
    const String definedBuildTime = String.fromEnvironment(
      'BUILD_TIME',
      defaultValue: 'unknown',
    );
    final envCommit = Platform.environment['GIT_COMMIT_HASH'];
    final envBuildTime = Platform.environment['BUILD_TIME'];
    final commitHash = (envCommit != null && envCommit.isNotEmpty)
        ? envCommit
        : definedCommit;
    final buildTime = (envBuildTime != null && envBuildTime.isNotEmpty)
        ? envBuildTime
        : definedBuildTime;
    return _jsonResponse(200, <String, dynamic>{
      'status': 'ok',
      'service': 'acessilia-rfw-server',
      'commit': commitHash,
      'buildTime': buildTime,
    });
  }

  router.get('/health', healthHandler);
  router.get('/api/v1/health', healthHandler);

  Response healthzHandler(Request request) {
    var databaseStatus = 'ok';
    try {
      db.db.select('SELECT 1');
    } catch (_) {
      databaseStatus = 'error';
    }
    final uptime = DateTime.now().toUtc().difference(startedAt);
    final healthy = databaseStatus == 'ok';
    return _jsonResponse(healthy ? 200 : 503, <String, dynamic>{
      'status': healthy ? 'ok' : 'degraded',
      'service': 'acessilia-rfw-server',
      'uptimeSeconds': uptime.inSeconds,
      'database': {
        'status': databaseStatus,
        'driver': 'sqlite',
        'path': db.path,
      },
      'core': {'status': 'configured', 'url': coreUrl},
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    });
  }

  router.get('/healthz', healthzHandler);
  router.get('/api/v1/healthz', healthzHandler);

  // --- SDUI screen data ---
  //
  // The RFW templates in screen_builders.dart contain no data fetching:
  // this provider resolves everything server-side and the result is
  // merged into the screen's initialData (state/errorMessage/items/form).
  // Permission checks mirror the equivalent REST endpoints, so a screen
  // never exposes data its REST counterpart would refuse. The client
  // must send its session credentials (Authorization: Bearer or cookie)
  // when fetching screens, exactly as it does for the REST API.

  // The admin screens read the migrated columns (status/city/state)
  // directly here; AdminRepository targets the same real columns, so
  // screens and REST endpoints agree on the schema.
  List<Map<String, Object?>> screenRows(
    String sql, [
    List<Object?> params = const [],
  ]) => db.db
      .select(sql, params)
      .map((row) => Map<String, Object?>.from(row))
      .toList();

  bool rowActive(Map<String, Object?> row) =>
      row['status'] == 'ACTIVE' || row['is_active'] == 1;

  /// Error state for a screen. [action] picks the primary button the
  /// template renders: 'login' (anonymous: "Entrar", no retry loop),
  /// 'none' (retrying cannot help) or 'retry' (transient failure).
  Map<String, Object> screenError(
    String message, {
    String action = 'retry',
    String? kind,
  }) => <String, Object>{
    'state': 'error',
    'errorMessage': message,
    'errorAction': action,
    if (kind != null) 'errorKind': kind,
  };

  /// Anonymous visitor on a protected screen.
  Map<String, Object> loginRequiredError() => screenError(
    'Você precisa entrar na sua conta para ver esta tela.',
    action: 'login',
  );

  /// Logged in, but without the required permission. Human message,
  /// no internal permission codes, no retry loop.
  Map<String, Object> forbiddenError() => screenError(
    'Você não tem permissão para acessar esta tela. '
    'Se você acha que isso é um erro, fale com a administração.',
    action: 'none',
    kind: 'forbidden',
  );

  /// Detalhe inexistente: vira a tela dedicada `not_found` na rota
  /// de telas (com esta mensagem específica), não o erro genérico
  /// da tela alvo.
  Map<String, Object> notFoundError(String message) =>
      screenError(message, action: 'none', kind: 'not_found');

  bool canAny(Request request, List<String> permissions) {
    final user = AcessiliaContext.identityOf(request)?.user;
    return user != null && permissions.any(user.can);
  }

  Map<String, Object>? deniedUnless(Request request, List<String> permissions) {
    if (canAny(request, permissions)) return null;
    if (AcessiliaContext.identityOf(request) == null) {
      return loginRequiredError();
    }
    return forbiddenError();
  }

  /// Disciplinas no escopo de [user] — mesmo desenho do escopo de
  /// materiais (etapa 5): supervisão (admin/gestor/revisor/
  /// coordenador) vê o catálogo; professor, as que leciona; monitor,
  /// as que monitora (ACTIVE); aluno, as das turmas em que está
  /// matriculado (MATRICULADO). Papéis acumulam (união). Sem vínculo
  /// nenhum, lista vazia — nunca o catálogo inteiro por ter só a
  /// permissão `disciplinas.visualizar`. Vale para a tela `subjects`
  /// e para `GET /api/v1/academic/subjects`, para a tela não mostrar
  /// o que o REST recusaria (nem o contrário).
  /// Supervisão (etapa 5): vê o catálogo inteiro de disciplinas e
  /// turmas. Um só lugar para [scopedSubjects] e [scopedClasses]
  /// nunca divergirem sobre quem é supervisão.
  bool hasSupervisionScope(AppUser user) =>
      user.isAdmin ||
      user.roles.contains('GESTOR_ACESSIBILIDADE') ||
      user.roles.contains('REVISOR') ||
      user.roles.contains('COORDENADOR');

  List<Subject> scopedSubjects(
    AppUser user, {
    int? departmentId,
    String? status,
  }) {
    final supervision = hasSupervisionScope(user);
    // Busca larga e corta depois do filtro de escopo: cortar em 200
    // antes faria a disciplina vinculada sumir se ela estivesse
    // além das 200 primeiras do catálogo em ordem alfabética.
    final all = academic.listSubjects(
      departmentId: departmentId,
      status: status,
      limit: 1000,
    );
    if (supervision) return all.take(200).toList();
    final links = <String>[];
    final params = <Object?>[];
    if (user.roles.contains('PROFESSOR')) {
      links.add(
        'EXISTS (SELECT 1 FROM classes c '
        'JOIN class_teachers ct ON ct.class_id = c.id '
        'WHERE c.subject_id = s.id AND ct.teacher_user_id = ?)',
      );
      params.add(user.id);
    }
    if (user.roles.contains('MONITOR')) {
      links.add(
        'EXISTS (SELECT 1 FROM classes c '
        'JOIN class_monitors cm ON cm.class_id = c.id '
        "WHERE c.subject_id = s.id AND cm.monitor_user_id = ? "
        "AND cm.status = 'ACTIVE')",
      );
      params.add(user.id);
    }
    if (user.roles.contains('ALUNO')) {
      links.add(
        'EXISTS (SELECT 1 FROM classes c '
        'JOIN class_students cs ON cs.class_id = c.id '
        "WHERE c.subject_id = s.id AND cs.student_user_id = ? "
        "AND cs.status = 'MATRICULADO')",
      );
      params.add(user.id);
    }
    if (links.isEmpty) return const <Subject>[];
    final ids = db.db
        .select(
          'SELECT s.id FROM subjects s WHERE (${links.join(' OR ')})',
          params,
        )
        .map((row) => row['id'] as int)
        .toSet();
    return all.where((subject) => ids.contains(subject.id)).take(200).toList();
  }

  /// Turmas no escopo de [user] — o mesmo vínculo/supervisão de
  /// [scopedSubjects], mas o vínculo é com a própria turma (como no
  /// escopo de materiais): supervisão vê todas; professor, as que
  /// leciona; monitor, as que monitora (ACTIVE); aluno, as em que
  /// está matriculado (MATRICULADO). Papéis acumulam (união). Sem
  /// vínculo, lista vazia — a permissão `turmas.visualizar` sozinha
  /// não enumera turma de disciplina alheia por `subjectId`/`courseId`
  /// nem na listagem sem filtro. Vale para a tela `classes`, para os
  /// itens de `course_detail` e para `GET /api/v1/academic/classes`,
  /// para nenhuma via mostrar o que outra recusaria.
  List<Class> scopedClasses(
    AppUser user, {
    int? courseId,
    int? subjectId,
    int? academicPeriodId,
    String? status,
  }) {
    // Busca larga e corta depois do filtro de escopo, como em
    // scopedSubjects: cortar em 200 antes faria a turma vinculada
    // sumir se ela estivesse além das 200 primeiras por código.
    final all = academic.listClasses(
      courseId: courseId,
      subjectId: subjectId,
      academicPeriodId: academicPeriodId,
      status: status,
      limit: 1000,
    );
    if (hasSupervisionScope(user)) return all.take(200).toList();
    final links = <String>[];
    final params = <Object?>[];
    if (user.roles.contains('PROFESSOR')) {
      links.add(
        'EXISTS (SELECT 1 FROM class_teachers ct '
        'WHERE ct.class_id = c.id AND ct.teacher_user_id = ?)',
      );
      params.add(user.id);
    }
    if (user.roles.contains('MONITOR')) {
      links.add(
        'EXISTS (SELECT 1 FROM class_monitors cm '
        'WHERE cm.class_id = c.id AND cm.monitor_user_id = ? '
        "AND cm.status = 'ACTIVE')",
      );
      params.add(user.id);
    }
    if (user.roles.contains('ALUNO')) {
      links.add(
        'EXISTS (SELECT 1 FROM class_students cs '
        'WHERE cs.class_id = c.id AND cs.student_user_id = ? '
        "AND cs.status = 'MATRICULADO')",
      );
      params.add(user.id);
    }
    if (links.isEmpty) return const <Class>[];
    final ids = db.db
        .select(
          'SELECT c.id FROM classes c WHERE (${links.join(' OR ')})',
          params,
        )
        .map((row) => row['id'] as int)
        .toSet();
    return all.where((cls) => ids.contains(cls.id)).take(200).toList();
  }

  /// Escopo das solicitações: quem pode gerenciar vê a fila inteira
  /// (e pode filtrar por solicitante); os demais só veem as próprias,
  /// mesmo que peçam outro `requesterId` na query.
  int? scopedRequesterId(AppUser user, int? requested) =>
      user.can('solicitacoes.gerenciar') ? requested : user.id;

  /// Status aceitos pela tabela `accessibility_requests` (CHECK).
  const requestStatuses = <String>{
    'SOLICITADA',
    'EM_ATENDIMENTO',
    'PROCESSANDO',
    'EM_REVISAO',
    'CONCLUIDA',
    'CANCELADA',
  };

  /// Botões de status da fila (só para quem gerencia): endpoint
  /// pré-composto validado pelo cliente, como remover função.
  List<Map<String, Object>> requestStatusActions(
    AccessibilityRequest r,
    String title,
  ) {
    const targets = <String, String>{
      'EM_ATENDIMENTO': 'em atendimento',
      'EM_REVISAO': 'em revisão',
      'CONCLUIDA': 'concluída',
      'CANCELADA': 'cancelada',
    };
    return [
      for (final target in targets.entries)
        if (target.key != r.status)
          <String, Object>{
            'label': 'Marcar solicitação de $title como ${target.value}',
            'endpoint':
                '/api/v1/solicitacoes/status?id=${r.id}&status=${target.key}',
          },
    ];
  }

  String twoDigits(int value) => value.toString().padLeft(2, '0');

  /// Brazilian date (dd/mm/aaaa), never raw ISO.
  String dateLabel(DateTime value) =>
      '${twoDigits(value.day)}/${twoDigits(value.month)}/${value.year}';

  String dateTimeLabel(DateTime value) =>
      '${dateLabel(value)} às ${twoDigits(value.hour)}:${twoDigits(value.minute)}';

  /// Parses a date typed/displayed as dd/mm/aaaa (ISO still accepted
  /// for API clients). Data inexistente (31/02) é inválida: o
  /// DateTime cru rolaria para o mês seguinte em silêncio.
  DateTime? parseBrDate(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return null;
    final br = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(text);
    final int day, month, year;
    if (br != null) {
      day = int.parse(br.group(1)!);
      month = int.parse(br.group(2)!);
      year = int.parse(br.group(3)!);
    } else if (iso != null) {
      year = int.parse(iso.group(1)!);
      month = int.parse(iso.group(2)!);
      day = int.parse(iso.group(3)!);
    } else {
      return null;
    }
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  /// Internal status codes -> pt-BR labels for display. Unknown codes
  /// are humanized (EM_ANDAMENTO -> "Em andamento"), never shown raw.
  String statusLabelPt(Object? raw) {
    final code = (raw ?? '').toString().trim().toUpperCase();
    const labels = <String, String>{
      'ACTIVE': 'Ativo',
      'INACTIVE': 'Inativo',
      'BLOCKED': 'Bloqueado',
      'SUSPENDED': 'Suspenso',
      'PENDING': 'Pendente',
      'PENDENTE': 'Pendente',
      'PROCESSING': 'Processando',
      'RUNNING': 'Em execução',
      'QUEUED': 'Na fila',
      'COMPLETED': 'Concluído',
      'CONCLUIDO': 'Concluído',
      'FAILED': 'Falhou',
      'ERROR': 'Erro',
      'UNKNOWN': 'Desconhecido',
      'EM_ANDAMENTO': 'Em andamento',
      'APROVADO': 'Aprovado',
      'REPROVADO': 'Reprovado',
      'CORRECAO_SOLICITADA': 'Correção solicitada',
      'SUPERADA': 'Superada',
      'PUBLICADO': 'Publicado',
      'RASCUNHO': 'Rascunho',
      'MATRICULADO': 'Matriculado',
      'TRANCADO': 'Trancado',
      'CANCELADO': 'Cancelado',
      'VALIDO': 'Válido',
      'EMITIDO': 'Emitido',
      'REVOGADO': 'Revogado',
      'SOLICITADA': 'Solicitada',
      'EM_ATENDIMENTO': 'Em atendimento',
      'EM_REVISAO': 'Em revisão',
      'PROCESSADO': 'Processado',
      'AGUARDANDO_REVISAO': 'Aguardando revisão',
      'CONCLUIDA': 'Concluída',
      'CANCELADA': 'Cancelada',
      'ATENDIDA': 'Atendida',
      'RECUSADA': 'Recusada',
      'CUSTOM': 'Personalizada',
      'PRODUCTION': 'Produção',
      'DEVELOPMENT': 'Desenvolvimento',
    };
    final known = labels[code];
    if (known != null) return known;
    if (code.isEmpty) return '';
    final words = code.toLowerCase().replaceAll('_', ' ');
    return words[0].toUpperCase() + words.substring(1);
  }

  /// Audit action codes -> pt-BR.
  String auditActionPt(Object? raw) {
    final code = (raw ?? '').toString().trim().toUpperCase();
    const labels = <String, String>{
      'LOGIN_SUCCESS': 'Entrou no sistema',
      'LOGIN_FAILED': 'Tentativa de entrada recusada',
      'LOGIN_BLOCKED': 'Entrada bloqueada',
      'LOGOUT': 'Saiu do sistema',
      'ACCESSIBILITY_REQUEST_CREATED': 'Criou solicitação de acessibilidade',
      'ACCESSIBILITY_REQUEST_STATUS': 'Alterou solicitação de acessibilidade',
      'FEEDBACK_CREATED': 'Enviou feedback',
      'MATERIAL_UPLOADED': 'Enviou material',
      'REVIEW_STARTED': 'Iniciou revisão',
      'REVIEW_CONCLUDED': 'Concluiu revisão',
      'REVIEW_COMMENT_ADDED': 'Comentou em revisão',
    };
    return labels[code] ?? statusLabelPt(code);
  }

  /// Audit details map -> short human text (no raw JSON/codes).
  String auditDetailsPt(Object? raw) {
    if (raw == null) return '';
    if (raw is Map) {
      const keys = <String, String>{
        'reason': 'Motivo',
        'status': 'Status',
        'email': 'E-mail',
      };
      const values = <String, String>{
        'invalid_password': 'senha inválida',
        'user_not_found': 'usuário não encontrado',
        'account_blocked': 'conta bloqueada',
        'account_inactive': 'conta inativa',
      };
      final parts = <String>[
        for (final entry in raw.entries)
          '${keys[entry.key] ?? statusLabelPt(entry.key)}: '
              '${values[entry.value] ?? statusLabelPt(entry.value)}',
      ];
      return parts.join('; ');
    }
    return raw.toString();
  }

  /// Resolves an institution/campus/department typed by name or code
  /// (the form no longer asks for raw IDs) to its numeric id. Numeric
  /// input that exists is accepted for API clients.
  int? resolveNamedId(String table, Object? raw) {
    final text = (raw ?? '').toString().trim();
    if (text.isEmpty) return null;
    final asInt = int.tryParse(text);
    if (asInt != null) {
      final found = screenRows('SELECT id FROM $table WHERE id = ?', [asInt]);
      if (found.isNotEmpty) return asInt;
    }
    final rows = screenRows(
      'SELECT id FROM $table WHERE LOWER(code) = LOWER(?) '
      'OR LOWER(name) = LOWER(?) LIMIT 1',
      [text, text],
    );
    return rows.isEmpty ? null : rows.first['id'] as int?;
  }

  String? namedValue(String table, Object? id) {
    final numeric = id is int ? id : int.tryParse('${id ?? ''}');
    if (numeric == null) return null;
    final rows = screenRows('SELECT name FROM $table WHERE id = ?', [numeric]);
    return rows.isEmpty ? null : '${rows.first['name']}';
  }

  /// Opções de seletor fechado a partir de uma tabela nomeada
  /// (instituições/campi): valor é o nome (o que o formulário já
  /// mandava e resolveNamedId aceita), rótulo nome + código.
  List<Map<String, Object>> namedOptions(String table) {
    return screenRows('SELECT code, name FROM $table ORDER BY name LIMIT 500')
        .map(
          (row) => <String, Object>{
            'value': '${row['name']}',
            'label': '${row['name']} (${row['code']})',
          },
        )
        .toList();
  }

  /// Opções de função a partir do banco, funções criadas pelo
  /// admin incluídas: valor é o código, rótulo é o nome.
  List<Map<String, Object>> roleOptions() {
    return screenRows('SELECT code, name FROM roles ORDER BY name LIMIT 500')
        .map(
          (row) => <String, Object>{
            'value': '${row['code']}',
            'label': '${row['name']}',
          },
        )
        .toList();
  }

  Map<String, Object> listData(List<Map<String, Object>> items) =>
      <String, Object>{
        'state': items.isEmpty ? 'empty' : 'ready',
        'items': items,
      };

  /// Download buttons for a material, in the order the detail
  /// screen renders them: the user's preferred format first
  /// (highlighted), then the other formats the download endpoint
  /// really generates. Empty when the user may not download this
  /// material (same scope check as the endpoint itself), so a
  /// screen never offers a button that would answer 403.
  /// Conteúdo acessível só existe após o processamento: oferecer
  /// Ouvir/Baixar em ENVIADO/PROCESSANDO/FALHA gera erro ou
  /// arquivo fingindo versão pronta.
  bool materialContentReady(String status) => !const {
    'ENVIADO',
    'AGUARDANDO_PROCESSAMENTO',
    'PROCESSANDO',
    'FALHA_PROCESSAMENTO',
  }.contains(status);

  String materialStatusMessage(String status) => switch (status) {
    'FALHA_PROCESSAMENTO' =>
      'O processamento deste material falhou. '
          'Ouvir e baixar ficam disponíveis após novo envio '
          'ou correção pela equipe.',
    'ENVIADO' || 'AGUARDANDO_PROCESSAMENTO' || 'PROCESSANDO' =>
      'Este material ainda está sendo processado. '
          'Ouvir e baixar ficam disponíveis quando o '
          'processamento terminar.',
    _ =>
      'O download deste material não está disponível para a '
          'sua conta. Se você acha que isso é um erro, fale '
          'com a administração.',
  };

  List<Map<String, Object>> materialDownloadOptions(
    Material material,
    int userId,
  ) {
    final check = materialDownload.checkDownloadScope(
      materialId: material.id,
      userId: userId,
      format: DownloadFormat.html,
    );
    if (!check.allowed || !materialContentReady(material.currentStatus)) {
      return const [];
    }
    final prefs = users.getPreferences(userId);
    final preferred = parseDownloadFormat(
      (prefs['preferredDownloadFormat'] as String? ?? 'html').toString(),
    );
    // 'pdf' as a preference means the accessible PDF (the
    // preferences screen offers "PDF acessível", stored as pdf_ua).
    final preferredFormat = preferred == DownloadFormat.pdf
        ? DownloadFormat.pdfUa
        : preferred;
    const offered = <DownloadFormat>[
      DownloadFormat.html,
      DownloadFormat.txt,
      DownloadFormat.docx,
      DownloadFormat.pdfUa,
      DownloadFormat.mp3,
      DownloadFormat.zip,
    ];
    final ordered = <DownloadFormat>[
      if (preferredFormat != null && offered.contains(preferredFormat))
        preferredFormat,
      ...offered.where((format) => format != preferredFormat),
    ];
    String formatName(DownloadFormat format) => switch (format) {
      DownloadFormat.html => 'HTML acessível',
      DownloadFormat.txt => 'TXT (texto simples)',
      DownloadFormat.docx => 'DOCX (Word)',
      DownloadFormat.pdf => 'PDF',
      DownloadFormat.pdfUa => 'PDF acessível',
      DownloadFormat.mp3 => 'MP3 (áudio)',
      DownloadFormat.zip => 'ZIP (todos os formatos)',
    };
    String formatParam(DownloadFormat format) =>
        format == DownloadFormat.pdfUa ? 'pdf_ua' : format.name;
    final baseFilename = material.title
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .trim();
    return [
      for (final format in ordered)
        <String, Object>{
          'format': formatParam(format),
          'label':
              'Baixar em ${formatName(format)}'
              '${format == preferredFormat ? ' (seu formato preferido)' : ''}',
          'url':
              '/api/v1/materials/${material.id}/download'
              '?format=${formatParam(format)}',
          'filename':
              '${baseFilename.isEmpty ? 'material' : baseFilename}'
              '${format.extension}',
          'kind': format == preferredFormat ? 'preferred' : 'other',
        },
    ];
  }

  Future<Map<String, Object>> screenData(
    Request request,
    String screenId,
    Map<String, String> query,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    try {
      switch (screenId) {
        case 'home':
          // A home reconhece quem já entrou: voltar ao início depois
          // do login não pode mostrar a boas-vindas anônima com
          // "Entrar na sua conta" como se a sessão não existisse.
          if (identity == null) {
            return <String, Object>{
              'authState': 'anonymous',
              'heading': 'Bem-vindo à Acessília',
              'subheading': 'Transformando documentos. Gerando acessibilidade.',
            };
          }
          return <String, Object>{
            'authState': 'authenticated',
            'heading': 'Bem-vindo, ${identity.user.name}',
            'subheading': 'Você já entrou na sua conta.',
          };
        case 'dashboard':
          if (identity == null) return loginRequiredError();
          final user = identity.user;
          final role = user.roles.isNotEmpty ? user.roles.first : '';
          // Menu mirrors each screen's own permission check in this
          // switch: the dashboard only offers screens the signed-in
          // user can actually open (no dead-end forbidden entries).
          bool canAnyOf(List<String> permissions) => permissions.any(user.can);
          Map<String, Object> menuEntry(String screenId, String label) =>
              <String, Object>{'screenId': screenId, 'label': label};
          final menuItems = <Map<String, Object>>[
            if (canAnyOf(['materiais.visualizar']))
              menuEntry('materials', 'Materiais Acadêmicos'),
            if (canAnyOf([
              'cursos.visualizar',
              'materiais.visualizar',
              'usuarios.visualizar',
            ]))
              menuEntry('courses', 'Meus Cursos'),
            if (canAnyOf(['disciplinas.visualizar']))
              menuEntry('subjects', 'Disciplinas'),
            menuEntry('notifications', 'Notificações'),
            if (user.can('revisoes.visualizar'))
              menuEntry('reviews', 'Avaliações'),
            if (admin.hasPermission(user.id, 'certificate_access'))
              menuEntry('certificates', 'Certificados'),
            if (canAnyOf([
              'solicitacoes.visualizar',
              'solicitacoes.criar',
              'solicitacoes.gerenciar',
            ]))
              menuEntry(
                'accessibility_requests',
                'Solicitações de Acessibilidade',
              ),
            menuEntry('preferences', 'Preferências de Acessibilidade'),
            menuEntry('details', 'Sobre a acessibilidade do aplicativo'),
          ];
          final adminMenuItems = <Map<String, Object>>[
            if (user.can('instituicoes.gerenciar'))
              menuEntry('admin_institutions', 'Instituições'),
            if (user.can('campuses.gerenciar'))
              menuEntry('admin_campuses', 'Campi'),
            if (user.can('departamentos.gerenciar'))
              menuEntry('admin_departments', 'Departamentos'),
            if (user.can('cursos.gerenciar'))
              menuEntry('admin_academic_periods', 'Períodos Acadêmicos'),
            if (user.can('usuarios.gerenciar'))
              menuEntry('admin_roles', 'Funções'),
            if (user.can('usuarios.gerenciar'))
              menuEntry('admin_permissions', 'Permissões'),
            if (user.can('usuarios.visualizar'))
              menuEntry('admin_users', 'Usuários'),
            if (user.can('auditoria.visualizar'))
              menuEntry('admin_audit_logs', 'Logs de Auditoria'),
            if (user.can('processing_jobs.gerenciar'))
              menuEntry('admin_processing_jobs', 'Processamentos de Materiais'),
            if (user.can('backups.gerenciar'))
              menuEntry('admin_backups', 'Backups do Sistema'),
            if (user.can('configuracoes.gerenciar'))
              menuEntry('admin_system_config', 'Configurações do Sistema'),
          ];
          return <String, Object>{
            'state': 'ready',
            'userName': user.name,
            'userRole': role,
            'heading': 'Bem-vindo, ${user.name}',
            'roleLabel': role.isEmpty ? '' : 'Perfil: ${statusLabelPt(role)}',
            'menuItems': menuItems,
            'adminMenuItems': adminMenuItems,
            'adminMenuState': adminMenuItems.isEmpty ? 'empty' : 'ready',
          };
        case 'preferences':
          if (identity == null) return loginRequiredError();
          final userId = identity.user.id;
          final prefs = users.getPreferences(userId);
          final contrastMode = prefs['contrastMode'] as String? ?? 'normal';
          final fontSize = (prefs['fontSize'] as num?)?.toInt() ?? 16;
          return <String, Object>{
            'state': 'ready',
            'form': <String, Object>{
              'contrastMode': contrastMode,
              'highContrast': contrastMode == 'high',
              'dyslexiaFont': prefs['dyslexiaFont'] == true,
              'fontSize': fontSize.toDouble(),
              'preferredDownloadFormat':
                  (prefs['preferredDownloadFormat'] as String? ?? 'HTML')
                      .toUpperCase(),
              'readingRuler': prefs['readingRuler'] == true,
              'currentPassword': '',
              'newPassword': '',
              'confirmPassword': '',
            },
          };
        case 'materials':
          final denied = deniedUnless(request, ['materiais.visualizar']);
          if (denied != null) return denied;
          final user = identity!.user;
          final data = listData(
            materials.listScoped(user: user, limit: 200).map((m) {
              final subject = m.subjectName ?? m.category;
              // One download button per card, in the user's
              // preferred format; the detail screen offers every
              // format. No button when the scope check refuses.
              final downloads = materialDownloadOptions(m, user.id);
              final preferred = downloads.isEmpty ? null : downloads.first;
              return <String, Object>{
                'id': m.id.toString(),
                'title': m.title,
                'description': m.description ?? '',
                'subjectLabel': subject,
                'metaLabel': 'Status: ${statusLabelPt(m.currentStatus)}',
                'openLabel': 'Abrir ${m.title}',
                'listenLabel': 'Ouvir ${m.title}',
                'listenState': materialContentReady(m.currentStatus)
                    ? 'ready'
                    : 'none',
                'requestLabel': 'Solicitar acessibilidade para ${m.title}',
                'downloadState': preferred == null ? 'none' : 'ready',
                'downloadLabel': preferred == null
                    ? ''
                    : '${preferred['label']} — ${m.title}',
                'downloadUrl': preferred?['url'] ?? '',
                'downloadFilename': preferred?['filename'] ?? '',
              };
            }).toList(),
          );
          data['canUploadState'] = user.can('materiais.enviar')
              ? 'ready'
              : 'none';
          // Botão "Solicitar acessibilidade" só para quem pode criar.
          data['canRequestState'] = user.can('solicitacoes.criar')
              ? 'ready'
              : 'none';
          return data;
        case 'material_detail':
        case 'tts_player':
          if (identity == null) return loginRequiredError();
          final materialId = int.tryParse(query['id'] ?? '');
          if (materialId == null) {
            return notFoundError('Material não encontrado.');
          }
          final check = materials.checkScope(
            materialId: materialId,
            userId: identity.user.id,
            users: users,
            requirePublished: identity.user.roles.contains('ALUNO'),
          );
          if (!check.allowed || check.material == null) {
            return check.reason == 'Material não encontrado'
                ? notFoundError('Material não encontrado.')
                : forbiddenError();
          }
          final material = check.material!;
          if (screenId == 'tts_player') {
            // O texto ouvido é o conteúdo processado (OCR) do
            // material, nunca a descrição: ela é metadado de
            // catálogo e lê-la como se fosse o material engana o
            // aluno. Sem versão processada legível, erro honesto
            // abaixo — sem fallback para a descrição. O escopo já
            // foi conferido pelo checkScope acima, antes de
            // qualquer leitura do documento processado.
            final processedVersion = processedDocumentService
                .findProcessedVersionOrNull(material.id);
            final enhanced = processedVersion == null
                ? null
                : await processedDocumentService.loadProcessedHtmlEnhanced(
                    processedVersion,
                  );
            final chunks = createTtsChunksFromHtml(enhanced ?? '');
            final text = chunks.map((c) => c['text'] as String).join('\n');
            if (text.trim().isEmpty) {
              return screenError(
                'Este material ainda não tem texto disponível para '
                'leitura em áudio.',
                action: 'none',
              );
            }
            final materialTitle = material.title.trim().isEmpty
                ? 'Material sem título'
                : material.title;
            return <String, Object>{
              'state': 'ready',
              'materialTitle': materialTitle,
              // Texto corrido que o botão de TTS fala: intacto.
              'materialText': text,
              // O mesmo conteúdo em blocos estruturados do HTML
              // processado (parágrafos/cabeçalhos/listas), para a
              // tela renderizar um nó de semântica por parágrafo
              // com cabeçalhos navegáveis, sem repetir o título —
              // nunca um Text gigante com o material inteiro.
              'materialBlocks': materialScreenBlocks(
                html: enhanced,
                text: text,
                title: materialTitle,
              ),
            };
          }
          final downloadOptions = materialDownloadOptions(
            material,
            identity.user.id,
          );
          return <String, Object>{
            'state': 'ready',
            'materialTitle': material.title,
            'subjectLabel': material.subjectName ?? material.category,
            'description': material.description ?? '',
            'downloadOptions': downloadOptions,
            'downloadState': downloadOptions.isEmpty ? 'none' : 'ready',
            'listenState': materialContentReady(material.currentStatus)
                ? 'ready'
                : 'none',
            'statusMessage': materialStatusMessage(material.currentStatus),
            'canRequestState': identity.user.can('solicitacoes.criar')
                ? 'ready'
                : 'none',
          };
        case 'courses':
          final denied = deniedUnless(request, [
            'cursos.visualizar',
            'materiais.visualizar',
            'usuarios.visualizar',
          ]);
          if (denied != null) return denied;
          return listData(
            academic.listCourses().map((c) {
              final description = <String>[
                c.modality,
                '${c.durationSemesters} semestres',
                if (c.departmentName != null) c.departmentName!,
              ].join(' - ');
              return <String, Object>{
                'id': c.id.toString(),
                'name': c.name,
                'description': description,
                'codeLabel': 'Código: ${c.code}',
                'metaLabel': statusLabelPt(c.status),
                'openLabel': 'Abrir ${c.name}',
              };
            }).toList(),
          );
        case 'course_detail':
          final denied = deniedUnless(request, [
            'cursos.visualizar',
            'materiais.visualizar',
            'usuarios.visualizar',
          ]);
          if (denied != null) return denied;
          final courseId = int.tryParse(query['id'] ?? '');
          final course = courseId == null
              ? null
              : academic.findCourseById(courseId);
          if (course == null) {
            return notFoundError('Curso não encontrado.');
          }
          return <String, Object>{
            'state': 'ready',
            'courseName': course.name,
            'codeLabel': 'Código: ${course.code}',
            'description': <String>[
              course.modality,
              '${course.durationSemesters} semestres',
              if (course.departmentName != null) course.departmentName!,
              statusLabelPt(course.status),
            ].join(' - '),
            // Turmas do curso no mesmo escopo da tela classes:
            // enumerar courseId não lista turma sem vínculo.
            'items': scopedClasses(identity!.user, courseId: course.id)
                .map(
                  (cls) => <String, Object>{
                    'id': cls.id.toString(),
                    'name': cls.subjectName ?? cls.code,
                    'subtitle':
                        'Turma ${cls.code} - Professor: '
                        '${(cls.teacherNames ?? const []).join(', ')}',
                    'viewLabel': 'Ver turma ${cls.subjectName ?? cls.code}',
                  },
                )
                .toList(),
          };
        case 'classes':
          final denied = deniedUnless(request, ['turmas.visualizar']);
          if (denied != null) return denied;
          final courseId = int.tryParse(query['courseId'] ?? query['id'] ?? '');
          final subjectId = int.tryParse(query['subjectId'] ?? '');
          // Mesmo escopo de disciplinas: subjectId/courseId enumerado
          // (ou listagem sem filtro) só entrega turma com vínculo,
          // ou todas para supervisão.
          return listData(
            scopedClasses(
              identity!.user,
              courseId: courseId,
              subjectId: subjectId,
            ).map((cls) {
              final name = cls.subjectName ?? cls.code;
              final teachers = (cls.teacherNames ?? const []).join(', ');
              final schedule = cls.scheduleDescription ?? '';
              return <String, Object>{
                'id': cls.id.toString(),
                'name': name,
                'subtitle':
                    'Turma ${cls.code} - Professor: $teachers'
                    '${schedule.isEmpty ? '' : ' - $schedule'}',
                'enrollmentsLabel': 'Matrículas de $name',
              };
            }).toList(),
          );
        case 'enrollments':
          if (identity == null) return loginRequiredError();
          final classId = int.tryParse(query['id'] ?? '');
          final enrollments = identity.user.can('usuarios.visualizar')
              ? academic.listEnrollments(classId: classId)
              : academic.listEnrollments(
                  classId: classId,
                  studentUserId: identity.user.id,
                );
          return listData(
            enrollments.map((e) {
              final name = e.studentName ?? 'Aluno ${e.studentUserId}';
              return <String, Object>{
                'id': e.id.toString(),
                'title': name,
                'subtitle': 'Matrícula em ${dateLabel(e.enrolledAt)}',
                'statusLabel': statusLabelPt(e.status),
              };
            }).toList(),
          );
        case 'reviews':
          final denied = deniedUnless(request, ['revisoes.visualizar']);
          if (denied != null) return denied;
          final user = identity!.user;
          final canEvaluate = user.can('revisoes.avaliar');
          final canApprove = user.can('revisoes.aprovar');
          // Fila só para quem avalia: materiais PROCESSADO com
          // botão pré-composto (query estrita validada no cliente).
          final queueItems = !canEvaluate
              ? const <Map<String, Object>>[]
              : reviews.listQueue(limit: 200).map((q) {
                  // Status no subtítulo, não em trailing: texto
                  // longo no trailing estoura o tile a 200%.
                  final subtitle = <String>[
                    'Aguardando revisão',
                    if (q.subjectName != null) q.subjectName!,
                    if (q.teacherName != null) 'Professor: ${q.teacherName}',
                    'Processado em ${dateLabel(q.updatedAt)}',
                  ].join(' - ');
                  return <String, Object>{
                    'id': q.materialId.toString(),
                    'title': q.title,
                    'subtitle': subtitle,
                    'statusLabel': 'Aguardando revisão',
                    'startLabel': 'Iniciar revisão de ${q.title}',
                    'startEndpoint':
                        '/api/v1/reviews/iniciar'
                        '?materialVersionId=${q.materialVersionId}',
                  };
                }).toList();
          // Em andamento: concluir com justificativa. Correção para
          // quem avalia a própria revisão; aprovar/reprovar só com
          // revisoes.aprovar (o servidor exige de novo no POST).
          // Revisão de versão superada por reprocessamento não
          // oferece conclusão normal: só o aviso e encerrar como
          // superada (sem publicar/reprovar; a versão nova volta
          // à fila). O servidor impõe o mesmo no POST.
          final activeReviews = reviews.list(
            status: 'EM_ANDAMENTO',
            limit: 200,
          );
          final activeItems = activeReviews.map((r) {
            final title = r.materialTitle ?? 'Material em revisão';
            final own = r.reviewerUserId == user.id;
            // decisionLabel alimenta a confirmação no cliente
            // (material + decisão + justificativa antes de
            // concluir); o endpoint segue sendo o alvo validado.
            Map<String, Object> action(
              String label,
              String status,
              String decisionLabel,
            ) => <String, Object>{
              'label': '$label $title',
              'decisionLabel': decisionLabel,
              'endpoint':
                  '/api/v1/reviews/concluir'
                  '?reviewId=${r.id}&status=$status',
            };
            return <String, Object>{
              'id': r.id.toString(),
              'title': title,
              'subtitle':
                  '${r.superseded ? 'Versão superada por reprocessamento' : 'Em revisão'}'
                  ' - Revisor: '
                  '${r.reviewerName ?? r.reviewerUserId} - '
                  'iniciada em ${dateLabel(r.createdAt)}',
              'statusLabel': r.superseded ? 'Revisão superada' : 'Em revisão',
              'supersededNotice': r.superseded
                  ? 'Atenção: este material foi reprocessado '
                        'durante a revisão e a versão revisada '
                        'foi superada. Aprovar, reprovar ou '
                        'solicitar correção nesta versão não '
                        'publica nem reprova o material. Encerre '
                        'esta revisão como superada para a '
                        'versão nova voltar à fila e ser '
                        'revisada.'
                  : '',
              'supersededNoticeState': r.superseded ? 'ready' : 'none',
              'concludeActions': r.superseded
                  ? <Map<String, Object>>[
                      if (canEvaluate && (own || canApprove))
                        action(
                          'Encerrar revisão superada de',
                          'SUPERADA',
                          'encerrar como superada a revisão de',
                        ),
                    ]
                  : <Map<String, Object>>[
                      if (canEvaluate && canApprove)
                        action('Aprovar', 'APROVADO', 'aprovar e publicar'),
                      if (canEvaluate && canApprove)
                        action('Reprovar', 'REPROVADO', 'reprovar'),
                      if (canEvaluate && (own || canApprove))
                        action(
                          'Solicitar correção de',
                          'CORRECAO_SOLICITADA',
                          'solicitar correção de',
                        ),
                    ],
            };
          }).toList();
          // Histórico: concluídas (ativas já aparecem acima).
          final historyItems = reviews
              .list(limit: 200)
              .where((r) => r.status != ReviewStatus.emAndamento)
              .map((r) {
                final title = r.materialTitle ?? 'Material revisado';
                return <String, Object>{
                  'id': r.id.toString(),
                  'title': title,
                  'statusLabel': statusLabelPt(r.status.value),
                  'comment': r.generalNotes ?? '',
                  'createdLabel':
                      'Revisão de ${r.reviewerName ?? 'revisor'} em '
                      '${dateLabel(r.finishedAt ?? r.createdAt)}',
                };
              })
              .toList();
          final hasAny =
              queueItems.isNotEmpty ||
              activeItems.isNotEmpty ||
              historyItems.isNotEmpty;
          // Campo de justificativa só quando alguma revisão NÃO
          // superada tem conclusão normal PARA ESTE usuário:
          // visualizador (e avaliador sem ação nas revisões dos
          // outros) não vê campo que não pode usar, e encerrar
          // revisão superada dispensa justificativa.
          final canConclude = activeReviews.any(
            (r) =>
                !r.superseded &&
                canEvaluate &&
                (canApprove || r.reviewerUserId == user.id),
          );
          final hasAnyAction = activeItems.any(
            (item) => (item['concludeActions']! as List<Object?>).isNotEmpty,
          );
          // Sem nenhuma ação, texto honesto em vez de campo morto.
          // Visualizador já recebe o aviso de somente leitura no
          // lugar da fila; aqui é o avaliador cuja revisão em
          // andamento é de outro revisor.
          final concludeNotice =
              canEvaluate && activeItems.isNotEmpty && !hasAnyAction
              ? 'As revisões em andamento são de outro revisor e você '
                    'não tem permissão para aprovar ou reprovar, por '
                    'isso não há conclusão disponível para você.'
              : '';
          return <String, Object>{
            'state': hasAny ? 'ready' : 'empty',
            'queueState': queueItems.isEmpty ? 'empty' : 'ready',
            'queueItems': queueItems,
            'activeState': activeItems.isEmpty ? 'empty' : 'ready',
            'activeItems': activeItems,
            'historyState': historyItems.isEmpty ? 'empty' : 'ready',
            'items': historyItems,
            'canEvaluateState': canEvaluate ? 'ready' : 'none',
            'canConcludeState': canConclude ? 'ready' : 'none',
            'concludeNotice': concludeNotice,
            'concludeNoticeState': concludeNotice.isEmpty ? 'none' : 'ready',
            // Vazio honesto: para quem só visualiza, a fila está
            // oculta por permissão — dizer "não há materiais
            // aguardando" seria falso se a fila tiver itens.
            'emptyMessage': canEvaluate
                ? 'Não há materiais aguardando revisão nem revisões '
                      'registradas.'
                : 'Não há revisões em andamento nem concluídas para '
                      'visualizar. A fila de materiais aguardando '
                      'revisão só aparece para quem tem permissão '
                      'para avaliar.',
            'form': <String, Object>{'reviewNotes': ''},
          };
        case 'certificates':
          if (identity == null) return loginRequiredError();
          if (!admin.hasPermission(identity.user.id, 'certificate_access')) {
            return forbiddenError();
          }
          return listData(
            certificates.listCertificates(limit: 200).map((c) {
              final title = c.materialTitle ?? 'Certificado ${c.id}';
              return <String, Object>{
                'id': c.id.toString(),
                'title': title,
                'subtitle': 'Emitido em ${dateLabel(c.issuedAt)}',
                'viewLabel': 'Ver $title',
              };
            }).toList(),
          );
        case 'certificate_detail':
          if (identity == null) return loginRequiredError();
          if (!admin.hasPermission(identity.user.id, 'certificate_access')) {
            return forbiddenError();
          }
          final certificateId = int.tryParse(query['id'] ?? '');
          final cert = certificateId == null
              ? null
              : certificates.findById(certificateId);
          if (cert == null) {
            return notFoundError('Certificado não encontrado.');
          }
          return <String, Object>{
            'state': 'ready',
            'certificateTitle': cert.materialTitle ?? 'Certificado ${cert.id}',
            'issuedLabel': 'Emitido em ${dateLabel(cert.issuedAt)}',
            'description': 'Status: ${statusLabelPt(cert.status)}',
          };
        case 'accessibility_requests':
          final denied = deniedUnless(request, [
            'solicitacoes.visualizar',
            'solicitacoes.criar',
            'solicitacoes.gerenciar',
          ]);
          if (denied != null) return denied;
          final user = identity!.user;
          final canManage = user.can('solicitacoes.gerenciar');
          // Gerenciar vê a fila inteira; os demais, só as próprias.
          final items = reqNotif
              .listRequests(
                requesterId: scopedRequesterId(user, null),
                limit: 200,
              )
              .map((r) {
                final title = r.materialTitle ?? 'Solicitação ${r.id}';
                final requester = r.requesterName;
                return <String, Object>{
                  'id': r.id.toString(),
                  'title': title,
                  'subtitle':
                      'Solicitado em ${dateLabel(r.createdAt)}'
                      '${canManage && requester != null ? ' por $requester' : ''}',
                  'statusLabel': statusLabelPt(r.status),
                  'statusActions': canManage
                      ? requestStatusActions(r, title)
                      : const <Map<String, Object>>[],
                };
              })
              .toList();
          final selectedMaterialId = int.tryParse(
            query['materialId'] ?? query['id'] ?? '',
          );
          // Pré-selecionado só dentro do escopo de solicitação
          // (sem publicação): título fora do escopo não vaza.
          final selectedMaterial = selectedMaterialId == null
              ? null
              : materials
                    .checkScope(
                      materialId: selectedMaterialId,
                      userId: user.id,
                      users: users,
                      requirePublished: false,
                    )
                    .material;
          final materialOptions =
              user.can('solicitacoes.criar') && user.can('materiais.visualizar')
              ? materials
                    .listScoped(
                      user: user,
                      limit: 50,
                      studentRequirePublished: false,
                    )
                    .map((m) {
                      final selected = m.id == selectedMaterial?.id;
                      return <String, Object>{
                        'id': m.id.toString(),
                        // Programmatic selected state for the picker
                        // (AccessibleListTile `selected`), mirrored in
                        // the visible label so it is never color-only.
                        'selected': selected,
                        'label': selected
                            ? '${m.title} (selecionado)'
                            : 'Selecionar ${m.title}',
                      };
                    })
                    .toList()
              : const <Map<String, Object>>[];
          return <String, Object>{
            'state': 'ready',
            'listState': items.isEmpty ? 'empty' : 'ready',
            'items': items,
            // Formulário só para quem pode criar; fila/botões de
            // status só para quem pode gerenciar.
            'canCreateState': user.can('solicitacoes.criar') ? 'ready' : 'none',
            'canManageState': canManage ? 'ready' : 'none',
            'heading': canManage
                ? 'Fila de solicitações de acessibilidade'
                : 'Solicitações enviadas',
            'emptyLabel': canManage
                ? 'A fila está vazia no momento.'
                : 'Você não possui solicitações de acessibilidade.',
            'selectedMaterialId': selectedMaterial?.id.toString() ?? '',
            'selectedMaterialState': selectedMaterial == null
                ? 'empty'
                : 'ready',
            'selectedMaterialLabel': selectedMaterial == null
                ? ''
                : 'Material selecionado: ${selectedMaterial.title} '
                      '(código ${selectedMaterial.id})',
            'materialOptions': materialOptions,
            'materialPickerState': materialOptions.isEmpty ? 'empty' : 'ready',
            'form': <String, Object>{
              'materialId': selectedMaterial?.id.toString() ?? '',
            },
          };
        case 'notifications':
          if (identity == null) return loginRequiredError();
          return listData(
            reqNotif
                .listNotifications(userId: identity.user.id, limit: 200)
                .map(
                  (n) => <String, Object>{
                    'id': n.id.toString(),
                    'title': n.title,
                    'message': n.isRead ? n.message : '${n.message} (não lida)',
                    'createdLabel': dateLabel(n.createdAt),
                    // MaterialIcons drafts (read) / email (unread).
                    'iconCode': n.isRead ? 57681 : 57534,
                    'iconColor': n.isRead ? 4288585374 : 4280391411,
                  },
                )
                .toList(),
          );
        case 'subjects':
          // Disciplinas fora do admin: permissão de visualizar +
          // escopo por vínculo (scopedSubjects). Só ativas na tela:
          // disciplina encerrada não é caminho de navegação do aluno
          // nem do professor (o catálogo completo, com status, segue
          // no REST para quem tem escopo de supervisão).
          final denied = deniedUnless(request, ['disciplinas.visualizar']);
          if (denied != null) return denied;
          return listData(
            scopedSubjects(identity!.user, status: 'ACTIVE')
                .map(
                  (subject) => <String, Object>{
                    'id': subject.id.toString(),
                    'name': subject.name,
                    'subtitle': <String>[
                      'Código: ${subject.code}',
                      if (subject.departmentName != null)
                        subject.departmentName!,
                      'Carga horária: ${subject.workloadHours} horas',
                      if (subject.description != null &&
                          subject.description!.trim().isNotEmpty)
                        subject.description!.trim(),
                    ].join(' - '),
                    'classesLabel': 'Ver turmas de ${subject.name}',
                  },
                )
                .toList(),
          );
        case 'forbidden':
        case 'not_found':
          // Telas dedicadas de erro: alcançáveis direto (link/deep
          // link) e como destino das recusas das outras telas. A
          // mensagem é a padrão da tela; authState decide a saída
          // oferecida (painel x entrar/início).
          return <String, Object>{
            'state': 'error',
            'errorKind': screenId,
            'errorAction': 'none',
            'authState': identity == null ? 'anonymous' : 'authenticated',
          };
        case 'admin_institutions':
          final denied = deniedUnless(request, ['instituicoes.gerenciar']);
          if (denied != null) return denied;
          return listData(
            screenRows(
              'SELECT * FROM institutions ORDER BY name LIMIT 200',
            ).map((i) {
              final status = rowActive(i) ? 'Ativa' : 'Inativa';
              return <String, Object>{
                'id': '${i['id']}',
                'name': '${i['name']}',
                'subtitle': 'Código: ${i['code']} - $status',
                'editLabel': 'Editar ${i['name']}',
              };
            }).toList(),
          );
        case 'admin_campuses':
          final denied = deniedUnless(request, ['campuses.gerenciar']);
          if (denied != null) return denied;
          final institutionId = int.tryParse(query['institutionId'] ?? '');
          return listData(
            screenRows(
              'SELECT * FROM campuses '
              '${institutionId == null ? '' : 'WHERE institution_id = ? '}'
              'ORDER BY name LIMIT 200',
              [if (institutionId != null) institutionId],
            ).map((c) {
              final status = rowActive(c) ? 'Ativo' : 'Inativo';
              final place = <String>[
                if (c['city'] != null) '${c['city']}',
                if (c['state'] != null) '${c['state']}',
              ].join('/');
              return <String, Object>{
                'id': '${c['id']}',
                'name': '${c['name']}',
                'subtitle': 'Código: ${c['code']} - $place - $status',
                'editLabel': 'Editar ${c['name']}',
              };
            }).toList(),
          );
        case 'admin_departments':
          final denied = deniedUnless(request, ['departamentos.gerenciar']);
          if (denied != null) return denied;
          final campusId = int.tryParse(query['campusId'] ?? '');
          return listData(
            screenRows(
              'SELECT * FROM departments '
              '${campusId == null ? '' : 'WHERE campus_id = ? '}'
              'ORDER BY name LIMIT 200',
              [if (campusId != null) campusId],
            ).map((d) {
              final status = rowActive(d) ? 'Ativo' : 'Inativo';
              return <String, Object>{
                'id': '${d['id']}',
                'name': '${d['name']}',
                'subtitle': 'Código: ${d['code']} - $status',
                'editLabel': 'Editar ${d['name']}',
              };
            }).toList(),
          );
        case 'admin_academic_periods':
          final denied = deniedUnless(request, ['cursos.gerenciar']);
          if (denied != null) return denied;
          return listData(
            academic
                .listPeriods(
                  institutionId: int.tryParse(query['institutionId'] ?? ''),
                )
                .map((p) {
                  final status = p.isActive ? 'Ativo' : 'Inativo';
                  return <String, Object>{
                    'id': p.id.toString(),
                    'name': p.code,
                    'subtitle':
                        'Início: ${dateLabel(p.startDate)} - Fim: ${dateLabel(p.endDate)}',
                    'statusLabel': status,
                    'editLabel': 'Editar período ${p.code}',
                  };
                })
                .toList(),
          );
        case 'admin_roles':
          final denied = deniedUnless(request, ['usuarios.gerenciar']);
          if (denied != null) return denied;
          return listData(
            screenRows('SELECT * FROM roles ORDER BY name LIMIT 200').map((r) {
              final kind = r['is_system'] == 1 ? 'Do sistema' : 'Personalizada';
              return <String, Object>{
                'id': '${r['id']}',
                'name': '${r['name']}',
                'subtitle': 'Código: ${r['code']} - ${r['description'] ?? ''}',
                'statusLabel': kind,
                'editLabel': 'Editar ${r['name']}',
              };
            }).toList(),
          );
        case 'admin_permissions':
          final denied = deniedUnless(request, ['usuarios.gerenciar']);
          if (denied != null) return denied;
          final module = query['module'] ?? '';
          return listData(
            screenRows(
                  'SELECT * FROM permissions '
                  '${module.isEmpty ? '' : 'WHERE module = ? '}'
                  'ORDER BY module, code LIMIT 500',
                  [if (module.isNotEmpty) module],
                )
                .map(
                  (p) => <String, Object>{
                    'id': '${p['id']}',
                    'name': '${p['name']}',
                    'subtitle': 'Código: ${p['code']} - Módulo: ${p['module']}',
                  },
                )
                .toList(),
          );
        case 'admin_users':
          final denied = deniedUnless(request, ['usuarios.visualizar']);
          if (denied != null) return denied;
          return <String, Object>{
            ...listData(
              screenRows(
                    'SELECT id, name, email, status FROM users '
                    'ORDER BY name LIMIT 200',
                  )
                  .map(
                    (u) => <String, Object>{
                      'id': '${u['id']}',
                      'name': '${u['name']}',
                      'subtitle':
                          '${u['email']} - ${statusLabelPt(u['status'])}',
                      'editLabel': 'Editar ${u['name']}',
                      'rolesLabel': 'Funções de ${u['name']}',
                    },
                  )
                  .toList(),
            ),
            'createUserState': identity!.user.can('usuarios.criar')
                ? 'ready'
                : 'empty',
          };
        case 'admin_user_roles':
          final denied = deniedUnless(request, ['usuarios.visualizar']);
          if (denied != null) return denied;
          final targetUserId = int.tryParse(query['targetUserId'] ?? '');
          if (targetUserId == null) {
            return screenError(
              'Não foi possível identificar o usuário. '
              'Volte e abra as funções a partir da lista de usuários.',
              action: 'none',
            );
          }
          final target = screenRows(
            'SELECT id, name, email FROM users WHERE id = ?',
            [targetUserId],
          );
          if (target.isEmpty) {
            return notFoundError('Usuário não encontrado.');
          }
          final targetName = '${target.first['name']}';
          final targetEmail = '${target.first['email']}';
          final items =
              screenRows(
                'SELECT r.code, r.name FROM user_roles ur '
                'JOIN roles r ON r.id = ur.role_id WHERE ur.user_id = ? '
                'ORDER BY r.name',
                [targetUserId],
              ).map((row) {
                final code = '${row['code']}';
                final roleName = '${row['name']}';
                return <String, Object>{
                  'name': roleName,
                  'userName': targetName,
                  'subtitle': 'Função de $targetName - código: $code',
                  'removeLabel': 'Remover $roleName de $targetName',
                  'removeEndpoint':
                      '/api/v1/admin/user-roles/remove'
                      '?targetUserId=$targetUserId&roleCode=$code',
                };
              }).toList();
          return <String, Object>{
            'state': 'ready',
            'listState': items.isEmpty ? 'empty' : 'ready',
            'items': items,
            'targetUserName': targetName,
            'targetUserHeading': 'Funções de $targetName',
            'targetUserLabel': 'Usuário: $targetName ($targetEmail)',
            'emptyRolesLabel': '$targetName não possui funções atribuídas.',
            'addRoleHeading': 'Adicionar função a $targetName',
            'addRoleLabel': 'Adicionar a função selecionada a $targetName',
            'roleOptions': roleOptions(),
            'form': <String, Object>{
              'targetUserId': targetUserId.toString(),
              'roleCode': '',
            },
          };
        case 'admin_audit_logs':
          final denied = deniedUnless(request, ['auditoria.visualizar']);
          if (denied != null) return denied;
          final limit = int.tryParse(query['limit'] ?? '') ?? 100;
          final offset = int.tryParse(query['offset'] ?? '') ?? 0;
          final logs = audit.list(limit: limit, offset: offset);
          return listData(
            List<Map<String, Object>>.generate(logs.length, (index) {
              final log = logs[index];
              final who =
                  (log['userName'] as String?)?.trim().isNotEmpty == true
                  ? log['userName']
                  : 'Sistema';
              final when = DateTime.tryParse('${log['createdAt'] ?? ''}');
              final details = auditDetailsPt(log['details']);
              return <String, Object>{
                'id': '${log['id'] ?? ''}',
                'title': '$who — ${auditActionPt(log['action'])}',
                'subtitle': <String>[
                  if (when != null) dateTimeLabel(when),
                  if (details.isNotEmpty) details,
                ].join(' - '),
              };
            }),
          );
        case 'admin_processing_jobs':
          final denied = deniedUnless(request, ['processing_jobs.gerenciar']);
          if (denied != null) return denied;
          return listData(
            monitoring.listRecentJobs(limit: 200).map((job) {
              final external = job['external_job_id'] ?? job['id'] ?? '';
              return <String, Object>{
                'id': '${job['id'] ?? ''}',
                'title': 'Processamento $external',
                'subtitle':
                    'Versão do material: ${job['material_version_id'] ?? ''}',
                'statusLabel': statusLabelPt(job['status']),
              };
            }).toList(),
          );
        case 'admin_backups':
          final denied = deniedUnless(request, ['backups.gerenciar']);
          if (denied != null) return denied;
          final items = monitoring
              .listBackups(limit: 200)
              .map(
                (b) => <String, Object>{
                  'id': b.id.toString(),
                  'title': b.filename,
                  'subtitle':
                      'Tamanho: ${b.sizeHuman} - ${dateLabel(b.createdAt)}',
                  'downloadLabel': 'Baixar backup ${b.filename}',
                  'downloadUrl': '/api/v1/admin/backups/${b.id}/download',
                },
              )
              .toList();
          return <String, Object>{
            'state': 'ready',
            'listState': items.isEmpty ? 'empty' : 'ready',
            'items': items,
          };
        case 'admin_system_config':
          final denied = deniedUnless(request, ['configuracoes.gerenciar']);
          if (denied != null) return denied;
          final config = <String, String>{
            for (final entry in monitoring.listConfig()) entry.key: entry.value,
          };
          return <String, Object>{
            'state': 'ready',
            'versionLabel':
                'Versão do Sistema: ${config['version'] ?? '1.0.0'}',
            'environmentLabel':
                'Ambiente: ${statusLabelPt(config['environment'] ?? 'production')}',
            'debugLabel':
                'Modo de depuração: ${config['debug'] == 'true' ? 'Sim' : 'Não'}',
            'form': <String, Object>{
              'botAcessWebhookUrl': config['botAcessWebhookUrl'] ?? '',
              'sduiBaseUrl': config['sduiBaseUrl'] ?? '',
            },
          };
        case 'admin_institutions_form':
          final denied = deniedUnless(request, ['instituicoes.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) return const <String, Object>{};
          final rows = screenRows('SELECT * FROM institutions WHERE id = ?', [
            id,
          ]);
          if (rows.isEmpty) {
            return notFoundError('Instituição não encontrada.');
          }
          final institution = rows.first;
          return <String, Object>{
            'state': 'ready',
            'form': <String, Object>{
              'code': '${institution['code']}',
              'name': '${institution['name']}',
              'isActive': rowActive(institution),
            },
          };
        case 'admin_campuses_form':
          final denied = deniedUnless(request, ['campuses.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) {
            final preset = namedValue('institutions', query['institutionId']);
            return <String, Object>{
              'institutionOptions': namedOptions('institutions'),
              if (preset != null)
                'form': <String, Object>{'institutionName': preset},
            };
          }
          final rows = screenRows('SELECT * FROM campuses WHERE id = ?', [id]);
          if (rows.isEmpty) {
            return notFoundError('Campus não encontrado.');
          }
          final campus = rows.first;
          return <String, Object>{
            'state': 'ready',
            'institutionOptions': namedOptions('institutions'),
            'form': <String, Object>{
              'institutionId': '${campus['institution_id']}',
              'institutionName':
                  namedValue('institutions', campus['institution_id']) ?? '',
              'code': '${campus['code']}',
              'name': '${campus['name']}',
              'city': '${campus['city'] ?? ''}',
              'state': '${campus['state'] ?? ''}',
              'isActive': rowActive(campus),
            },
          };
        case 'admin_departments_form':
          final denied = deniedUnless(request, ['departamentos.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) {
            final preset = namedValue('campuses', query['campusId']);
            return <String, Object>{
              'campusOptions': namedOptions('campuses'),
              if (preset != null)
                'form': <String, Object>{'campusName': preset},
            };
          }
          final rows = screenRows('SELECT * FROM departments WHERE id = ?', [
            id,
          ]);
          if (rows.isEmpty) {
            return notFoundError('Departamento não encontrado.');
          }
          final department = rows.first;
          return <String, Object>{
            'state': 'ready',
            'campusOptions': namedOptions('campuses'),
            'form': <String, Object>{
              'campusId': '${department['campus_id']}',
              'campusName':
                  namedValue('campuses', department['campus_id']) ?? '',
              'code': '${department['code']}',
              'name': '${department['name']}',
              'isActive': rowActive(department),
            },
          };
        case 'admin_academic_periods_form':
          final denied = deniedUnless(request, ['cursos.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) {
            final preset = namedValue('institutions', query['institutionId']);
            return <String, Object>{
              'institutionOptions': namedOptions('institutions'),
              if (preset != null)
                'form': <String, Object>{'institutionName': preset},
            };
          }
          final period = academic.findPeriodById(id);
          if (period == null) {
            return notFoundError('Período acadêmico não encontrado.');
          }
          return <String, Object>{
            'state': 'ready',
            'institutionOptions': namedOptions('institutions'),
            'form': <String, Object>{
              'institutionId': period.institutionId.toString(),
              'institutionName':
                  namedValue('institutions', period.institutionId) ?? '',
              'code': period.code,
              'startDate': dateLabel(period.startDate),
              'endDate': dateLabel(period.endDate),
              'isActive': period.isActive,
            },
          };
        case 'admin_roles_form':
          final denied = deniedUnless(request, ['usuarios.gerenciar']);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) return const <String, Object>{};
          final rows = screenRows('SELECT * FROM roles WHERE id = ?', [id]);
          if (rows.isEmpty) {
            return notFoundError('Função não encontrada.');
          }
          final role = rows.first;
          return <String, Object>{
            'state': 'ready',
            'form': <String, Object>{
              'code': '${role['code']}',
              'name': '${role['name']}',
              'description': '${role['description'] ?? ''}',
              'isSystem': role['is_system'] == 1,
            },
          };
        case 'admin_users_form':
          final editing = (query['id'] ?? '').isNotEmpty;
          final denied = deniedUnless(request, [
            editing ? 'usuarios.editar' : 'usuarios.criar',
          ]);
          if (denied != null) return denied;
          final id = int.tryParse(query['id'] ?? '');
          if (id == null) {
            return <String, Object>{'roleOptions': roleOptions()};
          }
          final rows = screenRows(
            'SELECT id, name, email, status FROM users WHERE id = ?',
            [id],
          );
          if (rows.isEmpty) {
            return notFoundError('Usuário não encontrado.');
          }
          final user = rows.first;
          final roleCodes = screenRows(
            'SELECT r.code FROM user_roles ur '
            'JOIN roles r ON r.id = ur.role_id WHERE ur.user_id = ? '
            'ORDER BY r.name',
            [id],
          ).map((row) => '${row['code']}').join(', ');
          return <String, Object>{
            'state': 'ready',
            'roleOptions': roleOptions(),
            'form': <String, Object>{
              'name': '${user['name']}',
              'email': '${user['email']}',
              'status': statusLabelPt(user['status']),
              'roleCodes': roleCodes,
            },
          };
        default:
          return const <String, Object>{};
      }
    } catch (_) {
      return screenError('Erro interno ao carregar a tela.');
    }
  }

  router.get('/api/v1/screens/<screenId>', (
    Request request,
    String screenId,
  ) async {
    final query = request.url.queryParameters;
    final identity = AcessiliaContext.identityOf(request);
    final authState = identity == null ? 'anonymous' : 'authenticated';

    // Tela desconhecida: 404 com a tela dedicada not_found
    // renderizável (o cliente mostra heading/mensagem/saída, não um
    // erro genérico de conexão). Nunca ecoa o screenId pedido.
    if (ScreenBuilders.buildScreen(screenId) == null) {
      final notFound = ScreenBuilders.buildScreen(
        'not_found',
        data: <String, Object>{'authState': authState},
      )!;
      return _jsonResponse(404, notFound.toJson());
    }

    final data = await screenData(request, screenId, query);

    // Recusa por permissão/escopo ou detalhe inexistente: a resposta
    // é a tela dedicada forbidden/not_found (403/404), com a
    // mensagem específica da rota — não o estado de erro genérico
    // da tela alvo, que escondia o que aconteceu atrás de "Erro ao
    // carregar X". Anônimo em tela protegida continua no fluxo de
    // login da própria tela (errorAction: login), sem virar 403.
    final errorKind = data['errorKind'];
    if ((errorKind == 'forbidden' || errorKind == 'not_found') &&
        screenId != errorKind) {
      final errorScreen = ScreenBuilders.buildScreen(
        errorKind as String,
        data: <String, Object>{...data, 'authState': authState},
      )!;
      return _jsonResponse(
        errorKind == 'forbidden' ? 403 : 404,
        errorScreen.toJson(),
      );
    }

    final screen = ScreenBuilders.buildScreen(
      screenId,
      queryParams: query,
      data: data,
    )!;
    return _jsonResponse(200, screen.toJson());
  });

  router.post('/api/v1/actions/submit', (Request request) async {
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }

    final name = _stringValue(data, 'name')?.trim() ?? '';
    final message = _stringValue(data, 'message')?.trim() ?? '';

    if (name.isEmpty || message.isEmpty) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Preencha seu nome e mensagem antes de enviar.',
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'ok': true,
      'received': <String, Object>{
        'name': name,
        'message': message,
        if (data['highContrast'] is bool)
          'highContrast': data['highContrast'] as bool,
      },
      'message': 'Obrigado, $name! Feedback recebido pelo servidor.',
    });
  });

  router.post('/api/v1/actions/login', (Request request) async {
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'ok': false,
        'error': 'Dados inválidos ou vazios.',
      });
    }

    final email = _stringValue(data, 'email')?.trim() ?? '';
    if (email.isEmpty ||
        !email.contains('@') ||
        (_stringValue(data, 'password') ?? '').isEmpty) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Informe um e-mail e uma senha válidos.',
      });
    }

    return authResponse(performLogin(request, data, useCookie: false));
  });

  // --- Acessilia Backend Endpoints (espelhando acessilia-ufg) ---

  // Autenticação e usuários

  router.post('/api/v1/auth/login', (Request request) async {
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'ok': false,
        'error': 'Dados inválidos ou vazios.',
      });
    }

    final email = _stringValue(data, 'email')?.trim() ?? '';
    if (email.isEmpty ||
        !email.contains('@') ||
        (_stringValue(data, 'password') ?? '').isEmpty) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Informe um e-mail e uma senha válidos.',
      });
    }

    return authResponse(performLogin(request, data, useCookie: false));
  });

  router.post('/api/v1/auth/logout', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Sessão não encontrada.',
      });
    }
    final body = authService.logout(
      identity.session,
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
    );
    return _jsonResponse(200, body);
  });

  // Troca de senha self-service (etapa 11): prova a senha atual,
  // aplica a política e revoga as outras sessões. Cookie exige
  // CSRF pelo middleware; bearer é isento como nas demais mutações.
  router.post('/api/v1/auth/change-password', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_body',
        'message': 'Dados inválidos ou vazios.',
      });
    }
    final outcome = authService.changePassword(
      session: identity.session,
      currentPassword: _stringValue(data, 'currentPassword') ?? '',
      newPassword: _stringValue(data, 'newPassword') ?? '',
      confirmPassword: _stringValue(data, 'confirmPassword') ?? '',
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
    );
    return _jsonResponse(outcome.status, outcome.body)
        .change(headers: const {'cache-control': 'no-store'});
  });

  // Web login/logout used by the browser-facing shell (cookie session + CSRF).

  router.get('/login', (Request request) {
    final status = request.url.queryParameters['status'];
    final error = request.url.queryParameters['error'];
    // The e-mail typed before a failed attempt comes back filled
    // in, so the person only retypes the password. Only a
    // plausible, short address is reflected, always escaped.
    final rawEmail = request.url.queryParameters['email']?.trim() ?? '';
    final preservedEmail =
        rawEmail.length <= 254 &&
            RegExp(r'^[^@\s<>"]+@[^@\s<>"]+$').hasMatch(rawEmail)
        ? rawEmail
        : '';
    final emailValue = preservedEmail
        .replaceAll('&', '&amp;')
        .replaceAll('"', '&quot;')
        .replaceAll('<', '&lt;');
    // Which field is wrong, when the server can tell without leaking
    // whether the account exists: a malformed e-mail or an empty
    // password is a field error; a credential mismatch stays generic
    // ('invalid'), so neither field is singled out as aria-invalid.
    final errorField = switch (error) {
      'email' => 'email',
      'password' => 'password',
      _ => null,
    };
    final hasError = errorField != null || error == 'invalid';
    final errorText = switch (error) {
      'email' => 'Informe um e-mail válido.',
      'password' => 'Informe a sua senha.',
      _ =>
        'E-mail ou senha inválidos. '
            'Confira os dois campos e tente novamente.',
    };
    final message = status == 'ok'
        ? '<p role="status">Login realizado. O aplicativo Flutter continua a '
              'navegação via SDUI.</p>'
        : hasError
        ? '<p role="alert" id="login-error" tabindex="-1">$errorText</p>'
        : '';
    // aria-invalid only on the field that is actually wrong; the
    // generic credential error is described by both fields instead.
    String fieldAttrs(String field) {
      if (!hasError) return '';
      final invalid = errorField == field ? ' aria-invalid="true"' : '';
      final describedBy = errorField == null || errorField == field
          ? ' aria-describedby="login-error"'
          : '';
      // Single focus target on error: the script below moves focus
      // to the error summary itself. No `autofocus` on a field as
      // well — two competing focus moves make screen readers
      // announce the error twice / land in the wrong place.
      return '$invalid$describedBy';
    }

    return Response.ok(
      '''<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Entrar — Acessília</title>
  <style>
    *, *::before, *::after { box-sizing: border-box; }
    body { font-family: system-ui, sans-serif; background: #f7f7f5; color: #1b1b1b;
      display: grid; place-items: center; min-height: 100vh; margin: 0; }
    main { background: #fff; padding: 2rem; border-radius: .75rem; max-width: 26rem;
      width: 100%; box-shadow: 0 4px 24px rgba(0,0,0,.08); }
    label, input, button { display: block; width: 100%; font-size: 1rem; }
    input { padding: .65rem; margin: .35rem 0 1rem; border: 1px solid #767676;
      border-radius: .4rem; box-sizing: border-box; }
    button { padding: .75rem; border: 0; border-radius: .4rem; background: #0b5cad;
      color: #fff; font-weight: 600; cursor: pointer; }
    /* #b45309 on the white card is 5.02:1 (WCAG 1.4.11 needs 3:1);
       the previous pale amber outline was only 1.64:1. */
    button:focus-visible, input:focus-visible, a:focus-visible {
      outline: 3px solid #b45309; outline-offset: 2px; }
    .show-password { display: flex; align-items: center; gap: .5rem;
      margin: 0 0 1rem; }
    .show-password input { width: auto; margin: 0; }
    .show-password label { width: auto; }
    .recovery { margin: 1rem 0 0; }
    a { color: #0b5cad; }
  </style>
</head>
<body>
  <main>
    <h1>Entrar na sua conta</h1>
    $message
    <form method="post" action="${_loginUrl(request)}">
      <label for="email">E-mail institucional</label>
      <input id="email" name="email" type="email" autocomplete="username" required value="$emailValue"${fieldAttrs('email')}>
      <label for="password">Senha</label>
      <input id="password" name="password" type="password"
        autocomplete="current-password" required${fieldAttrs('password')}>
      <div class="show-password">
        <input id="show-password" type="checkbox">
        <label for="show-password">Mostrar senha</label>
      </div>
      <button type="submit">Entrar</button>
    </form>
    <p class="recovery"><a href="${_siblingUrl(request, 'recuperar-senha')}">Esqueci minha senha</a></p>
  </main>
  <script>
    document.getElementById('show-password')
      .addEventListener('change', function () {
        document.getElementById('password').type =
          this.checked ? 'text' : 'password';
      });
  </script>
${hasError ? '  <script>document.getElementById(\'login-error\').focus();</script>\n' : ''}</body>
</html>''',
      headers: const {
        'content-type': 'text/html; charset=utf-8',
        'cache-control': 'no-store',
      },
    );
  });

  // Password recovery: there is no self-service reset (no e-mail
  // flow); an administrator resets the password. Say so honestly
  // instead of linking to a dead end.
  router.get('/recuperar-senha', (Request request) {
    // Clickable contact when the deployment provides one: the
    // ACESSILIA_SUPPORT_EMAIL environment variable, or a
    // `support_email` row in system_config. Without either, link
    // the project site named in the OpenAPI contact — never invent
    // an address.
    String? supportEmail = Platform.environment['ACESSILIA_SUPPORT_EMAIL']
        ?.trim();
    if (supportEmail == null || supportEmail.isEmpty) {
      try {
        supportEmail =
            monitoring.getConfig('support_email')?.value.trim() ??
            monitoring.getConfig('supportEmail')?.value.trim();
      } catch (_) {
        supportEmail = null; // table may not exist in old databases
      }
    }
    final hasSupportEmail =
        supportEmail != null &&
        RegExp(r'^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$').hasMatch(supportEmail);
    final contact = hasSupportEmail
        ? '<p>Você pode pedir a redefinição pelo e-mail '
              '<a href="mailto:$supportEmail'
              '?subject=${Uri.encodeQueryComponent('Redefinição de senha — Acessília')}'
              '&body=${Uri.encodeQueryComponent('Olá, preciso redefinir a minha senha da Acessília. Meu e-mail institucional é: ')}'
              '">$supportEmail</a> — o link já abre a mensagem '
              'com o assunto preenchido.</p>'
        : '<p>Você também pode falar com o projeto pelo site '
              '<a href="https://acessilia.org">acessilia.org</a>.</p>';
    return Response.ok(
      '''<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Recuperar senha — Acessília</title>
  <style>
    *, *::before, *::after { box-sizing: border-box; }
    body { font-family: system-ui, sans-serif; background: #f7f7f5;
      color: #1b1b1b; display: grid; place-items: center;
      min-height: 100vh; margin: 0; }
    main { background: #fff; padding: 2rem; border-radius: .75rem;
      max-width: 32rem; width: 100%;
      box-shadow: 0 4px 24px rgba(0,0,0,.08); line-height: 1.6; }
    a { color: #0b5cad; }
    a:focus-visible { outline: 3px solid #b45309; outline-offset: 2px; }
    ol { padding-left: 1.25rem; }
  </style>
</head>
<body>
  <main>
    <h1>Esqueci minha senha</h1>
    <p>A Acessília ainda não tem recuperação de senha automática
      por e-mail. A redefinição é feita pela administração:</p>
    <ol>
      <li>Peça a redefinição à administração do sistema ou à
        coordenação do seu curso, informando o seu e-mail
        institucional.</li>
      <li>Você recebe uma senha temporária.</li>
      <li>Entre com a senha temporária e troque a senha em
        Preferências de Acessibilidade, na seção Senha.</li>
    </ol>
    $contact
    <p><a href="${_loginUrl(request)}">Voltar para a página de entrada</a></p>
  </main>
</body>
</html>''',
      headers: const {
        'content-type': 'text/html; charset=utf-8',
        'cache-control': 'no-store',
      },
    );
  });

  router.post('/login', (Request request) async {
    final isForm = (request.headers['content-type'] ?? '')
        .toLowerCase()
        .contains('application/x-www-form-urlencoded');
    Map<String, dynamic> data;
    if (isForm) {
      final raw = await request.readAsString();
      data = Map<String, dynamic>.from(Uri.splitQueryString(raw));
    } else {
      data = await _readJsonObject(request) ?? const {};
    }

    if (isForm) {
      // Field errors the browser form should have caught (no-JS or
      // bypassed validation): point aria-invalid at that one field.
      // A credential mismatch below stays generic on purpose, so the
      // response never reveals whether the account exists.
      final email = _stringValue(data, 'email')?.trim() ?? '';
      final password = _stringValue(data, 'password') ?? '';
      final fieldError = !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
          ? 'email'
          : password.isEmpty
          ? 'password'
          : null;
      if (fieldError != null) {
        final back = email.isEmpty
            ? '?error=$fieldError'
            : '?error=$fieldError&email=${Uri.encodeQueryComponent(email)}';
        return Response.found(_loginUrl(request, back));
      }
    }
    final outcome = performLogin(request, data, useCookie: true);
    if (!isForm) {
      return authResponse(outcome);
    }
    if (!outcome.isSuccess) {
      final email = _stringValue(data, 'email')?.trim() ?? '';
      final back = email.isEmpty
          ? '?error=invalid'
          : '?error=invalid&email=${Uri.encodeQueryComponent(email)}';
      return Response.found(
        _loginUrl(request, back),
        headers: {if (outcome.cookie != null) 'set-cookie': outcome.cookie!},
      );
    }
    return Response.found(
      _loginUrl(request, '?status=ok'),
      headers: {if (outcome.cookie != null) 'set-cookie': outcome.cookie!},
    );
  });

  router.post('/logout', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity != null) {
      authService.logout(
        identity.session,
        ipAddress: clientIp(request),
        userAgent: request.headers['user-agent'],
      );
    }
    final wantsHtml = (request.headers['accept'] ?? '').contains('text/html');
    if (wantsHtml) {
      return Response.found(
        _loginUrl(request),
        headers: {'set-cookie': sessions.clearCookieHeader()},
      );
    }
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'message': 'Sessão encerrada.',
    }).change(headers: {'set-cookie': sessions.clearCookieHeader()});
  });

  router.get('/api/v1/auth/me', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    final user = identity.user;
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'userId': user.id.toString(),
      'name': user.name,
      'email': user.email,
      'role': user.roles.isNotEmpty ? user.roles.first : 'ALUNO',
      'csrfToken': identity.session.csrfToken,
      'user': user.toJson(),
    });
  });

  router.get('/api/v1/usuarios', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final userList = users.list();
    return _jsonResponse(200, <String, dynamic>{
      'users': userList.map((u) => u.toJson()).toList(),
    });
  });

  router.post('/api/v1/usuarios', (Request request) async {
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

    // Etapa 11: antes esta rota gravava o literal 'hashed_password'
    // e a função inexistente DISCENTE — usuário criado nunca logava.
    // Agora exige senha de verdade (política + Argon2id no servidor)
    // e função existente; DISCENTE/ESTUDANTE normalizam para ALUNO.
    final name = (_stringValue(data, 'name') ?? '').trim();
    final email = (_stringValue(data, 'email') ?? '').trim().toLowerCase();
    final password = _stringValue(data, 'password') ?? '';
    final roleCodes = _roleCodesValue(<String, dynamic>{
      'roleCodes': data['roleCodes'] ?? data['roleCode'] ?? 'ALUNO',
    });
    if (name.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe o nome do usuário.',
        'field': 'name',
      });
    }
    if (!plausibleEmail(email)) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe um e-mail válido.',
        'field': 'email',
      });
    }
    if (roleCodes.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe a função do usuário.',
        'field': 'roleCodes',
      });
    }
    final unknown = unknownRoleCodes(roleCodes);
    if (unknown.isNotEmpty) return unknownRolesRejection(unknown);
    final weak = passwordRejection(password, email: email, name: name);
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
      final userId = users.create(
        name: name,
        email: email,
        passwordHash: hasher.hash(password),
        roles: roleCodes,
      );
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
        'name': name,
        'email': email,
        'role': roleCodes.first,
        'roles': roleCodes,
      });
    } catch (_) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': 'Não foi possível criar o usuário. Confira os dados.',
      });
    }
  });

  // Preferências

  router.get('/api/v1/usuarios/preferencias', (Request request) async {
    // Preferências são sempre as do usuário autenticado: sem sessão
    // é 401 e um userId de outra pessoa é 403 (IDOR), nunca leitura
    // da preferência alheia.
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    final requestedId = int.tryParse(
      request.url.queryParameters['userId'] ?? '',
    );
    if (requestedId != null && requestedId != identity.user.id) {
      return _jsonResponse(403, <String, dynamic>{
        'success': false,
        'error': 'forbidden',
        'message': 'Você só pode ver as suas próprias preferências.',
      });
    }
    return _jsonResponse(200, users.getPreferences(identity.user.id));
  });

  router.post('/api/v1/usuarios/preferencias', (Request request) async {
    // Idem ao GET: grava só nas preferências do usuário autenticado.
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }
    final requestedId =
        int.tryParse(request.url.queryParameters['userId'] ?? '') ??
        _intValue(data, 'userId');
    if (requestedId != null && requestedId != identity.user.id) {
      return _jsonResponse(403, <String, dynamic>{
        'success': false,
        'error': 'forbidden',
        'message': 'Você só pode alterar as suas próprias preferências.',
      });
    }
    users.savePreferences(identity.user.id, data);
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'preferences': users.getPreferences(identity.user.id),
    });
  });

  // Academics

  router.get('/api/v1/academic/courses', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    final user = identity?.user;
    if (user?.can('cursos.visualizar') != true &&
        user?.can('materiais.visualizar') != true &&
        user?.can('usuarios.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final courses = academic.listCourses(
      departmentId: int.tryParse(
        request.url.queryParameters['departmentId'] ?? '',
      ),
      status: request.url.queryParameters['status'],
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'courses': courses.map((c) => c.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/courses', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('cursos.gerenciar') != true) {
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

    try {
      final courseId = academic.createCourse(
        departmentId: int.tryParse(data['departmentId']?.toString() ?? '') ?? 1,
        code:
            _stringValue(data, 'code') ?? _stringValue(data, 'courseId') ?? '',
        name: _stringValue(data, 'name') ?? '',
        modality: _stringValue(data, 'modality') ?? 'PRESENCIAL',
        durationSemesters:
            int.tryParse(data['durationSemesters']?.toString() ?? '') ?? 8,
        status: _stringValue(data, 'status') ?? 'ACTIVE',
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'id': courseId,
        'courseId': courseId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  router.get('/api/v1/academic/subjects', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('disciplinas.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final departmentId = int.tryParse(
      request.url.queryParameters['departmentId'] ?? '',
    );
    // Mesmo escopo da tela subjects: permissão sozinha não entrega o
    // catálogo inteiro a aluno/professor sem vínculo.
    final subjects = scopedSubjects(
      identity!.user,
      departmentId: departmentId,
      status: request.url.queryParameters['status'],
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'subjects': subjects.map((s) => s.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/subjects', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('disciplinas.gerenciar') != true) {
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

    try {
      final subjectId = academic.createSubject(
        departmentId: int.tryParse(data['departmentId']?.toString() ?? '') ?? 1,
        code:
            _stringValue(data, 'code') ?? _stringValue(data, 'subjectId') ?? '',
        name: _stringValue(data, 'name') ?? '',
        description: _stringValue(data, 'description'),
        workloadHours:
            int.tryParse(data['workloadHours']?.toString() ?? '') ?? 60,
        status: _stringValue(data, 'status') ?? 'ACTIVE',
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'id': subjectId,
        'subjectId': subjectId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  // Classes

  router.get('/api/v1/academic/classes', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('turmas.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final courseId = int.tryParse(
      request.url.queryParameters['courseId'] ?? '',
    );
    final subjectId = int.tryParse(
      request.url.queryParameters['subjectId'] ?? '',
    );
    final academicPeriodId = int.tryParse(
      request.url.queryParameters['academicPeriodId'] ?? '',
    );
    // Mesmo escopo da tela classes/disciplinas: permissão sozinha
    // não enumera turma alheia por subjectId/courseId, nem sem filtro.
    final classes = scopedClasses(
      identity!.user,
      courseId: courseId,
      subjectId: subjectId,
      academicPeriodId: academicPeriodId,
      status: request.url.queryParameters['status'],
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'classes': classes.map((c) => c.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/classes', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('turmas.gerenciar') != true) {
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

    try {
      final classId = academic.createClass(
        courseId: int.tryParse(data['courseId']?.toString() ?? '') ?? 1,
        subjectId: int.tryParse(data['subjectId']?.toString() ?? '') ?? 1,
        academicPeriodId:
            int.tryParse(data['academicPeriodId']?.toString() ?? '') ?? 1,
        code: _stringValue(data, 'code') ?? _stringValue(data, 'classId') ?? '',
        location: _stringValue(data, 'location'),
        scheduleDescription:
            _stringValue(data, 'scheduleDescription') ??
            _stringValue(data, 'description'),
        status: _stringValue(data, 'status') ?? 'ACTIVE',
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'id': classId,
        'classId': classId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  router.post('/api/v1/academic/enroll', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }
    final studentUserId =
        int.tryParse(
          (data['studentUserId'] ?? data['userId'])?.toString() ?? '',
        ) ??
        identity.user.id;
    // Matrícula própria é permitida; matricular outra pessoa exige permissão.
    if (studentUserId != identity.user.id &&
        !identity.user.can('usuarios.visualizar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }

    try {
      final enrollmentId = academic.enrollStudent(
        classId: int.tryParse(data['classId']?.toString() ?? '') ?? 0,
        studentUserId: studentUserId,
      );
      return _jsonResponse(200, <String, dynamic>{
        'success': true,
        'message': 'Matrícula realizada com sucesso.',
        'id': enrollmentId,
        'enrollmentId': enrollmentId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  router.get('/api/v1/academic/enrollments', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
    }
    final requestedUserId = int.tryParse(
      request.url.queryParameters['studentUserId'] ?? '',
    );
    if (requestedUserId != null &&
        requestedUserId != identity.user.id &&
        !identity.user.can('usuarios.visualizar')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final classId = int.tryParse(request.url.queryParameters['classId'] ?? '');
    final enrollments = academic.listEnrollments(
      studentUserId: requestedUserId ?? identity.user.id,
      classId: classId,
      status: request.url.queryParameters['status'],
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'enrollments': enrollments.map((e) => e.toJson()).toList(),
    });
  });

  // Materials (expansão)

  router.get('/api/v1/materials/<id>/tts/chunks', (
    Request request,
    String id,
  ) async {
    final materialId = int.tryParse(id);
    if (materialId == null) {
      // Sem sessão nem o id é validado: 401 antes de qualquer pista.
      return ttsAccessError(request) ??
          _jsonResponse(400, <String, dynamic>{
            'error': 'ID de material inválido.',
          });
    }
    final accessError = ttsAccessError(request, materialId: materialId);
    if (accessError != null) return accessError;

    // Material orfao de processamento (sem versao PROCESSADO_BOT)
    // nao tem texto para ler: erro claro em vez de 200 com zero
    // chunks, que a tela nao distinguia de "material vazio".
    final processedVersion = processedDocumentService
        .findProcessedVersionOrNull(materialId);
    if (processedVersion == null) {
      return _jsonResponse(409, <String, dynamic>{
        'success': false,
        'error': 'material_not_processed',
        'message':
            'Este material ainda não tem texto processado para leitura '
            'em voz alta. Solicite a acessibilidade do material ou '
            'aguarde o processamento terminar.',
        'materialId': materialId,
        'totalChunks': 0,
        'chunks': <Map<String, dynamic>>[],
        'voices': getAvailableVoices(),
      });
    }
    final enhanced = await processedDocumentService.loadProcessedHtmlEnhanced(
      processedVersion,
    );
    final chunks = createTtsChunksFromHtml(enhanced ?? '');
    if (chunks.isEmpty) {
      return _jsonResponse(409, <String, dynamic>{
        'success': false,
        'error': 'material_without_readable_text',
        'message':
            'O material foi processado, mas não foi encontrado texto '
            'legível para leitura em voz alta. Solicite o '
            'reprocessamento do material.',
        'materialId': materialId,
        'totalChunks': 0,
        'chunks': <Map<String, dynamic>>[],
        'voices': getAvailableVoices(),
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'materialId': materialId,
      'totalChunks': chunks.length,
      'chunks': chunks,
      'voices': getAvailableVoices(),
    });
  });

  /// Síntese de áudio (TTS) de um material.
  ///
  /// Sintetiza o `text` informado (ou o htmlContent do material, quando
  /// `text` não for fornecido) e retorna o áudio WAV.
  router.get('/api/v1/materials/<id>/tts/audio', (
    Request request,
    String id,
  ) async {
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return ttsAccessError(request) ??
          _jsonResponse(400, <String, dynamic>{
            'error': 'ID de material inválido.',
          });
    }
    final accessError = ttsAccessError(request, materialId: materialId);
    if (accessError != null) return accessError;

    final text = request.url.queryParameters['text'];
    final voice = request.url.queryParameters['voice'] ?? 'pt_BR-cadu-medium';
    final rate =
        double.tryParse(request.url.queryParameters['rate'] ?? '1.0') ?? 1.0;

    // Try to get processed HTML from the latest processed version if no text provided
    String rawText = text?.trim() ?? '';
    if (rawText.isEmpty) {
      final processedVersion = processedDocumentService
          .findProcessedVersionOrNull(materialId);
      if (processedVersion != null) {
        final enhanced = await processedDocumentService
            .loadProcessedHtmlEnhanced(processedVersion);
        rawText = (enhanced ?? '').trim();
      }
    }
    if (rawText.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Nenhum texto disponível para síntese.',
      });
    }

    try {
      final wav = await ttsService.synthesizeChunk(
        rawText,
        voice: voice,
        rate: rate,
      );
      return Response(
        200,
        body: wav as List<int>,
        headers: <String, String>{
          'content-type': 'audio/wav',
          'cache-control': 'no-cache',
        },
      );
    } on ArgumentError catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.message});
    } on StateError catch (e) {
      // Mensagens do serviço de TTS são pt-BR e seguras (sem caminho).
      return _jsonResponse(503, <String, dynamic>{'error': e.message});
    } catch (_) {
      return _jsonResponse(500, <String, dynamic>{
        'error': 'Não foi possível sintetizar o áudio agora.',
      });
    }
  });

  /// Retorna o HTML processado (acessível) de um material.
  ///
  /// Busca a versão `PROCESSADO_BOT` do material, carrega o HTML processado
  /// (cópia local primeiro, fetch remoto do Core como fallback) e o enriquece
  /// com o [MetaParser] para exibição acessível ao aluno.
  router.get('/api/v1/materials/<id>/processed', (
    Request request,
    String id,
  ) async {
    // Mesmo gate do TTS: o HTML processado é o conteúdo do material,
    // então exige sessão e o escopo do material (aluno só em material
    // publicado da turma dele). O 401 vem antes de validar id ou
    // existência, para anônimo não enumerar materiais.
    final authError = ttsAccessError(request);
    if (authError != null) return authError;
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'ID de material inválido.',
      });
    }
    final scopeError = ttsAccessError(request, materialId: materialId);
    if (scopeError != null) return scopeError;

    final material = materials.findById(materialId);
    if (material == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Material não encontrado.',
      });
    }

    final processedVersion = processedDocumentService
        .findProcessedVersionOrNull(materialId);
    if (processedVersion == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Nenhuma versão processada encontrada para este material.',
      });
    }

    final enhanced = await processedDocumentService.loadProcessedHtmlEnhanced(
      processedVersion,
    );
    if (enhanced == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Documento processado não disponível.',
      });
    }

    final meta = await processedDocumentService.loadProcessedMeta(
      processedVersion,
    );

    return _jsonResponse(200, <String, dynamic>{
      'materialId': materialId,
      'versionId': processedVersion.id,
      'versionNumber': processedVersion.versionNumber,
      'versionType': processedVersion.versionType,
      'html': enhanced,
      'meta': meta,
    });
  });

  /// Síntese de fala (TTS) de texto livre.
  ///
  /// Recebe `text` (e opcionalmente `voice` e `rate`) no body JSON ou nos
  /// parâmetros de query e retorna o áudio WAV. Suporta GET e POST.
  router.get('/api/v1/tts/synthesize', (Request request) async {
    return handleTtsSynthesize(request);
  });

  router.post('/api/v1/tts/synthesize', (Request request) async {
    return handleTtsSynthesize(request);
  });

  /// Dispara (ou re-dispara) o processamento no Core real a partir da
  /// versão ORIGINAL já salva. Sem body obrigatório.
  router.post('/api/v1/materials/<id>/process', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, {
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('materiais.enviar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para processar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {'error': 'ID de material inválido.'});
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: false,
    );
    if (!check.allowed) {
      final notFound = materials.findById(materialId) == null;
      return _jsonResponse(notFound ? 404 : 403, {
        'success': false,
        'error': notFound ? 'not_found' : 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    // Assíncrono (etapa 6): agenda e responde 202 sem esperar o
    // Core; o poller acompanha até concluir/falhar/cancelar.
    // Exceção pós-commit também é 202 reprocessável, nunca 500.
    final result = _scheduleDispatchSafe(
      botAcessService,
      materials,
      materialId: materialId,
      email: identity.user.email,
    );
    if (result['success'] == true || result['reprocessable'] == true) {
      return _jsonResponse(202, result);
    }
    return _jsonResponse(502, result);
  });

  /// Cancela o processamento ativo do material no Core e aqui.
  /// Mesmo gate do /process: permissão de envio + escopo.
  router.post('/api/v1/materials/<id>/process/cancel', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, {
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('materiais.enviar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para processar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {'error': 'ID de material inválido.'});
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: false,
    );
    if (!check.allowed) {
      final notFound = materials.findById(materialId) == null;
      return _jsonResponse(notFound ? 404 : 403, {
        'success': false,
        'error': notFound ? 'not_found' : 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    final result = await botAcessService.cancelActiveJobForMaterial(materialId);
    if (result['success'] == true) {
      return _jsonResponse(200, result);
    }
    return _jsonResponse(409, result);
  });

  // Accessibility requests

  // Alias em inglês das solicitações: mesma sessão/permissão da rota
  // /solicitacoes (o Bearer é o da sessão do usuário).
  router.post('/api/v1/accessibility-requests', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'error': 'Não autorizado.',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('solicitacoes.criar')) {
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

    // Form values arrive as strings; API clients may send an int.
    final materialId = _intValue(data, 'materialId');
    if (materialId == null) {
      return _jsonResponse(422, <String, dynamic>{
        'success': false,
        'message':
            'Informe o material da solicitação: escolha um material '
            'na lista ou digite o código dele.',
      });
    }
    // Mesmo escopo do detalhe: solicitar material fora do alcance
    // (ou inexistente) é 403 igual, sem confirmar existência.
    final scope = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      // Sem exigir publicação: solicitar acessibilidade é o
      // caminho para o material ainda não acessível da turma.
      requirePublished: false,
    );
    if (!scope.allowed) {
      return _jsonResponse(403, <String, dynamic>{
        'success': false,
        'error': 'forbidden',
        'message': 'Sem acesso a este material',
      });
    }
    try {
      // Pelo serviço (não direto no repositório): é ele que grava
      // auditoria, notifica gestors/revisores no banco e emite o
      // SSE filtrado por usuário. O alias direto pulava tudo isso.
      final created = reqNotifService.createRequest(
        materialId: materialId,
        requesterUserId: identity.user.id,
        priority: _stringValue(data, 'priority') ?? 'NORMAL',
        specificNotes: _stringValue(data, 'description'),
      );
      final requestId = created.id;
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'message': 'Solicitação de acessibilidade submetida.',
        'requestId': requestId.toString(),
      });
    } catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.toString()});
    }
  });

  router.get('/api/v1/accessibility-requests', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'error': 'Não autorizado.',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('solicitacoes.visualizar')) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final query = request.url.queryParameters;
    final requests = reqNotifService.listRequests(
      status: query['status'],
      priority: query['priority'],
      // Gerenciar vê tudo (filtro opcional); demais só as próprias.
      requesterId: scopedRequesterId(
        identity.user,
        int.tryParse(query['requesterId'] ?? ''),
      ),
      limit: int.tryParse(query['limit'] ?? '200') ?? 200,
      offset: int.tryParse(query['offset'] ?? '0') ?? 0,
    );
    final list = requests.map((r) => r.toJson()).toList();
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'accessibilityRequests': list,
      'requests': list,
    });
  });

  // Webhooks

  router.post('/api/v1/webhooks/bot-acess', (Request request) async {
    // Fail-closed: sem SDUI_WEBHOOK_TOKEN configurado o webhook não
    // aceita nada (antes, sem token, qualquer um gravava
    // processedContent arbitrário como material processado). O
    // poller do Core continua sincronizando os jobs enquanto o
    // token não é definido na operação.
    if (effectiveWebhookToken == null ||
        !_bearerTokenMatches(request, effectiveWebhookToken)) {
      return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }

    final externalJobId = _stringValue(data, 'externalJobId');
    final status = _stringValue(data, 'status');

    if (externalJobId == null ||
        externalJobId.isEmpty ||
        status == null ||
        status.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'externalJobId e status são obrigatórios',
      });
    }

    if (status != 'COMPLETED' && status != 'FAILED') {
      return _jsonResponse(400, <String, dynamic>{
        'error':
            'Status desconhecido ($status). Permitidos: COMPLETED, FAILED.',
      });
    }

    // Delegar ao serviço de integração bot-acess, que cria a versão
    // PROCESSADO_BOT, salva alt-texts e atualiza o job de processamento.
    final result = await botAcessService.handleJobCompleted(
      externalJobId: externalJobId,
      status: status,
      resultData: data,
    );

    if (!result['success']) {
      final error = result['error'] as String?;
      if (error == 'job_not_found') {
        return _jsonResponse(404, <String, dynamic>{
          'error': 'Job externo não localizado',
        });
      }
      return _jsonResponse(400, <String, dynamic>{
        'error': error ?? 'Falha ao processar job',
      });
    }

    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'externalJobId': externalJobId,
      'status': status,
      'jobId': result['jobId'],
      'materialId': result['materialId'],
      'versionId': result['versionId'],
      'versionType': result['versionType'],
      'message': result['message'],
    });
  });

  // ==================== ADMIN ROUTES ====================

  // Institutions
  router.get('/api/v1/admin/institutions', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('instituicoes.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final isActiveStr = request.url.queryParameters['isActive'];
    final isActive = isActiveStr == null ? null : isActiveStr == 'true';
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'institutions': admin
          .listInstitutions(isActive: isActive)
          .map((i) => i.toJson())
          .toList(),
    });
  });

  router.post('/api/v1/admin/institutions', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('instituicoes.gerenciar') != true) {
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
    final id = admin.createInstitution(
      code: _stringValue(data, 'code') ?? '',
      name: _stringValue(data, 'name') ?? '',
      isActive: data['isActive'] as bool? ?? true,
      status: _stringValue(data, 'status'),
      tradeName: _stringValue(data, 'tradeName'),
      cnpj: _stringValue(data, 'cnpj'),
    );
    return _jsonResponse(201, <String, dynamic>{
      'success': true,
      'id': id.toString(),
    });
  });

  // Campuses
  router.get('/api/v1/admin/campuses', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('campuses.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final institutionId = int.tryParse(
      request.url.queryParameters['institutionId'] ?? '',
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'campuses': admin
          .listCampuses(institutionId: institutionId)
          .map((c) => c.toJson())
          .toList(),
    });
  });

  router.post('/api/v1/admin/campuses', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('campuses.gerenciar') != true) {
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
    final institutionId =
        resolveNamedId('institutions', data['institutionName']) ??
        _intValue(data, 'institutionId');
    if (institutionId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Instituição não encontrada. Confira o nome ou código.',
      });
    }
    final id = admin.createCampus(
      institutionId: institutionId,
      code: _stringValue(data, 'code') ?? '',
      name: _stringValue(data, 'name') ?? '',
      city: _stringValue(data, 'city') ?? '',
      state: _stringValue(data, 'state') ?? '',
      isActive: data['isActive'] as bool? ?? true,
      status: _stringValue(data, 'status'),
    );
    return _jsonResponse(201, <String, dynamic>{
      'success': true,
      'id': id.toString(),
    });
  });

  // Departments
  router.get('/api/v1/admin/departments', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('departamentos.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final campusId = int.tryParse(
      request.url.queryParameters['campusId'] ?? '',
    );
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'departments': admin
          .listDepartments(campusId: campusId)
          .map((d) => d.toJson())
          .toList(),
    });
  });

  router.post('/api/v1/admin/departments', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('departamentos.gerenciar') != true) {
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
    final campusId =
        resolveNamedId('campuses', data['campusName']) ??
        _intValue(data, 'campusId');
    if (campusId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Campus não encontrado. Confira o nome ou código.',
      });
    }
    final id = admin.createDepartment(
      campusId: campusId,
      code: _stringValue(data, 'code') ?? '',
      name: _stringValue(data, 'name') ?? '',
      isActive: data['isActive'] as bool? ?? true,
      status: _stringValue(data, 'status'),
    );
    return _jsonResponse(201, <String, dynamic>{
      'success': true,
      'id': id.toString(),
    });
  });

  // Academic Periods
  router.get('/api/v1/admin/academic-periods', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('cursos.gerenciar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final institutionId = int.tryParse(
      request.url.queryParameters['institutionId'] ?? '',
    );
    return _jsonResponse(200, <String, dynamic>{
      'academicPeriods': academic
          .listPeriods(institutionId: institutionId)
          .map((p) => p.toJson())
          .toList(),
    });
  });

  router.post('/api/v1/admin/academic-periods', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('cursos.gerenciar') != true) {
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
    final institutionId =
        resolveNamedId('institutions', data['institutionName']) ??
        _intValue(data, 'institutionId');
    if (institutionId == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Instituição não encontrada. Confira o nome ou código.',
      });
    }
    final startDate = parseBrDate(data['startDate']?.toString());
    final endDate = parseBrDate(data['endDate']?.toString());
    if (startDate == null || endDate == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Informe as datas no formato dia/mês/ano.',
      });
    }
    if (endDate.isBefore(startDate)) {
      return _jsonResponse(400, <String, dynamic>{
        'error':
            'A data de término é anterior à data de início. '
            'Corrija a data de término.',
      });
    }
    final id = academic.createPeriod(
      institutionId: institutionId,
      code: _stringValue(data, 'code') ?? '',
      startDate: startDate,
      endDate: endDate,
      isActive: data['isActive'] as bool? ?? false,
    );
    return _jsonResponse(201, <String, dynamic>{
      'success': true,
      'id': id.toString(),
    });
  });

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

  // Notifications stream

  router.get('/api/v1/notifications/stream', (Request request) {
    // SSE exige identidade autenticada (sessão/bearer); sem ela, não
    // abrir o stream.
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{'error': 'Não autorizado.'});
    }
    final userId = identity.user.id;

    final controller = StreamController<List<int>>();
    late final StreamSubscription<NotificationSseEvent> sub;
    late final Timer heartbeat;

    controller.add(
      utf8.encode(
        NotificationSseEvent(
          type: 'CONNECTED',
          recipientUserIds: {userId},
          message: 'Canal de notificações conectado',
        ).encode(),
      ),
    );

    // Filtro por usuário no servidor: evento de outra pessoa nem
    // entra neste stream (título/mensagem/dados não vazam para
    // quem só está autenticado). Codificação única via encode().
    sub = notificationsStream.stream
        .where((event) => event.recipientUserIds.contains(userId))
        .listen(
          (event) {
            if (!controller.isClosed) {
              controller.add(utf8.encode(event.encode()));
            }
          },
          onDone: () {
            heartbeat.cancel();
            if (!controller.isClosed) controller.close();
          },
        );

    heartbeat = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (controller.isClosed) {
        timer.cancel();
        return;
      }
      controller.add(utf8.encode(': keep-alive\n\n'));
    });

    controller.onCancel = () {
      heartbeat.cancel();
      sub.cancel();
    };

    return Response.ok(
      controller.stream,
      headers: const <String, String>{
        'content-type': 'text/event-stream; charset=utf-8',
        'cache-control': 'no-cache',
        'connection': 'keep-alive',
        // Proxy reverso não pode segurar o stream em buffer.
        'x-accel-buffering': 'no',
      },
    );
  });

  // ==================== PHASE 2: MATERIALS ROUTES ====================

  // Helper for unauthorized response
  Map<String, dynamic> unauthorizedResponse() => {
    'success': false,
    'error': 'unauthorized',
    'message': 'Autenticação necessária.',
  };

  // GET /api/v1/materials/upload-subjects - disciplinas p/ upload
  router.get('/api/v1/materials/upload-subjects', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) return _jsonResponse(401, unauthorizedResponse());
    if (!identity.user.can('materiais.enviar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para enviar materiais',
      });
    }
    final bypass =
        identity.user.isAdmin ||
        identity.user.roles.contains('GESTOR_ACESSIBILIDADE');
    final rows = bypass
        ? db.db.select(
            "SELECT id, code, name FROM subjects WHERE status = 'ACTIVE' ORDER BY name",
          )
        : db.db.select(
            'SELECT DISTINCT s.id, s.code, s.name FROM subjects s '
            'JOIN classes c ON c.subject_id = s.id '
            'JOIN class_teachers ct ON ct.class_id = c.id '
            "WHERE ct.teacher_user_id = ? AND s.status = 'ACTIVE' ORDER BY s.name",
            [identity.user.id],
          );
    return _jsonResponse(200, {
      'success': true,
      'subjects': [
        for (final r in rows)
          {'id': r['id'], 'code': r['code'], 'name': r['name']},
      ],
    });
  });

  // POST /api/v1/materials - Upload material (multipart/form-data)
  router.post('/api/v1/materials', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.enviar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para enviar materiais',
      });
    }
    try {
      final result = await materialUpload.handleUpload(request, identity);
      // Pós-commit: nem auditoria nem agendamento podem virar 500
      // (cliente reenviaria e duplicaria o material já salvo).
      try {
        audit.add(
          userId: identity.user.id,
          action: 'MATERIAL_UPLOADED',
          resource: 'material',
          resourceId: result.material.id.toString(),
          details: {
            'title': result.material.title,
            'category': result.material.category,
            'version': result.version.versionNumber,
            'sha256': result.version.sha256Hash,
          },
        );
      } catch (e) {
        stderr.writeln('[upload] auditoria falhou pós-commit: $e');
      }
      // Dispatch assíncrono ao Core (etapa 6): o job nasce PENDING
      // no banco e a submissão roda em segundo plano; a resposta
      // 202 não espera o Core, então timeout de proxy não vira
      // 502 com o job andando. Falha do Core não desfaz o upload;
      // material vai a FALHA_PROCESSAMENTO e pode reprocessar.
      // Exceção ao agendar idem: 202 reprocessável (ver helper).
      final processing = _scheduleDispatchSafe(
        botAcessService,
        materials,
        materialId: result.material.id,
        email: identity.user.email,
      );
      final materialNow = materials.findById(result.material.id);
      return _jsonResponse(202, {
        'success': true,
        'material': (materialNow ?? result.material).toJson(),
        'version': result.version.toJson(),
        'processing': processing,
      });
    } on BodyTooLargeException {
      // Contagem em streaming estourou: o middleware traduz em 413.
      rethrow;
    } on UploadError catch (e) {
      return _jsonResponse(e.statusCode, {
        'success': false,
        'error': 'upload_error',
        'message': e.message,
      });
    } catch (e) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message': 'Erro ao processar upload: $e',
      });
    }
  });

  // GET /api/v1/materials - List materials with filters
  router.get('/api/v1/materials', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    final status = request.url.queryParameters['status'];
    final subjectId = int.tryParse(
      request.url.queryParameters['subjectId'] ?? '',
    );
    final classId = int.tryParse(request.url.queryParameters['classId'] ?? '');
    final teacherId = int.tryParse(
      request.url.queryParameters['teacherId'] ?? '',
    );
    // LIMIT negativo no SQLite é "sem limite": clamp 1..200.
    final limit =
        (int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200)
            .clamp(1, 200);
    final offset =
        (int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0).clamp(
          0,
          1 << 31,
        );
    final items = materials.listScoped(
      user: identity.user,
      status: status,
      subjectId: subjectId,
      classId: classId,
      teacherUserId: teacherId,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      // Aliases status/subject: cliente nativo e telas RFW leem esses nomes.
      'materials': items
          .map(
            (m) => <String, Object?>{
              ...m.toJson(),
              'status': m.currentStatus,
              'subject': m.subjectName,
            },
          )
          .toList(),
    });
  });

  // GET /api/v1/materials/<id> - Get material detail with scope check
  router.get('/api/v1/materials/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: identity.user.roles.contains('ALUNO'),
    );
    if (!check.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    final material = check.material!;
    return _jsonResponse(200, {
      'success': true,
      'material': <String, Object?>{
        ...material.toJson(includeContent: true),
        'status': material.currentStatus,
        'subject': material.subjectName,
        'htmlContent': '',
      },
      // Campos planos para as telas RFW (material_detail lê title direto).
      'materialId': material.id,
      'title': material.title,
      'description': material.description ?? '',
      'status': material.currentStatus,
      'subject': material.subjectName,
      'htmlContent': '',
    });
  });

  // GET /api/v1/materials/<id>/versions - List material versions
  router.get('/api/v1/materials/<id>/versions', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    // Mesmo gate do detalhe: aluno só vê versões de material
    // publicado (e com publish_at já vencido); professor/revisor
    // seguem vendo antes da publicação.
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: identity.user.roles.contains('ALUNO'),
    );
    if (!check.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    final versions = materials.versions(materialId);
    return _jsonResponse(200, {
      'success': true,
      'materialId': materialId,
      'versions': versions.map((v) => v.toJson()).toList(),
    });
  });

  // GET /api/v1/materials/<id>/diff?v1=<n>&v2=<n> - Diff real
  // entre duas versões (n = version_number) do mesmo material:
  // metadados sempre, linhas quando há texto acessível dos dois
  // lados. Mesmo gate de escopo do detalhe/versions.
  router.get('/api/v1/materials/<id>/diff', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final v1 = int.tryParse(request.url.queryParameters['v1'] ?? '');
    final v2 = int.tryParse(request.url.queryParameters['v2'] ?? '');
    if (v1 == null || v2 == null || v1 < 1 || v2 < 1) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message':
            'Informe v1 e v2 com o número das versões a comparar.',
      });
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: identity.user.roles.contains('ALUNO'),
    );
    if (!check.allowed) {
      final notFound = materials.findById(materialId) == null;
      return _jsonResponse(notFound ? 404 : 403, {
        'success': false,
        'error': notFound ? 'not_found' : 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    final versions = materials.versions(materialId);
    MaterialVersion? byNumber(int number) {
      for (final version in versions) {
        if (version.versionNumber == number) return version;
      }
      return null;
    }

    final from = byNumber(v1);
    final to = byNumber(v2);
    if (from == null || to == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'version_not_found',
        'message':
            'Versão ${from == null ? v1 : v2} não existe neste material.',
        'availableVersions':
            versions.map((v) => v.versionNumber).toList(),
      });
    }
    Future<String?> versionText(MaterialVersion version) async {
      final name = version.originalFilename.toLowerCase();
      final textual = version.versionType != 'ORIGINAL' ||
          version.mimeType.startsWith('text/') ||
          name.endsWith('.txt') ||
          name.endsWith('.html') ||
          name.endsWith('.htm') ||
          name.endsWith('.md');
      if (!textual) return null;
      return processedDocumentService.loadProcessedHtml(version);
    }

    final result = const MaterialDiffService().diff(
      from: from,
      to: to,
      fromText: await versionText(from),
      toText: await versionText(to),
    );
    return _jsonResponse(200, {
      'success': true,
      'materialId': materialId,
      'v1': v1,
      'v2': v2,
      'versions': {'v1': from.toJson(), 'v2': to.toJson()},
      ...result,
    });
  });

  // POST /api/v1/materials/<id>/alt-texts/<versionId> - Update alt-text
  router.post('/api/v1/materials/<id>/alt-texts/<versionId>', (
    Request request,
    String id,
    String versionId,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.alt_texts')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar alt-texts',
      });
    }
    final materialId = int.tryParse(id);
    final vid = int.tryParse(versionId);
    if (materialId == null || vid == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_body',
        'message': 'Corpo inválido',
      });
    }
    final altTextId = int.tryParse(data['altTextId']?.toString() ?? '');
    final humanAlt = data['humanReviewedAlt'] as String?;
    final status = data['status'] as String?;
    if (altTextId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'altTextId é obrigatório',
      });
    }
    materials.updateAltText(
      altTextId: altTextId,
      humanReviewedAlt: humanAlt,
      status: status,
      reviewedByUserId: identity.user.id,
    );
    return _jsonResponse(200, {
      'success': true,
      'message': 'Alt-text atualizado',
    });
  });

  // POST /api/v1/materials/<id>/feedback - Add feedback
  router.post('/api/v1/materials/<id>/feedback', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.roles.contains('ALUNO')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Apenas alunos podem enviar feedback',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: true,
    );
    if (!check.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_body',
        'message': 'Corpo inválido',
      });
    }
    final issueType = data['issueType'] as String?;
    final description = data['description'] as String?;
    if (issueType == null || description == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'issueType e description são obrigatórios',
      });
    }
    final feedbackId = materials.addFeedback(
      materialId: materialId,
      studentUserId: identity.user.id,
      issueType: issueType,
      description: description,
    );
    audit.add(
      userId: identity.user.id,
      action: 'FEEDBACK_CREATED',
      resource: 'material_feedback',
      resourceId: feedbackId.toString(),
      details: {'materialId': materialId, 'issueType': issueType},
    );
    return _jsonResponse(201, {'success': true, 'feedbackId': feedbackId});
  });

  // POST /api/v1/materials/feedbacks/<feedbackId>/status - Update feedback status
  router.post('/api/v1/materials/feedbacks/<feedbackId>/status', (
    Request request,
    String feedbackId,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.feedbacks')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar feedbacks',
      });
    }
    final fid = int.tryParse(feedbackId);
    if (fid == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_body',
        'message': 'Corpo inválido',
      });
    }
    final status = data['status'] as String?;
    if (status == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'status é obrigatório',
      });
    }
    materials.updateFeedbackStatus(fid, status);
    return _jsonResponse(200, {
      'success': true,
      'message': 'Status do feedback atualizado',
    });
  });

  // POST /api/v1/materials/bulk - Bulk actions on materials
  router.post('/api/v1/materials/bulk', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.bulk')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para ações em lote',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_body',
        'message': 'Corpo inválido',
      });
    }
    final materialIds =
        (data['materialIds'] as List?)
            ?.map((e) => int.tryParse(e.toString()) ?? 0)
            .where((e) => e > 0)
            .toList() ??
        [];
    final action = data['action'] as String?;
    if (materialIds.isEmpty || action == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'materialIds e action são obrigatórios',
      });
    }
    final affected = materials.bulkAction(
      materialIds: materialIds,
      action: action,
      actorId: identity.user.id,
    );
    audit.add(
      userId: identity.user.id,
      action: 'MATERIAL_BULK_${action.toUpperCase()}',
      resource: 'material',
      details: {
        'materialIds': materialIds,
        'action': action,
        'affected': affected,
      },
    );
    return _jsonResponse(200, {'success': true, 'affected': affected});
  });

  // GET /api/v1/materials/<id>/download - Multi-format download
  router.get('/api/v1/materials/<id>/download', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('materiais.baixar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para baixar materiais',
      });
    }
    final materialId = int.tryParse(id);
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final formatStr =
        request.url.queryParameters['format']?.toLowerCase() ?? 'html';
    final format = parseDownloadFormat(formatStr);
    if (format == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_format',
        'message':
            'Formato inválido. Use: html, txt, docx, pdf, pdf_ua, mp3, zip',
      });
    }
    final check = materialDownload.checkDownloadScope(
      materialId: materialId,
      userId: identity.user.id,
      format: format,
    );
    if (!check.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': check.reason ?? 'Sem acesso a este material',
      });
    }
    try {
      final (bytes, filename) = await materialDownload.generateDownload(
        materialId,
        format,
      );
      // ASCII fallback + RFC 5987 UTF-8 name (titles have accents);
      // a raw non-ASCII header value can break the download.
      final asciiName = filename.replaceAll(RegExp(r'[^\x20-\x7E]'), '_');
      return Response.ok(
        bytes,
        headers: {
          'content-type': format.contentType,
          'content-disposition':
              'attachment; filename="$asciiName"; '
              "filename*=UTF-8''${Uri.encodeComponent(filename)}",
        },
      );
    } on DownloadUnavailableException catch (e) {
      return _jsonResponse(503, {
        'success': false,
        'error': 'format_unavailable',
        'message': e.message,
      });
    } on StateError catch (e) {
      // StateError messages from the download service are pt-BR and
      // user-safe (no internal paths).
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_available',
        'message': e.message,
      });
    } catch (_) {
      // Never echo the exception: it can carry internal paths.
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message':
            'Não foi possível gerar o download agora. '
            'Tente novamente em instantes.',
      });
    }
  });

  // ==================== PHASE 2: REVIEWS ROUTES ====================

  // POST /api/v1/reviews/iniciar - Start a review
  router.post('/api/v1/reviews/iniciar', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para iniciar revisão',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_body',
        'message': 'Corpo inválido',
      });
    }
    final materialVersionId = _intValue(data, 'materialVersionId');
    final notes = _stringValue(data, 'notes');
    if (materialVersionId == null || materialVersionId <= 0) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe o material da fila para iniciar a revisão.',
      });
    }
    try {
      // Versão inexistente é ArgumentError no repositório -> 400,
      // nunca o 500 da FK. Iniciar põe o material EM_REVISAO.
      final review = reviewService.startReview(
        materialVersionId: materialVersionId,
        reviewerUserId: identity.user.id,
        notes: notes,
      );
      return _jsonResponse(201, {
        'success': true,
        'message':
            'Revisão iniciada de ${review.materialTitle ?? 'material'}. '
            'O material está em revisão.',
        'review': review.toJson(),
      });
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } on StateError catch (e) {
      return _jsonResponse(409, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    } catch (_) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message':
            'Não foi possível iniciar a revisão agora. '
            'Tente novamente em instantes.',
      });
    }
  });

  // GET /api/v1/reviews/fila - Materiais PROCESSADO aguardando revisão
  router.get('/api/v1/reviews/fila', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para ver a fila de revisão',
      });
    }
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    return _jsonResponse(200, {
      'success': true,
      'queue': reviewService
          .listQueue(limit: limit.clamp(1, 200))
          .map((q) => q.toJson())
          .toList(),
    });
  });

  // POST /api/v1/reviews/<id>/concluir - Conclude a review
  router.post('/api/v1/reviews/<id>/concluir', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para concluir revisão',
      });
    }
    final reviewId = int.tryParse(id);
    if (reviewId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_body',
        'message': 'Corpo inválido',
      });
    }
    final statusStr = _stringValue(data, 'status');
    // A tela chama o campo de justificativa; API aceita notes.
    final notes =
        _stringValue(data, 'notes') ?? _stringValue(data, 'reviewNotes');
    final status = statusStr == null
        ? null
        : ReviewStatus.fromString(statusStr);
    if (status == null || status == ReviewStatus.emAndamento) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_status',
        'message':
            'Conclusão inválida. Aprove, reprove, solicite correção '
            'ou encerre a revisão superada.',
      });
    }
    // Encerrar como superada não decide o conteúdo e dispensa
    // justificativa; as decisões continuam exigindo.
    if (status != ReviewStatus.superada &&
        (notes == null || notes.trim().isEmpty)) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message':
            'Informe a justificativa para aprovar, reprovar ou '
            'solicitar correção.',
      });
    }
    // Decidir (aprovar/reprovar) exige revisoes.aprovar além de
    // avaliar; solicitar correção continua só com avaliar.
    final decides =
        status == ReviewStatus.aprovado || status == ReviewStatus.reprovado;
    if (decides && !identity.user.can('revisoes.aprovar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para aprovar ou reprovar materiais',
      });
    }
    try {
      final review = reviewService.concludeReview(
        reviewId: reviewId,
        status: status,
        notes: (notes ?? '').trim(),
        actorId: identity.user.id,
      );
      // Mensagem pelo status EFETIVO: concluir versão superada
      // (mesmo pedindo aprovar/reprovar/correção) encerra como
      // superada, sem publicar nem reprovar, e a versão nova
      // volta à fila como processada.
      final message = review.status == ReviewStatus.superada
          ? 'Revisão encerrada como superada: '
                '${review.materialTitle ?? 'material'} foi '
                'reprocessado durante a revisão, não foi publicado '
                'nem reprovado e a versão nova aguarda revisão na '
                'fila.'
          : 'Revisão concluída: '
                '${review.materialTitle ?? 'material'} '
                '${switch (review.status) {
                  ReviewStatus.aprovado => 'aprovado e publicado',
                  ReviewStatus.reprovado => 'reprovado',
                  ReviewStatus.correcaoSolicitada => 'com correção solicitada',
                  _ => 'em revisão',
                }}.';
      return _jsonResponse(200, {
        'success': true,
        'message': message,
        'review': review.toJson(),
      });
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } on StateError catch (e) {
      return _jsonResponse(409, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    } catch (_) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message':
            'Não foi possível concluir a revisão agora. '
            'Tente novamente em instantes.',
      });
    }
  });

  // GET /api/v1/reviews - List reviews (queue/history)
  router.get('/api/v1/reviews', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar revisões',
      });
    }
    final status = request.url.queryParameters['status'];
    final reviewerId = int.tryParse(
      request.url.queryParameters['reviewerId'] ?? '',
    );
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final reviewsList = reviewService.listReviews(
      status: status,
      reviewerId: reviewerId,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'reviews': reviewsList.map((r) => r.toJson()).toList(),
    });
  });

  // GET /api/v1/reviews/<id>/comentarios - List review comments
  router.get('/api/v1/reviews/<id>/comentarios', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar comentários',
      });
    }
    final reviewId = int.tryParse(id);
    if (reviewId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final comments = reviewService.listComments(reviewId);
    return _jsonResponse(200, {
      'success': true,
      'comments': comments.map((c) => c.toJson()).toList(),
    });
  });

  // POST /api/v1/reviews/<id>/comentarios - Add comment to review
  router.post('/api/v1/reviews/<id>/comentarios', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('revisoes.avaliar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para comentar revisão',
      });
    }
    final reviewId = int.tryParse(id);
    if (reviewId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_body',
        'message': 'Corpo inválido',
      });
    }
    final pageOrSection = data['pageOrSection'] as String?;
    final comment = data['comment'] as String?;
    final severity = data['severity'] as String? ?? 'OBSERVACAO';
    if (comment == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'comment é obrigatório',
      });
    }
    reviewService.addComment(
      reviewId: reviewId,
      userId: identity.user.id,
      pageOrSection: pageOrSection,
      comment: comment,
      severity: severity,
    );
    return _jsonResponse(201, {
      'success': true,
      'message': 'Comentário adicionado',
    });
  });

  // ==================== PHASE 2: ACCESSIBILITY REQUESTS ROUTES ====================

  // POST /api/v1/solicitacoes - Create accessibility request
  router.post('/api/v1/solicitacoes', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('solicitacoes.criar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para criar solicitações',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_body',
        'message': 'Corpo inválido',
      });
    }
    final materialId = int.tryParse(data['materialId']?.toString() ?? '');
    final priority = data['priority'] as String? ?? 'NORMAL';
    final specificNotes = data['specificNotes'] as String?;
    if (materialId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'materialId é obrigatório',
      });
    }
    final scope = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      // Sem exigir publicação: solicitar acessibilidade é o
      // caminho para o material ainda não acessível da turma.
      requirePublished: false,
    );
    if (!scope.allowed) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem acesso a este material',
      });
    }
    try {
      final requestObj = reqNotifService.createRequest(
        materialId: materialId,
        requesterUserId: identity.user.id,
        priority: priority,
        specificNotes: specificNotes,
      );
      return _jsonResponse(201, {
        'success': true,
        'request': requestObj.toJson(),
      });
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } catch (e) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message': 'Erro ao criar solicitação: $e',
      });
    }
  });

  // GET /api/v1/solicitacoes - List accessibility requests
  router.get('/api/v1/solicitacoes', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('solicitacoes.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar solicitações',
      });
    }
    final status = request.url.queryParameters['status'];
    final priority = request.url.queryParameters['priority'];
    final requesterId = int.tryParse(
      request.url.queryParameters['requesterId'] ?? '',
    );
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final requests = reqNotifService.listRequests(
      status: status,
      priority: priority,
      // Gerenciar vê tudo (filtro opcional); demais só as próprias,
      // mesmo pedindo outro requesterId.
      requesterId: scopedRequesterId(identity.user, requesterId),
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'requests': requests.map((r) => r.toJson()).toList(),
    });
  });

  // POST /api/v1/solicitacoes/<id>/status - Update request status
  // POST /api/v1/solicitacoes/status?id=<id>&status=<status> - idem,
  // endpoint pré-composto pelos botões da fila na tela SDUI (o
  // cliente valida id/status e manda os mesmos valores no corpo).
  Future<Response> updateRequestStatusHandler(
    Request request, {
    String? pathId,
  }) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('solicitacoes.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar solicitações',
      });
    }
    final data = await _readJsonObject(request) ?? <String, dynamic>{};
    final reqId =
        int.tryParse(pathId ?? '') ??
        _intValue(data, 'id') ??
        int.tryParse(request.url.queryParameters['id'] ?? '');
    if (reqId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    final status =
        (data['status'] as String? ??
                request.url.queryParameters['status'] ??
                '')
            .trim()
            .toUpperCase();
    if (status.isEmpty) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'status é obrigatório',
      });
    }
    if (!requestStatuses.contains(status)) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Status inválido. Use: ${requestStatuses.join(', ')}',
      });
    }
    try {
      reqNotifService.updateRequestStatus(
        id: reqId,
        status: status,
        notes: data['notes'] as String?,
        actorId: identity.user.id,
      );
    } on ArgumentError {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Solicitação não encontrada',
      });
    }
    return _jsonResponse(200, {
      'success': true,
      'message': 'Status da solicitação atualizado',
    });
  }

  router.post(
    '/api/v1/solicitacoes/<id>/status',
    (Request request, String id) =>
        updateRequestStatusHandler(request, pathId: id),
  );
  router.post(
    '/api/v1/solicitacoes/status',
    (Request request) => updateRequestStatusHandler(request),
  );

  // ==================== PHASE 2: NOTIFICATIONS ROUTES ====================

  // GET /api/v1/notificacoes - List user notifications
  router.get('/api/v1/notificacoes', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final unreadOnly = request.url.queryParameters['unread'] == 'true';
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '50') ?? 50;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final notifications = reqNotifService.listNotifications(
      userId: identity.user.id,
      unreadOnly: unreadOnly,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'notifications': notifications.map((n) => n.toJson()).toList(),
    });
  });

  // GET /api/v1/notificacoes/nao-lidas - Count unread notifications
  router.get('/api/v1/notificacoes/nao-lidas', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final count = reqNotifService.countUnread(identity.user.id);
    return _jsonResponse(200, {'success': true, 'unreadCount': count});
  });

  // POST /api/v1/notificacoes/<id>/ler - Mark notification as read
  router.post('/api/v1/notificacoes/<id>/ler', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final notificationId = int.tryParse(id);
    if (notificationId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_id',
        'message': 'ID inválido',
      });
    }
    if (!reqNotifService.markAsRead(notificationId, userId: identity.user.id)) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Notificação não encontrada',
      });
    }
    return _jsonResponse(200, {
      'success': true,
      'message': 'Marcada como lida',
    });
  });

  // POST /api/v1/notificacoes/ler-todas - Mark all as read
  router.post('/api/v1/notificacoes/ler-todas', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    reqNotifService.markAllAsRead(identity.user.id);
    return _jsonResponse(200, {
      'success': true,
      'message': 'Todas marcadas como lidas',
    });
  });

  // ==================== PHASE 3: ACADEMIC ROUTES ====================

  // Institutions
  router.get('/api/v1/academic/institutions', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.visualizar') ||
        identity.user.can('instituicoes.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar instituições',
      });
    }
    final institutions = academic.listInstitutions();
    return _jsonResponse(200, {'success': true, 'institutions': institutions});
  });

  router.post('/api/v1/academic/institutions', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('instituicoes.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar instituições',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    // Etapa 11: esta rota criava um CURSO (cópia da rota de cursos,
    // com cast direto que virava 500 em corpo inválido). Instituição
    // é code/name (+ tradeName/cnpj/status opcionais), como no admin.
    final code = (_stringValue(data, 'code') ?? '').trim();
    final name = (_stringValue(data, 'name') ?? '').trim();
    if (code.isEmpty || name.isEmpty) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe o código e o nome da instituição.',
        'field': code.isEmpty ? 'code' : 'name',
      });
    }
    final status = _stringValue(data, 'status')?.trim().toUpperCase();
    if (status != null &&
        status.isNotEmpty &&
        status != 'ACTIVE' &&
        status != 'INACTIVE' &&
        status != 'ATIVO' &&
        status != 'INATIVO') {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Status inválido. Use ACTIVE ou INACTIVE.',
        'field': 'status',
      });
    }
    final duplicate = db.db.select(
      'SELECT id FROM institutions WHERE code = ?',
      [code],
    );
    if (duplicate.isNotEmpty) {
      return _jsonResponse(409, {
        'success': false,
        'error': 'code_already_exists',
        'message': 'Já existe uma instituição com esse código.',
        'field': 'code',
      });
    }
    try {
      final id = admin.createInstitution(
        code: code,
        name: name,
        isActive: data['isActive'] is bool ? data['isActive'] as bool : true,
        status: (status == null || status.isEmpty) ? null : status,
        tradeName: _stringValue(data, 'tradeName'),
        cnpj: _stringValue(data, 'cnpj'),
      );
      return _jsonResponse(201, {'success': true, 'id': id});
    } catch (_) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message':
            'Não foi possível criar a instituição. Confira os dados.',
      });
    }
  });

  // Departments
  router.get('/api/v1/academic/departments', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('disciplinas.visualizar') ||
        identity.user.can('departamentos.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar departamentos',
      });
    }
    final campusId = int.tryParse(
      request.url.queryParameters['campusId'] ?? '',
    );
    final departments = academic.listDepartments(campusId: campusId);
    return _jsonResponse(200, {'success': true, 'departments': departments});
  });

  // Courses

  router.get('/api/v1/academic/courses/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.visualizar') ||
        identity.user.can('materiais.visualizar') ||
        identity.user.can('usuarios.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar cursos',
      });
    }
    final courseId = int.tryParse(id);
    if (courseId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final course = academic.findCourseById(courseId);
    if (course == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Curso não encontrado',
      });
    }
    return _jsonResponse(200, {'success': true, 'course': course.toJson()});
  });

  router.put('/api/v1/academic/courses/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar cursos',
      });
    }
    final courseId = int.tryParse(id);
    if (courseId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.updateCourse(
      courseId,
      code: data['code'] as String?,
      name: data['name'] as String?,
      modality: data['modality'] as String?,
      durationSemesters: int.tryParse(
        data['durationSemesters']?.toString() ?? '',
      ),
      status: data['status'] as String?,
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/academic/courses/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar cursos',
      });
    }
    final courseId = int.tryParse(id);
    if (courseId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    academic.deleteCourse(courseId);
    return _jsonResponse(200, {'success': true});
  });

  // Subjects

  // Curriculum Matrix
  router.get('/api/v1/academic/course-subjects', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.visualizar') ||
        identity.user.can('disciplinas.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar a matriz curricular',
      });
    }
    final courseId = int.tryParse(
      request.url.queryParameters['courseId'] ?? '',
    );
    final subjectId = int.tryParse(
      request.url.queryParameters['subjectId'] ?? '',
    );
    final items = academic.listCourseSubjects(
      courseId: courseId,
      subjectId: subjectId,
    );
    return _jsonResponse(200, {
      'success': true,
      'items': items.map((i) => i.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/course-subjects', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar matriz curricular',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final id = academic.addCourseSubject(
      courseId: int.tryParse(data['courseId']?.toString() ?? '') ?? 0,
      subjectId: int.tryParse(data['subjectId']?.toString() ?? '') ?? 0,
      recommendedSemester:
          int.tryParse(data['recommendedSemester']?.toString() ?? '1') ?? 1,
      isMandatory: data['isMandatory'] as bool? ?? true,
    );
    return _jsonResponse(201, {'success': true, 'id': id});
  });

  // Academic Periods
  router.get('/api/v1/academic/periods', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar períodos',
      });
    }
    final institutionId = int.tryParse(
      request.url.queryParameters['institutionId'] ?? '',
    );
    final isActiveStr = request.url.queryParameters['isActive'];
    final isActive = isActiveStr == null ? null : isActiveStr == 'true';
    final periods = academic.listPeriods(
      institutionId: institutionId,
      isActive: isActive,
    );
    return _jsonResponse(200, {
      'success': true,
      'periods': periods.map((p) => p.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/periods', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar períodos',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final id = academic.createPeriod(
      institutionId: int.tryParse(data['institutionId']?.toString() ?? '') ?? 0,
      code: data['code'] as String,
      startDate:
          DateTime.tryParse(data['startDate'] as String? ?? '') ??
          DateTime.now(),
      endDate:
          DateTime.tryParse(data['endDate'] as String? ?? '') ??
          DateTime.now().add(const Duration(days: 180)),
      isActive: data['isActive'] as bool? ?? false,
    );
    return _jsonResponse(201, {'success': true, 'id': id});
  });

  // Classes

  router.get('/api/v1/academic/classes/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    // O detalhe lista alunos e docentes com e-mail: só quem pode
    // ver usuários, ou docente/monitor da própria turma.
    final linkedToClass = db.db.select(
      'SELECT 1 FROM class_teachers WHERE class_id = ? AND teacher_user_id = ? '
      'UNION SELECT 1 FROM class_monitors WHERE class_id = ? '
      "AND monitor_user_id = ? AND status = 'ACTIVE'",
      [classId, identity.user.id, classId, identity.user.id],
    ).isNotEmpty;
    if (!identity.user.can('usuarios.visualizar') && !linkedToClass) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para ver os participantes desta turma',
      });
    }
    final detail = academic.getClassDetail(classId);
    if (detail == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Turma não encontrada',
      });
    }
    return _jsonResponse(200, {'success': true, 'class': detail.toJson()});
  });

  router.put('/api/v1/academic/classes/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.updateClass(
      classId,
      code: data['code'] as String?,
      location: data['location'] as String?,
      scheduleDescription: data['scheduleDescription'] as String?,
      status: data['status'] as String?,
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/academic/classes/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    academic.deleteClass(classId);
    return _jsonResponse(200, {'success': true});
  });

  // Class Teachers
  router.post('/api/v1/academic/classes/<id>/teachers', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.assignTeacherToClass(
      classId: classId,
      teacherUserId: int.tryParse(data['teacherUserId']?.toString() ?? '') ?? 0,
      roleInClass: data['roleInClass'] as String? ?? 'TITULAR',
    );
    return _jsonResponse(201, {'success': true});
  });

  router.delete('/api/v1/academic/classes/<id>/teachers/<teacherId>', (
    Request request,
    String id,
    String teacherId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('cursos.gerenciar') ||
        identity.user.can('turmas.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    final tid = int.tryParse(teacherId);
    if (classId == null || tid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    academic.removeTeacherFromClass(classId, tid);
    return _jsonResponse(200, {'success': true});
  });

  // Enrollments

  router.delete('/api/v1/academic/enroll', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final classId = int.tryParse(data['classId']?.toString() ?? '');
    final studentUserId = int.tryParse(data['studentUserId']?.toString() ?? '');
    if (classId == null || studentUserId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_params'});
    }
    // Desmatricular a si mesmo é permitido; outra pessoa, só quem
    // gerencia usuários/turmas (espelha o POST /enroll).
    if (studentUserId != identity.user.id &&
        !identity.user.can('usuarios.visualizar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para desmatricular outra pessoa',
      });
    }
    academic.unenrollStudent(classId, studentUserId);
    return _jsonResponse(200, {
      'success': true,
      'message': 'Matrícula removida',
    });
  });

  // Monitors
  router.post('/api/v1/academic/classes/<id>/monitors', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar') &&
        !identity.user.can('turmas.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar turmas',
      });
    }
    final classId = int.tryParse(id);
    if (classId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.assignMonitor(
      classId: classId,
      monitorUserId: int.tryParse(data['monitorUserId']?.toString() ?? '') ?? 0,
      assignedByUserId: identity.user.id,
    );
    return _jsonResponse(201, {'success': true});
  });

  // Teacher Profiles
  router.get('/api/v1/academic/teacher-profiles', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('usuarios.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar perfis docentes',
      });
    }
    final departmentId = int.tryParse(
      request.url.queryParameters['departmentId'] ?? '',
    );
    final profiles = academic.listTeacherProfiles(departmentId: departmentId);
    return _jsonResponse(200, {
      'success': true,
      'profiles': profiles.map((p) => p.toJson()).toList(),
    });
  });

  router.get('/api/v1/academic/teacher-profiles/<userId>', (
    Request request,
    String userId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final uid = int.tryParse(userId);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    if (uid != identity.user.id && !identity.user.can('usuarios.visualizar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar perfis docentes',
      });
    }
    final profile = academic.getTeacherProfile(uid);
    if (profile == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Perfil docente não encontrado',
      });
    }
    return _jsonResponse(200, {'success': true, 'profile': profile.toJson()});
  });

  router.post('/api/v1/academic/teacher-profiles', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar perfis',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.createOrUpdateTeacherProfile(
      userId: int.tryParse(data['userId']?.toString() ?? '') ?? 0,
      departmentId: int.tryParse(data['departmentId']?.toString() ?? '') ?? 0,
      academicTitle: data['academicTitle'] as String?,
      officeLocation: data['officeLocation'] as String?,
    );
    return _jsonResponse(201, {'success': true});
  });

  // Student Profiles
  router.get('/api/v1/academic/student-profiles', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('usuarios.visualizar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar perfis de alunos',
      });
    }
    final courseId = int.tryParse(
      request.url.queryParameters['courseId'] ?? '',
    );
    final profiles = academic.listStudentProfiles(courseId: courseId);
    return _jsonResponse(200, {
      'success': true,
      'profiles': profiles.map((p) => p.toJson()).toList(),
    });
  });

  router.post('/api/v1/academic/student-profiles', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!identity.user.can('cursos.gerenciar')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar perfis',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.createOrUpdateStudentProfile(
      userId: int.tryParse(data['userId']?.toString() ?? '') ?? 0,
      courseId: int.tryParse(data['courseId']?.toString() ?? '') ?? 0,
      entryPeriodId: int.tryParse(data['entryPeriodId']?.toString() ?? '') ?? 0,
      currentSemester:
          int.tryParse(data['currentSemester']?.toString() ?? '1') ?? 1,
    );
    return _jsonResponse(201, {'success': true});
  });

  // Accessibility Preferences
  router.get('/api/v1/academic/accessibility-preferences/<userId>', (
    Request request,
    String userId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final uid = int.tryParse(userId);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    // Preferência de acessibilidade alheia é dado sensível: só a
    // própria, ou gestor/revisor/admin com a permissão de leitura
    // (o ALUNO também tem a permissão, mas para as próprias).
    final canReadOthers =
        identity.user.can('preferencias_acessibilidade.visualizar') &&
        (identity.user.isAdmin ||
            identity.user.roles.contains('GESTOR_ACESSIBILIDADE') ||
            identity.user.roles.contains('REVISOR'));
    if (uid != identity.user.id && !canReadOthers) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para ver preferências de outra pessoa',
      });
    }
    final prefs = academic.getAccessibilityPreferences(uid);
    return _jsonResponse(200, {'success': true, 'preferences': prefs});
  });

  router.post('/api/v1/academic/accessibility-preferences/<userId>', (
    Request request,
    String userId,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    final uid = int.tryParse(userId);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    // Espelha o GET: o ALUNO também tem a permissão de editar, mas
    // só as próprias. Alterar as de outra pessoa exige a permissão
    // E papel de gestão/revisão (gestor/revisor só com delegação da
    // permissão de editar, que o seed não lhes dá).
    final canEditOthers =
        identity.user.can('preferencias_acessibilidade.editar') &&
        (identity.user.isAdmin ||
            identity.user.roles.contains('GESTOR_ACESSIBILIDADE') ||
            identity.user.roles.contains('REVISOR'));
    if (uid != identity.user.id && !canEditOthers) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para alterar preferências de outra pessoa',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    academic.saveAccessibilityPreferences(
      userId: uid,
      preferredFormat: data['preferredFormat'] as String? ?? 'html',
      neededAssistiveTech: data['neededAssistiveTech'] as String?,
      authorizedObservations: data['authorizedObservations'] as String?,
    );
    return _jsonResponse(200, {'success': true});
  });

  // ==================== PHASE 3: ADMIN ROUTES ====================

  // Institutions (Admin)

  router.put('/api/v1/admin/institutions/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'instituicoes.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final instId = int.tryParse(id);
    if (instId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updateInstitution(
      instId,
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      isActive: data['isActive'] as bool?,
      status: _stringValue(data, 'status'),
      tradeName: _stringValue(data, 'tradeName'),
      cnpj: _stringValue(data, 'cnpj'),
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/institutions/<id>', (
    Request request,
    String id,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'instituicoes.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final instId = int.tryParse(id);
    if (instId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.deleteInstitution(instId);
    return _jsonResponse(200, {'success': true});
  });

  // Campuses (Admin)

  router.put('/api/v1/admin/campuses/<id>', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'campuses.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final campusId = int.tryParse(id);
    if (campusId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updateCampus(
      campusId,
      institutionId:
          resolveNamedId('institutions', data['institutionName']) ??
          _intValue(data, 'institutionId'),
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      city: _stringValue(data, 'city'),
      state: _stringValue(data, 'state'),
      isActive: data['isActive'] as bool?,
      status: _stringValue(data, 'status'),
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/campuses/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('campuses.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar campi',
      });
    }
    final campusId = int.tryParse(id);
    if (campusId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.deleteCampus(campusId);
    return _jsonResponse(200, {'success': true});
  });

  // Departments (Admin)

  router.put('/api/v1/admin/departments/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'departamentos.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final deptId = int.tryParse(id);
    if (deptId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updateDepartment(
      deptId,
      campusId:
          resolveNamedId('campuses', data['campusName']) ??
          _intValue(data, 'campusId'),
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      isActive: data['isActive'] as bool?,
      status: _stringValue(data, 'status'),
    );
    return _jsonResponse(200, {'success': true});
  });

  // Academic Periods (Admin) — the edit form submits here via PUT;
  // only POST existed before, so editing a period could never save.
  router.put('/api/v1/admin/academic-periods/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'cursos.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final periodId = int.tryParse(id);
    if (periodId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    // Mesma validação de datas do POST: data presente mas
    // inexistente/malformada é recusada (antes virava null e a
    // edição "salvava" mantendo a data antiga em silêncio), e
    // término antes do início também — comparando com as datas
    // já salvas quando só uma das duas vem na edição.
    final startRaw = _stringValue(data, 'startDate');
    final endRaw = _stringValue(data, 'endDate');
    final startDate = parseBrDate(startRaw);
    final endDate = parseBrDate(endRaw);
    if ((startRaw != null && startRaw.trim().isNotEmpty && startDate == null) ||
        (endRaw != null && endRaw.trim().isNotEmpty && endDate == null)) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'Informe as datas no formato dia/mês/ano.',
      });
    }
    final current = academic.findPeriodById(periodId);
    final effectiveStart = startDate ?? current?.startDate;
    final effectiveEnd = endDate ?? current?.endDate;
    if (effectiveStart != null &&
        effectiveEnd != null &&
        effectiveEnd.isBefore(effectiveStart)) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error':
            'A data de término é anterior à data de início. '
            'Corrija a data de término.',
      });
    }
    academic.updatePeriod(
      periodId,
      institutionId:
          resolveNamedId('institutions', data['institutionName']) ??
          _intValue(data, 'institutionId'),
      code: _stringValue(data, 'code'),
      startDate: startDate,
      endDate: endDate,
      isActive: data['isActive'] as bool?,
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/departments/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('departamentos.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar departamentos',
      });
    }
    final deptId = int.tryParse(id);
    if (deptId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.deleteDepartment(deptId);
    return _jsonResponse(200, {'success': true});
  });

  // Roles & Permissions (Admin)

  router.post('/api/v1/admin/roles', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final code = _stringValue(data, 'code')?.trim() ?? '';
    final name = _stringValue(data, 'name')?.trim() ?? '';
    if (code.isEmpty || name.isEmpty) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'code e name são obrigatórios',
      });
    }
    final id = admin.createRole(
      code: code,
      name: name,
      description: _stringValue(data, 'description') ?? '',
      isSystem: data['isSystem'] as bool? ?? false,
    );
    return _jsonResponse(201, {'success': true, 'id': id});
  });

  router.put('/api/v1/admin/roles/<id>', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final roleId = int.tryParse(id);
    if (roleId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updateRole(
      roleId,
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      description: _stringValue(data, 'description'),
      isSystem: data['isSystem'] as bool?,
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/roles/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final roleId = int.tryParse(id);
    if (roleId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    try {
      admin.deleteRole(roleId);
      return _jsonResponse(200, {'success': true});
    } on StateError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    }
  });

  router.post('/api/v1/admin/permissions', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final code = _stringValue(data, 'code')?.trim() ?? '';
    final name = _stringValue(data, 'name')?.trim() ?? '';
    if (code.isEmpty || name.isEmpty) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'code e name são obrigatórios',
      });
    }
    // Schema groups by `module`; accept the old `resource` name and
    // fall back to the code prefix ("usuarios.criar" -> "usuarios").
    final module =
        _stringValue(data, 'module') ??
        _stringValue(data, 'resource') ??
        code.split('.').first;
    final id = admin.createPermission(
      code: code,
      name: name,
      description: _stringValue(data, 'description') ?? '',
      module: module,
    );
    return _jsonResponse(201, {'success': true, 'id': id});
  });

  router.put('/api/v1/admin/permissions/<id>', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final permId = int.tryParse(id);
    if (permId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    admin.updatePermission(
      permId,
      code: _stringValue(data, 'code'),
      name: _stringValue(data, 'name'),
      description: _stringValue(data, 'description'),
      module: _stringValue(data, 'module') ?? _stringValue(data, 'resource'),
    );
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/permissions/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('usuarios.gerenciar'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar permissões',
      });
    }
    final permId = int.tryParse(id);
    if (permId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.deletePermission(permId);
    return _jsonResponse(200, {'success': true});
  });

  // Role Permissions assignment
  router.post('/api/v1/admin/roles/<roleId>/permissions/<permId>', (
    Request request,
    String roleId,
    String permId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final rid = int.tryParse(roleId);
    final pid = int.tryParse(permId);
    if (rid == null || pid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.assignPermissionToRole(rid, pid);
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/roles/<roleId>/permissions/<permId>', (
    Request request,
    String roleId,
    String permId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.gerenciar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final rid = int.tryParse(roleId);
    final pid = int.tryParse(permId);
    if (rid == null || pid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.removePermissionFromRole(rid, pid);
    return _jsonResponse(200, {'success': true});
  });

  // Users (Admin)

  router.get('/api/v1/admin/users/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(id);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final user = admin.findUserById(uid);
    if (user == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Usuário não encontrado',
      });
    }
    return _jsonResponse(200, {'success': true, 'user': user.toJson()});
  });

  router.put('/api/v1/admin/users/<id>', (Request request, String id) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.editar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(id);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final target = users.findById(uid);
    if (target == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Usuário não encontrado.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final preHashed = preHashedRejection(data);
    if (preHashed != null) return preHashed;
    // Valida tudo antes de gravar: senha fraca ou função fantasma
    // não pode deixar nome/e-mail já alterados pela metade.
    final plainPassword = _stringValue(data, 'password') ?? '';
    if (plainPassword.isNotEmpty) {
      final weak = passwordRejection(
        plainPassword,
        email: _stringValue(data, 'email') ?? target.email,
        name: _stringValue(data, 'name') ?? target.name,
      );
      if (weak != null) return weak;
    }
    List<String>? roleCodes;
    if (data.containsKey('roleCodes')) {
      roleCodes = _roleCodesValue(data);
      final unknown = unknownRoleCodes(roleCodes);
      if (unknown.isNotEmpty) return unknownRolesRejection(unknown);
    }
    try {
      admin.updateUser(
        uid,
        name: _stringValue(data, 'name'),
        email: _stringValue(data, 'email')?.trim().toLowerCase(),
        status: _stringValue(data, 'status'),
      );
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } catch (_) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'Não foi possível editar o usuário. Confira os dados.',
      });
    }
    var revokedSessions = 0;
    if (plainPassword.isNotEmpty) {
      // Senha nova pelo admin = reset: cai toda sessão do alvo,
      // inclusive a do próprio admin se ele editar a si mesmo.
      users.updatePassword(uid, hasher.hash(plainPassword));
      revokedSessions = sessions.deleteForUser(uid);
      audit.add(
        userId: identity.user.id,
        action: 'PASSWORD_RESET_BY_ADMIN',
        resource: 'users',
        resourceId: uid,
        ipAddress: clientIp(request),
        userAgent: request.headers['user-agent'],
        details: {'revokedSessions': revokedSessions, 'via': 'edit_user'},
      );
    }
    if (roleCodes != null) {
      admin.setUserRoles(uid, roleCodes);
    }
    return _jsonResponse(200, {
      'success': true,
      if (plainPassword.isNotEmpty) 'revokedSessions': revokedSessions,
    });
  });

  router.delete('/api/v1/admin/users/<id>', (Request request, String id) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.desativar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(id);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    try {
      admin.deleteUser(uid);
      return _jsonResponse(200, {'success': true});
    } on StateError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    }
  });

  router.post('/api/v1/admin/users/<id>/reset-password', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.editar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(id);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final target = users.findById(uid);
    if (target == null) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Usuário não encontrado.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final preHashed = preHashedRejection(data);
    if (preHashed != null) return preHashed;
    final plainPassword = _stringValue(data, 'password') ?? '';
    final weak = passwordRejection(
      plainPassword,
      email: target.email,
      name: target.name,
    );
    if (weak != null) return weak;
    // Reset revoga TODAS as sessões do alvo e limpa o bloqueio de
    // tentativas: senha temporária nova não convive com sessão velha.
    users.updatePassword(uid, hasher.hash(plainPassword));
    final revokedSessions = sessions.deleteForUser(uid);
    audit.add(
      userId: identity.user.id,
      action: 'PASSWORD_RESET_BY_ADMIN',
      resource: 'users',
      resourceId: uid,
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
      details: {'revokedSessions': revokedSessions, 'via': 'reset_password'},
    );
    return _jsonResponse(200, {
      'success': true,
      'message': 'Senha redefinida. As sessões do usuário foram encerradas.',
      'revokedSessions': revokedSessions,
    });
  });

  // User Roles assignment
  router.post('/api/v1/admin/users/<userId>/roles/<roleId>', (
    Request request,
    String userId,
    String roleId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.editar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(userId);
    final rid = int.tryParse(roleId);
    if (uid == null || rid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.assignRoleToUser(uid, rid);
    return _jsonResponse(200, {'success': true});
  });

  router.delete('/api/v1/admin/users/<userId>/roles/<roleId>', (
    Request request,
    String userId,
    String roleId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.editar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(userId);
    final rid = int.tryParse(roleId);
    if (uid == null || rid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    admin.removeRoleFromUser(uid, rid);
    return _jsonResponse(200, {'success': true});
  });

  // User permissions check
  router.get('/api/v1/admin/users/<userId>/permissions', (
    Request request,
    String userId,
  ) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'usuarios.visualizar')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final uid = int.tryParse(userId);
    if (uid == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final perms = admin.getUserPermissions(uid);
    return _jsonResponse(200, {'success': true, 'permissions': perms});
  });

  // ==================== PHASE 3: CERTIFICATE ROUTES ====================

  // Generate certificate for approved material version
  router.post('/api/v1/certificates/generate', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'certificate_manage')) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para gerenciar certificados',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_body'});
    }
    final materialId = int.tryParse(data['materialId']?.toString() ?? '');
    final materialVersionId = int.tryParse(
      data['materialVersionId']?.toString() ?? '',
    );
    final reviewId = int.tryParse(data['reviewId']?.toString() ?? '');
    final validityDays =
        int.tryParse(data['validityDays']?.toString() ?? '365') ?? 365;
    if (materialId == null || materialVersionId == null || reviewId == null) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': 'materialId, materialVersionId e reviewId são obrigatórios',
      });
    }
    try {
      final cert = await certificateService.generateCertificate(
        materialId: materialId,
        materialVersionId: materialVersionId,
        reviewId: reviewId,
        reviewerUserId: identity.user.id,
        validityDays: validityDays,
      );
      return _jsonResponse(201, {
        'success': true,
        'certificate': cert.toJson(),
      });
    } on ArgumentError catch (e) {
      return _jsonResponse(400, {
        'success': false,
        'error': 'invalid_params',
        'message': e.message,
      });
    } on StateError catch (e) {
      return _jsonResponse(409, {
        'success': false,
        'error': 'conflict',
        'message': e.message,
      });
    } catch (e) {
      return _jsonResponse(500, {
        'success': false,
        'error': 'internal_error',
        'message': 'Erro ao gerar certificado: $e',
      });
    }
  });

  // Validate certificate by hash (public endpoint)
  router.get('/api/v1/certificates/validate/<hash>', (
    Request request,
    String hash,
  ) {
    final result = certificateService.validateCertificate(hash);
    final isValid = result['valid'] as bool? ?? false;
    return _jsonResponse(isValid ? 200 : 404, result);
  });

  // Public certificate page
  router.get('/certificados/<hash>', (Request request, String hash) {
    final data = certificateService.getCertificatePageData(hash);
    if (data.isEmpty) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Certificado não encontrado',
      });
    }
    return _jsonResponse(200, {'success': true, ...data});
  });

  // List certificates
  router.get('/api/v1/certificates', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'certificate_access')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final materialId = int.tryParse(
      request.url.queryParameters['materialId'] ?? '',
    );
    final status = request.url.queryParameters['status'];
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '200') ?? 200;
    final offset =
        int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
    final certs = certificates.listCertificates(
      materialId: materialId,
      status: status,
      limit: limit,
      offset: offset,
    );
    return _jsonResponse(200, {
      'success': true,
      'certificates': certs.map((c) => c.toJson()).toList(),
    });
  });

  // Certificate stats
  router.get('/api/v1/certificates/stats', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!(identity.user.can('certificate_access'))) {
      return _jsonResponse(403, {
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar certificados',
      });
    }
    final stats = certificates.getCertificateStats();
    return _jsonResponse(200, {'success': true, 'stats': stats});
  });

  // Revoke certificate
  router.post('/api/v1/certificates/<id>/revoke', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'certificate_manage')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final certId = int.tryParse(id);
    if (certId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    final reason = data?['reason'] as String? ?? 'Revogado por administrador';
    certificateService.revokeCertificate(certId, reason);
    return _jsonResponse(200, {'success': true});
  });

  // Renew certificate
  router.post('/api/v1/certificates/<id>/renew', (
    Request request,
    String id,
  ) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, unauthorizedResponse());
    }
    if (!admin.hasPermission(identity.user.id, 'certificate_manage')) {
      return _jsonResponse(403, {'success': false, 'error': 'forbidden'});
    }
    final certId = int.tryParse(id);
    if (certId == null) {
      return _jsonResponse(400, {'success': false, 'error': 'invalid_id'});
    }
    final data = await _readJsonObject(request);
    final additionalDays =
        int.tryParse(data?['additionalDays']?.toString() ?? '365') ?? 365;
    certificateService.renewCertificate(certId, additionalDays);
    return _jsonResponse(200, {'success': true});
  });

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

  // ==================== SWAGGER UI ====================

  // Especificação OpenAPI (JSON)
  router.get('/openapi.json', (Request request) {
    return Response.ok(
      jsonEncode(openApiSpec),
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );
  });

  // Swagger UI em /docs (página própria: o pacote shelf_swagger_ui
  // fixa lang="en"; aqui o documento é pt-BR, com título e alternativa
  // textual para quem não usa o Swagger UI).
  router.get('/docs', (Request request) {
    return Response.ok(
      '''<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Documentação da API — Acessília</title>
  <link rel="stylesheet"
    href="https://unpkg.com/swagger-ui-dist@4.5.0/swagger-ui.css">
</head>
<body>
  <main>
    <h1>Documentação da API da Acessília</h1>
    <p>Referência dos endpoints do servidor. A especificação completa,
      em formato aberto, está em
      <a href="openapi.json">openapi.json</a>.</p>
    <div id="swagger-ui"></div>
    <noscript>
      <p>O visualizador interativo precisa de JavaScript. Sem ele, use
        o arquivo <a href="openapi.json">openapi.json</a>, que traz a
        mesma documentação em texto estruturado.</p>
    </noscript>
  </main>
  <script src="https://unpkg.com/swagger-ui-dist@4.5.0/swagger-ui-bundle.js"
    crossorigin></script>
  <script>
    window.onload = () => {
      window.ui = SwaggerUIBundle({
        dom_id: '#swagger-ui',
        url: 'openapi.json',
        docExpansion: 'list',
      });
    };
  </script>
</body>
</html>''',
      headers: const {'content-type': 'text/html; charset=utf-8'},
    );
  });

  // Deployment root (`/` locally, `/app` and `/app/` in
  // production): a real home page. It used to answer the 404
  // page, so the 404's own "página inicial" link looped back to
  // a 404; now that link lands here.
  router.get('/', homePageResponse);

  // Canonical pages with a trailing slash redirect to the real
  // page instead of 404ing (`/app/login/` -> `/app/login`).
  for (final page in ['login', 'recuperar-senha', 'docs']) {
    router.get('/$page/', (Request request) {
      final query = request.requestedUri.query;
      return Response.found(
        siblingPageUrl(request, page, query.isEmpty ? '' : '?$query'),
      );
    });
  }

  // Catch-all 404. Unknown browser pages get an accessible pt-BR
  // page with links to the (real) home page and to the login,
  // never shelf_router's bare "Route not found". Unknown API
  // routes keep the JSON contract.
  Response notFound(Request request) {
    if (request.url.path.startsWith('api/')) {
      return _jsonResponse(404, {
        'success': false,
        'error': 'not_found',
        'message': 'Recurso não encontrado.',
      });
    }
    return notFoundPageResponse(request);
  }

  router.all('/', notFound);
  router.all('/<path|.*>', (Request request, String path) {
    return notFound(request);
  });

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
