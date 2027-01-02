import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// CORS do servidor real (o mesmo middleware de `bin/server.dart`).
void main() {
  const origin = 'http://localhost:5000';

  Handler handlerWith(String allowedOrigins) => const Pipeline()
      .addMiddleware(corsMiddleware(allowedOrigins: allowedOrigins))
      .addHandler((_) => Response.ok('corpo'));

  Request request(String method, {String from = origin}) => Request(
    method,
    Uri.parse('http://localhost:8081/api/v1/notifications/stream'),
    headers: {'origin': from},
  );

  Set<String> listed(Response response, String header) => response
      .headers[header]!
      .split(',')
      .map((value) => value.trim().toLowerCase())
      .toSet();

  test('preflight libera todos os cabeçalhos que o app envia (#48)', () async {
    final response = await handlerWith('')(request('OPTIONS'));
    expect(response.statusCode, 200);
    expect(await response.readAsString(), isEmpty);
    expect(response.headers['access-control-allow-origin'], '*');
    expect(
      listed(response, 'access-control-allow-headers'),
      containsAll(<String>[
        'authorization',
        'accept',
        'content-type',
        'cache-control', // canal de notificações
        'x-csrf-token',
      ]),
    );
    expect(
      listed(response, 'access-control-allow-methods'),
      containsAll(<String>['get', 'post', 'put', 'patch', 'delete']),
    );
  });

  test('origem configurada passa; outra é recusada no preflight', () async {
    final handler = handlerWith('$origin, https://exemplo.br');
    final ok = await handler(request('OPTIONS'));
    expect(ok.statusCode, 200);
    expect(ok.headers['access-control-allow-origin'], origin);

    final denied = await handler(
      request('OPTIONS', from: 'https://outro-site.example'),
    );
    expect(denied.statusCode, 403);
    expect(denied.headers['access-control-allow-origin'], isNull);
  });

  test('resposta comum também leva a origem liberada', () async {
    final response = await handlerWith('')(request('GET'));
    expect(response.headers['access-control-allow-origin'], '*');
    expect(await response.readAsString(), 'corpo');
  });
}
