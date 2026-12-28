import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'file_pick.dart';

void _log(String message) {
  if (kDebugMode) debugPrint(message);
}

StateError _pickerError() => StateError(
      'Não foi possível abrir o seletor de arquivos. Verifique se '
      'o xdg-desktop-portal ou o zenity está instalado e tente '
      'novamente.',
    );

/// Resultado da resposta do portal: status 0 = sucesso,
/// 1 = pessoa cancelou, 2 = falha do backend.
enum PortalOutcome { success, cancelled, failed }

PortalOutcome portalOutcome(int status) => switch (status) {
      0 => PortalOutcome.success,
      1 => PortalOutcome.cancelled,
      _ => PortalOutcome.failed,
    };

/// No Linux o file_picker só fala com o XDG Desktop Portal e
/// devolve null tanto para cancelamento quanto para falha do
/// backend — botão morto silencioso. Aqui a chamada ao portal é
/// própria, lendo o status da resposta: falha cai para o zenity
/// (declarado no .deb) e, sem ele, vira erro humano visível.
Future<PickedUploadFile?> pickUploadFile() async {
  if (!Platform.isLinux) {
    try {
      final result = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: uploadAllowedExtensions,
      );
      if (result == null) return null;
      return PickedUploadFile(
          name: result.name, readAsBytes: result.readAsBytes);
    } catch (error) {
      _log('Seletor de arquivo falhou: $error');
      throw StateError(
        'Não foi possível abrir o seletor de arquivos. Tente novamente.',
      );
    }
  }
  try {
    return await _pickViaPortal();
  } on _PortalFailed {
    return pickWithZenity();
  }
}

class _PortalFailed implements Exception {}

Future<PickedUploadFile?> _pickViaPortal() async {
  final client = DBusClient.session();
  try {
    final chooser = DBusRemoteObject(
      client,
      name: 'org.freedesktop.portal.Desktop',
      path: DBusObjectPath('/org/freedesktop/portal/desktop'),
    );
    // Preflight: conecta e confirma a interface FileChooser.
    await chooser.getProperty(
      'org.freedesktop.portal.FileChooser',
      'version',
      signature: DBusSignature('u'),
    );
    final token = 'acessilia_${DateTime.now().microsecondsSinceEpoch}';
    final sender = client.uniqueName.replaceFirst(':', '').replaceAll('.', '_');
    final requestPath = DBusObjectPath(
      '/org/freedesktop/portal/desktop/request/$sender/$token',
    );
    final responses = DBusSignalStream(
      client,
      sender: 'org.freedesktop.portal.Desktop',
      interface: 'org.freedesktop.portal.Request',
      name: 'Response',
      path: requestPath,
    );
    final firstResponse = responses.first;
    final filters = DBusArray(
      DBusSignature.struct([
        DBusSignature.string,
        DBusSignature.array(
          DBusSignature.struct([DBusSignature.uint32, DBusSignature.string]),
        ),
      ]),
      [
        DBusStruct([
          DBusString('Material'),
          DBusArray(
            DBusSignature.struct(
                [DBusSignature.uint32, DBusSignature.string]),
            [
              for (final ext in uploadAllowedExtensions) ...[
                DBusStruct([DBusUint32(0), DBusString('*.$ext')]),
                DBusStruct(
                    [DBusUint32(0), DBusString('*.${ext.toUpperCase()}')]),
              ],
            ],
          ),
        ]),
      ],
    );
    await chooser.callMethod(
      'org.freedesktop.portal.FileChooser',
      'OpenFile',
      [
        DBusString(''),
        DBusString('Selecionar arquivo do material'),
        DBusDict.stringVariant({
          'handle_token': DBusString(token),
          'modal': DBusBoolean(true),
          'multiple': DBusBoolean(false),
          'filters': filters,
        }),
      ],
      replySignature: DBusSignature('o'),
    );
    final signal = await firstResponse;
    final status = signal.values[0].asUint32();
    switch (portalOutcome(status)) {
      case PortalOutcome.cancelled:
        return null;
      case PortalOutcome.failed:
        _log('Portal respondeu falha (status $status)');
        throw _PortalFailed();
      case PortalOutcome.success:
        final results = signal.values[1].asStringVariantDict();
        final uris = results['uris']?.asStringArray().toList() ?? const [];
        if (uris.isEmpty) throw _PortalFailed();
        return await _pickedFromPath(Uri.parse(uris.first).toFilePath());
    }
  } on _PortalFailed {
    rethrow;
  } on StateError {
    rethrow; // validação do arquivo: erro humano, não fallback
  } catch (error) {
    _log('Portal indisponível: $error');
    throw _PortalFailed();
  } finally {
    await client.close();
  }
}

Future<PickedUploadFile> _pickedFromPath(String path) async {
  final name = path.split('/').last;
  final extension =
      name.contains('.') ? name.split('.').last.toLowerCase() : '';
  final type = await FileSystemEntity.type(path);
  if (!uploadAllowedExtensions.contains(extension) ||
      type != FileSystemEntityType.file) {
    throw StateError(
      'O arquivo selecionado não é de um tipo aceito ou não pôde '
      'ser lido. Selecione um PDF, documento, apresentação, texto '
      'ou imagem.',
    );
  }
  final file = File(path);
  return PickedUploadFile(name: name, readAsBytes: file.readAsBytes);
}

/// Fallback Linux via zenity. Exit 1 sem stderr = cancelamento;
/// exit 1 com stderr (ex.: sem display) e demais erros viram
/// [StateError] humano — nunca falha silenciosa.
Future<PickedUploadFile?> pickWithZenity({
  Future<ProcessResult> Function(String, List<String>)? runProcess,
}) async {
  final run = runProcess ?? Process.run;
  ProcessResult result;
  try {
    result = await run('zenity', [
      '--file-selection',
      '--title=Selecionar arquivo do material',
      '--file-filter=Material | '
          '${uploadAllowedExtensions.map((e) => '*.$e *.${e.toUpperCase()}').join(' ')}',
    ]);
  } catch (error) {
    _log('Zenity indisponível: $error');
    throw _pickerError();
  }
  final stderr = (result.stderr as String).trim();
  if (result.exitCode == 1 && stderr.isEmpty) return null;
  final path = (result.stdout as String).replaceAll(RegExp(r'\r?\n$'), '');
  if (result.exitCode != 0 || path.isEmpty) {
    _log('Zenity falhou (${result.exitCode}): $stderr');
    throw _pickerError();
  }
  return _pickedFromPath(path);
}
