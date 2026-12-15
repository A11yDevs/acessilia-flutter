import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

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

  static const allowedSubmitEndpoints = <String>{
    '/api/v1/actions/submit',
    '/api/v1/actions/login',
    '/api/v1/usuarios/preferencias',
    '/api/v1/accessibility-requests',
    '/api/v1/admin/backups',
    '/api/v1/admin/system-config',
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
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    // Default to production URL for desktop (Windows, macOS, Linux) and iOS/web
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
      final response = await _httpClient
          .get(uri)
          .timeout(const Duration(seconds: 5));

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
    if (!allowedSubmitEndpoints.contains(endpoint)) {
      throw ArgumentError.value(endpoint, 'endpoint', 'Endpoint não permitido');
    }

    final uri = Uri.parse('$baseUrl$endpoint');
    final response = await _httpClient
        .post(
          uri,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
          body: jsonEncode(payload),
        )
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
      final response = await _httpClient
          .get(uri)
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
