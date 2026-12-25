import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';

Object? _sanitizeValue(Object? value) {
  if (value is Map) {
    final result = <String, Object>{};
    for (final entry in value.entries) {
      final sanitized = _sanitizeValue(entry.value);
      if (sanitized != null) {
        result[entry.key.toString()] = sanitized;
      }
    }
    return result;
  }
  if (value is List) {
    return value.map(_sanitizeValue).whereType<Object>().toList();
  }
  return value;
}

/// Parsed RFW screen payload returned by the Dart Shelf server.
class RfwScreenData {
  const RfwScreenData({
    required this.screenId,
    required this.title,
    required this.rfwtxt,
    this.initialData = const <String, Object>{},
  });

  factory RfwScreenData.fromJson(Map<String, dynamic> json) {
    final rawInitialData = json['initialData'];
    final initialData = <String, Object>{};
    if (rawInitialData is Map) {
      for (final entry in rawInitialData.entries) {
        final sanitized = _sanitizeValue(entry.value);
        if (sanitized != null) {
          initialData[entry.key.toString()] = sanitized;
        }
      }
    }
    return RfwScreenData(
      screenId: json['screenId'] as String? ?? 'unknown',
      title: json['title'] as String? ?? '',
      rfwtxt: json['rfwtxt'] as String? ?? '',
      initialData: initialData,
    );
  }

  final String screenId;
  final String title;
  final String rfwtxt;
  final Map<String, Object> initialData;
}

/// Result of fetching an [RfwScreenData], including cache/offline metadata.
class RfwFetchResult {
  const RfwFetchResult({
    required this.screen,
    this.isFromCache = false,
    this.isOfflineFallback = false,
  });

  final RfwScreenData screen;
  final bool isFromCache;
  final bool isOfflineFallback;
}

/// Error returned by the backend when a form submission is rejected.
class RfwSubmitException implements Exception {
  const RfwSubmitException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Fetches RFW templates from the backend with [SharedPreferences] cache
/// and offline fallback.
class RfwRepository {
  RfwRepository({
    String? baseUrl,
    http.Client? httpClient,
    Future<SharedPreferences> Function()? prefsProvider,
  })  : baseUrl = baseUrl ?? _defaultBaseUrl(),
        _httpClient = httpClient ?? http.Client(),
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  /// Endpoints que um formulário SDUI pode submeter. Qualquer outro
  /// caminho (inclusive URL absoluta vinda da tela) é rejeitado: a tela
  /// é conteúdo remoto e não pode apontar o cliente para onde quiser.
  static const allowedSubmitEndpoints = <String>{
    '/api/v1/actions/submit',
    '/api/v1/actions/login',
    '/api/v1/usuarios/preferencias',
    '/api/v1/accessibility-requests',
    '/api/v1/admin/backups',
    '/api/v1/admin/system-config',
    // Formulários administrativos (criar = POST, editar = PUT /<id>).
    '/api/v1/admin/institutions',
    '/api/v1/admin/campuses',
    '/api/v1/admin/departments',
    '/api/v1/admin/academic-periods',
    '/api/v1/admin/roles',
    '/api/v1/admin/users',
  };

  /// Formulários admin cuja edição a tela expressa como
  /// `<endpoint>?id=<n>`; o cliente traduz para `PUT <endpoint>/<n>`
  /// (a rota real do servidor). Sem `id`, é criação: `POST <endpoint>`.
  static const _adminFormEndpoints = <String>{
    '/api/v1/admin/institutions',
    '/api/v1/admin/campuses',
    '/api/v1/admin/departments',
    '/api/v1/admin/academic-periods',
    '/api/v1/admin/roles',
    '/api/v1/admin/users',
  };

  final String baseUrl;
  final http.Client _httpClient;
  final Future<SharedPreferences> Function() _prefsProvider;

  void dispose() {
    _httpClient.close();
  }

  static String _defaultBaseUrl() {
    const defined = String.fromEnvironment('SDUI_BASE_URL');
    if (defined.isNotEmpty) {
      return defined;
    }
    // Default to production URL for all platforms (Android, iOS, Desktop, Web)
    // Use --dart-define=SDUI_BASE_URL=http://10.0.2.2:8080 for Android emulator development
    return 'https://www.acessilia3.inf.ufg.br/app';
  }

  Future<RfwFetchResult> fetchScreen(
    String screenId, {
    Map<String, String> queryParams = const <String, String>{},
  }) async {
    final uri = Uri.parse('$baseUrl/api/v1/screens/$screenId').replace(
      queryParameters: queryParams.isEmpty ? null : queryParams,
    );
    final cacheKey = _cacheKey(screenId, queryParams);

    try {
      // Telas protegidas resolvem a identidade pelo Bearer da sessão
      // (mesmo token do ApiService); sem ele caíam em "Permissão
      // negada" mesmo com o usuário logado.
      final response = await _httpClient
          .get(uri, headers: await _authHeaders())
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 401 || response.statusCode == 403) {
        // Negativa explícita do servidor: não servir a cópia em cache
        // de uma sessão anterior/outro usuário.
        throw Exception(
          'Permissão negada ao carregar a tela "$screenId" '
          '(${response.statusCode}).',
        );
      }
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final screen = RfwScreenData.fromJson(decoded);
          if (screen.screenId == screenId && screen.rfwtxt.isNotEmpty) {
            final prefs = await _prefsProvider();
            await prefs.setString(cacheKey, response.body);
            return RfwFetchResult(screen: screen);
          }
        }
      }
    } on Exception catch (error) {
      if (error.toString().contains('Permissão negada')) rethrow;
      // Fallback to cache or bundled offline RFW template below.
    } catch (_) {
      // Fallback to cache or bundled offline RFW template below.
    }

    final cached = await _readCachedScreen(cacheKey);
    if (cached != null) {
      return cached;
    }

    if (screenId == 'home') {
      return RfwFetchResult(
        screen: _offlineHomeFallback(),
        isOfflineFallback: true,
      );
    }

    throw Exception('Não foi possível carregar a tela "$screenId".');
  }

  Future<String> submitForm(
    String endpoint,
    Map<String, Object> payload,
  ) async {
    final route = _resolveSubmitRoute(endpoint);
    final uri = Uri.parse('$baseUrl${route.path}');
    final headers = <String, String>{
      'content-type': 'application/json; charset=utf-8',
      ...await _authHeaders(),
    };
    final body = jsonEncode(_normalizePayload(payload));
    final response = await (route.isEdit
            ? _httpClient.put(uri, headers: headers, body: body)
            : _httpClient.post(uri, headers: headers, body: body))
        .timeout(const Duration(seconds: 5));

    final message = _serverMessage(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return message ?? 'Resposta recebida do servidor.';
    }
    throw RfwSubmitException(
      message ?? 'Não foi possível enviar os dados (${response.statusCode}).',
    );
  }

  /// Baixa o conteúdo de uma URL como bytes (útil para áudio TTS).
  ///
  /// Retorna `null` quando a requisição falhar.
  Future<Uint8List?> downloadBytes(String url) async {
    try {
      final uri = Uri.parse(url);
      // O Bearer só vai para a origem do próprio servidor: a URL vem
      // da tela remota e não pode vazar o token para terceiros.
      final sameOrigin =
          uri.hasScheme && uri.origin == Uri.parse(baseUrl).origin;
      final response = await _httpClient
          .get(uri, headers: sameOrigin ? await _authHeaders() : null)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Baixa o áudio de uma URL (ex: endpoint de TTS).
  Future<Uint8List?> downloadAudio(String url) => downloadBytes(url);

  /// Cabeçalho de autenticação da sessão, se houver login salvo.
  Future<Map<String, String>> _authHeaders() async {
    try {
      final prefs = await _prefsProvider();
      final token = prefs.getString(ApiService.tokenPrefsKey);
      if (token != null && token.isNotEmpty) {
        return <String, String>{'authorization': 'Bearer $token'};
      }
    } catch (_) {
      // Sem acesso às preferências: segue sem credenciais (telas
      // públicas continuam funcionando).
    }
    return const <String, String>{};
  }

  /// Valida o endpoint vindo da tela e resolve método + caminho.
  ///
  /// Só caminhos da allowlist, sem esquema/host, e a única query
  /// aceita é `?id=<número>` nos formulários admin (edição via PUT).
  ({String path, bool isEdit}) _resolveSubmitRoute(String endpoint) {
    final parsed = Uri.tryParse(endpoint);
    if (parsed == null ||
        parsed.hasScheme ||
        parsed.hasAuthority ||
        !allowedSubmitEndpoints.contains(parsed.path)) {
      throw ArgumentError.value(endpoint, 'endpoint', 'Endpoint não permitido');
    }
    if (parsed.queryParameters.isEmpty) {
      return (path: parsed.path, isEdit: false);
    }
    final id = parsed.queryParameters['id'];
    final numericId = id == null ? null : int.tryParse(id);
    if (!_adminFormEndpoints.contains(parsed.path) ||
        parsed.queryParameters.length != 1 ||
        numericId == null ||
        numericId <= 0) {
      throw ArgumentError.value(endpoint, 'endpoint', 'Endpoint não permitido');
    }
    return (path: '${parsed.path}/$numericId', isEdit: true);
  }

  /// Ajustes de contrato tela -> API antes de enviar.
  Map<String, Object> _normalizePayload(Map<String, Object> payload) {
    final normalized = Map<String, Object>.from(payload);
    // O formulário de usuário edita as roles como texto separado por
    // vírgula; o endpoint espera a lista de códigos.
    final roleCodes = normalized['roleCodes'];
    if (roleCodes is String) {
      normalized['roleCodes'] = roleCodes
          .split(',')
          .map((code) => code.trim().toUpperCase())
          .where((code) => code.isNotEmpty)
          .toSet()
          .toList();
    } else if (roleCodes is List) {
      normalized['roleCodes'] = roleCodes
          .map((code) => code.toString().trim().toUpperCase())
          .where((code) => code.isNotEmpty)
          .toSet()
          .toList();
    }
    return normalized;
  }

  Future<RfwFetchResult?> _readCachedScreen(String cacheKey) async {
    try {
      final prefs = await _prefsProvider();
      final cachedRaw = prefs.getString(cacheKey);
      if (cachedRaw == null) return null;
      final decoded = jsonDecode(cachedRaw);
      if (decoded is! Map<String, dynamic>) return null;
      return RfwFetchResult(
        screen: RfwScreenData.fromJson(decoded),
        isFromCache: true,
      );
    } catch (_) {
      return null;
    }
  }

  String? _serverMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final value = decoded['message'] ?? decoded['error'];
        if (value is String && value.isNotEmpty) {
          return value;
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  String _cacheKey(String screenId, Map<String, String> queryParams) {
    if (queryParams.isEmpty) {
      return 'rfw_cache_$screenId';
    }
    final sorted = queryParams.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final suffix = sorted.map((e) => '${e.key}=${e.value}').join('&');
    return 'rfw_cache_${screenId}_$suffix';
  }

  RfwScreenData _offlineHomeFallback() {
    return const RfwScreenData(
      screenId: 'home',
      title: 'Acessilia RFW (Offline)',
      rfwtxt: r'''
import core.widgets;
import core.material;
import acessilia.accessibility;

widget root = Padding(
  padding: [24.0],
  child: Column(
    crossAxisAlignment: "start",
    children: [
      SemanticHeader(text: "Modo Offline"),
      SizedBox(height: 12.0),
      Text(
        text: "Não foi possível conectar ao servidor RFW. Inicie o servidor Dart Shelf e toque em tentar novamente.",
      ),
      SizedBox(height: 20.0),
      ElevatedButton(
        onPressed: event "refresh" {},
        child: Text(text: "Tentar Novamente"),
      ),
    ],
  ),
);
''',
    );
  }
}
