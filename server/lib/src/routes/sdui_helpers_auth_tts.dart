part of 'sdui_routes.dart';

// Helpers de senha/auth/TTS das rotas SDUI.
// Etapa 12: extraído de sdui_routes.dart sem mudar comportamento
// (mesma biblioteca via part; ordem de registro das rotas preservada
// em createSduiRouter).

extension _SduiAuthTtsHelpers on _SduiContext {
  // --- Etapa 11: contrato e senha ---
  // Toda definição de senha passa pela mesma política, e hash
  // pré-calculado pelo cliente nunca é aceito: quem define a senha
  // manda a senha (TLS), o servidor hasheia com Argon2id. Aceitar
  // `passwordHash` permitia plantar hash com parâmetros absurdos
  // (DoS no login) ou hash de senha conhecida.
  Response? passwordRejection(
    String password, {
    String? email,
    String? name,
    String field = 'password',
  }) {
    final errors = const PasswordPolicy().validate(
      password,
      email: email,
      name: name,
    );
    if (errors.isEmpty) return null;
    return _jsonResponse(400, <String, dynamic>{
      'success': false,
      'error': 'weak_password',
      'message': errors.first,
      'field': field,
      'errors': errors,
      'policy': PasswordPolicy.description,
    });
  }

  Response? preHashedRejection(Map<String, dynamic> data) {
    if (!data.containsKey('passwordHash')) return null;
    return _jsonResponse(400, <String, dynamic>{
      'success': false,
      'error': 'password_hash_not_accepted',
      'message':
          'Envie a senha no campo password. Hash pré-calculado '
          'não é aceito.',
      'field': 'password',
    });
  }

  bool plausibleEmail(String email) =>
      email.length <= 254 &&
      RegExp(r'^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$').hasMatch(email);

  /// Códigos de função que não existem no banco. Criar usuário com
  /// função fantasma gerava conta que entra sem permissão nenhuma
  /// (o bug do `DISCENTE` literal); agora é erro de contrato.
  List<String> unknownRoleCodes(List<String> codes) {
    if (codes.isEmpty) return const [];
    final known = db.db
        .select('SELECT code FROM roles')
        .map((row) => row['code'] as String)
        .toSet();
    return codes.where((code) => !known.contains(code)).toList();
  }

  Response unknownRolesRejection(List<String> unknown) =>
      _jsonResponse(400, <String, dynamic>{
        'success': false,
        'error': 'unknown_role',
        'message':
            'Função não encontrada: ${unknown.join(', ')}. '
            'Confira o código da função.',
        'field': 'roleCodes',
        'unknownRoles': unknown,
      });

  /// Helper para dividir HTML em chunks de texto para TTS (portado do JSON store).
  List<Map<String, dynamic>> createTtsChunksFromHtml(String html) {
    final stripped = html
        .replaceAll(RegExp(r'<[^>]+>'), '\n')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    return List<Map<String, dynamic>>.generate(stripped.length, (index) {
      return <String, dynamic>{'index': index, 'text': stripped[index]};
    });
  }

  /// Helper: retorna as vozes Piper disponíveis (para compatibilidade RFW).
  List<String> getAvailableVoices() => const <String>[
    'pt_BR-cadu-medium',
    'pt_BR-faber-medium',
  ];

  /// Gate das rotas TTS: síntese consome CPU e o áudio/chunks de um
  /// material expõem o conteúdo dele — nada disso é público.
  /// Retorna a resposta de erro (401 sem sessão, 403 fora do
  /// escopo, 404 material inexistente) ou null se pode seguir.
  /// Com [materialId], aplica o mesmo escopo do detalhe do
  /// material (aluno só em material publicado da turma dele).
  Response? ttsAccessError(Request request, {int? materialId}) {
    final identity = AcessiliaContext.identityOf(request);
    if (identity == null) {
      return _jsonResponse(401, <String, dynamic>{
        'success': false,
        'error': 'unauthorized',
        'message': 'Autenticação necessária.',
      });
    }
    if (!identity.user.can('materiais.visualizar')) {
      return _jsonResponse(403, <String, dynamic>{
        'success': false,
        'error': 'forbidden',
        'message': 'Sem permissão para visualizar materiais',
      });
    }
    if (materialId == null) return null;
    final check = materials.checkScope(
      materialId: materialId,
      userId: identity.user.id,
      users: users,
      requirePublished: identity.user.roles.contains('ALUNO'),
    );
    if (check.allowed) return null;
    if (materials.findById(materialId) == null) {
      return _jsonResponse(404, <String, dynamic>{
        'error': 'Material não encontrado.',
      });
    }
    return _jsonResponse(403, <String, dynamic>{
      'success': false,
      'error': 'forbidden',
      'message': check.reason ?? 'Sem acesso a este material',
    });
  }

  /// Handler compartilhado para síntese de fala (GET e POST).
  Future<Response> handleTtsSynthesize(Request request) async {
    final accessError = ttsAccessError(request);
    if (accessError != null) return accessError;
    String? text;
    String voice = 'pt_BR-cadu-medium';
    double rate = 1.0;

    if (request.method == 'POST') {
      final data = await _readJsonObject(request);
      if (data != null) {
        text = _stringValue(data, 'text');
        voice = _stringValue(data, 'voice') ?? voice;
        rate = double.tryParse(_stringValue(data, 'rate') ?? '1.0') ?? 1.0;
      }
    }
    text ??= request.url.queryParameters['text'];
    voice = request.url.queryParameters['voice'] ?? voice;
    rate =
        double.tryParse(request.url.queryParameters['rate'] ?? '1.0') ?? rate;

    final rawText = (text ?? '').trim();
    if (rawText.isEmpty) {
      return _jsonResponse(400, <String, dynamic>{
        'error': 'Nenhum texto fornecido para síntese.',
      });
    }

    try {
      final wav = await ttsService.synthesizeChunk(
        rawText,
        voice: voice,
        rate: rate,
      );
      return Response(
        200,
        body: wav as List<int>,
        headers: <String, String>{
          'content-type': 'audio/wav',
          'cache-control': 'no-cache',
        },
      );
    } on ArgumentError catch (e) {
      return _jsonResponse(400, <String, dynamic>{'error': e.message});
    } on StateError catch (e) {
      // Mensagens do serviço de TTS são pt-BR e seguras (sem caminho).
      return _jsonResponse(503, <String, dynamic>{'error': e.message});
    } catch (_) {
      return _jsonResponse(500, <String, dynamic>{
        'error': 'Não foi possível sintetizar o áudio agora.',
      });
    }
  }

  Response authResponse(AuthOutcome outcome, {bool clearCookie = false}) {
    final body = <String, dynamic>{...outcome.body};
    final user = outcome.user;
    if (outcome.isSuccess && user != null) {
      body['ok'] = true;
      body['userId'] = user.id.toString();
      body['userName'] = user.name;
      body['email'] = user.email;
      body['role'] = user.roles.isNotEmpty ? user.roles.first : 'ALUNO';
      body['message'] ??= 'Autenticação bem-sucedida.';
    } else {
      body['ok'] = false;
      body['message'] ??= body['error'];
    }
    final headers = <String, String>{
      'cache-control': 'no-store',
      if (outcome.session != null)
        SessionManager.csrfHeader: outcome.session!.csrfToken,
    };
    if (outcome.cookie != null) {
      headers['set-cookie'] = outcome.cookie!;
    }
    if (clearCookie) {
      headers['set-cookie'] = sessions.clearCookieHeader();
    }
    return _jsonResponse(outcome.status, body).change(headers: headers);
  }

  AuthOutcome performLogin(
    Request request,
    Map<String, dynamic> data, {
    required bool useCookie,
  }) {
    final email = _stringValue(data, 'email')?.trim() ?? '';
    final password = _stringValue(data, 'password') ?? '';
    return authService.login(
      email: email,
      password: password,
      useCookie: useCookie,
      ipAddress: clientIp(request),
      userAgent: request.headers['user-agent'],
    );
  }

  // Helper for unauthorized response
  Map<String, dynamic> unauthorizedResponse() => {
    'success': false,
    'error': 'unauthorized',
    'message': 'Autenticação necessária.',
  };
}
