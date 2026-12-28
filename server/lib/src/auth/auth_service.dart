import '../data/repositories/audit_repository.dart';
import '../data/repositories/user_repository.dart';
import 'password.dart';
import 'password_policy.dart';
import 'sessions.dart';

/// Result of a login attempt, already shaped for the HTTP layer.
class AuthOutcome {
  const AuthOutcome({
    required this.status,
    required this.body,
    this.session,
    this.user,
    this.cookie,
  });

  final int status;
  final Map<String, Object?> body;
  final SessionInfo? session;
  final AppUser? user;

  /// `Set-Cookie` value to emit when the caller is a browser.
  final String? cookie;

  bool get isSuccess => status >= 200 && status < 300;
}

/// Shared login/logout logic for `/api/v1/auth/login`, `/api/v1/actions/login`
/// and the web `/login`, so both token and cookie clients behave identically.
class AuthService {
  AuthService({
    required UserRepository users,
    required SessionManager sessions,
    required AuditRepository audit,
    PasswordHasher hasher = PasswordHasher.defaultHasher,
  }) : _users = users,
       _sessions = sessions,
       _audit = audit,
       _hasher = hasher;

  final UserRepository _users;
  final SessionManager _sessions;
  final AuditRepository _audit;
  final PasswordHasher _hasher;

  /// PHC hash of an unused password, used to keep timing uniform for
  /// unknown e-mails.
  static const String _dummyHash =
      '\$argon2id\$v=19\$m=65536,t=3,p=1\$YWNlc3NpbGlhLWR1bW15LTE2'
      '\$8oVaLS7n1LX1YWKnZNEpHg9fXmCBqbBWQVhIYvP3YTo';

  /// Authenticates [email]/[password].
  ///
  /// When [useCookie] is true a browser session is created and the cookie is
  /// returned in [AuthOutcome.cookie]; otherwise an opaque bearer token is
  /// created for API clients.
  AuthOutcome login({
    required String email,
    required String password,
    bool useCookie = false,
    String? ipAddress,
    String? userAgent,
  }) {
    final normalizedEmail = email.trim().toLowerCase();
    // Teto generoso só contra abuso: senhas antigas (pré-política)
    // continuam entrando, corpo gigante não vira custo de Argon2.
    if (password.runes.length > 1024) {
      return const AuthOutcome(
        status: 401,
        body: {
          'success': false,
          'error': 'invalid_credentials',
          'message': 'E-mail ou senha inválidos.',
        },
      );
    }
    if (normalizedEmail.isEmpty || password.isEmpty) {
      return const AuthOutcome(
        status: 400,
        body: {
          'success': false,
          'error': 'missing_credentials',
          'message': 'Informe e-mail e senha.',
        },
      );
    }

    final user = _users.findByEmail(normalizedEmail);
    if (user == null) {
      // Spend the same time as a real verification to avoid user enumeration.
      _hasher.verify(password, _dummyHash);
      _audit.add(
        action: 'LOGIN_FAILED',
        resource: 'auth',
        ipAddress: ipAddress,
        userAgent: userAgent,
        details: {'email': normalizedEmail, 'reason': 'user_not_found'},
      );
      return const AuthOutcome(
        status: 401,
        body: {
          'success': false,
          'error': 'invalid_credentials',
          'message': 'E-mail ou senha inválidos.',
        },
      );
    }

    if (!user.isActive) {
      _audit.add(
        userId: user.id,
        action: 'LOGIN_BLOCKED',
        resource: 'auth',
        ipAddress: ipAddress,
        userAgent: userAgent,
        details: {'status': user.status},
      );
      return AuthOutcome(
        status: 403,
        body: {
          'success': false,
          'error': 'account_inactive',
          'message': user.status == 'BLOCKED'
              ? 'Conta bloqueada. Procure a gestão de acessibilidade.'
              : 'Conta inativa. Procure a secretaria acadêmica.',
        },
      );
    }

    if (user.isLocked) {
      final retryAfter = user.lockedUntil!.difference(DateTime.now().toUtc());
      _audit.add(
        userId: user.id,
        action: 'LOGIN_BLOCKED',
        resource: 'auth',
        ipAddress: ipAddress,
        userAgent: userAgent,
        details: {
          'reason': 'locked',
          'retryAfterSeconds': retryAfter.inSeconds,
        },
      );
      return AuthOutcome(
        status: 423,
        body: {
          'success': false,
          'error': 'account_locked',
          'message':
              'Muitas tentativas. Tente novamente em '
              '${(retryAfter.inSeconds / 60).ceil()} minuto(s).',
          'retryAfterSeconds': retryAfter.inSeconds,
        },
      );
    }

    if (!_hasher.verify(password, user.passwordHash)) {
      final lockedUntil = _users.recordFailedLogin(user.id);
      _audit.add(
        userId: user.id,
        action: 'LOGIN_FAILED',
        resource: 'auth',
        ipAddress: ipAddress,
        userAgent: userAgent,
        details: {'reason': 'invalid_password'},
      );
      if (lockedUntil != null) {
        return AuthOutcome(
          status: 423,
          body: {
            'success': false,
            'error': 'account_locked',
            'message': 'Conta bloqueada por 15 minutos após várias tentativas.',
            'retryAfterSeconds': lockedUntil
                .difference(DateTime.now().toUtc())
                .inSeconds,
          },
        );
      }
      return const AuthOutcome(
        status: 401,
        body: {
          'success': false,
          'error': 'invalid_credentials',
          'message': 'E-mail ou senha inválidos.',
        },
      );
    }

    _users.recordSuccessfulLogin(user.id);
    if (_hasher.needsRehash(user.passwordHash)) {
      _users.updatePassword(user.id, _hasher.hash(password));
    }
    _sessions.cleanupExpired();

    final session = _sessions.create(user.id, isBearer: !useCookie);
    _audit.add(
      userId: user.id,
      action: 'LOGIN_SUCCESS',
      resource: 'auth',
      ipAddress: ipAddress,
      userAgent: userAgent,
      details: {'method': useCookie ? 'cookie' : 'bearer'},
    );

    final refreshed = _users.findById(user.id) ?? user;
    return AuthOutcome(
      status: 200,
      body: {
        'success': true,
        'user': refreshed.toJson(),
        'token': session.isBearer ? session.id : null,
        'csrfToken': session.csrfToken,
        'expiresAt': session.expiresAt.toIso8601String(),
        'method': useCookie ? 'cookie' : 'bearer',
      },
      session: session,
      user: refreshed,
      cookie: useCookie ? _sessions.cookieHeader(session) : null,
    );
  }

  /// Revokes [session]; returns the outcome for the HTTP layer.
  Map<String, Object?> logout(
    SessionInfo session, {
    String? ipAddress,
    String? userAgent,
  }) {
    _sessions.delete(session.id);
    _audit.add(
      userId: session.userId,
      action: 'LOGOUT',
      resource: 'auth',
      ipAddress: ipAddress,
      userAgent: userAgent,
    );
    return {'success': true, 'message': 'Sessão encerrada.'};
  }

  /// Troca de senha self-service (etapa 11): exige a senha atual,
  /// aplica a [PasswordPolicy], recusa repetir a atual e revoga
  /// todas as OUTRAS sessões do usuário (a sessão que provou a
  /// senha atual continua). Senha atual errada conta para o mesmo
  /// bloqueio de tentativas do login e fica auditada — sem nunca
  /// gravar senha alguma na auditoria.
  AuthOutcome changePassword({
    required SessionInfo session,
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
    String? ipAddress,
    String? userAgent,
  }) {
    AuthOutcome fail(
      int status,
      String error,
      String message, [
      Map<String, Object?> extra = const {},
    ]) => AuthOutcome(
      status: status,
      body: {
        'success': false,
        'ok': false,
        'error': error,
        'message': message,
        ...extra,
      },
    );

    final user = _users.findById(session.userId);
    if (user == null || !user.isActive) {
      return fail(401, 'unauthorized', 'Autenticação necessária.');
    }
    if (currentPassword.isEmpty ||
        newPassword.isEmpty ||
        confirmPassword.isEmpty) {
      return fail(
        400,
        'missing_password_fields',
        'Informe a senha atual, a nova senha e a confirmação.',
      );
    }
    if (newPassword != confirmPassword) {
      return fail(
        400,
        'password_confirmation_mismatch',
        'A confirmação não é igual à nova senha. Confira e tente de novo.',
        {'field': 'confirmPassword'},
      );
    }
    if (user.isLocked) {
      final retryAfter = user.lockedUntil!.difference(DateTime.now().toUtc());
      return fail(
        423,
        'account_locked',
        'Muitas tentativas. Tente novamente em '
            '${(retryAfter.inSeconds / 60).ceil()} minuto(s).',
        {'retryAfterSeconds': retryAfter.inSeconds},
      );
    }
    if (!_hasher.verify(currentPassword, user.passwordHash)) {
      final lockedUntil = _users.recordFailedLogin(user.id);
      _audit.add(
        userId: user.id,
        action: 'PASSWORD_CHANGE_FAILED',
        resource: 'auth',
        ipAddress: ipAddress,
        userAgent: userAgent,
        details: {'reason': 'invalid_current_password'},
      );
      if (lockedUntil != null) {
        return fail(
          423,
          'account_locked',
          'Conta bloqueada por 15 minutos após várias tentativas.',
          {
            'retryAfterSeconds': lockedUntil
                .difference(DateTime.now().toUtc())
                .inSeconds,
          },
        );
      }
      return fail(
        401,
        'invalid_current_password',
        'A senha atual não confere. Confira e tente de novo.',
        {'field': 'currentPassword'},
      );
    }
    if (newPassword == currentPassword) {
      return fail(
        400,
        'password_unchanged',
        'A nova senha precisa ser diferente da senha atual.',
        {'field': 'newPassword'},
      );
    }
    final errors = const PasswordPolicy().validate(
      newPassword,
      email: user.email,
      name: user.name,
    );
    if (errors.isNotEmpty) {
      return fail(400, 'weak_password', errors.first, {
        'field': 'newPassword',
        'errors': errors,
        'policy': PasswordPolicy.description,
      });
    }
    _users.updatePassword(user.id, _hasher.hash(newPassword));
    final revoked = _sessions.deleteForUserExcept(user.id, session.id);
    _audit.add(
      userId: user.id,
      action: 'PASSWORD_CHANGED',
      resource: 'auth',
      ipAddress: ipAddress,
      userAgent: userAgent,
      details: {'revokedSessions': revoked},
    );
    return AuthOutcome(
      status: 200,
      body: {
        'success': true,
        'ok': true,
        'message':
            'Senha alterada com sucesso. '
            'As outras sessões da sua conta foram encerradas.',
        'revokedSessions': revoked,
      },
    );
  }
}
