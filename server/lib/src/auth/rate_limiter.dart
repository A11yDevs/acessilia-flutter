import 'dart:collection';

/// Outcome of a rate-limit check.
class RateLimitResult {
  const RateLimitResult({
    required this.allowed,
    required this.remaining,
    required this.retryAfter,
  });

  final bool allowed;
  final int remaining;

  /// Time until the oldest hit leaves the window (zero when allowed).
  final Duration retryAfter;
}

/// In-memory sliding-window rate limiter, equivalent to
/// `@fastify/rate-limit` (100 requests/minute by default in `acessilia-ufg`).
///
/// The server is a single process, so an in-memory window is enough; the
/// login lockout itself is persisted in the `users` table.
class RateLimiter {
  RateLimiter({this.limit = 100, this.window = const Duration(minutes: 1)});

  final int limit;
  final Duration window;

  final Map<String, Queue<DateTime>> _hits = {};
  DateTime _lastCleanup = DateTime.now().toUtc();

  RateLimitResult check(String key, {DateTime? now}) {
    final current = (now ?? DateTime.now().toUtc());
    _maybeCleanup(current);

    final queue = _hits.putIfAbsent(key, () => Queue<DateTime>());
    final cutoff = current.subtract(window);
    while (queue.isNotEmpty && queue.first.isBefore(cutoff)) {
      queue.removeFirst();
    }

    if (queue.length >= limit) {
      final retryAfter = window - current.difference(queue.first);
      return RateLimitResult(
        allowed: false,
        remaining: 0,
        retryAfter: retryAfter.isNegative ? Duration.zero : retryAfter,
      );
    }

    queue.add(current);
    return RateLimitResult(
      allowed: true,
      remaining: limit - queue.length,
      retryAfter: Duration.zero,
    );
  }

  void reset(String key) => _hits.remove(key);

  void _maybeCleanup(DateTime now) {
    if (now.difference(_lastCleanup) < const Duration(minutes: 5)) {
      return;
    }
    _lastCleanup = now;
    final cutoff = now.subtract(window * 2);
    _hits.removeWhere((_, queue) {
      while (queue.isNotEmpty && queue.first.isBefore(cutoff)) {
        queue.removeFirst();
      }
      return queue.isEmpty;
    });
  }
}
