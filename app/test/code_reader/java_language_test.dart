import 'dart:convert';

import 'package:acessilia_app/src/code_reader/code_reader_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Object? _roundTrip(Object? o) => jsonDecode(jsonEncode(o));

void main() {
  group('Java × implementação de referência (Tree-sitter real)', () {
    for (final name in <String>['exemplo', 'construcoes', 'quebrado']) {
      test('$name.java gera o mesmo JSON semântico que a referência', () {
        final doc = serializeFixture(name, language: 'java');
        expect(_roundTrip(doc.toJson()), equals(loadGolden('$name.semantic.json', language: 'java')));
      });
    }

    test('modo literal gera o mesmo JSON que a referência', () {
      final doc = serializeFixture('exemplo', language: 'java', mode: SpeechMode.literal);
      expect(_roundTrip(doc.toJson()), equals(loadGolden('exemplo.literal.json', language: 'java')));
    });
  });

  group('Resumos em Java', () {
    late SemanticDocument doc;
    setUp(() => doc = serializeFixture('exemplo', language: 'java'));

    test('classe e método anunciam modificadores, parâmetros, retorno e instruções', () {
      final cls = doc.root.children.single;
      expect(cls.speechSummary, 'classe pública Frete, 1 membro');
      final method = cls.children.single;
      expect(
        method.speechSummary,
        'método público estático calcularFrete, 2 parâmetros: peso, destino, devolve double, corpo com 4 instruções',
      );
    });

    test('else if sem else_clause é anunciado como senão se', () {
      final ifNode = doc.allNodes.firstWhere((n) => n.type == 'if_statement');
      expect(ifNode.speechSummary, contains('bloco com 1 instrução, com senão se'));
      expect(ifNode.children.last.speechSummary, 'senão se: peso igual a 0, bloco com 1 instrução');
    });

    test('variável com tipo genérico e lambda', () {
      final all = doc.allNodes.map((n) => n.speechSummary).toList();
      expect(all, contains('variável ajustar do tipo Function de Double, Double recebe função anônima, 1 parâmetro: valor'));
      expect(all, contains('função anônima, 1 parâmetro: valor, retorna valor vezes 1,1'));
    });
  });

  group('Construções de Java', () {
    late List<String> all;
    setUp(() => all = serializeFixture('construcoes', language: 'java').allNodes.map((n) => n.speechSummary).toList());

    test('herança, anotações, campos e construtor', () {
      expect(all, contains('classe pública Pedido, com anotação Entity, herda de Base, implementa Comparable de Pedido, Serializable, 9 membros'));
      expect(all, contains('campo privado estático final LIMITE do tipo int recebe 100'));
      expect(all.any((s) => s.startsWith('construtor público Pedido, 1 parâmetro: itens')), isTrue);
      expect(all, contains('chama o construtor da superclasse'));
    });

    test('método void, varargs e throws', () {
      expect(all.any((s) => s.contains('pode lançar IllegalStateException')), isTrue);
      expect(all, contains('parâmetro extras, quantidade variável, do tipo int'));
      expect(all, contains('método area, sem parâmetros, devolve double, sem corpo'));
    });

    test('switch clássico e com setas, sem contar o rótulo como instrução', () {
      expect(all, contains('escolha nivel, 3 casos'));
      expect(all, contains('casos 2, 3, 1 instrução'));
      expect(all, contains('caso padrão, 1 instrução'));
      expect(all, contains('caso 4, resulta em texto alto'));
    });

    test('try com recursos, captura múltipla e finally', () {
      expect(all, contains('bloco tentar com recursos leitor, 1 instrução, com captura, com finalmente'));
      expect(all, contains('captura IOException, RuntimeException como e, 1 instrução'));
    });

    test('instanceof com padrão, conversão, referência a método e bloco de texto', () {
      expect(all.any((s) => s.contains('obj é instância de String, guardado em s')), isTrue);
      expect(all, contains('obj convertido para String'));
      expect(all, contains('valor: referência ao método length de String'));
      expect(all, contains('valor: bloco de texto texto em bloco'));
    });

    test('interface, enumeração e registro', () {
      expect(all, contains('interface Forma, 1 membro'));
      expect(all, contains('enumeração Cor, 2 itens'));
      expect(all, contains('registro Ponto, 2 parâmetros: x, y, sem membros'));
    });

    test('nenhum item fica sem fala', () {
      expect(all.where((s) => s.trim().isEmpty), isEmpty);
    });
  });

  test('código quebrado continua navegável e marca o erro', () {
    final doc = serializeFixture('quebrado', language: 'java');
    expect(doc.hasErrors, isTrue);
    expect(doc.allNodes.map((n) => n.speechSummary), contains('falta fecha parêntese'));
  });

  test('detecta Java pela extensão', () {
    final langs = CodeLanguage.builtInIds.map(loadLanguage).toList();
    expect(CodeLanguage.detect(langs, 'Frete.java')?.id, 'java');
  });

  test('declaração e referências: parâmetros e variáveis contam, nome de método não', () async {
    final cst = loadCst('exemplo', language: 'java');
    final doc = serializeFixture('exemplo', language: 'java');
    await applyEnrichers(doc, cst.source, cst.root, <SemanticEnricher>[LocalScopeEnricher()]);
    SemanticNode ident(String name) => doc.allNodes.firstWhere((n) => n.type == 'identifier' && n.rawCode == name);
    expect(ident('peso').semantics?.declaration?.start.line, 1);
    expect(ident('peso').semantics?.referenceCount, 3); // peso > 30, peso * 1.5, peso == 0
    expect(ident('taxaBase').semantics?.declaration?.start.line, 2);
    expect(ident('taxaBase').semantics?.referenceCount, 2);
  });
}
