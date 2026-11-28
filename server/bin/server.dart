import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';

Middleware _corsMiddleware() {
  const corsHeaders = <String, String>{
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Origin, Content-Type, Accept',
  };

  return (Handler innerHandler) {
    return (Request request) async {
      if (request.method == 'OPTIONS') {
        return Response.ok('', headers: corsHeaders);
      }
      final response = await innerHandler(request);
      return response.change(headers: corsHeaders);
    };
  };
}

int _resolvePort(List<String> args) {
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '-port' || arg == '--port' || arg == '-p') {
      if (i + 1 < args.length) {
        final parsed = int.tryParse(args[i + 1]);
        if (parsed != null) return parsed;
      }
    } else if (arg.startsWith('-port=') || arg.startsWith('--port=')) {
      final parsed = int.tryParse(arg.split('=').last);
      if (parsed != null) return parsed;
    }
  }
  return int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;
}

Future<void> main(List<String> args) async {
  final port = _resolvePort(args);
  final router = createSduiRouter();

  final handler = const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(_corsMiddleware())
      .addHandler(router.call);

  final server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
  stdout.writeln(
    'Acessilia SDUI Server rodando em http://${server.address.address}:${server.port}',
  );
}
