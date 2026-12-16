import 'package:acessilia_app/src/code_reader/code_reader_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  late TreeNavigator nav;
  setUp(() => nav = TreeNavigator(serializeFixture('exemplo')));

  test('começa na primeira declaração, recolhida', () {
    expect(nav.focusedId, 'program/function_declaration:0');
    final items = nav.visibleItems();
    expect(items, hasLength(1));
    expect(items.single.level, 1);
    expect(items.single.expanded, isFalse);
  });

  test('seta para a direita expande e entra; esquerda volta ao pai', () {
    final r = nav.right();
    expect(r.earcon, Earcon.scopeEnter);
    expect(nav.focused.type, 'formal_parameters');
    expect(nav.isExpanded('program/function_declaration:0'), isTrue);

    final l = nav.left();
    expect(l.earcon, Earcon.scopeExit);
    expect(nav.focusedId, 'program/function_declaration:0');

    // Segunda seta para a esquerda: recolhe o nó expandido.
    nav.left();
    expect(nav.isExpanded('program/function_declaration:0'), isFalse);
  });

  test('setas verticais andam entre irmãos e tocam boundary nas pontas', () {
    nav.right(); // parâmetros
    expect(nav.previous().earcon, Earcon.boundary);
    nav.next();
    expect(nav.focused.speechSummary, 'constante taxaBase recebe 10');
    nav.next();
    expect(nav.focused.type, 'if_statement');
    nav.last();
    expect(nav.focused.type, 'return_statement');
    expect(nav.next().earcon, Earcon.boundary);
  });

  test('atributos ARIA: nível, posição e tamanho do conjunto', () {
    nav.right();
    final items = nav.visibleItems();
    final ifItem = items.firstWhere((v) => v.node.type == 'if_statement');
    expect(ifItem.level, 2);
    expect(ifItem.posInSet, 3);
    expect(ifItem.setSize, 5);
    expect(ifItem.expanded, isFalse);
    final param = items.firstWhere((v) => v.node.type == 'formal_parameters');
    expect(param.expanded, isFalse);
  });

  test('modo APG percorre todos os itens visíveis', () {
    nav.verticalMode = VerticalMode.visible;
    nav.right(); // entra na função; foco nos parâmetros
    nav.right(); // entra nos parâmetros; foco em "peso"
    nav.next(); // "destino"
    nav.next(); // sai do grupo: próxima instrução da função
    expect(nav.focused.speechSummary, 'constante taxaBase recebe 10');
  });

  test('folha toca o earcon leaf', () {
    nav.right();
    nav.right(); // peso
    expect(nav.right().earcon, Earcon.leaf);
  });

  test('editor → árvore: revela o nó no offset e expande os ancestrais', () {
    final offset = nav.document.root.rawCode.indexOf('peso * 1.5');
    final n = nav.revealOffset(offset);
    expect(n.rawCode, 'peso');
    expect(nav.isExpanded('program/function_declaration:0/if_statement:0'), isTrue);
    expect(nav.visibleItems().any((v) => v.node.id == n.id), isTrue);
  });

  test('detalhe com Espaço lista o começo de cada filho', () {
    nav.right();
    nav.left(); // de volta à função (expandida)
    expect(
      nav.detail(),
      '5 itens: 2 parâmetros; constante taxaBase recebe 10; condicional se; '
      'constante ajustar recebe função anônima; retorna chamada de ajustar com taxaBase',
    );
  });

  test('reparse preserva foco e expansão por id', () {
    nav.right();
    nav.next();
    nav.next(); // if
    final id = nav.focusedId;
    nav.replaceDocument(serializeFixture('exemplo'));
    expect(nav.focusedId, id);
    expect(nav.isExpanded('program/function_declaration:0'), isTrue);
  });
}
