import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'file_download.dart';

/// Salva na pasta de downloads do usuário e abre o arquivo no
/// aplicativo padrão. Nome repetido ganha sufixo `(1)`, `(2)`...
/// em vez de sobrescrever o download anterior.
///
/// No Linux, Downloads e Documentos dependem do binário externo
/// `xdg-user-dir` (pacote xdg-user-dirs): sem ele, o path_provider
/// devolve null/lança e o download quebrava sempre, mesmo com o
/// servidor entregando o arquivo. Por isso a cadeia de fallback
/// tenta cada pasta isoladamente e termina em pastas que não
/// dependem desse binário (suporte do app, $HOME/Downloads e
/// temporário do sistema).
Future<SavedDownload> saveAndOpenDownload({
  required Uint8List bytes,
  required String filename,
}) async {
  final file = await saveBytesToFirstWritableDirectory(
    bytes: bytes,
    filename: filename,
    directoryProviders: [
      getDownloadsDirectory,
      getApplicationDocumentsDirectory,
      () async {
        final home = Platform.environment['HOME'];
        return home == null || home.isEmpty
            ? null
            : Directory('$home/Downloads');
      },
      getApplicationSupportDirectory,
      () async => Directory.systemTemp,
    ],
  );

  var opened = false;
  try {
    final result = await OpenFilex.open(file.path);
    opened = result.type == ResultType.done;
  } catch (_) {
    // Sem aplicativo para abrir: arquivo salvo, caminho anunciado.
    opened = false;
  }
  return SavedDownload(
    filename: file.path.split(Platform.pathSeparator).last,
    path: file.path,
    opened: opened,
  );
}

/// Grava [bytes] como [filename] na primeira pasta de
/// [directoryProviders] que existir e aceitar escrita. Cada
/// provedor é tentado isoladamente. Se nenhum funcionar, lança
/// [StateError] com mensagem humana e registra o erro no log.
Future<File> saveBytesToFirstWritableDirectory({
  required Uint8List bytes,
  required String filename,
  required List<Future<Directory?> Function()> directoryProviders,
}) async {
  Object? lastError;
  for (final provider in directoryProviders) {
    try {
      final directory = await provider();
      if (directory == null) continue;
      await directory.create(recursive: true);
      var file = File('${directory.path}${Platform.pathSeparator}$filename');
      if (await file.exists()) {
        final dot = filename.lastIndexOf('.');
        final stem = dot > 0 ? filename.substring(0, dot) : filename;
        final extension = dot > 0 ? filename.substring(dot) : '';
        for (var suffix = 1; await file.exists(); suffix++) {
          file = File(
            '${directory.path}${Platform.pathSeparator}$stem ($suffix)$extension',
          );
        }
      }
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } catch (error) {
      lastError = error;
      debugPrint('Download: pasta não utilizável, tentando a próxima: $error');
    }
  }
  debugPrint('Download: nenhuma pasta utilizável. Último erro: $lastError');
  throw StateError(
    'Não foi possível salvar o arquivo baixado em nenhuma pasta '
    'deste aparelho. Verifique o espaço em disco e as permissões '
    'da pasta de downloads e tente novamente.',
  );
}
