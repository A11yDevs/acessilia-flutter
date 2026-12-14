import 'dart:convert' show json;

import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:acessilia_sdui_server/src/services/piper_tts_service.dart';
import 'package:acessilia_sdui_server/src/store/acessilia_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Handler handler;

  setUp(() {
    handler = createSduiRouter(
      store: AcessiliaStore(enablePersistence: false),
    ).call;
  });

  test('PiperTtsService.getAvailableVoices returns voices', () {
    final tts = PiperTtsService();
    final voices = tts.getAvailableVoices();
    expect(voices, isNotEmpty);
    expect(voices.first.containsKey('id'), isTrue);
    expect(voices.first.containsKey('name'), isTrue);
  });

  test('PiperTtsService.applyCssSpeechAndLexicon strips HTML and applies lexicon', () {
    final tts = PiperTtsService();
    final clean = tts.applyCssSpeechAndLexicon('<h1>Olá Acessilia</h1>\n<p>Texto &amp; mais</p>');
    expect(clean, isNot(contains('<h1>')));
    expect(clean, isNot(contains('&amp;')));
    expect(clean, contains('Acessília'));
    expect(clean.endsWith('.'), isTrue);
  });

  test('PiperTtsService.synthesizeChunk returns a valid WAV buffer', () async {
    final tts = PiperTtsService();
    final wav = await tts.synthesizeChunk('Olá, mundo. Teste de síntese.');
    expect(wav, isNotNull);
    expect(wav.length, greaterThan(44));
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
  });

  test('GET /api/v1/materials/1/tts/audio returns WAV audio (200)', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/materials/1/tts/audio')),
    );
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], 'audio/wav');
  });

  test('GET /api/v1/materials/1/tts/audio?text= custom text returns WAV (200)', () async {
    final uri = Uri.parse('http://localhost/api/v1/materials/1/tts/audio')
        .replace(queryParameters: {'text': 'Texto customizado para síntese de áudio.'});
    final response = await handler(Request('GET', uri));
    expect(response.statusCode, 200);
  });

  test('GET /api/v1/materials/1/tts/audio with voice and rate returns WAV (200)', () async {
    final uri = Uri.parse('http://localhost/api/v1/materials/1/tts/audio')
        .replace(queryParameters: {
          'text': 'Teste de voz e taxa.',
          'voice': 'pt_BR-faber-medium',
          'rate': '1.2',
        });
    final response = await handler(Request('GET', uri));
    expect(response.statusCode, 200);
  });

  test('GET /api/v1/materials/99999/tts/audio returns 404 for missing material', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/materials/99999/tts/audio')),
    );
    expect(response.statusCode, 404);
  });

  test('GET /api/v1/materials/abc/tts/audio returns 400 for invalid id', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/materials/abc/tts/audio')),
    );
    expect(response.statusCode, 400);
  });

  test('GET /api/v1/tts/synthesize with text returns WAV audio (200)', () async {
    final uri = Uri.parse('http://localhost/api/v1/tts/synthesize')
        .replace(queryParameters: {'text': 'Olá, mundo. Teste de síntese de fala.'});
    final response = await handler(Request('GET', uri));
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], 'audio/wav');
  });

  test('GET /api/v1/tts/synthesize without text returns 400', () async {
    final response = await handler(
      Request('GET', Uri.parse('http://localhost/api/v1/tts/synthesize')),
    );
    expect(response.statusCode, 400);
  });

  test('POST /api/v1/tts/synthesize with JSON body returns WAV audio (200)', () async {
    final request = Request(
      'POST',
      Uri.parse('http://localhost/api/v1/tts/synthesize'),
      headers: {'content-type': 'application/json'},
      body: json.encode({'text': 'Texto via POST para síntese.', 'voice': 'pt_BR-faber-medium', 'rate': '1.1'}),
    );
    final response = await handler(request);
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], 'audio/wav');
  });
}
