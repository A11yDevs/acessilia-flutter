// ignore_for_file: deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';

import 'file_download.dart';

/// No navegador, o download é o do próprio navegador: um link
/// temporário com o conteúdo em memória, clicado uma vez. Quem
/// anuncia o início e o fim é a página, como nas outras plataformas.
Future<SavedDownload> saveAndOpenDownload({
  required Uint8List bytes,
  required String filename,
}) async {
  final blob = html.Blob(<Object>[bytes]);
  final url = html.Url.createObjectUrlFromBlob(blob);
  try {
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
  } finally {
    html.Url.revokeObjectUrl(url);
  }
  return SavedDownload(filename: filename, opened: true);
}
