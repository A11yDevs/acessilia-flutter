import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Endpoints do backend Dart Shelf do Acessilia Gestor.
abstract class AppApiEndpoints {
  static const authLogin = '/api/v1/auth/login';
  static const authLogout = '/api/v1/auth/logout';
  static const authMe = '/api/v1/auth/me';
  static const usuariosPreferencias = '/api/v1/usuarios/preferencias';
  static const materiais = '/api/v1/materials';
  static const materialUploadSubjects = '/api/v1/materials/upload-subjects';
  static const materialTtsChunks = '/api/v1/materials/{id}/tts/chunks';
  static const materialProcess = '/api/v1/materials/{id}/process';
  static const materialProcessed = '/api/v1/materials/{id}/processed';
  static const ttsSynthesize = '/api/v1/tts/synthesize';
  static const academicCourses = '/api/v1/academic/courses';
  static const webhookBotAcess = '/api/v1/webhooks/bot-acess';
  static const accessibilityRequests = '/api/v1/accessibility-requests';
  static const academicEnroll = '/api/v1/academic/enroll';
  static const adminBackups = '/api/v1/admin/backups';
  static const adminSystemConfig = '/api/v1/admin/system-config';

  // Admin endpoints (GET list)
  static const adminInstitutions = '/api/v1/admin/institutions';
  static const adminCampuses = '/api/v1/admin/campuses';
  static const adminDepartments = '/api/v1/admin/departments';
  static const adminAcademicPeriods = '/api/v1/admin/academic-periods';
  static const adminRoles = '/api/v1/admin/roles';
  static const adminPermissions = '/api/v1/admin/permissions';
  static const adminUserRoles = '/api/v1/admin/user-roles';
  static const adminUsers = '/api/v1/admin/users';
  static const adminAuditLogs = '/api/v1/admin/audit-logs';
  static const adminProcessingJobs = '/api/v1/admin/processing-jobs';

  // Certificate, review and notification endpoints
  static const certificates = '/api/v1/certificates';
  static const reviews = '/api/v1/reviews';
  static const reviewsQueue = '/api/v1/reviews/fila';
  static const reviewsStart = '/api/v1/reviews/iniciar';
  static const notifications = '/api/v1/notifications';
}

/// Resposta do login autenticado.
class AuthResult {
  const AuthResult({
    required this.ok,
    required this.userId,
    required this.email,
    required this.role,
    this.userName,
    this.message,
  });

  final bool ok;
  final String userId;
  final String email;
  final String role;
  final String? userName;
  final String? message;

  factory AuthResult.fromJson(Map<String, dynamic> json) => AuthResult(
    ok: json['ok'] as bool? ?? false,
    userId: json['userId'] as String? ?? '',
    email: json['email'] as String? ?? '',
    role: json['role'] as String? ?? '',
    userName: json['userName'] as String?,
    message: json['message'] as String?,
  );
}

/// Dados do usuário autenticado.
class UserMe {
  const UserMe({
    required this.userId,
    required this.name,
    required this.email,
    required this.role,
  });

  final String userId;
  final String name;
  final String email;
  final String role;

  factory UserMe.fromJson(Map<String, dynamic> json) => UserMe(
    userId: json['userId'] as String? ?? '',
    name: json['name'] as String? ?? '',
    email: json['email'] as String? ?? '',
    role: json['role'] as String? ?? '',
  );
}

/// Preferências de acessibilidade como trafegam na API
/// (`/api/v1/usuarios/preferencias`).
///
/// Não confundir com `AccessibilityPreferences` de
/// `presentation/accessibility_preferences.dart` (estado aplicado em
/// tempo real na interface): os dois nomes iguais tornavam os imports
/// ambíguos em `main.dart`/`rfw_screen_page.dart`.
class ApiAccessibilityPreferences {
  const ApiAccessibilityPreferences({
    this.contrastMode = 'normal',
    this.fontSize = 16,
    this.dyslexiaFont = false,
    this.readingRuler = false,
    this.preferredDownloadFormat = 'HTML',
  });

  /// 'normal' ou 'high' (derivado do interruptor `highContrast` da tela).
  final String contrastMode;
  final int fontSize;
  final bool dyslexiaFont;
  final bool readingRuler;
  final String preferredDownloadFormat;

  bool get highContrast => contrastMode == 'high';

  factory ApiAccessibilityPreferences.fromJson(Map<String, dynamic> json) =>
      ApiAccessibilityPreferences(
        contrastMode:
            json['contrastMode'] as String? ??
            (json['highContrast'] == true ? 'high' : 'normal'),
        fontSize: (json['fontSize'] as num?)?.toInt() ?? 16,
        dyslexiaFont: json['dyslexiaFont'] as bool? ?? false,
        readingRuler: json['readingRuler'] as bool? ?? false,
        preferredDownloadFormat:
            json['preferredDownloadFormat'] as String? ?? 'HTML',
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'contrastMode': contrastMode,
    'highContrast': highContrast,
    'fontSize': fontSize,
    'dyslexiaFont': dyslexiaFont,
    'readingRuler': readingRuler,
    'preferredDownloadFormat': preferredDownloadFormat,
  };
}

/// Material acadêmico.
class MaterialItem {
  const MaterialItem({
    required this.id,
    required this.title,
    required this.description,
    required this.status,
    this.htmlContent,
  });

  final int id;
  final String title;
  final String description;
  final String status;
  final String? htmlContent;

  factory MaterialItem.fromJson(Map<String, dynamic> json) => MaterialItem(
    id: (json['id'] as num?)?.toInt() ?? 0,
    title: json['title'] as String? ?? '',
    description: json['description'] as String? ?? '',
    status: json['status'] as String? ?? '',
    htmlContent: json['htmlContent'] as String?,
  );
}

/// Chunk de TTS para um material.
class TtsChunk {
  const TtsChunk({required this.index, required this.text});

  final int index;
  final String text;

  factory TtsChunk.fromJson(Map<String, dynamic> json) => TtsChunk(
    index: (json['index'] as num?)?.toInt() ?? 0,
    text: json['text'] as String? ?? '',
  );
}

/// Decisão ao concluir uma revisão (códigos da API).
enum ReviewConclusionStatus {
  aprovado('APROVADO'),
  reprovado('REPROVADO'),
  correcaoSolicitada('CORRECAO_SOLICITADA'),
  // Encerrar revisão superada por reprocessamento (sem publicar
  // nem reprovar, sem justificativa obrigatória).
  superada('SUPERADA');

  const ReviewConclusionStatus(this.code);
  final String code;
}

/// Revisão humana de um material, como trafega na API.
class ReviewItem {
  const ReviewItem({
    required this.id,
    required this.materialVersionId,
    this.materialId,
    required this.reviewerUserId,
    required this.status,
    this.generalNotes,
    this.materialTitle,
    this.reviewerName,
    this.createdAt,
    this.finishedAt,
    this.message,
  });

  final int id;
  final int materialVersionId;
  final int? materialId;
  final int reviewerUserId;
  final String status;
  final String? generalNotes;
  final String? materialTitle;
  final String? reviewerName;
  final DateTime? createdAt;
  final DateTime? finishedAt;

  /// Mensagem humana do servidor ao iniciar/concluir (anúncio).
  final String? message;

  factory ReviewItem.fromJson(Map<String, dynamic> json, {String? message}) =>
      ReviewItem(
        id: (json['id'] as num?)?.toInt() ?? 0,
        materialVersionId: (json['materialVersionId'] as num?)?.toInt() ?? 0,
        materialId: (json['materialId'] as num?)?.toInt(),
        reviewerUserId: (json['reviewerUserId'] as num?)?.toInt() ?? 0,
        status: json['status'] as String? ?? '',
        generalNotes: json['generalNotes'] as String?,
        materialTitle: json['materialTitle'] as String?,
        reviewerName: json['reviewerName'] as String?,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
        finishedAt: DateTime.tryParse(json['finishedAt'] as String? ?? ''),
        message: message,
      );
}

/// Material PROCESSADO na fila do revisor.
class ReviewQueueItem {
  const ReviewQueueItem({
    required this.materialId,
    required this.materialVersionId,
    required this.title,
    required this.status,
    this.subjectName,
    this.teacherName,
  });

  final int materialId;
  final int materialVersionId;
  final String title;
  final String status;
  final String? subjectName;
  final String? teacherName;

  factory ReviewQueueItem.fromJson(Map<String, dynamic> json) =>
      ReviewQueueItem(
        materialId: (json['materialId'] as num?)?.toInt() ?? 0,
        materialVersionId: (json['materialVersionId'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        status: json['status'] as String? ?? '',
        subjectName: json['subjectName'] as String?,
        teacherName: json['teacherName'] as String?,
      );
}

/// Resposta de chunks de TTS.
class TtsChunksResponse {
  const TtsChunksResponse({
    required this.materialId,
    required this.totalChunks,
    required this.chunks,
    required this.voices,
  });

  final int materialId;
  final int totalChunks;
  final List<TtsChunk> chunks;
  final List<String> voices;

  factory TtsChunksResponse.fromJson(Map<String, dynamic> json) =>
      TtsChunksResponse(
        materialId: (json['materialId'] as num?)?.toInt() ?? 0,
        totalChunks: (json['totalChunks'] as num?)?.toInt() ?? 0,
        chunks:
            (json['chunks'] as List?)
                ?.map((e) => TtsChunk.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const <TtsChunk>[],
        voices:
            (json['voices'] as List?)?.whereType<String>().toList() ??
            const <String>[],
      );
}

/// Exceção lançada quando a API retorna erro.
class ApiException implements Exception {
  const ApiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() => 'ApiException(statusCode: $statusCode, $message)';
}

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

  /// Retorna os dados do usuário autenticado (GET /auth/me).
  Future<UserMe> getMe(String userId) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.authMe}')
        .replace(queryParameters: <String, String>{'userId': userId});
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return UserMe.fromJson(data);
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível obter dados do usuário (${response.statusCode})',
      response.statusCode,
    );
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

  /// Lista os materiais acadêmicos.
  Future<List<MaterialItem>> getMaterials() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.materiais}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['materials'] as List?;
      return list
              ?.map((e) => MaterialItem.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const <MaterialItem>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar materiais (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Retorna os detalhes de um material específico.
  ///
  /// GET /api/v1/materials/{id}
  Future<MaterialItem?> getMaterialDetail(int materialId) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.materiais}/$materialId');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final material = data['material'] as Map<String, dynamic>?;
      if (material != null) {
        return MaterialItem.fromJson(material);
      }
      return null;
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar o material (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Retorna os chunks de TTS para um material.
  Future<TtsChunksResponse> getTtsChunks(int materialId) async {
    final path = AppApiEndpoints.materialTtsChunks.replaceAll(
      '{id}',
      materialId.toString(),
    );
    final uri = Uri.parse('$baseUrl$path');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return TtsChunksResponse.fromJson(data);
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar chunks de TTS (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Dispara o processamento de um material via bot-acess.
  ///
  /// POST /api/v1/materials/{id}/process
  Future<Map<String, dynamic>> processMaterial({
    required int materialId,
    String? documentId,
    String? filePath,
    String? mimeType,
  }) async {
    final path = AppApiEndpoints.materialProcess.replaceAll(
      '{id}',
      materialId.toString(),
    );
    final uri = Uri.parse('$baseUrl$path');
    final headers = await _authHeaders();
    final response = await _httpClient
        .post(
          uri,
          headers: headers,
          body: jsonEncode(<String, dynamic>{
            if (documentId != null) 'documentId': documentId,
            if (filePath != null) 'filePath': filePath,
            if (mimeType != null) 'mimeType': mimeType,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível processar o material (${response.statusCode})',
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

  /// Obtém o documento processado (HTML acessível) de um material.
  ///
  /// GET /api/v1/materials/{id}/processed
  Future<ProcessedMaterialResult> getProcessedMaterial(int materialId) async {
    final path = AppApiEndpoints.materialProcessed.replaceAll(
      '{id}',
      materialId.toString(),
    );
    final uri = Uri.parse('$baseUrl$path');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return ProcessedMaterialResult(
        materialId: (data['materialId'] as num?)?.toInt() ?? materialId,
        versionId: (data['versionId'] as num?)?.toInt() ?? 0,
        versionNumber: (data['versionNumber'] as num?)?.toInt() ?? 0,
        versionType: data['versionType'] as String? ?? '',
        html: data['html'] as String? ?? '',
        meta: (data['meta'] as Map?) != null
            ? Map<String, dynamic>.from(data['meta'] as Map)
            : const <String, dynamic>{},
      );
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar documento processado (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Baixa o conteúdo de um material em um formato específico.
  ///
  /// GET /api/v1/materials/{id}/download
  Future<Uint8List?> downloadMaterial({
    required int materialId,
    String format = 'html',
  }) async {
    final uri = Uri.parse(
      '$baseUrl${AppApiEndpoints.materiais}/$materialId/download',
    ).replace(queryParameters: <String, String>{'format': format});
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 30));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível baixar o material (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Sintetiza o áudio de um material (ou texto livre) via TTS.
  ///
  /// GET /api/v1/materials/{id}/tts/audio
  Future<Uint8List?> synthesizeMaterialTts({
    required int materialId,
    String? text,
    String voice = 'pt_BR-cadu-medium',
    double rate = 1.0,
  }) async {
    final uri =
        Uri.parse('$baseUrl${AppApiEndpoints.materiais}/$materialId/tts/audio')
            .replace(
              queryParameters: <String, String>{
                if (text != null && text.isNotEmpty) 'text': text,
                'voice': voice,
                'rate': rate.toString(),
              },
            );
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 30));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível sintetizar áudio do material (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista os cursos acadêmicos.
  Future<List<Map<String, dynamic>>> getCourses() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.academicCourses}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['courses'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar cursos (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista as disciplinas de um curso.
  ///
  /// GET `/api/v1/academic/subjects?courseId=<courseId>`
  Future<List<Map<String, dynamic>>> getSubjects({
    required String courseId,
  }) async {
    final uri = Uri.parse(
      '$baseUrl${AppApiEndpoints.academicCourses.replaceAll('/courses', '/subjects')}',
    ).replace(queryParameters: <String, String>{'courseId': courseId});
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['subjects'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar disciplinas (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista as turmas de um curso/disciplina.
  ///
  /// GET `/api/v1/academic/classes?courseId=<courseId>&subjectId=<subjectId>`
  Future<List<Map<String, dynamic>>> getClasses({
    required String courseId,
    String subjectId = '',
  }) async {
    final uri = Uri.parse('$baseUrl/api/v1/academic/classes').replace(
      queryParameters: <String, String>{
        'courseId': courseId,
        if (subjectId.isNotEmpty) 'subjectId': subjectId,
      },
    );
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['classes'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar turmas (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista as matrículas de um usuário.
  ///
  /// GET `/api/v1/academic/enrollments?userId=<userId>`
  Future<List<Map<String, dynamic>>> getEnrollments({
    required String userId,
  }) async {
    final uri = Uri.parse('$baseUrl/api/v1/academic/enrollments')
        .replace(queryParameters: <String, String>{'userId': userId});
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['enrollments'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar matrículas (${response.statusCode})',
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

  /// Lista solicitações de acessibilidade.
  ///
  /// GET /api/v1/accessibility-requests
  Future<List<Map<String, dynamic>>> getAccessibilityRequests() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.accessibilityRequests}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['accessibilityRequests'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar solicitações (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Inscreve um aluno em uma turma.
  ///
  /// POST /api/v1/academic/enroll
  Future<Map<String, dynamic>> enrollStudent({
    required String classId,
    required String studentUserId,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.academicEnroll}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .post(
          uri,
          headers: headers,
          body: jsonEncode(<String, String>{
            'classId': classId,
            'studentUserId': studentUserId,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível realizar a matrícula (${response.statusCode})',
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

  /// Lista as instituições (admin).
  ///
  /// GET /api/v1/admin/institutions
  Future<List<Map<String, dynamic>>> getAdminInstitutions() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminInstitutions}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['institutions'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar instituições (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista os campi (admin).
  ///
  /// GET /api/v1/admin/campuses
  Future<List<Map<String, dynamic>>> getAdminCampuses({
    String? institutionId,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminCampuses}').replace(
      queryParameters: {
        if (institutionId != null && institutionId.isNotEmpty)
          'institutionId': institutionId,
      },
    );
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['campuses'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar campi (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista os departamentos (admin).
  ///
  /// GET /api/v1/admin/departments
  Future<List<Map<String, dynamic>>> getAdminDepartments({
    String? campusId,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminDepartments}')
        .replace(
          queryParameters: {
            if (campusId != null && campusId.isNotEmpty) 'campusId': campusId,
          },
        );
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['departments'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar departamentos (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista os períodos acadêmicos (admin).
  ///
  /// GET /api/v1/admin/academic-periods
  Future<List<Map<String, dynamic>>> getAdminAcademicPeriods({
    String? institutionId,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminAcademicPeriods}')
        .replace(
          queryParameters: {
            if (institutionId != null && institutionId.isNotEmpty)
              'institutionId': institutionId,
          },
        );
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['academicPeriods'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar períodos acadêmicos (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista as roles do sistema (admin).
  ///
  /// GET /api/v1/admin/roles
  Future<List<Map<String, dynamic>>> getAdminRoles() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminRoles}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['roles'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar roles (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista as permissões (admin).
  ///
  /// GET /api/v1/admin/permissions
  Future<List<Map<String, dynamic>>> getAdminPermissions({
    String? module,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminPermissions}')
        .replace(
          queryParameters: {
            if (module != null && module.isNotEmpty) 'module': module,
          },
        );
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['permissions'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar permissões (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista os usuários (admin).
  ///
  /// GET /api/v1/admin/users
  Future<List<Map<String, dynamic>>> getAdminUsers() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminUsers}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['users'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar usuários (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista as roles de um usuário (admin).
  ///
  /// GET /api/v1/admin/user-roles
  Future<List<Map<String, dynamic>>> getAdminUserRoles({
    required String targetUserId,
  }) async {
    final uri = Uri.parse(
      '$baseUrl${AppApiEndpoints.adminUserRoles}',
    ).replace(queryParameters: <String, String>{'targetUserId': targetUserId});
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['roles'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar roles do usuário (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista os logs de auditoria (admin).
  ///
  /// GET /api/v1/admin/audit-logs
  Future<List<Map<String, dynamic>>> getAdminAuditLogs({
    int limit = 100,
    int offset = 0,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminAuditLogs}').replace(
      queryParameters: <String, String>{
        'limit': limit.toString(),
        'offset': offset.toString(),
      },
    );
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['logs'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar logs de auditoria (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista os jobs de processamento (admin / bot-acess).
  ///
  /// GET /api/v1/admin/processing-jobs
  Future<List<Map<String, dynamic>>> getAdminProcessingJobs() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.adminProcessingJobs}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['jobs'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar jobs de processamento (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista os certificados.
  ///
  /// GET /api/v1/certificates
  Future<List<Map<String, dynamic>>> getCertificates() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.certificates}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final list = data['certificates'] as List?;
      return list?.map((e) => e as Map<String, dynamic>).toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar certificados (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Lista as revisões (histórico/em andamento).
  ///
  /// GET /api/v1/reviews
  Future<List<ReviewItem>> getReviews() async {
    final data = await _getJson(
      AppApiEndpoints.reviews,
      'Não foi possível carregar as revisões',
    );
    final list = data['reviews'] as List?;
    return list
            ?.whereType<Map<String, dynamic>>()
            .map(ReviewItem.fromJson)
            .toList() ??
        const <ReviewItem>[];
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

  /// Lista as notificações.
  ///
  /// GET /api/v1/notifications
  Future<List<Map<String, dynamic>>> getNotifications() async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.notifications}');
    final headers = await _authHeaders();
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body);
      if (data is List) {
        return data.cast<Map<String, dynamic>>();
      }
      if (data is Map<String, dynamic>) {
        final list = data['notifications'] as List?;
        return list?.map((e) => e as Map<String, dynamic>).toList() ??
            const <Map<String, dynamic>>[];
      }
      return const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar notificações (${response.statusCode})',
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

/// Resultado da síntese de fala (TTS).
class TtsSynthesizeResult {
  const TtsSynthesizeResult({
    required this.audioBytes,
    required this.contentType,
  });

  final Uint8List audioBytes;
  final String contentType;
}

/// Resultado da obtenção do documento processado.
class ProcessedMaterialResult {
  const ProcessedMaterialResult({
    required this.materialId,
    required this.versionId,
    required this.versionNumber,
    required this.versionType,
    required this.html,
    required this.meta,
  });

  final int materialId;
  final int versionId;
  final int versionNumber;
  final String versionType;
  final String html;
  final Map<String, dynamic> meta;
}

/// Resultado da criação de solicitação de acessibilidade.
class AccessibilityRequestResult {
  const AccessibilityRequestResult({
    required this.success,
    required this.message,
    this.requestId,
  });

  final bool success;
  final String message;
  final String? requestId;

  factory AccessibilityRequestResult.fromJson(Map<String, dynamic> json) =>
      AccessibilityRequestResult(
        success: json['success'] as bool? ?? false,
        message: json['message'] as String? ?? '',
        requestId: json['requestId'] as String?,
      );
}

/// Resultado da criação de backup.
class BackupResult {
  const BackupResult({
    required this.success,
    required this.message,
    this.backupId,
  });

  final bool success;
  final String message;
  final String? backupId;

  factory BackupResult.fromJson(Map<String, dynamic> json) => BackupResult(
    success: json['success'] as bool? ?? false,
    message: json['message'] as String? ?? '',
    backupId: json['backupId'] as String?,
  );
}

/// Resultado da atualização de configuração do sistema.
class SystemConfigResult {
  const SystemConfigResult({required this.success, required this.config});

  final bool success;
  final Map<String, dynamic> config;

  factory SystemConfigResult.fromJson(Map<String, dynamic> json) =>
      SystemConfigResult(
        success: json['success'] as bool? ?? false,
        config: (json['config'] as Map?) != null
            ? Map<String, dynamic>.from(json['config'] as Map)
            : const <String, dynamic>{},
      );
}
