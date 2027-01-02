import 'dart:convert';

import 'package:acessilia_app/src/code_reader/code_reader_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Object? _roundTrip(Object? o) => jsonDecode(jsonEncode(o));

void main() {
  group('Python × implementação de referência (Tree-sitter real)', () {
    for (final name in <String>['exemplo', 'construcoes', 'variacoes', 'quebrado']) {
      test('$name.py gera o mesmo JSON semântico que a referência', () {
        final doc = serializeFixture(name, language: 'python');
        expect(_roundTrip(doc.toJson()), equals(loadGolden('$name.semantic.json', language: 'python')));
      });
    }

    test('modo literal gera o mesmo JSON que a referência', () {
      final doc = serializeFixture('exemplo', language: 'python', mode: SpeechMode.literal);
      expect(_roundTrip(doc.toJson()), equals(loadGolden('exemplo.literal.json', language: 'python')));
    });

    test('o documento declara a linguagem e a gramática', () {
      final doc = serializeFixture('exemplo', language: 'python');
      expect(doc.language, 'python');
      expect(_roundTrip(doc.toJson()), containsPair('language', 'python'));
    });
  });

  group('Resumos em Python', () {
    late SemanticDocument doc;
    setUp(() => doc = serializeFixture('exemplo', language: 'python'));

    test('função anuncia parâmetros e instruções, como em JavaScript', () {
      final fn = doc.root.children.single;
      expect(fn.speechSummary, 'função calcular_frete, 2 parâmetros: peso, destino, corpo com 4 instruções');
      expect(fn.children.map((c) => c.type).toList(), <String>[
        'parameters',
        'assignment',
        'if_statement',
        'assignment',
        'return_statement',
      ]);
    });

    test('if/elif/else e operadores de palavra', () {
      final ifNode = doc.byId('module/function_definition:0/if_statement:0')!;
      expect(
        ifNode.speechSummary,
        'condicional se: peso maior que 30 e destino diferente de texto local, bloco com 1 instrução, com senão se',
      );
      expect(ifNode.children.last.speechSummary, 'senão se: peso igual a 0, bloco com 1 instrução');
    });

    test('lambda e número com vírgula decimal', () {
      final decl = doc.byId('module/function_definition:0/assignment:1')!;
      expect(decl.speechSummary, 'ajustar recebe função anônima, 1 parâmetro: valor');
      expect(decl.children.last.speechSummary, 'função anônima, 1 parâmetro: valor, retorna valor vezes 1,1');
    });
  });

  group('Construções de Python', () {
    late SemanticDocument doc;
    late List<String> all;
    setUp(() {
      doc = serializeFixture('construcoes', language: 'python');
      all = doc.allNodes.map((n) => n.speechSummary).toList();
    });

    test('docstring, classe com herança e método', () {
      expect(all, contains('classe Pedido, herda de Base, 2 membros'));
      expect(all, contains('documentação: Um pedido.'));
      expect(all.any((s) => s.startsWith('método total, 5 parâmetros:')), isTrue);
    });

    test('parâmetros com valor padrão, *args e **kwargs', () {
      expect(all, contains('parâmetro desconto com padrão 0'));
      expect(all, contains('parâmetro com posicionais restantes extras'));
      expect(all, contains('parâmetro com nomeados restantes kw'));
    });

    test('try/except/finally, with, async e match', () {
      expect(all, contains('bloco tentar, 1 instrução, com captura, com finalmente'));
      expect(all.any((s) => s.startsWith('gerenciador de contexto chamada de open')), isTrue);
      expect(all.any((s) => s.startsWith('função assíncrona carregar')), isTrue);
      expect(all, contains('escolha cor, 2 casos'));
      expect(all, contains('caso qualquer valor, 1 instrução'));
    });

    test('operadores com mais de uma palavra', () {
      expect(all, contains('a recebe b não é nulo e texto z não está em c'));
    });

    test('nenhum item fica sem fala', () {
      expect(doc.allNodes.where((n) => n.speechSummary.trim().isEmpty), isEmpty);
    });
  });

  test('código quebrado vira trecho com erro e mantém a árvore navegável', () {
    final doc = serializeFixture('quebrado', language: 'python');
    expect(doc.hasErrors, isTrue);
    expect(doc.root.children.single.speechSummary, startsWith('trecho com erro de sintaxe:'));
  });

  group('Navegação na árvore de Python', () {
    test('setas passam de um bloco para o seguinte sem recolher', () {
      final doc = serializeFixture('construcoes', language: 'python');
      final nav = TreeNavigator(doc);
      final seen = <String>[nav.focused.speechSummary];
      for (var i = 0; i < 6; i++) {
        nav.next();
        seen.add(nav.focused.speechSummary);
      }
      // Sem expandir nada, os itens da raiz vêm um depois do outro.
      expect(seen[1], 'importa os');
      expect(seen[2], 'importa de math: sqrt como raiz, pi');
    });
  });

  group('Linguagens e pacotes de regras', () {
    test('detecta a linguagem pela extensão, sem diferenciar maiúsculas', () {
      final langs = CodeLanguage.builtInIds.map(loadLanguage).toList();
      expect(CodeLanguage.detect(langs, 'calcular.py')?.id, 'python');
      expect(CodeLanguage.detect(langs, 'CALCULAR.PY')?.id, 'python');
      expect(CodeLanguage.detect(langs, 'a.mjs')?.id, 'javascript');
      expect(CodeLanguage.detect(langs, 'sem_extensao'), isNull);
      expect(CodeLanguage.detect(langs, 'a.rb'), isNull);
    });

    test('pacote de Python junta a tabela comum com a própria', () {
      final pack = loadPack(language: 'python');
      expect(pack.language, 'python');
      expect(pack.operators['not in'], 'não está em'); // da linguagem
      expect(pack.operators['+'], 'mais'); // do arquivo comum
      expect(pack.rules.any((r) => r.id == 'elif'), isTrue);
    });

    test('a constante NavigationPolicy.javascript é igual ao JSON da linguagem', () {
      final j = loadLanguage('javascript').policy;
      const c = NavigationPolicy.javascript;
      List<String> sorted(Set<String> s) => s.toList()..sort();
      Map<String, List<String>> sortedMap(Map<String, Set<String>> m) =>
          <String, List<String>>{for (final e in m.entries) e.key: sorted(e.value)};
      expect(sorted(j.transparent), sorted(c.transparent), reason: 'transparent');
      expect(sorted(j.flattenBody), sorted(c.flattenBody), reason: 'flattenBody');
      expect(sorted(j.flattenParents), sorted(c.flattenParents), reason: 'flattenParents');
      expect(sorted(j.leaf), sorted(c.leaf), reason: 'leaf');
      expect(sorted(j.hiddenTypes), sorted(c.hiddenTypes), reason: 'hiddenTypes');
      expect(sortedMap(j.hiddenFields), sortedMap(c.hiddenFields), reason: 'hiddenFields');
      expect(sortedMap(j.alwaysHiddenFields), sortedMap(c.alwaysHiddenFields), reason: 'alwaysHiddenFields');
      expect(sorted(j.skipIfEmpty), sorted(c.skipIfEmpty), reason: 'skipIfEmpty');
      expect(sorted(j.singleDelegate), sorted(c.singleDelegate), reason: 'singleDelegate');
      expect(sorted(j.listLike), sorted(c.listLike), reason: 'listLike');
      expect(sorted(j.expressionTypes), sorted(c.expressionTypes), reason: 'expressionTypes');
      expect(sorted(j.argumentLists), sorted(c.argumentLists), reason: 'argumentLists');
      expect(sorted(j.paramLists), sorted(c.paramLists), reason: 'paramLists');
      expect(sorted(j.passthrough), sorted(c.passthrough), reason: 'passthrough');
      expect(sorted(j.hiddenSimple), sorted(c.hiddenSimple), reason: 'hiddenSimple');
    });
  });

  group('Declaração e referências (LocalScopeEnricher)', () {
    test('em Python, parâmetros e atribuições declaram; atributos não contam', () async {
      final cst = loadCst('exemplo', language: 'python');
      final doc = serializeFixture('exemplo', language: 'python');
      await applyEnrichers(doc, cst.source, cst.root, <SemanticEnricher>[LocalScopeEnricher()]);
      final fn = doc.root.children.single;
      expect(fn.semantics?.referenceCount, 0);
      final params = fn.children.first.children;
      final peso = params.firstWhere((n) => n.rawCode == 'peso');
      expect(peso.semantics?.declaration?.start.line, 0);
      expect(peso.semantics?.referenceCount, 3); // peso > 30, peso * 1.5, peso == 0
    });
  });
}
