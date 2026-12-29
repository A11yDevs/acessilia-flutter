part of 'sdui_routes.dart';

// Registradores de rota SDUI deste domínio.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas de health.
void _registerHealthRoutes(_SduiContext c) {
  final router = c.router;
  final startedAt = c.startedAt;
  final db = c.db;
  final coreUrl = c.coreUrl;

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
}

// Rotas de telas SDUI e ações (submit/login).
void _registerScreenRoutes(_SduiContext c) {
  final router = c.router;
  final authResponse = c.authResponse;
  final performLogin = c.performLogin;
  final screenData = c.screenData;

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
}
