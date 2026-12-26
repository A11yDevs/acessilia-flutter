import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Grava os bytes WAV num arquivo temporário e devolve a URI de
/// arquivo, que o libmpv (media_kit) abre normalmente.
///
/// A pasta é criada com [Directory.createTemp]: nome aleatório e
/// permissão 0700 no POSIX, para o áudio do texto do usuário não
/// ficar legível por outros usuários locais num /tmp compartilhado.
/// Quem chama deve descartar com [deleteAudioSourceUri] ao trocar
/// de áudio, sair da tela ou falhar o carregamento.
Future<Uri> audioSourceUriForWavBytes(Uint8List bytes) async {
  Directory base;
  try {
    base = await getTemporaryDirectory();
  } catch (_) {
    base = Directory.systemTemp;
  }
  final dir = await base.createTemp('acessilia-tts-');
  final file = File('${dir.path}/audio.wav');
  await file.writeAsBytes(bytes, flush: true);
  return file.uri;
}

/// Descarta o temporário criado por [audioSourceUriForWavBytes]
/// (arquivo e pasta). Best-effort: erro (ex.: arquivo travado no
/// Windows) é ignorado, nunca quebra o player.
Future<void> deleteAudioSourceUri(Uri? uri) async {
  if (uri == null || uri.scheme != 'file') return;
  try {
    final dir = File.fromUri(uri).parent;
    if (dir.path.split(Platform.pathSeparator).last.startsWith(
      'acessilia-tts-',
    )) {
      await dir.delete(recursive: true);
    }
  } catch (_) {
    // Temporário órfão é limpo pelo sistema; não interromper o uso.
  }
}
