import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import '../data/repositories/user_repository.dart';
import '../web/accessible_pages.dart';
import 'rate_limiter.dart';
import 'sessions.dart';

/// Identity resolved from the session cookie or a bearer token.
class AuthIdentity {
  const AuthIdentity({
    required this.user,
    required this.session,
  });

  final AppUser user;
  final SessionInfo session;

  bool get viaCookie => !session.isBearer;
}

/// Request-context keys shared between middleware and routes.
class AcessiliaContext {
  static const String identity = 'acessilia.identity';
  static const String session = 'acessilia.session';
  static const String requestId = 'acessilia.requestId';

  static AuthIdentity? identityOf(Request request) =>
      request.context[identity] as AuthIdentity?;
}

const Map<String, String> _securityHeaders = {
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Referrer-Policy': 'no-referrer',
  'X-Permitted-Cross-Domain-Policies': 'none',
  'Permissions-Policy': 'geolocation=(), microphone=(), camera=()',
  'Cross-Origin-Opener-Policy': 'same-origin',
};

/// Adds Helmet-like security headers to every response.
Middleware securityHeaders() {
  return (Handler inner) {
    return (Request request) async {
      final response = await inner(request);
      return response.change(headers: {
        ..._securityHeaders,
        if (request.url.scheme == 'https')
          'Strict-Transport-Security': 'max-age=15552000; includeSubDomains',
      });
    };
  };
}

/// Limite padrão (JSON/formulário): 1 MB.
const int defaultBodyLimitBytes = 1024 * 1024;

/// Limite da rota de upload multipart: arquivo de até 50 MB
/// (`UploadConfig.maxBytes`) mais até 1 MB de enquadramento
/// multipart (campos de texto e boundaries). Sem a folga, um
/// arquivo legítimo de 50 MB nunca caberia no corpo.
const int multipartUploadBodyLimitBytes = 51 * 1024 * 1024;

/// Lançada pela contagem em streaming quando o corpo passa do
/// limite da rota. O middleware a converte em HTTP 413; handlers
/// que capturam exceções genéricas devem relançá-la.
class BodyTooLargeException implements Exception {
  BodyTooLargeException(this.maxBytes);
  final int maxBytes;
  @override
  String toString() => 'BodyTooLargeException(maxBytes: $maxBytes)';
}

/// Estado da contagem do corpo, compartilhado via contexto da
/// requisição. O stream contado NÃO lança erro no meio: o parser
/// multipart engole erro da fonte e travaria a requisição. Em
/// vez disso ele fecha truncado, marca [exceeded] e quem grava
/// efeito colateral (upload) confere antes de confirmar; o
/// middleware troca qualquer resposta/erro por 413.
class BodyLimitState {
  BodyLimitState(this.limit);
  final int limit;
  bool exceeded = false;

  static const String contextKey = 'acessilia.bodyLimitState';

  static BodyLimitState? of(Request request) =>
      request.context[contextKey] as BodyLimitState?;
}

/// Quanto do corpo excedente é drenado/descartado antes de
/// abortar a conexão (ver [bodyLimit]).
const int _maxDrainBytes = 16 * 1024 * 1024;

Response _payloadTooLarge(int maxBytes) => Response(
      413,
      body: jsonEncode({
        'success': false,
        'error': 'payload_too_large',
        'message': 'O corpo da requisição excede o limite de '
            '${(maxBytes / (1024 * 1024)).toStringAsFixed(0)} MB.',
      }),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Limite por rota com contagem em streaming (etapa 6):
///
/// * `POST /api/v1/materials` multipart (upload) aceita até
///   [multipartMaxBytes]; todo o resto (JSON/form) até [maxBytes].
/// * `Content-Length` declarado acima do limite é recusado na
///   hora, sem ler o corpo.
/// * Sem `Content-Length` (chunked) ou com declaração mentirosa,
///   os bytes são contados conforme chegam e a leitura é abortada
///   ao passar do limite — chunked não fura mais o teto nem
///   enche o disco. O corpo nunca é bufferizado por inteiro aqui.
Middleware bodyLimit({
  int maxBytes = defaultBodyLimitBytes,
  int multipartMaxBytes = multipartUploadBodyLimitBytes,
}) {
  return (Handler inner) {
    return (Request request) async {
      final contentType =
          (request.headers['content-type'] ?? '').toLowerCase();
      final isUpload = request.method == 'POST' &&
          request.url.path == 'api/v1/materials' &&
          contentType.startsWith('multipart/form-data');
      final limit = isUpload ? multipartMaxBytes : maxBytes;
      final raw = request.headers['content-length'];
      final declared = raw == null ? null : int.tryParse(raw);
      if (declared != null && declared > limit) {
        return _payloadTooLarge(limit);
      }
      final state = BodyLimitState(limit);
      // Boundary do multipart de upload, para fechar o corpo
      // truncado de forma que o parser termine (ver abaixo).
      String? boundary;
      if (isUpload) {
        final match = RegExp(r'boundary="?([^";]+)"?')
            .firstMatch(request.headers['content-type'] ?? '');
        boundary = match?.group(1);
      }
      Stream<List<int>> counted() async* {
        var total = 0;
        var drained = 0;
        await for (final chunk in request.read()) {
          total += chunk.length;
          if (total > limit) {
            // Passou do limite: nada mais é entregue ao handler
            // (nem gravado), mas o resto é drenado e descartado
            // até um teto para o cliente conseguir receber o 413
            // em vez de travar escrevendo num socket fechado.
            // Corpo infinito/muito maior que o teto de drenagem
            // para de ser lido e a conexão fecha com o 413.
            state.exceeded = true;
            drained += chunk.length;
            if (drained > _maxDrainBytes) break;
            continue;
          }
          yield chunk;
        }
        if (state.exceeded && boundary != null) {
          // O parser multipart não encerra a parte em EOF
          // truncado (travaria a requisição): injeta o fechamento
          // para ele concluir com o arquivo parcial, que o
          // serviço recusa pelo BodyLimitState sem confirmar nada.
          yield '\r\n--$boundary--\r\n'.codeUnits;
        }
      }

      try {
        final response = await inner(
          request.change(
            body: counted(),
            context: {BodyLimitState.contextKey: state},
          ),
        );
        // Handler pode ter "aceitado" o corpo truncado (JSON
        // inválido vira 400, multipart parcial…): quem estourou
        // o limite recebe 413 de qualquer forma.
        return state.exceeded ? _payloadTooLarge(limit) : response;
      } on BodyTooLargeException {
        return _payloadTooLarge(limit);
      } catch (_) {
        if (state.exceeded) return _payloadTooLarge(limit);
        rethrow;
      }
    };
  };
}

String clientIp(Request request) {
  final forwarded = request.headers['x-forwarded-for'];
  if (forwarded != null && forwarded.trim().isNotEmpty) {
    return forwarded.split(',').first.trim();
  }
  final info = request.context['shelf.io.connection_info'];
  if (info is HttpConnectionInfo) {
    return info.remoteAddress.address;
  }
  return 'unknown';
}

/// Applies a sliding-window limit keyed by client IP.
Middleware rateLimit(RateLimiter limiter) {
  return (Handler inner) {
    return (Request request) async {
      final ip = clientIp(request);
      final result = limiter.check(ip);
      if (!result.allowed) {
        final retryAfterSeconds = result.retryAfter.inSeconds;
        // A browser navigation (e.g. the web login form) gets an
        // accessible pt-BR page, never raw JSON; API clients keep
        // the JSON contract.
        if (wantsHtml(request)) {
          final minutes = (retryAfterSeconds / 60).ceil();
          final wait = retryAfterSeconds >= 60
              ? 'cerca de $minutes ${minutes == 1 ? 'minuto' : 'minutos'}'
              : '$retryAfterSeconds '
                    '${retryAfterSeconds == 1 ? 'segundo' : 'segundos'}';
          return accessibleErrorResponse(
            request,
            statusCode: 429,
            title: 'Muitas tentativas',
            heading: 'Muitas tentativas em pouco tempo',
            message:
                'Você fez muitas requisições seguidas e o acesso foi '
                'pausado por instantes para proteger a sua conta. '
                'Aguarde $wait e tente novamente.',
            extraHeaders: {'retry-after': retryAfterSeconds.toString()},
          );
        }
        return Response(
          429,
          body: jsonEncode({
            'success': false,
            'error': 'rate_limited',
            'message': 'Muitas requisições. Tente novamente em instantes.',
          }),
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'retry-after': retryAfterSeconds.toString(),
          },
        );
      }
      final response = await inner(request);
      return response.change(headers: {
        'x-ratelimit-limit': limiter.limit.toString(),
        'x-ratelimit-remaining': result.remaining.toString(),
      });
    };
  };
}

/// Resolves the caller identity from `Authorization: Bearer` or the
/// `acessilia_session` cookie. Never rejects: routes decide whether auth is
/// required, so public screens keep working.
Middleware identity({
  required UserRepository users,
  required SessionManager sessions,
}) {
  return (Handler inner) {
    return (Request request) {
      SessionInfo? session;
      final authorization = request.headers['authorization'];
      if (authorization != null && authorization.startsWith('Bearer ')) {
        final token = authorization.substring('Bearer '.length).trim();
        if (token.isNotEmpty) {
          session = sessions.find(token);
        }
      }
      if (session == null) {
        final cookies = SessionManager.parseCookies(request.headers['cookie']);
        final cookieValue = cookies[sessions.cookieName];
        if (cookieValue != null && cookieValue.isNotEmpty) {
          session = sessions.find(cookieValue);
        }
      }
      if (session == null) {
        return inner(request);
      }
      final user = users.findById(session.userId);
      if (user == null || !user.isActive) {
        sessions.delete(session.id);
        return inner(request);
      }
      return inner(request.change(context: {
        AcessiliaContext.identity: AuthIdentity(user: user, session: session),
        AcessiliaContext.session: session,
      }));
    };
  };
}

const Set<String> _csrfExemptPaths = {
  '/login',
  '/logout',
  '/api/v1/auth/login',
  '/api/v1/auth/logout',
  '/api/v1/actions/login',
  '/api/v1/webhooks/bot-acess',
};

/// Requires a valid CSRF token for browser (cookie) mutations. Bearer-token
/// clients are exempt, as are the login/logout/webhook endpoints.
Middleware csrf({required SessionManager sessions}) {
  return (Handler inner) {
    return (Request request) {
      const mutating = {'POST', 'PUT', 'PATCH', 'DELETE'};
      if (!mutating.contains(request.method)) {
        return inner(request);
      }
      final path = '/${request.url.path}';
      if (_csrfExemptPaths.contains(path)) {
        return inner(request);
      }
      final identity = AcessiliaContext.identityOf(request);
      if (identity == null || !identity.viaCookie) {
        return inner(request);
      }
      final token = request.headers[SessionManager.csrfHeader] ??
          request.url.queryParameters['_csrf'];
      if (!sessions.isValidCsrf(identity.session, token)) {
        return Response(
          403,
          body: jsonEncode({
            'success': false,
            'error': 'csrf_invalid',
            'message': 'Token CSRF ausente ou inválido. Recarregue a página.',
          }),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return inner(request);
    };
  };
}

/// Adds `Access-Control-Expose-Headers` entries the client needs (CSRF and
/// pagination headers) while keeping the existing CORS middleware untouched.
Middleware exposeHeaders() {
  return (Handler inner) {
    return (Request request) async {
      final response = await inner(request);
      return response.change(headers: {
        'access-control-expose-headers':
            'x-csrf-token, x-ratelimit-limit, x-ratelimit-remaining, content-disposition',
      });
    };
  };
}
