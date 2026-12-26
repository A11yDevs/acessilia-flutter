import 'dart:convert' show json;
import 'dart:typed_data';

import 'package:acessilia_sdui_server/src/data/database.dart';
import 'package:acessilia_sdui_server/src/data/repositories/material_repository.dart';
import 'package:acessilia_sdui_server/src/routes/sdui_routes.dart';
import 'package:acessilia_sdui_server/src/services/piper_tts_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Handler handler;
  late AcessiliaDatabase database;
  late MaterialRepository materials;
  late int materialId;

  setUp(() {
    database = AcessiliaDatabase.inMemory();
    materials = MaterialRepository(database.db);
    // Seed a subject for the material (departmentId=1 from seed)
    database.db.execute(
      "INSERT INTO subjects (department_id, code, name, workload_hours, status) VALUES (1, 'DISC', 'Disciplina', 60, 'ACTIVE')",
    );
    final subjectId = database.db.lastInsertRowId;
    // Seed a material for TTS tests (teacherUserId=2 from seed)
    final material = materials.create(
      subjectId: subjectId,
      teacherUserId: 2,
      title: 'Material de Teste',
      description: '<p>Conteúdo do material para teste de síntese de fala.</p>',
      category: 'APOSTILA',
    );
    materialId = material.id;
    handler = createSduiRouter(database: database).call;
  });

  tearDown(() {
    database.close();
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

  test('fixWavHeaderSizes corrige placeholder RIFF/data do espeak', () {
    final wav = PiperTtsService().generateSyntheticWav();
    final broken = Uint8List.fromList(wav);
    final view = ByteData.view(broken.buffer);
    // Placeholder típico de quem escreve WAV para stdout.
    view.setUint32(4, 0x7fffffff, Endian.little);
    view.setUint32(40, 0x7fffffff, Endian.little);

    final fixed = PiperTtsService.fixWavHeaderSizes(broken);
    final fixedView = ByteData.view(fixed.buffer);
    expect(fixedView.getUint32(4, Endian.little), fixed.length - 8);
    expect(fixedView.getUint32(40, Endian.little), fixed.length - 44);
    // Não muta o buffer de entrada nem o áudio em si.
    expect(view.getUint32(4, Endian.little), 0x7fffffff);
    expect(fixed.sublist(44), wav.sublist(44));
  });

  test('fixWavHeaderSizes acha o data apos subchunk extra', () {
    final wav = PiperTtsService().generateSyntheticWav();
    // Insere um LIST de 5 bytes (+1 padding) entre fmt e data.
    final list = Uint8List(8 + 5 + 1);
    list.setRange(0, 4, 'LIST'.codeUnits);
    ByteData.view(list.buffer).setUint32(4, 5, Endian.little);
    final withList = Uint8List.fromList([
      ...wav.sublist(0, 36),
      ...list,
      ...wav.sublist(36),
    ]);
    final view = ByteData.view(withList.buffer);
    view.setUint32(4, 0xffffffff, Endian.little);
    view.setUint32(36 + list.length + 4, 0xffffffff, Endian.little);

    final fixed = PiperTtsService.fixWavHeaderSizes(withList);
    final fixedView = ByteData.view(fixed.buffer);
    expect(fixedView.getUint32(4, Endian.little), fixed.length - 8);
    expect(
      fixedView.getUint32(36 + list.length + 4, Endian.little),
      fixed.length - (36 + list.length + 8),
    );
  });

  test('fixWavHeaderSizes devolve nao-WAV intacto', () {
    final junk = Uint8List.fromList(List<int>.filled(64, 7));
    expect(PiperTtsService.fixWavHeaderSizes(junk), junk);
  });

  test('GET /api/v1/materials/<id>/tts/audio returns WAV audio (200)', () async {
    final uri = Uri.parse('http://localhost/api/v1/materials/$materialId/tts/audio')
        .replace(queryParameters: {'text': 'Texto para síntese de áudio.'});
    final response = await handler(Request('GET', uri));
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], 'audio/wav');
  });

  test('GET /api/v1/materials/<id>/tts/audio?text= custom text returns WAV (200)', () async {
    final uri = Uri.parse('http://localhost/api/v1/materials/$materialId/tts/audio')
        .replace(queryParameters: {'text': 'Texto customizado para síntese de áudio.'});
    final response = await handler(Request('GET', uri));
    expect(response.statusCode, 200);
  });

  test('GET /api/v1/materials/<id>/tts/audio with voice and rate returns WAV (200)', () async {
    final uri = Uri.parse('http://localhost/api/v1/materials/$materialId/tts/audio')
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
