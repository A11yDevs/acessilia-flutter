import 'package:acessilia_app/src/code_reader/audio/earcon_player.dart';
import 'package:acessilia_app/src/code_reader/code_reader_core.dart';
import 'package:acessilia_app/src/code_reader/controller/code_reader_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

/// Controlador com o exemplo em JavaScript e earcons silenciosos (gravados).
Future<(CodeReaderController, SilentEarconPlayer)> _controller() async {
  final fixture = loadCst('exemplo');
  final earcons = SilentEarconPlayer();
  final c = CodeReaderController(
    source: fixture.source,
    pack: loadPack(),
    language: loadLanguage('javascript'),
    parser: JsonCstParser(<String, CstNode>{fixture.source: fixture.root}),
    earcons: earcons,
  );
  await c.init();
  return (c, earcons);
}

void main() {
  group('Earcons no controlador (#6)', () {
    test('Enter seleciona o trecho no editor e toca o som de seleção', () async {
      final (c, earcons) = await _controller();
      c.handle(TreeCommand.activate);
      expect(earcons.played.last, Earcon.select);
      expect(c.editorSelectionRequest.value, c.focusedNode!.range);
      c.dispose();
    });

    test('seta para a esquerda num nó aberto recolhe com o som de recolher', () async {
      final (c, earcons) = await _controller();
      c.handle(TreeCommand.right); // abre a função e entra
      c.handle(TreeCommand.left); // volta à função
      expect(earcons.played.last, Earcon.scopeExit);
      c.handle(TreeCommand.left); // recolhe sem sair
      expect(earcons.played.last, Earcon.collapse);
      c.dispose();
    });

    test('volume: limita entre 0 e 1, toca uma amostra e avisa a tela', () async {
      final (c, earcons) = await _controller();
      var notified = 0;
      c.addListener(() => notified++);
      c.setVolume(0.4);
      expect(c.volume, 0.4);
      expect(earcons.masterGain, 0.4);
      expect(earcons.played.last, Earcon.select);
      expect(notified, greaterThan(0));

      c.setVolume(7);
      expect(c.volume, 1.0);
      c.setVolume(-1);
      expect(c.volume, 0.0);

      final before = earcons.played.length;
      c.setVolume(0.0); // mesmo valor: nada acontece
      expect(earcons.played.length, before);
      c.dispose();
    });

    test('desligar os sons anuncia e silencia a navegação', () async {
      final (c, earcons) = await _controller();
      c.setSoundsEnabled(false);
      expect(c.soundsEnabled, isFalse);
      expect(c.announcement, 'Sons de navegação desligados');
      final before = earcons.played.length;
      c.handle(TreeCommand.next);
      expect(earcons.played.length, before);
      c.setSoundsEnabled(true);
      expect(c.announcement, 'Sons de navegação ligados');
      c.dispose();
    });
  });
}
