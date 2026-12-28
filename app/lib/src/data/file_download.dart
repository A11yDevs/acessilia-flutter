import 'dart:typed_data';

import 'file_download_stub.dart'
    if (dart.library.io) 'file_download_io.dart'
    if (dart.library.js_interop) 'file_download_web.dart'
    as impl;

/// Resultado de salvar (e, quando possível, abrir) um arquivo baixado.
class SavedDownload {
  const SavedDownload({required this.filename, this.path, this.opened = false});

  /// Nome final do arquivo (já sanitizado, sem caminho).
  final String filename;

  /// Caminho onde ficou salvo, quando a plataforma expõe um.
  final String? path;

  /// Se o arquivo foi aberto no aplicativo padrão do sistema.
  final bool opened;
}

/// Nome de arquivo seguro a partir do que a tela/servidor informou:
/// só o nome base, sem pastas, sem caracteres de caminho e nunca
/// vazio (a tela é conteúdo remoto e não escolhe onde gravar).
String sanitizeDownloadFilename(
  String? raw, {
  String fallback = 'arquivo-baixado',
}) {
  var name = (raw ?? '').trim().replaceAll('\\', '/');
  name = name.split('/').last.trim();
  name = name.replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_');
  name = name.replaceAll(RegExp(r'^\.+'), '');
  if (name.isEmpty || name == '.' || name == '..') return fallback;
  if (name.length > 120) {
    final dot = name.lastIndexOf('.');
    final rawExtension = dot > 0 ? name.substring(dot) : '';
    final extension = rawExtension.length <= 20 ? rawExtension : '';
    name = '${name.substring(0, 120 - extension.length)}$extension';
  }
  return name;
}

/// Salva [bytes] como [filename] e tenta abrir o arquivo.
///
/// Lança [StateError] com mensagem humana quando a plataforma não
/// consegue salvar; abrir é melhor esforço (o arquivo salvo continua
/// valendo e o caminho volta em [SavedDownload.path] para anunciar).
Future<SavedDownload> saveAndOpenDownload({
  required Uint8List bytes,
  required String filename,
}) {
  return impl.saveAndOpenDownload(
    bytes: bytes,
    filename: sanitizeDownloadFilename(filename),
  );
}
