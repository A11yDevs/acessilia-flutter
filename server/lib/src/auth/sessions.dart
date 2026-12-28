import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

/// A server-side session/token record.
class SessionInfo {
  SessionInfo({
    required this.id,
    required this.userId,
    required this.csrfToken,
    required this.isBearer,
    required this.expiresAt,
  });

  final String id;
  final int userId;
  final String csrfToken;
  final bool isBearer;
  final DateTime expiresAt;

  bool get isExpired => expiresAt.isBefore(DateTime.now().toUtc());
}

/// Persists cookie sessions and bearer tokens in the `sessions` table, as the
/// `acessilia-ufg` project does with `@fastify/session` + SQLite.
///
/// A browser session lives in the `acessilia_session` cookie; API clients get
/// an opaque bearer token. Both carry a per-session CSRF token.
class SessionManager {
  SessionManager(
    this._db, {
    this.sessionTtl = const Duration(hours: 8),
    this.bearerTtl = const Duration(hours: 24),
    this.cookieName = 'acessilia_session',
    this.secureCookies = false,
  });

  final Database _db;
  final Duration sessionTtl;
  final Duration bearerTtl;
  final String cookieName;

  /// Set to true behind HTTPS so the cookie carries the `Secure` flag.
  final bool secureCookies;

  static const String csrfHeader = 'x-csrf-token';

  SessionInfo create(int userId, {bool isBearer = false}) {
    final ttl = isBearer ? bearerTtl : sessionTtl;
    final expiresAt = DateTime.now().toUtc().add(ttl);
    final id = _randomToken(32);
    final csrfToken = _randomToken(32);
    _db.execute(
      'INSERT INTO sessions (sessionId, sessionData, expiresAt) VALUES (?, ?, ?)',
      [
        id,
        jsonEncode({
          'userId': userId,
          'csrfToken': csrfToken,
          'kind': isBearer ? 'bearer' : 'session',
        }),
        expiresAt.millisecondsSinceEpoch,
      ],
    );
    return SessionInfo(
      id: id,
      userId: userId,
      csrfToken: csrfToken,
      isBearer: isBearer,
      expiresAt: expiresAt,
    );
  }

  SessionInfo? find(String id) {
    final rows = _db.select(
      'SELECT sessionId, sessionData, expiresAt FROM sessions '
      'WHERE sessionId = ?',
      [id],
    );
    if (rows.isEmpty) {
      return null;
    }
    final row = rows.first;
    final expiresAt = DateTime.fromMillisecondsSinceEpoch(
      row['expiresAt'] as int,
      isUtc: true,
    );
    if (expiresAt.isBefore(DateTime.now().toUtc())) {
      delete(id);
      return null;
    }
    try {
      final data =
          jsonDecode(row['sessionData'] as String) as Map<String, dynamic>;
      return SessionInfo(
        id: id,
        userId: data['userId'] as int,
        csrfToken: (data['csrfToken'] as String?) ?? '',
        isBearer: data['kind'] == 'bearer',
        expiresAt: expiresAt,
      );
    } catch (_) {
      delete(id);
      return null;
    }
  }

  void delete(String id) {
    _db.execute('DELETE FROM sessions WHERE sessionId = ?', [id]);
  }

  /// Revoga todas as sessões de [userId] e devolve quantas caíram.
  /// Linhas corrompidas também são removidas (não autenticam ninguém).
  int deleteForUser(int userId) => _deleteForUser(userId);

  /// Revoga as OUTRAS sessões de [userId], mantendo [keepSessionId]:
  /// é o comportamento da troca de senha self-service — quem acabou
  /// de provar a senha atual continua dentro, qualquer outra sessão
  /// (inclusive uma roubada) cai na hora.
  int deleteForUserExcept(int userId, String keepSessionId) =>
      _deleteForUser(userId, keepSessionId: keepSessionId);

  int _deleteForUser(int userId, {String? keepSessionId}) {
    var deleted = 0;
    final rows = _db.select('SELECT sessionId, sessionData FROM sessions');
    for (final row in rows) {
      final sessionId = row['sessionId'] as String;
      if (sessionId == keepSessionId) continue;
      var remove = false;
      try {
        final data =
            jsonDecode(row['sessionData'] as String) as Map<String, dynamic>;
        remove = data['userId'] == userId;
      } catch (_) {
        remove = true;
      }
      if (remove) {
        delete(sessionId);
        deleted++;
      }
    }
    return deleted;
  }

  void cleanupExpired() {
    _db.execute('DELETE FROM sessions WHERE expiresAt < ?', [
      DateTime.now().toUtc().millisecondsSinceEpoch,
    ]);
  }

  bool isValidCsrf(SessionInfo session, String? token) {
    if (token == null || token.isEmpty || session.csrfToken.isEmpty) {
      return false;
    }
    return _constantTimeEquals(session.csrfToken, token);
  }

  String cookieHeader(SessionInfo session) {
    final maxAge = session.expiresAt
        .difference(DateTime.now().toUtc())
        .inSeconds;
    final parts = <String>[
      '$cookieName=${session.id}',
      'Path=/',
      'HttpOnly',
      'SameSite=Lax',
      'Max-Age=${maxAge < 0 ? 0 : maxAge}',
      if (secureCookies) 'Secure',
    ];
    return parts.join('; ');
  }

  String clearCookieHeader() => [
    '$cookieName=',
    'Path=/',
    'HttpOnly',
    'SameSite=Lax',
    'Max-Age=0',
    if (secureCookies) 'Secure',
  ].join('; ');

  static Map<String, String> parseCookies(String? header) {
    if (header == null || header.isEmpty) {
      return const {};
    }
    final cookies = <String, String>{};
    for (final part in header.split(';')) {
      final separator = part.indexOf('=');
      if (separator <= 0) {
        continue;
      }
      final name = part.substring(0, separator).trim();
      final value = part.substring(separator + 1).trim();
      if (name.isNotEmpty) {
        cookies[name] = value;
      }
    }
    return cookies;
  }

  static String _randomToken(int bytes) {
    final random = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < bytes; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
