import 'dart:io';

import 'package:acessilia_app/src/data/file_pick_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('zenity exit 1 é cancelamento silencioso', () async {
    final picked = await pickWithZenity(
      runProcess: (_, _) async => ProcessResult(0, 1, '', ''),
    );
    expect(picked, isNull);
  });

  test('zenity ausente vira erro humano visível', () async {
    expect(
      () => pickWithZenity(
        runProcess: (_, _) async => throw const ProcessException('zenity', []),
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('seletor de arquivos'),
        ),
      ),
    );
  });

  test('zenity devolve arquivo aceito', () async {
    final dir = await Directory.systemTemp.createTemp('pick');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/material.pdf');
    await file.writeAsBytes([1, 2]);
    final picked = await pickWithZenity(
      runProcess: (_, _) async => ProcessResult(0, 0, '${file.path}\n', ''),
    );
    expect(picked?.name, 'material.pdf');
    expect(await picked!.readAsBytes(), [1, 2]);
  });
  test('status do portal: 1 cancela, 2 falha (cai p/ zenity)', () {
    expect(portalOutcome(0), PortalOutcome.success);
    expect(portalOutcome(1), PortalOutcome.cancelled);
    expect(portalOutcome(2), PortalOutcome.failed);
  });

  test('zenity exit 1 com stderr é erro, não cancelamento', () async {
    expect(
      () => pickWithZenity(
        runProcess: (_, _) async =>
            ProcessResult(0, 1, '', 'cannot open display'),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('zenity extensão rejeitada vira erro humano', () async {
    final dir = await Directory.systemTemp.createTemp('pick-ext');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/programa.exe');
    await file.writeAsBytes([1]);
    expect(
      () => pickWithZenity(
        runProcess: (_, _) async => ProcessResult(0, 0, '${file.path}\n', ''),
      ),
      throwsA(isA<StateError>()),
    );
  });
}
