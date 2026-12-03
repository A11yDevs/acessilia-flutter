import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Endpoints do backend Dart Shelf do Acessilia Gestor.
abstract class AppApiEndpoints {
  static const authLogin = '/api/v1/auth/login';
  static const authMe = '/api/v1/auth/me';
  static const usuariosPreferencias = '/api/v1/usuarios/preferencias';
  static const materiais = '/api/v1/materials';
  static const materialTtsChunks = '/api/v1/materials/{id}/tts/chunks';
  static const academicCourses = '/api/v1/academic/courses';
  static const webhookBotAcess = '/api/v1/webhooks/bot-acess';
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

/// Preferências de acessibilidade do usuário.
class AccessibilityPreferences {
  const AccessibilityPreferences({
    this.contrastMode = 'normal',
    this.fontSize = 16,
    this.dyslexiaFont = false,
    this.preferredDownloadFormat = 'HTML',
  });

  final String contrastMode;
  final int fontSize;
  final bool dyslexiaFont;
  final String preferredDownloadFormat;

  factory AccessibilityPreferences.fromJson(Map<String, dynamic> json) =>
      AccessibilityPreferences(
        contrastMode: json['contrastMode'] as String? ?? 'normal',
        fontSize: (json['fontSize'] as num?)?.toInt() ?? 16,
        dyslexiaFont: json['dyslexiaFont'] as bool? ?? false,
        preferredDownloadFormat:
            json['preferredDownloadFormat'] as String? ?? 'HTML',
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'contrastMode': contrastMode,
    'fontSize': fontSize,
    'dyslexiaFont': dyslexiaFont,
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
  const TtsChunk({
    required this.index,
    required this.text,
  });

  final int index;
  final String text;

  factory TtsChunk.fromJson(Map<String, dynamic> json) => TtsChunk(
        index: (json['index'] as num?)?.toInt() ?? 0,
        text: json['text'] as String? ?? '',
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
        chunks: (json['chunks'] as List?)
            ?.map((e) => TtsChunk.fromJson(e as Map<String, dynamic>))
            .toList() ??
            const <TtsChunk>[],
        voices: (json['voices'] as List?)
            ?.whereType<String>()
            .toList() ??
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
  })  : baseUrl = baseUrl ?? _defaultBaseUrl(),
        _httpClient = httpClient ?? http.Client(),
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  static const _tokenKey = 'acessilia_api_token';
  static const _userIdKey = 'acessilia_user_id';

  final String baseUrl;
  final http.Client _httpClient;
  final Future<SharedPreferences> Function() _prefsProvider;

  static String _defaultBaseUrl() {
    const defined = String.fromEnvironment('SDUI_BASE_URL');
    if (defined.isNotEmpty) return defined;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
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
    throw ApiException(error ?? 'Falha no login (${response.statusCode})',
        response.statusCode);
  }

  /// Retorna os dados do usuário autenticado (GET /auth/me).
  Future<UserMe> getMe(String userId) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.authMe}').replace(
      queryParameters: <String, String>{'userId': userId},
    );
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
      error ?? 'Não foi possível obter dados do usuário (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Retorna as preferências de acessibilidade do usuário.
  Future<AccessibilityPreferences> getPreferences(
    String userId, {
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.usuariosPreferencias}').replace(
      queryParameters: <String, String>{'userId': userId},
    );
    final headers = await _authHeaders();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return AccessibilityPreferences.fromJson(data);
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível carregar preferências (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Salva as preferências de acessibilidade do usuário.
  Future<AccessibilityPreferences> savePreferences(
    String userId,
    AccessibilityPreferences prefs, {
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl${AppApiEndpoints.usuariosPreferencias}');
    final headers = await _authHeaders();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final response = await _httpClient
        .post(
          uri,
          headers: headers,
          body: jsonEncode(prefs.toJson()),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return AccessibilityPreferences.fromJson(data);
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ??
          'Não foi possível salvar preferências (${response.statusCode})',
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
      error ?? 'Não foi possível carregar chunks de TTS (${response.statusCode})',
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
      return list
          ?.map((e) => e as Map<String, dynamic>)
          .toList() ??
          const <Map<String, dynamic>>[];
    }

    final error = _extractError(response.body);
    throw ApiException(
      error ?? 'Não foi possível carregar cursos (${response.statusCode})',
      response.statusCode,
    );
  }

  /// Extrai mensagem de erro do corpo da resposta.
  String? _extractError(dynamic body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return decoded['error'] as String? ??
            decoded['message'] as String?;
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
