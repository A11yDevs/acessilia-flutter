import 'dart:typed_data';

import 'file_pick_stub.dart'
    if (dart.library.io) 'file_pick_io.dart'
    if (dart.library.js_interop) 'file_pick_web.dart'
    as impl;

/// Extensões aceitas no envio de material.
const uploadAllowedExtensions = <String>[
  'pdf', 'docx', 'doc', 'pptx', 'ppt', 'txt', 'png', 'jpg', 'jpeg',
];

/// Arquivo escolhido para envio, independente do seletor usado
/// (portal do sistema, zenity ou navegador).
class PickedUploadFile {
  const PickedUploadFile({required this.name, required this.readAsBytes});

  final String name;
  final Future<Uint8List> Function() readAsBytes;
}

/// Abre o seletor de arquivo. Devolve null só em cancelamento;
/// falha do seletor lança [StateError] com mensagem humana para
/// a tela exibir e anunciar (nunca falha silenciosa).
Future<PickedUploadFile?> pickUploadFile() => impl.pickUploadFile();
