import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';

Middleware corsMiddleware() {
  final configured = Platform.environment['SDUI_ALLOWED_ORIGINS'] ?? '';
  final allowed = configured
      .split(',')
      .map((origin) => origin.trim())
      .where((origin) => origin.isNotEmpty)
      .toSet();

  const baseHeaders = <String, String>{
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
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

Future<void> main(List<String> args) async {
  final port = _resolvePort(args);
  final bindAddress = Platform.environment['SDUI_BIND_ADDRESS'] ?? '0.0.0.0';
  final router = createSduiRouter();

  final handler = const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(corsMiddleware())
      .addMiddleware(errorHandlerMiddleware())
      .addHandler(router.call);

  final server = await shelf_io.serve(
    handler,
    InternetAddress(bindAddress),
    port,
  );
  stdout.writeln(
    'Acessilia SDUI Server rodando em http://${server.address.address}:${server.port}',
  );

  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen((_) async {
      await server.close(force: true);
      exit(0);
    });
  }
}
