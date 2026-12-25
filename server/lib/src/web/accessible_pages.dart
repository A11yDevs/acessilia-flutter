import 'package:shelf/shelf.dart';

/// Base path the browser sees in front of the routed path, e.g. `/app`
/// in production (`https://www.acessilia3.inf.ufg.br/app/login`).
///
/// Two deployments are covered:
/// * the prefix reaches this server and `pathPrefixRewrite` strips it
///   from [Request.url] while [Request.requestedUri] keeps it, so the
///   prefix is the difference between the two paths;
/// * a reverse proxy strips the prefix before forwarding and reports
///   it in `X-Forwarded-Prefix`.
///
/// Returns `''` when no prefix is detectable (plain localhost, or a
/// stripping proxy that sends no header).
String requestBasePath(Request request) {
  final forwarded = request.headers['x-forwarded-prefix']?.trim() ?? '';
  if (forwarded.startsWith('/') &&
      !forwarded.startsWith('//') &&
      RegExp(r'^/[A-Za-z0-9._~/-]*$').hasMatch(forwarded)) {
    return forwarded.replaceAll(RegExp(r'/+$'), '');
  }
  final requestedPath = request.requestedUri.path;
  final routedPath = request.url.path;
  if (routedPath.isNotEmpty && requestedPath.endsWith('/$routedPath')) {
    return requestedPath.substring(
      0,
      requestedPath.length - routedPath.length - 1,
    );
  }
  // The routed path is empty (site root under a prefix, e.g. the
  // browser asked for `/app/` and the router sees ``): everything in
  // the requested path except a trailing slash is the prefix.
  if (routedPath.isEmpty && requestedPath.length > 1) {
    return requestedPath.replaceAll(RegExp(r'/+$'), '');
  }
  return '';
}

/// URL of a sibling web page (login, password recovery, ...) as the
/// browser must resolve it.
///
/// With a detected base path the URL is absolute under that prefix
/// (`/app/login`); without one it stays relative to the current page
/// (`login` from `/login`, `../login` from `/login/`), which the
/// browser resolves against the current page URL — so it also works
/// behind a proxy that strips `/app` without telling us, where an
/// absolute `/login` would escape the prefix and 404.
String siblingPageUrl(Request request, String page, [String query = '']) {
  final basePath = requestBasePath(request);
  if (basePath.isNotEmpty) return '$basePath/$page$query';
  // No detectable prefix: climb out of the current directory. The
  // requested path is what the browser resolves against, so its
  // depth (not the routed path) decides how many `../` are needed.
  final requestedPath = request.requestedUri.path;
  final segments = requestedPath
      .split('/')
      .where((part) => part.isNotEmpty)
      .length;
  final ups = requestedPath.endsWith('/') ? segments : segments - 1;
  // From a top-level page (`/login`, `/qualquer-coisa`) a plain
  // relative name already resolves at the root of the deployment.
  if (ups <= 0) return '$page$query';
  return '${'../' * ups}$page$query';
}

/// URL of the web login page as the browser must resolve it.
String loginPageUrl(Request request, [String query = '']) =>
    siblingPageUrl(request, 'login', query);

/// URL of the deployment home (`/app/` in production).
String homePageUrl(Request request) {
  final basePath = requestBasePath(request);
  if (basePath.isNotEmpty) return '$basePath/';
  final requestedPath = request.requestedUri.path;
  final segments = requestedPath
      .split('/')
      .where((part) => part.isNotEmpty)
      .length;
  final ups = requestedPath.endsWith('/') ? segments : segments - 1;
  if (ups <= 0) return './';
  return '../' * ups;
}

/// True when the client is a browser navigation (or at least accepts
/// HTML), as opposed to an API client expecting JSON.
bool wantsHtml(Request request) {
  final accept = (request.headers['accept'] ?? '').toLowerCase();
  return accept.contains('text/html');
}

String _escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Standalone accessible pt-BR error page (404, 429, ...) with a way
/// back: links to the home page and to the login page, always inside
/// the deployment prefix. Never echoes the requested path or any
/// internal detail.
Response accessibleErrorResponse(
  Request request, {
  required int statusCode,
  required String title,
  required String heading,
  required String message,
  Map<String, String> extraHeaders = const {},
}) {
  final body =
      '''<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${_escapeHtml(title)} — Acessília</title>
  <style>
    *, *::before, *::after { box-sizing: border-box; }
    body { font-family: system-ui, sans-serif; background: #f7f7f5;
      color: #1b1b1b; display: grid; place-items: center;
      min-height: 100vh; margin: 0; }
    main { background: #fff; padding: 2rem; border-radius: .75rem;
      max-width: 32rem; width: 100%;
      box-shadow: 0 4px 24px rgba(0,0,0,.08); }
    a { color: #0b5cad; }
    a:focus-visible { outline: 3px solid #b45309; outline-offset: 2px; }
    nav ul { padding-left: 1.25rem; line-height: 1.8; }
  </style>
</head>
<body>
  <main>
    <h1>${_escapeHtml(heading)}</h1>
    <p>${_escapeHtml(message)}</p>
    <nav aria-label="Para onde ir agora">
      <ul>
        <li><a href="${homePageUrl(request)}">Ir para a página inicial</a></li>
        <li><a href="${loginPageUrl(request)}">Entrar na sua conta</a></li>
      </ul>
    </nav>
  </main>
</body>
</html>''';
  return Response(
    statusCode,
    body: body,
    headers: {
      'content-type': 'text/html; charset=utf-8',
      'cache-control': 'no-store',
      ...extraHeaders,
    },
  );
}

/// Accessible pt-BR 404 for browser navigations (site root under the
/// prefix, `/login/` with a trailing slash, unknown pages).
Response notFoundPageResponse(Request request) => accessibleErrorResponse(
  request,
  statusCode: 404,
  title: 'Página não encontrada',
  heading: 'Página não encontrada',
  message:
      'O endereço que você acessou não existe ou foi movido. '
      'Confira o endereço ou use um dos links abaixo.',
);

/// Real home page for the deployment root (`/` locally, `/app/` in
/// production). The root used to answer the 404 page, so the 404's
/// own "página inicial" link pointed back at a 404 (a loop). This
/// page is the destination those links promise: what the Acessília
/// is and where to go next, always inside the deployment prefix.
Response homePageResponse(Request request) {
  final body =
      '''<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Acessília — materiais acadêmicos acessíveis</title>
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
    nav ul { padding-left: 1.25rem; line-height: 1.8; }
  </style>
</head>
<body>
  <main>
    <h1>Acessília</h1>
    <p>Plataforma de materiais acadêmicos acessíveis: os materiais
      das suas disciplinas em formatos que funcionam com leitores
      de tela — HTML acessível, PDF acessível, DOCX, texto e
      áudio — pelo aplicativo da Acessília.</p>
    <nav aria-label="Para onde ir agora">
      <ul>
        <li><a href="${loginPageUrl(request)}">Entrar na sua conta</a></li>
        <li><a href="${siblingPageUrl(request, 'recuperar-senha')}">Esqueci minha senha</a></li>
        <li><a href="${siblingPageUrl(request, 'docs')}">Documentação da API</a></li>
      </ul>
    </nav>
  </main>
</body>
</html>''';
  return Response.ok(
    body,
    headers: const {
      'content-type': 'text/html; charset=utf-8',
      'cache-control': 'no-store',
    },
  );
}
