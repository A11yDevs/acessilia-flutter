import 'dart:typed_data';

/// Web: sem sistema de arquivos, a data URI é a fonte do player.
Future<Uri> audioSourceUriForWavBytes(Uint8List bytes) async =>
    Uri.dataFromBytes(bytes, mimeType: 'audio/wav');

/// Web: nada a descartar.
Future<void> deleteAudioSourceUri(Uri? uri) async {}
