import 'dart:io';
import 'dart:typed_data';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'file_download.dart';

/// Salva na pasta de downloads do usuário (ou nos documentos do
/// aplicativo, quando o sistema não expõe downloads) e abre o
/// arquivo no aplicativo padrão. Nome repetido ganha sufixo
/// `(1)`, `(2)`... em vez de sobrescrever o download anterior.
Future<SavedDownload> saveAndOpenDownload({
  required Uint8List bytes,
  required String filename,
}) async {
  Directory? directory;
  try {
    directory = await getDownloadsDirectory();
  } catch (_) {
    directory = null;
  }
  directory ??= await getApplicationDocumentsDirectory();
  await directory.create(recursive: true);

  var file = File('${directory.path}/$filename');
  if (await file.exists()) {
    final dot = filename.lastIndexOf('.');
    final stem = dot > 0 ? filename.substring(0, dot) : filename;
    final extension = dot > 0 ? filename.substring(dot) : '';
    for (var suffix = 1; await file.exists(); suffix++) {
      file = File('${directory.path}/$stem ($suffix)$extension');
    }
  }
  await file.writeAsBytes(bytes, flush: true);

  var opened = false;
  try {
    final result = await OpenFilex.open(file.path);
    opened = result.type == ResultType.done;
  } catch (_) {
    // Sem aplicativo para abrir (ex.: zip sem descompactador): o
    // arquivo continua salvo e o caminho é anunciado à pessoa.
    opened = false;
  }
  return SavedDownload(
    filename: file.path.split('/').last,
    path: file.path,
    opened: opened,
  );
}
