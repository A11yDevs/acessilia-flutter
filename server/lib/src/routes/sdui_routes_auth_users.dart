part of 'sdui_routes.dart';

// Rotas de autenticação, páginas de login/recuperação e usuários/preferências.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

// Rotas de autenticação, páginas de login/recuperação e usuários/preferências.
void _registerAuthUserRoutes(_SduiContext c) {
  final router = c.router;
  final users = c.users;
  final audit = c.audit;
  final hasher = c.hasher;
  final sessions = c.sessions;
  final authService = c.authService;
  final monitoring = c.monitoring;
  final passwordRejection = c.passwordRejection;
  final preHashedRejection = c.preHashedRejection;
  final plausibleEmail = c.plausibleEmail;
  final unknownRoleCodes = c.unknownRoleCodes;
  final unknownRolesRejection = c.unknownRolesRejection;
  final authResponse = c.authResponse;
  final performLogin = c.performLogin;

  // --- Acessilia Backend Endpoints (espelhando acessilia-ufg) ---

  // Autenticação e usuários

  router.post('/api/v1/auth/login', (Request request) async {
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'ok': false,
        'error': 'Dados inválidos ou vazios.',
      });
    }

    final email = _stringValue(data, 'email')?.trim() ?? '';
    if (email.isEmpty ||
        !email.contains('@') ||
        (_stringValue(data, 'password') ?? '').isEmpty) {
      return _jsonResponse(422, <String, dynamic>{
        'ok': false,
        'message': 'Informe um e-mail e uma senha válidos.',
      });
    }

    return authResponse(performLogin(request, data, useCookie: false));
  });

  router.post('/api/v1/auth/logout', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Sessão não encontrada.',
      });
    }
    final body = authService.logout(
      identity.session,
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
    );
    return _jsonResponse(200, body);
  });

  // Troca de senha self-service (etapa 11): prova a senha atual,
  // aplica a política e revoga as outras sessões. Cookie exige
  // CSRF pelo middleware; bearer é isento como nas demais mutações.
  router.post('/api/v1/auth/change-password', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_body',
        'message': 'Dados inválidos ou vazios.',
      });
    }
    final outcome = authService.changePassword(
      session: identity.session,
      currentPassword: _stringValue(data, 'currentPassword') ?? '',
      newPassword: _stringValue(data, 'newPassword') ?? '',
      confirmPassword: _stringValue(data, 'confirmPassword') ?? '',
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
    );
    return _jsonResponse(outcome.status, outcome.body)
        .change(headers: const {'cache-control': 'no-store'});
  });

  // Web login/logout used by the browser-facing shell (cookie session + CSRF).

  router.get('/login', (Request request) {
    final status = request.url.queryParameters['status'];
    final error = request.url.queryParameters['error'];
    // The e-mail typed before a failed attempt comes back filled
    // in, so the person only retypes the password. Only a
    // plausible, short address is reflected, always escaped.
    final rawEmail = request.url.queryParameters['email']?.trim() ?? '';
    final preservedEmail =
        rawEmail.length <= 254 &&
            RegExp(r'^[^@\s<>"]+@[^@\s<>"]+$').hasMatch(rawEmail)
        ? rawEmail
        : '';
    final emailValue = preservedEmail
        .replaceAll('&', '&amp;')
        .replaceAll('"', '&quot;')
        .replaceAll('<', '&lt;');
    // Which field is wrong, when the server can tell without leaking
    // whether the account exists: a malformed e-mail or an empty
    // password is a field error; a credential mismatch stays generic
    // ('invalid'), so neither field is singled out as aria-invalid.
    final errorField = switch (error) {
      'email' => 'email',
      'password' => 'password',
      _ => null,
    };
    final hasError = errorField != null || error == 'invalid';
    final errorText = switch (error) {
      'email' => 'Informe um e-mail válido.',
      'password' => 'Informe a sua senha.',
      _ =>
        'E-mail ou senha inválidos. '
            'Confira os dois campos e tente novamente.',
    };
    final message = status == 'ok'
        ? '<p role="status">Login realizado. O aplicativo Flutter continua a '
              'navegação via SDUI.</p>'
        : hasError
        ? '<p role="alert" id="login-error" tabindex="-1">$errorText</p>'
        : '';
    // aria-invalid only on the field that is actually wrong; the
    // generic credential error is described by both fields instead.
    String fieldAttrs(String field) {
      if (!hasError) return '';
      final invalid = errorField == field ? ' aria-invalid="true"' : '';
      final describedBy = errorField == null || errorField == field
          ? ' aria-describedby="login-error"'
          : '';
      // Single focus target on error: the script below moves focus
      // to the error summary itself. No `autofocus` on a field as
      // well — two competing focus moves make screen readers
      // announce the error twice / land in the wrong place.
      return '$invalid$describedBy';
    }

    return Response.ok(
      '''<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Entrar — Acessília</title>
  <style>
    *, *::before, *::after { box-sizing: border-box; }
    body { font-family: system-ui, sans-serif; background: #f7f7f5; color: #1b1b1b;
      display: grid; place-items: center; min-height: 100vh; margin: 0; }
    main { background: #fff; padding: 2rem; border-radius: .75rem; max-width: 26rem;
      width: 100%; box-shadow: 0 4px 24px rgba(0,0,0,.08); }
    label, input, button { display: block; width: 100%; font-size: 1rem; }
    input { padding: .65rem; margin: .35rem 0 1rem; border: 1px solid #767676;
      border-radius: .4rem; box-sizing: border-box; }
    button { padding: .75rem; border: 0; border-radius: .4rem; background: #0b5cad;
      color: #fff; font-weight: 600; cursor: pointer; }
    /* #b45309 on the white card is 5.02:1 (WCAG 1.4.11 needs 3:1);
       the previous pale amber outline was only 1.64:1. */
    button:focus-visible, input:focus-visible, a:focus-visible {
      outline: 3px solid #b45309; outline-offset: 2px; }
    .show-password { display: flex; align-items: center; gap: .5rem;
      margin: 0 0 1rem; }
    .show-password input { width: auto; margin: 0; }
    .show-password label { width: auto; }
    .recovery { margin: 1rem 0 0; }
    a { color: #0b5cad; }
  </style>
</head>
<body>
  <main>
    <h1>Entrar na sua conta</h1>
    $message
    <form method="post" action="${_loginUrl(request)}">
      <label for="email">E-mail institucional</label>
      <input id="email" name="email" type="email" autocomplete="username" required value="$emailValue"${fieldAttrs('email')}>
      <label for="password">Senha</label>
      <input id="password" name="password" type="password"
        autocomplete="current-password" required${fieldAttrs('password')}>
      <div class="show-password">
        <input id="show-password" type="checkbox">
        <label for="show-password">Mostrar senha</label>
      </div>
      <button type="submit">Entrar</button>
    </form>
    <p class="recovery"><a href="${_siblingUrl(request, 'recuperar-senha')}">Esqueci minha senha</a></p>
  </main>
  <script>
    document.getElementById('show-password')
      .addEventListener('change', function () {
        document.getElementById('password').type =
          this.checked ? 'text' : 'password';
      });
  </script>
${hasError ? '  <script>document.getElementById(\'login-error\').focus();</script>\n' : ''}</body>
</html>''',
      headers: const {
        'content-type': 'text/html; charset=utf-8',
        'cache-control': 'no-store',
      },
    );
  });

  // Password recovery: there is no self-service reset (no e-mail
  // flow); an administrator resets the password. Say so honestly
  // instead of linking to a dead end.
  router.get('/recuperar-senha', (Request request) {
    // Clickable contact when the deployment provides one: the
    // ACESSILIA_SUPPORT_EMAIL environment variable, or a
    // `support_email` row in system_config. Without either, link
    // the project site named in the OpenAPI contact — never invent
    // an address.
    String? supportEmail = Platform.environment['ACESSILIA_SUPPORT_EMAIL']
        ?.trim();
    if (supportEmail == null || supportEmail.isEmpty) {
      try {
        supportEmail =
            monitoring.getConfig('support_email')?.value.trim() ??
            monitoring.getConfig('supportEmail')?.value.trim();
      } catch (_) {
        supportEmail = null; // table may not exist in old databases
      }
    }
    final hasSupportEmail =
        supportEmail != null &&
        RegExp(r'^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$').hasMatch(supportEmail);
    final contact = hasSupportEmail
        ? '<p>Você pode pedir a redefinição pelo e-mail '
              '<a href="mailto:$supportEmail'
              '?subject=${Uri.encodeQueryComponent('Redefinição de senha — Acessília')}'
              '&body=${Uri.encodeQueryComponent('Olá, preciso redefinir a minha senha da Acessília. Meu e-mail institucional é: ')}'
              '">$supportEmail</a> — o link já abre a mensagem '
              'com o assunto preenchido.</p>'
        : '<p>Você também pode falar com o projeto pelo site '
              '<a href="https://acessilia.org">acessilia.org</a>.</p>';
    return Response.ok(
      '''<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Recuperar senha — Acessília</title>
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
    ol { padding-left: 1.25rem; }
  </style>
</head>
<body>
  <main>
    <h1>Esqueci minha senha</h1>
    <p>A Acessília ainda não tem recuperação de senha automática
      por e-mail. A redefinição é feita pela administração:</p>
    <ol>
      <li>Peça a redefinição à administração do sistema ou à
        coordenação do seu curso, informando o seu e-mail
        institucional.</li>
      <li>Você recebe uma senha temporária.</li>
      <li>Entre com a senha temporária e troque a senha em
        Preferências de Acessibilidade, na seção Senha.</li>
    </ol>
    $contact
    <p><a href="${_loginUrl(request)}">Voltar para a página de entrada</a></p>
  </main>
</body>
</html>''',
      headers: const {
        'content-type': 'text/html; charset=utf-8',
        'cache-control': 'no-store',
      },
    );
  });

  router.post('/login', (Request request) async {
    final isForm = (request.headers['content-type'] ?? '')
        .toLowerCase()
        .contains('application/x-www-form-urlencoded');
    Map<String, dynamic> data;
    if (isForm) {
      final raw = await request.readAsString();
      data = Map<String, dynamic>.from(Uri.splitQueryString(raw));
    } else {
      data = await _readJsonObject(request) ?? const {};
    }

    if (isForm) {
      // Field errors the browser form should have caught (no-JS or
      // bypassed validation): point aria-invalid at that one field.
      // A credential mismatch below stays generic on purpose, so the
      // response never reveals whether the account exists.
      final email = _stringValue(data, 'email')?.trim() ?? '';
      final password = _stringValue(data, 'password') ?? '';
      final fieldError = !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
          ? 'email'
          : password.isEmpty
          ? 'password'
          : null;
      if (fieldError != null) {
        final back = email.isEmpty
            ? '?error=$fieldError'
            : '?error=$fieldError&email=${Uri.encodeQueryComponent(email)}';
        return Response.found(_loginUrl(request, back));
      }
    }
    final outcome = performLogin(request, data, useCookie: true);
    if (!isForm) {
      return authResponse(outcome);
    }
    if (!outcome.isSuccess) {
      final email = _stringValue(data, 'email')?.trim() ?? '';
      final back = email.isEmpty
          ? '?error=invalid'
          : '?error=invalid&email=${Uri.encodeQueryComponent(email)}';
      return Response.found(
        _loginUrl(request, back),
        headers: {if (outcome.cookie != null) 'set-cookie': outcome.cookie!},
      );
    }
    return Response.found(
      _loginUrl(request, '?status=ok'),
      headers: {if (outcome.cookie != null) 'set-cookie': outcome.cookie!},
    );
  });

  router.post('/logout', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity != null) {
      authService.logout(
        identity.session,
        ipAddress: clientIp(request),
        userAgent: request.headers['user-agent'],
      );
    }
    final wantsHtml = (request.headers['accept'] ?? '').contains('text/html');
    if (wantsHtml) {
      return Response.found(
        _loginUrl(request),
        headers: {'set-cookie': sessions.clearCookieHeader()},
      );
    }
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'message': 'Sessão encerrada.',
    }).change(headers: {'set-cookie': sessions.clearCookieHeader()});
  });

  router.get('/api/v1/auth/me', (Request request) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    final user = identity.user;
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'userId': user.id.toString(),
      'name': user.name,
      'email': user.email,
      'role': user.roles.isNotEmpty ? user.roles.first : 'ALUNO',
      'csrfToken': identity.session.csrfToken,
      'user': user.toJson(),
    });
  });

  router.get('/api/v1/usuarios', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.visualizar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }
    final userList = users.list();
    return _jsonResponse(200, <String, dynamic>{
      'users': userList.map((u) => u.toJson()).toList(),
    });
  });

  router.post('/api/v1/usuarios', (Request request) async {
    final identity = AcessiliaContext.identityOf(request);
    if (identity?.user.can('usuarios.criar') != true) {
      return _jsonResponse(403, <String, dynamic>{
        'error': 'Você não tem permissão para fazer isso.',
      });
    }

    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }
    final preHashed = preHashedRejection(data);
    if (preHashed != null) return preHashed;

    // Etapa 11: antes esta rota gravava o literal 'hashed_password'
    // e a função inexistente DISCENTE — usuário criado nunca logava.
    // Agora exige senha de verdade (política + Argon2id no servidor)
    // e função existente; DISCENTE/ESTUDANTE normalizam para ALUNO.
    final name = (_stringValue(data, 'name') ?? '').trim();
    final email = (_stringValue(data, 'email') ?? '').trim().toLowerCase();
    final password = _stringValue(data, 'password') ?? '';
    final roleCodes = _roleCodesValue(<String, dynamic>{
      'roleCodes': data['roleCodes'] ?? data['roleCode'] ?? 'ALUNO',
    });
    if (name.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe o nome do usuário.',
        'field': 'name',
      });
    }
    if (!plausibleEmail(email)) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe um e-mail válido.',
        'field': 'email',
      });
    }
    if (roleCodes.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': 'Informe a função do usuário.',
        'field': 'roleCodes',
      });
    }
    final unknown = unknownRoleCodes(roleCodes);
    if (unknown.isNotEmpty) return unknownRolesRejection(unknown);
    final weak = passwordRejection(password, email: email, name: name);
    if (weak != null) return weak;
    if (users.findByEmail(email) != null) {
      return _jsonResponse(409, <String, dynamic>{
        'success': false,
        'error': 'email_already_exists',
        'message': 'Já existe um usuário com esse e-mail.',
        'field': 'email',
      });
    }
    try {
      final userId = users.create(
        name: name,
        email: email,
        passwordHash: hasher.hash(password),
        roles: roleCodes,
      );
      audit.add(
        userId: identity!.user.id,
        action: 'USER_CREATED',
        resource: 'users',
        resourceId: userId,
        ipAddress: clientIp(request),
        userAgent: request.headers['user-agent'],
        details: {'roles': roleCodes},
      );
      return _jsonResponse(201, <String, dynamic>{
        'success': true,
        'id': userId,
        'userId': userId.toString(),
        'name': name,
        'email': email,
        'role': roleCodes.first,
        'roles': roleCodes,
      });
    } catch (_) {
      return _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'invalid_params',
        'message': 'Não foi possível criar o usuário. Confira os dados.',
      });
    }
  });

  // Preferências

  router.get('/api/v1/usuarios/preferencias', (Request request) async {
    // Preferências são sempre as do usuário autenticado: sem sessão
    // é 401 e um userId de outra pessoa é 403 (IDOR), nunca leitura
    // da preferência alheia.
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    final requestedId = int.tryParse(
      request.url.queryParameters['userId'] ?? '',
    );
    if (requestedId != null && requestedId != identity.user.id) {
      return _jsonResponse(403, <String, dynamic>{
        'success': false,
        'error': 'forbidden',
        'message': 'Você só pode ver as suas próprias preferências.',
      });
    }
    return _jsonResponse(200, users.getPreferences(identity.user.id));
  });

  router.post('/api/v1/usuarios/preferencias', (Request request) async {
    // Idem ao GET: grava só nas preferências do usuário autenticado.
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    final data = await _readJsonObject(request);
    if (data == null) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Dados inválidos ou vazios.',
      });
    }
    final requestedId =
        int.tryParse(request.url.queryParameters['userId'] ?? '') ??
        _intValue(data, 'userId');
    if (requestedId != null && requestedId != identity.user.id) {
      return _jsonResponse(403, <String, dynamic>{
        'success': false,
        'error': 'forbidden',
        'message': 'Você só pode alterar as suas próprias preferências.',
      });
    }
    users.savePreferences(identity.user.id, data);
    return _jsonResponse(200, <String, dynamic>{
      'success': true,
      'preferences': users.getPreferences(identity.user.id),
    });
  });
}
