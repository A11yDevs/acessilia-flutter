import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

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
    return RfwScreenData(
      screenId: json['screenId'] as String? ?? 'unknown',
      title: json['title'] as String? ?? '',
      rfwtxt: json['rfwtxt'] as String? ?? '',
      initialData: rawInitialData is Map
          ? rawInitialData.map(
              (key, value) => MapEntry(key.toString(), value as Object),
            )
          : const <String, Object>{},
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

  final String baseUrl;
  final http.Client _httpClient;
  final Future<SharedPreferences> Function() _prefsProvider;

  static String _defaultBaseUrl() {
    const defined = String.fromEnvironment('SDUI_BASE_URL');
    if (defined.isNotEmpty) {
      return defined;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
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
        final jsonMap = jsonDecode(response.body) as Map<String, dynamic>;
        final screen = RfwScreenData.fromJson(jsonMap);
        final prefs = await _prefsProvider();
        await prefs.setString(cacheKey, response.body);
        return RfwFetchResult(screen: screen);
      }
    } catch (_) {
      // Fallback to cache or bundled offline RFW template below.
    }

    final prefs = await _prefsProvider();
    final cachedRaw = prefs.getString(cacheKey);
    if (cachedRaw != null) {
      final jsonMap = jsonDecode(cachedRaw) as Map<String, dynamic>;
      return RfwFetchResult(
        screen: RfwScreenData.fromJson(jsonMap),
        isFromCache: true,
      );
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

    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) {
      return decoded['message'] as String? ??
          decoded['error'] as String? ??
          'Resposta recebida do servidor.';
    }
    return 'Resposta recebida do servidor.';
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
