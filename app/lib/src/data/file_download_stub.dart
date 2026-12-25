import 'dart:typed_data';

import 'file_download.dart';

/// Plataforma sem sistema de arquivos acessível ao aplicativo.
Future<SavedDownload> saveAndOpenDownload({
  required Uint8List bytes,
  required String filename,
}) async {
  throw StateError(
    'Baixar arquivos não é suportado neste aparelho. '
    'Tente pelo computador ou pelo celular.',
  );
}
