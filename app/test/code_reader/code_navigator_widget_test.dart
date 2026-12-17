import 'package:acessilia_app/src/code_reader/code_reader.dart';
import 'package:acessilia_app/src/code_reader/ui/code_editor_pane.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  testWidgets('navegação por teclado na árvore e sincronização com o editor', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    final fixture = loadCst('exemplo');
    final parser = JsonCstParser(<String, CstNode>{fixture.source: fixture.root});
    final earcons = SilentEarconPlayer();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CodeNavigator(
          source: fixture.source,
          title: 'calcular-frete.js',
          parser: parser,
          earcons: earcons,
          pack: loadPack(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    const fn = 'função calcularFrete, 2 parâmetros: peso, destino, corpo com 4 instruções';
    expect(find.text(fn), findsOneWidget);

    // Foca a árvore clicando no item e navega por teclado.
    await tester.tap(find.text(fn));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(earcons.played.last, Earcon.scopeEnter);
    expect(find.text('2 parâmetros: peso, destino'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(earcons.played.last, Earcon.depth);

    // Rótulo do item focado: resumo + nível + posição, estado selecionado.
    final focused = find.bySemanticsLabel('constante taxaBase recebe 10, nível 2, 2 de 5');
    expect(focused, findsOneWidget);
    expect(tester.getSemantics(focused), containsSemantics(
      label: 'constante taxaBase recebe 10, nível 2, 2 de 5',
      isSelected: true,
    ));

    // Árvore → editor: o trecho do nó focado fica destacado.
    final field = tester.widget<TextField>(find.byType(TextField));
    final text = field.controller! as HighlightingTextController;
    expect(text.highlight?.startOffset, fixture.source.indexOf('const taxaBase'));

    // Enter seleciona o trecho no editor.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(text.selection.textInside(text.text), 'const taxaBase = 10;');

    // Condicional: o estado recolhido vai como flag nativa "expanded".
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final ifItem = find.bySemanticsLabel(RegExp(r'^condicional se: peso maior que 30'));
    expect(tester.getSemantics(ifItem), containsSemantics(
      label: 'condicional se: peso maior que 30 e destino estritamente diferente de texto local, '
          'bloco com 1 instrução, com senão se, nível 2, 3 de 5',
      isSelected: true,
      hasExpandedState: true,
      isExpanded: false,
    ));

    // Seta para a esquerda volta ao pai com o earcon de saída.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(earcons.played.last, Earcon.scopeExit);
    semantics.dispose();
  });

  testWidgets('arquivo .py abre em Python, com regras e seletor de linguagem', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    final fixture = loadCst('exemplo', language: 'python');
    final parser = JsonCstParser(<String, CstNode>{fixture.source: fixture.root});

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CodeNavigator(
          source: fixture.source,
          title: 'calcular_frete.py',
          parser: parser,
          earcons: SilentEarconPlayer(),
          pack: loadPack(language: 'python'),
        ),
      ),
    ));
    // O leitor carrega assets (E/S real) antes de montar a árvore, e o indicador
    // de carregamento anima sem parar: em vez de pumpAndSettle, alterna turnos
    // reais do laço de eventos com quadros, por um tempo limitado.
    for (var i = 0; i < 40 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 500));

    final failure = find.textContaining('Não foi possível abrir');
    expect(failure, findsNothing,
        reason: failure.evaluate().isEmpty ? '' : (failure.evaluate().first.widget as Text).data);
    expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'o leitor não terminou de carregar');
    expect(find.text('Linguagem: Python'), findsOneWidget);
    expect(find.text('função calcular_frete, 2 parâmetros: peso, destino, corpo com 4 instruções'), findsOneWidget);
    semantics.dispose();
  });
}
