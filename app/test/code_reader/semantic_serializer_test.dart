import 'dart:convert';

import 'package:acessilia_app/src/code_reader/code_reader_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

/// Normaliza via JSON para comparar mapas e listas por valor.
Object? _roundTrip(Object? o) => jsonDecode(jsonEncode(o));

void main() {
  group('Serializador × implementação de referência (Tree-sitter real)', () {
    for (final name in <String>['exemplo', 'construcoes', 'quebrado']) {
      test('$name.js gera o mesmo JSON semântico que a referência', () {
        final doc = serializeFixture(name);
        expect(_roundTrip(doc.toJson()), equals(loadGolden('$name.semantic.json')));
      });
    }

    test('modo literal gera o mesmo JSON que a referência', () {
      final doc = serializeFixture('exemplo', mode: SpeechMode.literal);
      expect(_roundTrip(doc.toJson()), equals(loadGolden('exemplo.literal.json')));
    });
  });

  group('Resumo antes do detalhe', () {
    late SemanticDocument doc;
    setUp(() => doc = serializeFixture('exemplo'));

    test('função anuncia parâmetros e quantidade de instruções', () {
      final fn = doc.root.children.single;
      expect(fn.speechSummary, 'função calcularFrete, 2 parâmetros: peso, destino, corpo com 4 instruções');
      // Instruções do corpo são filhas diretas (statement_block achatado).
      expect(fn.children.map((c) => c.type).toList(), <String>[
        'formal_parameters',
        'lexical_declaration',
        'if_statement',
        'lexical_declaration',
        'return_statement',
      ]);
    });

    test('condicional anuncia condição, tamanho do bloco e senão se', () {
      final ifNode = doc.byId('program/function_declaration:0/if_statement:0')!;
      expect(
        ifNode.speechSummary,
        'condicional se: peso maior que 30 e destino estritamente diferente de texto local, '
        'bloco com 1 instrução, com senão se',
      );
      final cond = ifNode.children.first;
      expect(cond.role, 'condition');
      expect(cond.flags.grouped, isTrue, reason: 'parênteses do if viram a marca grouped');
      expect(ifNode.children.last.speechSummary, 'senão se: peso estritamente igual a 0, bloco com 1 instrução');
    });

    test('função anônima e números com vírgula decimal', () {
      final decl = doc.byId('program/function_declaration:0/lexical_declaration:1')!;
      expect(decl.speechSummary, 'constante ajustar recebe função anônima, 1 parâmetro: valor');
      expect(decl.children.single.speechSummary, 'função anônima, 1 parâmetro: valor, retorna valor vezes 1,1');
    });

    test('código quebrado continua navegável', () {
      final broken = serializeFixture('quebrado');
      expect(broken.hasErrors, isTrue);
      final err = broken.root.children.single;
      expect(err.flags.error, isTrue);
      expect(err.speechSummary, startsWith('trecho com erro de sintaxe: function soma abre parêntese'));
    });
  });

  group('Mapeamento de offset para nó', () {
    test('cursor dentro de "1.5" encontra o número', () {
      final doc = serializeFixture('exemplo');
      final offset = doc.root.rawCode.indexOf('1.5') + 1;
      final n = doc.deepestAt(offset);
      expect(n.type, 'number');
      expect(n.rawCode, '1.5');
    });
  });

  group('Templates', () {
    test('agrupamento entre parênteses vira "abre grupo … fecha grupo"', () {
      // (a + b) * c, CST montada à mão com os tipos do tree-sitter-javascript.
      const src = '(a + b) * c';
      CstNode leaf(String type, int s, int e, {String? field, bool named = true}) => CstNode(
            type: type,
            isNamed: named,
            fieldName: field,
            range: SourceRange(
              start: SourcePoint(0, s),
              end: SourcePoint(0, e),
              startOffset: s,
              endOffset: e,
            ),
          );
      final inner = CstNode(
        type: 'binary_expression',
        isNamed: true,
        range: const SourceRange(start: SourcePoint(0, 1), end: SourcePoint(0, 6), startOffset: 1, endOffset: 6),
        children: <CstNode>[
          leaf('identifier', 1, 2, field: 'left'),
          leaf('+', 3, 4, field: 'operator', named: false),
          leaf('identifier', 5, 6, field: 'right'),
        ],
      );
      final paren = CstNode(
        type: 'parenthesized_expression',
        isNamed: true,
        fieldName: 'left',
        range: const SourceRange(start: SourcePoint(0, 0), end: SourcePoint(0, 7), startOffset: 0, endOffset: 7),
        children: <CstNode>[leaf('(', 0, 1, named: false), inner, leaf(')', 6, 7, named: false)],
      );
      final mul = CstNode(
        type: 'binary_expression',
        isNamed: true,
        range: const SourceRange(start: SourcePoint(0, 0), end: SourcePoint(0, 11), startOffset: 0, endOffset: 11),
        children: <CstNode>[paren, leaf('*', 8, 9, field: 'operator', named: false), leaf('identifier', 10, 11, field: 'right')],
      );
      final engine = SpeechRuleEngine(loadPack())..source = src;
      expect(engine.inline(mul, 0, false), 'abre grupo a mais b fecha grupo vezes c');
    });
  });
}
