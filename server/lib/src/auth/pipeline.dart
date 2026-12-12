import 'package:shelf/shelf.dart';

import '../data/repositories/user_repository.dart';
import 'middleware.dart';
import 'rate_limiter.dart';
import 'sessions.dart';

/// Composes the security/auth middleware stack used by the real server and by
/// integration tests, so both exercise the same CSRF/rate-limit behaviour.
Handler buildAcessiliaPipeline({
  required Handler inner,
  required UserRepository users,
  required SessionManager sessions,
  RateLimiter? rateLimiter,
  int maxBodyBytes = 1024 * 1024,
}) {
  return const Pipeline()
      .addMiddleware(securityHeaders())
      .addMiddleware(exposeHeaders())
      .addMiddleware(bodyLimit(maxBytes: maxBodyBytes))
      .addMiddleware(rateLimit(rateLimiter ?? RateLimiter()))
      .addMiddleware(identity(users: users, sessions: sessions))
      .addMiddleware(csrf(sessions: sessions))
      .addHandler(inner);
}
