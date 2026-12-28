import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart'
    show
        SduiFixturePayload,
        acessiliaTestTheme,
        ensureSemantics,
        pumpFixture,
        pumpScreenPage,
        singleAnnouncement;

/// ETAPA F: switch focado por Tab não pode ser silencioso.
///
/// O AccessibleSwitchTile e o switchTile do diálogo de preferências
/// tinham UM nó semântico nomeado (título+subtítulo+estado) com o
/// SwitchListTile interno fora da semântica — mas, diferente de
/// botão/item de lista/checkbox (foco religado nas etapas B/C), o
/// foco de teclado do tile não alimentava o `focused` do nó
/// nomeado: Tab pousava no switch e o nó nunca ganhava isFocused,
/// então o leitor de tela ficava silencioso justamente no controle
/// focado. O mesmo valia para o AccessibleCard clicável com rótulo
/// (InkWell excluído da semântica).
///
/// Correção: AcessiliaFocusLinkedControl generalizado para papel de
/// botão, interruptor (toggled) e caixa (checked), religando o foco
/// nos dois sentidos (Tab -> isFocused no nó nomeado; ação semântica
/// de foco do leitor -> foco de teclado no controle interno, para
/// Espaço/Enter agirem no elemento anunciado).
///
/// LIMITE: widget test prova a árvore de semântica e o foco; não a
/// fala real de TalkBack/NVDA/VoiceOver.

const String _imports = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;
''';

Future<List<(String, Map<String, Object?>)>> _pump(
  WidgetTester tester,
  String rfwtxt, {
  Map<String, Object> data = const <String, Object>{},
}) {
  return pumpFixture(
    tester,
    SduiFixturePayload(
      screenId: 'etapa-f',
      title: 'Etapa F',
      rfwtxt: rfwtxt,
      initialData: data,
    ),
    theme: acessiliaTestTheme(platform: TargetPlatform.linux),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('AccessibleSwitchTile: Tab pousa e o nó nomeado fica '
      'isFocused (não silencioso); Espaço alterna', (tester) async {
    ensureSemantics(tester);
    final events = await _pump(
      tester,
      '''
$_imports
widget root = Column(children: [
  AccessibleSwitchTile(
    title: "Alto contraste",
    subtitle: "Aumenta o contraste das cores",
    value: data.form.highContrast,
    onChanged: event "fieldChanged" { key: "highContrast" },
  ),
  AccessibleButton(
    label: "Salvar",
    onPressed: event "submit" {},
  ),
]);
''',
      data: const <String, Object>{
        'form': <String, Object>{'highContrast': false},
      },
    );

    final before = singleAnnouncement(tester, 'Alto contraste');
    expect(before.flagsCollection.isToggled, ui.Tristate.isFalse);
    expect(
      before.flagsCollection.isButton,
      isFalse,
      reason: 'interruptor anuncia como switch, não como botão',
    );
    expect(
      before.hasAction(SemanticsAction.focus),
      isTrue,
      reason: 'nó nomeado precisa aceitar o foco do leitor de tela',
    );
    expect(before.flagsCollection.isFocused, isNot(ui.Tristate.isTrue));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    final focused = singleAnnouncement(tester, 'Alto contraste');
    expect(
      focused.flagsCollection.isFocused,
      ui.Tristate.isTrue,
      reason:
          'Tab no switch: sem isFocused no nó nomeado o leitor de '
          'tela fica silencioso no controle focado',
    );
    expect(focused.label, contains('Aumenta o contraste das cores'));
    expect(focused.flagsCollection.isToggled, ui.Tristate.isFalse);

    // Teclado age no elemento anunciado.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(events.single.$1, 'fieldChanged');
    expect(events.single.$2['value'], isTrue);
  });

  testWidgets('AccessibleSwitchTile: foco do leitor (ação semântica) '
      'leva o foco de teclado ao tile', (tester) async {
    ensureSemantics(tester);
    final events = await _pump(tester, '''
$_imports
widget root = AccessibleSwitchTile(
  title: "Fonte para dislexia",
  subtitle: "Usa a fonte OpenDyslexic",
  value: false,
  onChanged: event "fieldChanged" { key: "dyslexiaFont" },
);
''');

    final node = tester.semantics.find(find.text('Fonte para dislexia'));
    node.owner!.performAction(node.id, SemanticsAction.focus);
    // O foco de teclado pousa na ação; o isFocused na árvore de
    // semântica acompanha no frame seguinte.
    await tester.pump();
    await tester.pump();

    final focused = singleAnnouncement(tester, 'Fonte para dislexia');
    expect(focused.flagsCollection.isFocused, ui.Tristate.isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(events.single.$2['value'], isTrue);
  });

  testWidgets('AccessibleSwitchTile desabilitado: sem parada de Tab, '
      'sem ação de foco/toque', (tester) async {
    ensureSemantics(tester);
    await _pump(tester, '''
$_imports
widget root = Column(children: [
  AccessibleSwitchTile(
    title: "Alto contraste",
    value: true,
    enabled: false,
    onChanged: event "fieldChanged" { key: "highContrast" },
  ),
  AccessibleButton(
    label: "Salvar",
    onPressed: event "submit" {},
  ),
]);
''');

    final node = singleAnnouncement(tester, 'Alto contraste');
    expect(node.flagsCollection.isEnabled, ui.Tristate.isFalse);
    expect(node.flagsCollection.isToggled, ui.Tristate.isTrue);
    expect(node.hasAction(SemanticsAction.tap), isFalse);
    expect(node.hasAction(SemanticsAction.focus), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      singleAnnouncement(tester, 'Alto contraste').flagsCollection.isFocused,
      isNot(ui.Tristate.isTrue),
      reason: 'switch desabilitado não é parada de Tab',
    );
    expect(
      singleAnnouncement(tester, 'Salvar').flagsCollection.isFocused,
      ui.Tristate.isTrue,
    );
  });

  testWidgets('diálogo de preferências: autofocus e Tab nos switches '
      'ficam isFocused no nó nomeado', (tester) async {
    ensureSemantics(tester);
    await pumpScreenPage(tester, 'home');
    await tester.tap(find.text('Preferências de acessibilidade'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    // Autofocus inicial pousa no primeiro switch: o nó nomeado tem
    // de estar isFocused, senão o diálogo abre em silêncio.
    final first = singleAnnouncement(tester, 'Alto contraste');
    expect(first.flagsCollection.isToggled, isNot(ui.Tristate.none));
    expect(
      first.flagsCollection.isFocused,
      ui.Tristate.isTrue,
      reason: 'autofocus do diálogo silencioso para o leitor de tela',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      singleAnnouncement(
        tester,
        'Fonte para dislexia',
      ).flagsCollection.isFocused,
      ui.Tristate.isTrue,
      reason: 'Tab para o segundo switch silencioso',
    );
    expect(
      singleAnnouncement(tester, 'Alto contraste').flagsCollection.isFocused,
      isNot(ui.Tristate.isTrue),
    );

    // Espaço alterna o switch focado e o estado anunciado acompanha.
    expect(
      singleAnnouncement(
        tester,
        'Fonte para dislexia',
      ).flagsCollection.isToggled,
      ui.Tristate.isFalse,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(
      singleAnnouncement(
        tester,
        'Fonte para dislexia',
      ).flagsCollection.isToggled,
      ui.Tristate.isTrue,
    );
    expect(
      singleAnnouncement(
        tester,
        'Fonte para dislexia',
      ).flagsCollection.isFocused,
      ui.Tristate.isTrue,
      reason: 'alternar não pode derrubar o foco do switch',
    );
  });

  testWidgets('AccessibleCard clicável com rótulo: Tab fica isFocused '
      'no nó nomeado e Enter ativa', (tester) async {
    ensureSemantics(tester);
    final events = await _pump(tester, '''
$_imports
widget root = AccessibleCard(
  label: "Abrir material de Cálculo",
  hint: "Toque para abrir",
  onTap: event "navigate" { screenId: "material_detail", id: "42" },
  child: Text(text: "Cálculo I"),
);
''');

    final before = singleAnnouncement(tester, 'Abrir material de Cálculo');
    expect(before.flagsCollection.isButton, isTrue);
    expect(before.hasAction(SemanticsAction.focus), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      singleAnnouncement(
        tester,
        'Abrir material de Cálculo',
      ).flagsCollection.isFocused,
      ui.Tristate.isTrue,
      reason: 'card clicável focado por Tab silencioso no leitor',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(events.map((e) => e.$1), contains('navigate'));
  });

  testWidgets('AccessibleCard clicável sem rótulo: Tab fica isFocused '
      'no nó do texto interno', (tester) async {
    ensureSemantics(tester);
    final events = await _pump(tester, '''
$_imports
widget root = AccessibleCard(
  onTap: event "navigate" { screenId: "courses" },
  child: Text(text: "Meus cursos"),
);
''');

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final node = singleAnnouncement(tester, 'Meus cursos');
    expect(node.flagsCollection.isButton, isTrue);
    expect(
      node.flagsCollection.isFocused,
      ui.Tristate.isTrue,
      reason: 'card sem rótulo focado por Tab silencioso no leitor',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(events.map((e) => e.$1), contains('navigate'));
  });
}
