import 'package:acessilia_app/src/rfw/acessilia_local_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rfw/formats.dart';
import 'package:rfw/rfw.dart';

/// Etapa D, item 9: o texto do material era UM nó gigante
/// (`Text(data.materialText)`). O `AccessibleLongText` renderiza os
/// blocos estruturados do servidor com um nó de semântica por
/// parágrafo, cabeçalhos com nível real, texto selecionável
/// (SelectionArea, uma parada de Tab) e sem repetir o título —
/// inclusive no fallback de texto corrido (cache/tela antiga).
///
/// Sonda central: material com 12 parágrafos e cabeçalhos precisa
/// virar 12 nós de parágrafo separados na árvore de semântica.

Future<void> _pumpRfw(
  WidgetTester tester,
  String rfwtxt, {
  Map<String, Object> data = const <String, Object>{},
}) async {
  final runtime = Runtime()
    ..update(
      const LibraryName(<String>['core', 'widgets']),
      createAcessiliaCoreWidgets(),
    )
    ..update(
      const LibraryName(<String>['core', 'material']),
      createAcessiliaMaterialWidgets(),
    )
    ..update(
      const LibraryName(<String>['acessilia', 'accessibility']),
      createAcessiliaAccessibilityWidgets(),
    )
    ..update(
      const LibraryName(<String>['acessilia', 'forms']),
      createAcessiliaFormWidgets(),
    );
  addTearDown(runtime.dispose);
  runtime.update(const LibraryName(<String>['main']), parseLibraryFile(rfwtxt));

  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RemoteWidget(
          runtime: runtime,
          data: DynamicContent(data),
          widget: const FullyQualifiedWidgetName(
            LibraryName(<String>['main']),
            'root',
          ),
          onEvent: (String name, DynamicMap arguments) {},
        ),
      ),
    ),
  );
  await tester.pump();
}

List<SemanticsData> _allSemantics(WidgetTester tester) {
  SemanticsNode? root;
  void search(PipelineOwner owner) {
    root ??= owner.semanticsOwner?.rootSemanticsNode;
    owner.visitChildren(search);
  }

  search(tester.binding.rootPipelineOwner);
  final result = <SemanticsData>[];
  void visit(SemanticsNode node) {
    result.add(node.getSemanticsData());
    node.visitChildren((SemanticsNode child) {
      visit(child);
      return true;
    });
  }

  if (root != null) visit(root!);
  return result;
}

List<SemanticsData> _announcements(WidgetTester tester, String needle) =>
    _allSemantics(tester).where((d) => d.label.contains(needle)).toList();

const String _imports = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;
''';

const String _screen =
    '''
$_imports
widget root = ListView(
  padding: [16.0],
  children: [
    SemanticHeader(text: data.materialTitle, level: 2),
    SizedBox(height: 16.0),
    AccessibleLongText(
      blocks: data.materialBlocks,
      text: data.materialText,
      title: data.materialTitle,
    ),
    SizedBox(height: 24.0),
    ElevatedButton(
      onPressed: event "tts" { text: data.materialText },
      child: Text(text: "Ouvir o texto do material"),
    ),
  ],
);
''';

void main() {
  testWidgets('12 parágrafos viram 12 nós separados, headings com nível', (
    tester,
  ) async {
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': 'texto corrido que o TTS fala',
        'materialBlocks': <Map<String, Object>>[
          // Título repetido no primeiro bloco: tem de sumir.
          {'kind': 'heading', 'text': 'Aula de Limites', 'level': 3},
          {'kind': 'heading', 'text': 'Capítulo um', 'level': 3},
          for (var i = 1; i <= 6; i++)
            {'kind': 'paragraph', 'text': 'Parágrafo $i do material.'},
          {'kind': 'heading', 'text': 'Exercícios', 'level': 4},
          for (var i = 7; i <= 12; i++)
            {'kind': 'paragraph', 'text': 'Parágrafo $i do material.'},
        ],
      },
    );

    // Título uma vez só (o H2 da tela), nível 2.
    final title = _announcements(tester, 'Aula de Limites');
    expect(title, hasLength(1));
    expect(title.single.flagsCollection.isHeader, isTrue);
    expect(title.single.headingLevel, 2);

    // 12 nós de parágrafo, cada um com um parágrafo só.
    for (var i = 1; i <= 12; i++) {
      final nodes = _announcements(tester, 'Parágrafo $i do material.');
      expect(nodes, hasLength(1), reason: 'parágrafo $i duplicado/ausente');
      expect(
        'Parágrafo'.allMatches(nodes.single.label).length,
        1,
        reason: 'nó gigante com mais de um parágrafo: ${nodes.single.label}',
      );
      expect(nodes.single.flagsCollection.isHeader, isFalse);
    }
    // Nenhum nó carrega o material inteiro.
    for (final node in _allSemantics(tester)) {
      expect(node.label, isNot(contains('texto corrido que o TTS fala')));
    }

    final chapter = _announcements(tester, 'Capítulo um').single;
    expect(chapter.flagsCollection.isHeader, isTrue);
    expect(chapter.headingLevel, 3);
    final exercises = _announcements(tester, 'Exercícios').single;
    expect(exercises.flagsCollection.isHeader, isTrue);
    expect(exercises.headingLevel, 4);
  });

  testWidgets('selecionável: SelectionArea, copiar e uma parada de Tab', (
    tester,
  ) async {
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': 'Parágrafo um do material.',
        'materialBlocks': <Map<String, Object>>[
          for (var i = 1; i <= 12; i++)
            {'kind': 'paragraph', 'text': 'Parágrafo $i do material.'},
        ],
      },
    );

    expect(find.byType(SelectionArea), findsOneWidget);
    // Nada de SelectableText (campo de texto na semântica).
    expect(find.byType(SelectableText), findsNothing);

    // Tab: a região de seleção é exatamente UMA parada (não 12,
    // não zero), depois o botão, e o ciclo recomeça na região —
    // ou seja, só há duas paradas na tela inteira.
    final focusLabels = <String?>[];
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      focusLabels.add(FocusManager.instance.primaryFocus?.debugLabel);
    }
    expect(
      focusLabels.take(2).where((label) => label == 'SelectableRegion'),
      hasLength(1),
      reason: 'paradas de Tab: $focusLabels',
    );
    expect(focusLabels[0], 'SelectableRegion');
    expect(focusLabels[1], isNot('SelectableRegion'));
    expect(focusLabels[2], 'SelectableRegion');

    // Toque longo seleciona e oferece copiar.
    await tester.longPress(find.text('Parágrafo 1 do material.'));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
  });

  testWidgets('fallback texto corrido: parágrafos e heading detectados', (
    tester,
  ) async {
    final text = [
      'Aula de Limites',
      'Capítulo 1: Limites',
      for (var i = 1; i <= 12; i++) 'Parágrafo $i do material.',
    ].join('\n\n');
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': text,
        'materialBlocks': <Object>[],
      },
    );

    expect(_announcements(tester, 'Aula de Limites'), hasLength(1));
    final heading = _announcements(tester, 'Capítulo 1: Limites').single;
    expect(heading.flagsCollection.isHeader, isTrue);
    expect(heading.headingLevel, 3);
    for (var i = 1; i <= 12; i++) {
      final nodes = _announcements(tester, 'Parágrafo $i do material.');
      expect(nodes, hasLength(1), reason: 'parágrafo $i');
      expect('Parágrafo'.allMatches(nodes.single.label).length, 1);
    }
  });

  testWidgets('fallback: falsos headings continuam parágrafos', (tester) async {
    final falseHeadings = [
      // Capítulo sem separador depois do número.
      'Capítulo 1 Limites e continuidade das funções',
      'Capítulo 2 aborda os limites das funções reais',
      // Decimal que é valor/frase, não numeração de seção.
      '3.14 é uma aproximação de pi',
      '1.2 Apresenta os resultados obtidos no experimento',
      // Caixa alta longa é frase, não título.
      'ESTE É UM AVISO IMPORTANTE PARA TODOS OS ALUNOS DA TURMA',
    ];
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': falseHeadings.join('\n\n'),
        'materialBlocks': <Object>[],
      },
    );

    for (final line in falseHeadings) {
      final nodes = _announcements(tester, line);
      expect(nodes, hasLength(1), reason: line);
      expect(nodes.single.flagsCollection.isHeader, isFalse, reason: line);
    }
    // O único cabeçalho é o título H2 da tela.
    final headers = _allSemantics(tester)
        .where((d) => d.flagsCollection.isHeader)
        .toList();
    expect(headers, hasLength(1));
    expect(headers.single.headingLevel, 2);
  });

  testWidgets('fallback multilinha: meio do parágrafo, borda e fórmula', (
    tester,
  ) async {
    final text = [
      // Heading aparente no MEIO do parágrafo: continua parágrafo.
      'Texto antes da linha de abertura.\n'
          'Capítulo 1: Limites\n'
          'Texto depois da linha de abertura.',
      // Heading na primeira linha do grupo: heading + parágrafo.
      'Capítulo 2: Continuidade\n'
          'Um limite descreve o comportamento da função.',
      // Fórmula multilinha: linhas preservadas, não colapsadas.
      'f(x) = x² + 2x + 1\n'
          'g(x) = 3.14 * x',
    ].join('\n\n');
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': text,
        'materialBlocks': <Object>[],
      },
    );

    final middle = _announcements(tester, 'Capítulo 1: Limites').single;
    expect(middle.flagsCollection.isHeader, isFalse);
    expect(middle.label, contains('Texto antes da linha de abertura.'));
    expect(middle.label, contains('Texto depois da linha de abertura.'));

    final edge = _announcements(tester, 'Capítulo 2: Continuidade').single;
    expect(edge.flagsCollection.isHeader, isTrue);
    expect(edge.headingLevel, 3);
    expect(
      _announcements(
        tester,
        'Um limite descreve o comportamento da função.',
      ).single.flagsCollection.isHeader,
      isFalse,
    );

    final formula = _announcements(tester, 'f(x) = x² + 2x + 1');
    expect(formula, hasLength(1));
    expect(formula.single.label, 'f(x) = x² + 2x + 1\ng(x) = 3.14 * x');
  });

  testWidgets(r'fallback \n simples: 12 linhas, 12 nós; fórmula agrupada', (
    tester,
  ) async {
    final text = [
      for (var i = 1; i <= 12; i++) 'Parágrafo $i do material.',
      'f(x) = x² + 2x + 1',
      'g(x) = 3.14 * x',
    ].join('\n');
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': text,
        'materialBlocks': <Object>[],
      },
    );

    for (var i = 1; i <= 12; i++) {
      final nodes = _announcements(tester, 'Parágrafo $i do material.');
      expect(nodes, hasLength(1), reason: 'parágrafo $i');
      expect('Parágrafo'.allMatches(nodes.single.label).length, 1);
    }
    final formula = _announcements(tester, 'f(x) = x² + 2x + 1');
    expect(formula, hasLength(1));
    expect(formula.single.label, 'f(x) = x² + 2x + 1\ng(x) = 3.14 * x');
  });

  testWidgets('nível do cliente preso em 3-6; listIndex ausente não é 0', (
    tester,
  ) async {
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': 'texto corrido',
        'materialBlocks': <Map<String, Object>>[
          {'kind': 'heading', 'text': 'Nível um forjado', 'level': 1},
          {'kind': 'heading', 'text': 'Nível dois forjado', 'level': 2},
          {'kind': 'heading', 'text': 'Nível nove forjado', 'level': 9},
          {'kind': 'listItem', 'text': 'Passo sem índice', 'ordered': true},
          {
            'kind': 'listItem',
            'text': 'Passo índice zero',
            'ordered': true,
            'listIndex': 0,
          },
          {
            'kind': 'listItem',
            'text': 'Passo numerado',
            'ordered': true,
            'listIndex': 2,
          },
        ],
      },
    );

    // Sob o H2 do título: nunca 1, 2 ou acima de 6.
    expect(_announcements(tester, 'Nível um forjado').single.headingLevel, 3);
    expect(_announcements(tester, 'Nível dois forjado').single.headingLevel, 3);
    expect(_announcements(tester, 'Nível nove forjado').single.headingLevel, 6);
    // Sem índice: sem número inventado (nada de "0.").
    expect(
      _announcements(tester, 'Passo sem índice').single.label,
      'Passo sem índice',
    );
    expect(
      _announcements(tester, 'Passo índice zero').single.label,
      'Passo índice zero',
    );
    for (final node in _allSemantics(tester)) {
      expect(node.label, isNot(contains('0.')));
    }
    expect(
      _announcements(tester, 'Passo numerado').single.label,
      contains('2.'),
    );
  });

  testWidgets('reparte li, pre e frase única longa vindos do servidor', (
    tester,
  ) async {
    final longSentence =
        '${List.filled(40, 'uma cláusula alfa bem longa sobre limites e continuidade').join(', ')}.';
    final longItem = [
      for (var i = 1; i <= 30; i++) 'Frase bravo número $i do item longo.',
    ].join(' ');
    final preLines = [
      for (var i = 1; i <= 40; i++) 'charlie $i: x_$i = $i + ${i + 1}',
    ];
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': 'texto corrido',
        'materialBlocks': <Map<String, Object>>[
          {'kind': 'paragraph', 'text': longSentence},
          {
            'kind': 'listItem',
            'text': longItem,
            'ordered': true,
            'listIndex': 1,
          },
          {'kind': 'preformatted', 'text': preLines.join('\n')},
        ],
      },
    );

    tester.view.physicalSize = const Size(800, 8000);
    await tester.pump();

    final sentenceNodes = _announcements(tester, 'cláusula alfa');
    expect(sentenceNodes.length, greaterThan(2));
    for (final node in sentenceNodes) {
      expect(node.label.length, lessThanOrEqualTo(600));
    }
    expect(sentenceNodes.map((n) => n.label).join(' '), longSentence);

    final itemNodes = _announcements(tester, 'Frase bravo');
    expect(itemNodes.length, greaterThan(1));
    // Índice uma vez só, no primeiro pedaço.
    expect(itemNodes.where((n) => n.label.startsWith('1. ')), hasLength(1));
    expect(
      itemNodes
          .map((n) => n.label.replaceFirst(RegExp(r'^1\. '), ''))
          .join(' '),
      longItem,
    );

    final preNodes = _announcements(tester, 'charlie');
    expect(preNodes.length, greaterThan(1));
    for (final node in preNodes) {
      expect(node.label.length, lessThanOrEqualTo(600));
    }
    expect(preNodes.map((n) => n.label).join('\n'), preLines.join('\n'));
  });

  testWidgets('fallback: imperativo/caixa alta/quantidade não é heading', (
    tester,
  ) async {
    final falseHeadings = [
      '1.2 Calcule o limite da função',
      'Capítulo 1: Resolva os exercícios propostos',
      'CALCULE O LIMITE DA FUNÇÃO',
      'LEIA O TEXTO COM ATENÇÃO',
      'A FUNÇÃO CRESCE SEM PARAR',
      'DOIS MILHÕES DE PESSOAS AFETADAS',
      '2.5 Litros de água foram usados',
      '3.5 Toneladas de carga no caminhão',
      'Amor = respeito e cuidado',
    ];
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': falseHeadings.join('\n\n'),
        'materialBlocks': <Object>[],
      },
    );
    for (final line in falseHeadings) {
      final nodes = _announcements(tester, line);
      expect(nodes, hasLength(1), reason: line);
      expect(nodes.single.flagsCollection.isHeader, isFalse, reason: line);
    }
    final headers = _allSemantics(tester)
        .where((d) => d.flagsCollection.isHeader)
        .toList();
    expect(headers, hasLength(1));
    expect(headers.single.headingLevel, 2);
  });

  testWidgets('fallback: títulos com vírgula, dois-pontos e interrogação', (
    tester,
  ) async {
    final titles = [
      'Capítulo 1: Limites, derivadas e integrais',
      '1.2 Limites: definição e exemplos',
      'Capítulo 2: O que é uma função?',
      'LIMITES, DERIVADAS E INTEGRAIS',
      'O QUE É UM LIMITE?',
    ];
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': titles.join('\n\n'),
        'materialBlocks': <Object>[],
      },
    );
    for (final title in titles) {
      final nodes = _announcements(tester, title);
      expect(nodes, hasLength(1), reason: title);
      expect(nodes.single.flagsCollection.isHeader, isTrue, reason: title);
    }
  });

  testWidgets(r'fallback \n misto: separação local, sem fundir vizinhos', (
    tester,
  ) async {
    final text =
        'Primeiro parágrafo do material.\n'
        'Segundo parágrafo do material.\n\n'
        'Um limite descreve o comportamento\n'
        'da função quando x se aproxima\n'
        'de um valor determinado.\n'
        'Quarto parágrafo do material.';
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': text,
        'materialBlocks': <Object>[],
      },
    );
    for (final paragraph in [
      'Primeiro parágrafo do material.',
      'Segundo parágrafo do material.',
      'Um limite descreve o comportamento da função quando x se '
          'aproxima de um valor determinado.',
      'Quarto parágrafo do material.',
    ]) {
      final nodes = _announcements(tester, paragraph);
      expect(nodes, hasLength(1), reason: paragraph);
      expect(nodes.single.label, paragraph);
    }
  });

  testWidgets('heading longo do servidor e do fallback reparte', (
    tester,
  ) async {
    final longHeading = List.filled(
      30,
      'um título muito longo sobre limites e continuidade',
    ).join(', ');
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': 'texto corrido',
        'materialBlocks': <Map<String, Object>>[
          {'kind': 'heading', 'text': longHeading, 'level': 3},
          {'kind': 'paragraph', 'text': 'Texto do material.'},
        ],
      },
    );
    tester.view.physicalSize = const Size(800, 8000);
    await tester.pump();
    final nodes = _announcements(tester, 'título muito longo');
    expect(nodes.length, greaterThan(1));
    for (final node in nodes) {
      expect(node.label.length, lessThanOrEqualTo(600));
    }
    // Papel de heading uma vez só; continuação é parágrafo.
    expect(nodes.where((n) => n.flagsCollection.isHeader), hasLength(1));
    expect(nodes.map((n) => n.label).join(' '), longHeading);
  });

  testWidgets('lista, citação e pré-formatado: um nó cada, sem duplicar', (
    tester,
  ) async {
    await _pumpRfw(
      tester,
      _screen,
      data: <String, Object>{
        'materialTitle': 'Aula de Limites',
        'materialText': 'texto corrido',
        'materialBlocks': <Map<String, Object>>[
          {'kind': 'listItem', 'text': 'Primeiro item', 'ordered': false},
          {
            'kind': 'listItem',
            'text': 'Segundo passo',
            'ordered': true,
            'listIndex': 2,
            'listDepth': 1,
          },
          {'kind': 'blockquote', 'text': 'Uma citação importante.'},
          {'kind': 'preformatted', 'text': 'x = 3.14'},
        ],
      },
    );

    expect(_announcements(tester, 'Primeiro item'), hasLength(1));
    final ordered = _announcements(tester, 'Segundo passo').single;
    expect(ordered.label, contains('2.'));
    // Citação anunciada como citação, uma vez só.
    final quote = _announcements(tester, 'Uma citação importante.');
    expect(quote, hasLength(1));
    expect(quote.single.label, startsWith('Citação:'));
    expect(_announcements(tester, 'x = 3.14'), hasLength(1));
  });
}
