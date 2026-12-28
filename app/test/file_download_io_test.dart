import 'dart:io';
import 'dart:typed_data';

import 'package:acessilia_app/src/data/file_download_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sem Downloads/Documentos (sem xdg-user-dir) salva no fallback',
      () async {
    final fallback = await Directory.systemTemp.createTemp('dl-fallback');
    addTearDown(() => fallback.delete(recursive: true));
    final file = await saveBytesToFirstWritableDirectory(
      bytes: Uint8List.fromList('conteudo'.codeUnits),
      filename: 'material.txt',
      directoryProviders: [
        () async => null,
        () async => throw StateError('MissingPlatformDirectoryException'),
        () async => fallback,
      ],
    );
    expect(await file.readAsString(), 'conteudo');
    expect(file.path, startsWith(fallback.path));
  });

  test('nome repetido ganha sufixo sem sobrescrever', () async {
    final dir = await Directory.systemTemp.createTemp('dl-suffix');
    addTearDown(() => dir.delete(recursive: true));
    Future<File> save() => saveBytesToFirstWritableDirectory(
          bytes: Uint8List.fromList([1]),
          filename: 'a.txt',
          directoryProviders: [() async => dir],
        );
    expect((await save()).path, endsWith('a.txt'));
    expect((await save()).path, endsWith('a (1).txt'));
  });

  test('nenhuma pasta utilizável lança StateError humano', () async {
    expect(
      () => saveBytesToFirstWritableDirectory(
        bytes: Uint8List.fromList([1]),
        filename: 'a.txt',
        directoryProviders: [() async => null],
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message',
          isNot(contains('detalhe')))),
    );
  });
  test('pasta não gravável cai para a próxima', () async {
    final blocker = await Directory.systemTemp.createTemp('dl-block');
    addTearDown(() => blocker.delete(recursive: true));
    final notDir = File('${blocker.path}/arquivo');
    await notDir.writeAsString('x');
    final fallback = await Directory.systemTemp.createTemp('dl-ok');
    addTearDown(() => fallback.delete(recursive: true));
    final file = await saveBytesToFirstWritableDirectory(
      bytes: Uint8List.fromList([2]),
      filename: 'b.txt',
      directoryProviders: [
        () async => Directory('${notDir.path}/sub'),
        () async => fallback,
      ],
    );
    expect(file.path, startsWith(fallback.path));
  });
}
