import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'file_download.dart';

/// No navegador, o download é o do próprio navegador: um link
/// temporário com o conteúdo em memória, clicado uma vez. Quem
/// anuncia o início e o fim é a página, como nas outras plataformas.
/// (package:web + dart:js_interop; dart:html foi descontinuado e
/// não compila para Wasm.)
Future<SavedDownload> saveAndOpenDownload({
  required Uint8List bytes,
  required String filename,
}) async {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'application/octet-stream'),
  );
  final url = web.URL.createObjectURL(blob);
  try {
    final anchor =
        web.document.createElement('a') as web.HTMLAnchorElement
          ..href = url
          ..download = filename
          ..style.display = 'none';
    web.document.body?.appendChild(anchor);
    anchor.click();
    anchor.remove();
  } finally {
    web.URL.revokeObjectURL(url);
  }
  return SavedDownload(filename: filename, opened: true);
}
