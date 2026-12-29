import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

part 'api_models.dart';

/// Cliente de API para o backend Dart Shelf do Acessilia.
class ApiService {
  ApiService({
    String? baseUrl,
    http.Client? httpClient,
    Future<SharedPreferences> Function()? prefsProvider,
  }) : baseUrl = baseUrl ?? _defaultBaseUrl(),
       _httpClient = httpClient ?? http.Client(),
       _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  /// Chave do token de sessão no SharedPreferences. Compartilhada com
  /// o RfwRepository, que precisa mandar o mesmo Bearer ao buscar
  /// telas SDUI protegidas.
  static const tokenPrefsKey = 'acessilia_api_token';
  static const _tokenKey = tokenPrefsKey;
  static const _userIdKey = 'acessilia_user_id';

  final String baseUrl;
  final http.Client _httpClient;
  final Future<SharedPreferences> Function() _prefsProvider;

  static String _defaultBaseUrl() {
    const defined = String.fromEnvironment('SDUI_BASE_URL');
    if (defined.isNotEmpty) return defined;
    // Default to production URL for all platforms (Android, iOS, Desktop, Web)
    // Use --dart-define=SDUI_BASE_URL=http://10.0.2.2:8080 for Android emulator development
    return 'https://www.acessilia3.inf.ufg.br/app';
  }

  void dispose() {
    _httpClient.close();
  }

  Future<SharedPreferences> _getPrefs() => _prefsProvider();

  /// Retorna o token JWT armazenado, se houver.
  Future<String?> getToken() async {
    final prefs = await _getPrefs();
    return prefs.getString(_tokenKey);
  }

  /// Armazena o token JWT e o userId.
  Future<void> saveToken(String token, String userId) async {
    final prefs = await _getPrefs();
    await prefs.setString(_tokenKey, token);
    await prefs.setString(_userIdKey, userId);
  }

  /// Remove o token armazenado (logout).
  Future<void> clearToken() async {
    final prefs = await _getPrefs();
    await prefs.remove(_tokenKey);
    await prefs.remove(_userIdKey);
  }

  /// Monta os headers com Authorization se houver token.
  Future<Map<String, String>> _authHeaders() async {
    final token = await getToken();
    final headers = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// Disciplinas para as quais o usuário pode enviar material.
  Future<List<Map<String, dynamic>>> uploadSubjects() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.materialUploadSubjects}');
    final response = await _httpClient.get(uri, headers: await _authHeaders());
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      // ApiException com a mensagem do servidor: o cliente mostra a
      // mensagem amigável, nunca "Exception: ..." cru na tela.
      throw ApiException(
        data['message']?.toString() ??
            'Não foi possível carregar suas disciplinas. '
                'Verifique sua conexão e tente novamente.',
        response.statusCode,
      );
    }
    return (data['subjects'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  /// Envia material (multipart) como Professor/admin/gestor.
  ///
  /// [onProgress] recebe a fração enviada (0.0 a 1.0) conforme os
  /// bytes saem; o servidor responde 202 (recebido, processamento
  /// agendado) — 200/201 antigos também são aceitos.
  Future<void> uploadMaterial({
    required String title,
    required int subjectId,
    required String category,
    required String filename,
    required List<int> bytes,
    String? description,
    void Function(double fraction)? onProgress,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.materiais}');
    final multipart = http.MultipartRequest('POST', uri)
      ..headers.addAll(await _authHeaders())
      ..fields['title'] = title
      ..fields['subjectId'] = subjectId.toString()
      ..fields['category'] = category
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );
    if (description != null && description.trim().isNotEmpty) {
      multipart.fields['description'] = description.trim();
    }
    multipart.headers.remove('Content-Type');
    // Finaliza o multipart e conta os bytes em streaming para
    // reportar progresso sem montar o corpo de novo.
    final total = multipart.contentLength;
    var sent = 0;
    final counted = multipart.finalize().map((chunk) {
      sent += chunk.length;
      if (onProgress != null && total > 0) {
        onProgress((sent / total).clamp(0.0, 1.0));
      }
      return chunk;
    });
    final request = http.StreamedRequest('POST', uri)
      ..headers.addAll(multipart.headers)
      ..contentLength = total;
    counted.listen(
      request.sink.add,
      onError: request.sink.addError,
      onDone: request.sink.close,
    );
    final streamed = await _httpClient.send(request);
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200 &&
        streamed.statusCode != 201 &&
        streamed.statusCode != 202) {
      var message = 'Não foi possível enviar o material. Tente novamente.';
      try {
        message =
            (jsonDecode(body) as Map<String, dynamic>)['message'] as String? ??
            message;
      } catch (_) {}
      throw ApiException(message, streamed.statusCode);
    }
  }

  /// Autentica o usuário com email e senha.
  Future<AuthResult> login(String email, String password) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.authLogin}');
    final response = await _httpClient
        .post(
          uri,
          headers: const <String, String>{
            'Content-Type': 'application/json; charset=utf-8',
            'Accept': 'application/json',
          },
          body: jsonEncode(<String, String>{
            'email': email,
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final result = AuthResult.fromJson(data);
      if (result.ok) {
        // O server retorna o userId; usamos também o email como identificador
        await saveToken(data['token'] as String? ?? '', result.userId);
      }
      return result;
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Falha no login (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Encerra a sessão do usuário (POST /api/v1/auth/logout).
  ///
  /// Remove o token armazenado localmente e notifica o servidor.
  Future<void> logout() async {
    try {
      // Headers ANTES de limpar o token: sem o Bearer o servidor não sabe
      // qual sessão encerrar e o logout remoto nunca acontecia.
      final uri = Uri.parse('$baseUrl${AppApiEndpoints.authLogout}');
      final headers = await _authHeaders();
      await _httpClient
          .post(uri, headers: headers)
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // Falha de rede não impede o logout local abaixo.
    } finally {
      await clearToken();
    }
  }

  /// Retorna as preferências de acessibilidade do usuário.
  Future<ApiAccessibilityPreferences> getPreferences(
    String userId, {
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.usuariosPreferencias}')
        .replace(queryParameters: <String, String>{'userId': userId});
    final headers = await _authHeaders();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return ApiAccessibilityPreferences.fromJson(data);
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar preferências (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Salva as preferências de acessibilidade do usuário.
  Future<ApiAccessibilityPreferences> savePreferences(
    String userId,
    ApiAccessibilityPreferences prefs, {
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.usuariosPreferencias}');
    final headers = await _authHeaders();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final response = await _httpClient
        .post(uri, headers: headers, body: jsonEncode(prefs.toJson()))
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      // O servidor responde {success, preferences: {...}}; sem desembrulhar,
      // o retorno virava sempre os defaults (contraste normal, régua off).
      final saved = data['preferences'];
      return ApiAccessibilityPreferences.fromJson(
        saved is Map<String, dynamic> ? saved : data,
      );
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível salvar preferências (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Sintetiza fala a partir de texto livre.
  ///
  /// POST /api/v1/tts/synthesize (aceita query params ou JSON body)
  Future<TtsSynthesizeResult> synthesizeTts({
    required String text,
    String voice = 'pt_BR-cadu-medium',
    double rate = 1.0,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.ttsSynthesize}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .post(
          uri,
          headers: headers,
          body: jsonEncode(<String, dynamic>{
            'text': text,
            'voice': voice,
            'rate': rate,
          }),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return TtsSynthesizeResult(
        audioBytes: response.bodyBytes,
        contentType: response.headers['content-type'] ?? 'audio/wav',
      );
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível sintetizar áudio (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Cria uma solicitação de acessibilidade.
  ///
  /// POST /api/v1/accessibility-requests
  Future<AccessibilityRequestResult> createAccessibilityRequest({
    required String materialId,
    required String requestType,
    required String description,
    String? userId,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.accessibilityRequests}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .post(
          uri,
          headers: headers,
          body: jsonEncode(<String, dynamic>{
            'materialId': materialId,
            'requestType': requestType,
            'description': description,
            if (userId != null && userId.isNotEmpty) 'userId': userId,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return AccessibilityRequestResult.fromJson(data);
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi criar solicitação de acessibilidade (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Cria um backup do sistema.
  ///
  /// POST /api/v1/admin/backups
  Future<BackupResult> createBackup({
    String type = 'manual',
    String? description,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminBackups}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .post(
          uri,
          headers: headers,
          body: jsonEncode(<String, dynamic>{
            'type': type,
            if (description != null && description.isNotEmpty)
              'description': description,
          }),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return BackupResult.fromJson(data);
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível criar backup (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Atualiza a configuração do sistema.
  ///
  /// POST /api/v1/admin/system-config
  Future<SystemConfigResult> updateSystemConfig(
    Map<String, dynamic> config, {
    String? description,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminSystemConfig}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .post(
          uri,
          headers: headers,
          body: jsonEncode(<String, dynamic>{
            ...config,
            if (description != null && description.isNotEmpty)
              'description': description,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return SystemConfigResult.fromJson(data);
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível atualizar configuração (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Fila do revisor: materiais PROCESSADO aguardando revisão.
  ///
  /// GET /api/v1/reviews/fila (exige revisoes.avaliar)
  Future<List<ReviewQueueItem>> getReviewQueue() async {
    final data = await _getJson(
      AppApiEndpoints.reviewsQueue,
      'Não foi possível carregar a fila de revisão',
    );
    final list = data['queue'] as List?;
    return list
            ?.whereType<Map<String, dynamic>>()
            .map(ReviewQueueItem.fromJson)
            .toList() ??
        const <ReviewQueueItem>[];
  }

  /// Inicia a revisão da versão processada; o material passa a
  /// EM_REVISAO no servidor.
  ///
  /// POST /api/v1/reviews/iniciar (exige revisoes.avaliar)
  Future<ReviewItem> startReview({required int materialVersionId}) async {
    if (materialVersionId <= 0) {
      throw ArgumentError.value(
        materialVersionId,
        'materialVersionId',
        'Versão do material inválida',
      );
    }
    return _postReview(AppApiEndpoints.reviewsStart, <String, dynamic>{
      'materialVersionId': materialVersionId,
    }, 'Não foi possível iniciar a revisão');
  }

  /// Conclui a revisão aprovando, reprovando ou solicitando
  /// correção, sempre com justificativa; ou encerra como
  /// superada (reprocessamento durante a revisão), sem
  /// justificativa obrigatória. Aprovar/reprovar exige
  /// revisoes.aprovar no servidor.
  ///
  /// POST `/api/v1/reviews/<id>/concluir`
  Future<ReviewItem> concludeReview({
    required int reviewId,
    required ReviewConclusionStatus status,
    required String notes,
  }) async {
    if (reviewId <= 0) {
      throw ArgumentError.value(reviewId, 'reviewId', 'Revisão inválida');
    }
    if (notes.trim().isEmpty && status != ReviewConclusionStatus.superada) {
      throw ArgumentError.value(
        notes,
        'notes',
        'Justificativa é obrigatória para aprovar, reprovar ou '
            'solicitar correção',
      );
    }
    return _postReview(
      '${AppApiEndpoints.reviews}/$reviewId/concluir',
      <String, dynamic>{'status': status.code, 'notes': notes.trim()},
      'Não foi possível concluir a revisão',
    );
  }

  Future<Map<String, dynamic>> _getJson(
    String endpoint,
    String errorPrefix,
  ) async {
    final uri = Uri.parse('$baseUrl$endpoint');
    final response = await _httpClient
        .get(uri, headers: await _authHeaders())
        .timeout(const Duration(seconds: 10));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      return const <String, dynamic>{};
    }
    throw ApiException(
      _extractError(response.body) ?? '$errorPrefix (${response.statusCode})',
      response.statusCode,
    );
  }

  Future<ReviewItem> _postReview(
    String endpoint,
    Map<String, dynamic> body,
    String errorPrefix,
  ) async {
    final uri = Uri.parse('$baseUrl$endpoint');
    final response = await _httpClient
        .post(uri, headers: await _authHeaders(), body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final review = decoded['review'];
        if (review is Map<String, dynamic>) {
          return ReviewItem.fromJson(
            review,
            message: decoded['message'] as String?,
          );
        }
      }
      throw ApiException('$errorPrefix: resposta inesperada do servidor');
    }
    throw ApiException(
      _extractError(response.body) ?? '$errorPrefix (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Extrai mensagem de erro do corpo da resposta.
  ///
  /// A mensagem humana (`message`, pt-BR) vem PRIMEIRO: o servidor
  /// responde `{error: 'invalid_credentials', message: 'E-mail ou
  /// senha inválidos.'}` e preferir `error` fazia o leitor de tela
  /// anunciar o código interno em vez da explicação. Código
  /// snake_case sem mensagem não é exibido: quem chama usa o texto
  /// genérico em pt-BR.
  String? _extractError(dynamic body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'];
        if (message is String && message.trim().isNotEmpty) {
          return message;
        }
        final error = decoded['error'];
        if (error is String &&
            error.trim().isNotEmpty &&
            !RegExp(r'^[a-z][a-z0-9]*(_[a-z0-9]+)+$').hasMatch(error.trim())) {
          return error;
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
