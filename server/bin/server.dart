import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:acessilia_sdui_server/src/auth/pipeline.dart';
import 'package:acessilia_sdui_server/src/auth/sessions.dart';
import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/user_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';

Middleware corsMiddleware() {
  final configured = Platform.environment['SDUI_ALLOWED_ORIGINS'] ?? '';
  final allowed = configured
      .split(',')
      .map((origin) => origin.trim())
      .where((origin) => origin.isNotEmpty)
      .toSet();

  const baseHeaders = <String, String>{
    'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
    'Access-Control-Allow-Headers':
        'Origin, Content-Type, Accept, Authorization, X-CSRF-Token',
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

/// Serves the API both at the root and under the legacy `/gestor` prefix
/// (configurable through `SDUI_PATH_PREFIX`).
Middleware pathPrefixRewrite(Set<String> prefixes) {
  final tokens = prefixes
      .map((prefix) => prefix.replaceAll('/', ''))
      .where((prefix) => prefix.isNotEmpty)
      .toSet();
  return (Handler innerHandler) {
    return (Request request) {
      final path = request.url.path;
      for (final token in tokens) {
        if (path == token || path.startsWith('$token/')) {
          final rest = path.length == token.length
              ? ''
              : path.substring(token.length + 1);
          return innerHandler(
            Request(
              request.method,
              request.requestedUri,
              url: request.url.replace(path: rest),
              protocolVersion: request.protocolVersion,
              headers: request.headers,
              body: request.read(),
              context: request.context,
            ),
          );
        }
      }
      return innerHandler(request);
    };
  };
}

int? _parsePort(String? value) {
  final parsed = int.tryParse(value ?? '');
  if (parsed == null || parsed < 1 || parsed > 65535) return null;
  return parsed;
}

int _resolvePort(List<String> args) {
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '-port' || arg == '--port' || arg == '-p') {
      if (i + 1 < args.length) {
        final parsed = _parsePort(args[i + 1]);
        if (parsed != null) return parsed;
      }
    } else if (arg.startsWith('-port=') ||
        arg.startsWith('--port=') ||
        arg.startsWith('-p=')) {
      final parsed = _parsePort(arg.split('=').last);
      if (parsed != null) return parsed;
    }
  }
  return _parsePort(Platform.environment["PORT"]) ?? 8081;
}

/// `server --healthcheck`: probes the already-running server on
/// 127.0.0.1:$PORT/healthz (which also checks the database) and exits
/// 0/1. Used by the Docker HEALTHCHECK so the runtime image needs no
/// curl/wget. Must never open the database or run migrations itself.
Future<void> _healthcheck(List<String> args) async {
  final port = _resolvePort(args);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final request = await client
        .getUrl(Uri.parse('http://127.0.0.1:$port/healthz'))
        .timeout(const Duration(seconds: 4));
    final response = await request.close().timeout(
      const Duration(seconds: 4),
    );
    await response.drain<void>();
    exit(response.statusCode == 200 ? 0 : 1);
  } catch (_) {
    exit(1);
  } finally {
    client.close(force: true);
  }
}

Future<void> main(List<String> args) async {
  if (args.contains('--healthcheck')) {
    await _healthcheck(args);
    return;
  }
  final port = _resolvePort(args);
  final bindAddress = Platform.environment['SDUI_BIND_ADDRESS'] ?? '0.0.0.0';
  final database = AcessiliaDatabase.open();
  final users = UserRepository(database.db);
  final sessions = SessionManager(
    database.db,
    secureCookies:
        (Platform.environment['SDUI_SECURE_COOKIES'] ?? '').toLowerCase() ==
        'true',
  );
  final prefix = Platform.environment['SDUI_PATH_PREFIX'] ?? '/gestor';
  final router = createSduiRouter(
      database: database,
      sessionManager: sessions,
      enableCorePoller: true,
    );

  final handler = const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(corsMiddleware())
      .addMiddleware(errorHandlerMiddleware())
      .addMiddleware(pathPrefixRewrite({prefix, '/gestor', '/app'}))
      .addHandler(
        buildAcessiliaPipeline(
          inner: router.call,
          users: users,
          sessions: sessions,
        ),
      );

  final server = await shelf_io.serve(
    handler,
    InternetAddress(bindAddress),
    port,
  );
  stdout.writeln(
    'Acessilia SDUI Server rodando em http://${server.address.address}:${server.port}',
  );
  stdout.writeln('SQLite: ${database.path}');
  stdout.writeln('Prefixos aceitos: /, $prefix, /app, /gestor');

  Future<void> shutdown() async {
    await server.close(force: true);
    database.close();
    exit(0);
  }

  ProcessSignal.sigint.watch().listen((_) => shutdown());
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen((_) => shutdown());
  }
}
