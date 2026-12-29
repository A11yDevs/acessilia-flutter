part of 'sdui_routes.dart';

// OpenAPI/Swagger, página inicial e catch-all 404.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// OpenAPI/Swagger, página inicial e catch-all 404.
void _registerDocsFallbackRoutes(_SduiContext c) {
  final router = c.router;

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
}
