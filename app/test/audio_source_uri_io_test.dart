import 'dart:io';
import 'dart:typed_data';

import 'package:acessilia_app/src/data/audio_source_uri.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bytes WAV viram URI de arquivo temporário tocável', () async {
    final bytes = Uint8List.fromList(<int>[82, 73, 70, 70, 1, 2, 3]);
    final uri = await audioSourceUriForWavBytes(bytes);
    expect(uri.scheme, 'file');
    expect(uri.path, endsWith('.wav'));
    final file = File.fromUri(uri);
    expect(await file.readAsBytes(), bytes);
    await deleteAudioSourceUri(uri);
    expect(await file.exists(), isFalse);
  });

  test('chamadas seguidas geram arquivos únicos e íntegros', () async {
    final a = Uint8List.fromList(<int>[1, 2, 3]);
    final b = Uint8List.fromList(<int>[4, 5, 6, 7]);
    final uriA = await audioSourceUriForWavBytes(a);
    final uriB = await audioSourceUriForWavBytes(b);
    expect(uriA, isNot(uriB));
    expect(await File.fromUri(uriA).readAsBytes(), a);
    expect(await File.fromUri(uriB).readAsBytes(), b);
    await deleteAudioSourceUri(uriA);
    await deleteAudioSourceUri(uriB);
    expect(await File.fromUri(uriA).exists(), isFalse);
    expect(await File.fromUri(uriB).exists(), isFalse);
  });
}
