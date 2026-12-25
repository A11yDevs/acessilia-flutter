import 'dart:io';

import 'package:acessilia_sdui_server/src/screens/screen_builders.dart';
import 'package:test/test.dart';

/// Regra de Jonathan: nada de seta de voltar na barra superior (o
/// leitor de tela lê só "botão"); voltar é sempre o botão "Voltar"
/// com texto no conteúdo da tela. A única exceção é a home, tela
/// inicial/raiz, que não tem para onde voltar.
void main() {
  List<String> screenIds() {
    const candidates = <String>[
      'lib/src/screens/screen_builders.dart',
      'server/lib/src/screens/screen_builders.dart',
    ];
    for (final path in candidates) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final source = file.readAsStringSync();
      final start = source.indexOf('buildScreen');
      final end = source.indexOf('default:', start);
      final region = source.substring(start, end < 0 ? source.length : end);
      return RegExp(
        r"case\s+'([a-z0-9_]+)'\s*:",
      ).allMatches(region).map((m) => m.group(1)!).toList();
    }
    return const <String>[];
  }

  test('toda tela (menos a home) tem exatamente um Voltar por estado', () {
    final ids = screenIds();
    expect(ids, isNotEmpty);
    for (final id in ids) {
      final payload = ScreenBuilders.buildScreen(id);
      expect(payload, isNotNull, reason: id);
      final rfwtxt = payload!.rfwtxt;
      // Cada widget de estado (contentState, emptyState, errorState,
      // loadingState, root de conteúdo) é uma tela que a pessoa pode
      // ver: exatamente UM botão "Voltar…" em cada um — zero é beco
      // sem saída (foi assim que Instituições e os erros ficaram),
      // dois é duplicidade confusa no leitor de tela. O root que só
      // faz switch de estado não é conteúdo e fica de fora.
      for (final part in rfwtxt.split(RegExp(r'\nwidget ')).skip(1)) {
        final name = part.split(' ').first;
        if (name == 'root' && part.contains('= switch')) continue;
        final count = 'Text(text: "Voltar'.allMatches(part).length;
        if (id == 'home') {
          expect(count, 0, reason: 'home é a raiz: sem Voltar');
        } else {
          expect(
            count,
            1,
            reason: '$id/$name: esperado 1 botão Voltar, achados $count',
          );
        }
      }
    }
  });
}
