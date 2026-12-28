import 'package:acessilia_app/src/code_reader/code_reader.dart';
import 'package:acessilia_app/src/code_reader/ui/code_tree_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/sdui_test_harness.dart';
import 'test_support.dart';

/// Tela `code_reader` completa, como o servidor a manda (fixture
/// gerada), dentro da página do app. A árvore, a fala e o teclado do
/// leitor têm testes próprios nesta pasta; aqui vale a integração.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  const jsFunction = 'função calcularFrete, 2 parâmetros: peso, destino, corpo com 4 instruções';

  String? focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

  bool focusInTree() {
    var inside = false;
    FocusManager.instance.primaryFocus?.context?.visitAncestorElements((element) {
      inside = element.widget is CodeTreeView;
      return !inside;
    });
    return inside;
  }

  testWidgets('abre pela tela do servidor, com Voltar, opções e árvore', (tester) async {
    await pumpScreenPage(tester, 'code_reader');

    expect(find.text('Voltar'), findsOneWidget);
    expect(find.text('Linguagem: JavaScript'), findsOneWidget);
    expect(find.text(jsFunction), findsOneWidget);
    expectSingleH1(tester, 'code_reader');
    expectInteractiveLabelled(tester, 'code_reader');
  });

  testWidgets('F6 e F8 funcionam com o foco ainda no conteúdo da página', (tester) async {
    await pumpScreenPage(tester, 'code_reader');
    expect(focusLabel(), 'conteudo-principal');

    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pumpAndSettle();
    expect(focusInTree(), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.f8);
    await tester.pumpAndSettle();
    expect(focusLabel(), 'code-toolbar');
  });

  // Também protege a leitura dos assets: com o cache de `loadString`, a
  // segunda tela aberta no mesmo arquivo de teste nunca terminava de carregar.
  testWidgets('arquivo .py abre em Python', (tester) async {
    useViewport(tester, const Size(1400, 900));
    final fixture = loadCst('exemplo', language: 'python');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CodeNavigator(
          source: fixture.source,
          title: 'calcular_frete.py',
          parser: JsonCstParser(<String, CstNode>{fixture.source: fixture.root}),
          earcons: SilentEarconPlayer(),
          settingsStore: MemorySettingsStore(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Linguagem: Python'), findsOneWidget);
    expect(find.text('função calcular_frete, 2 parâmetros: peso, destino, corpo com 4 instruções'), findsOneWidget);
  });
}
