import 'package:acessilia_app/src/rfw/acessilia_local_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rfw/formats.dart';
import 'package:rfw/rfw.dart';

import 'support/sdui_test_harness.dart'
    show acessiliaTestTheme, ensureSemantics, useViewport;

/// ETAPA E (juiz antes do commit):
///
/// 1. Contraste do item SELECIONADO em alto contraste: o fundo é
///    `primaryContainer`, então o texto tem de ser
///    `onPrimaryContainer` — o padrão do ListTile (`primary`) sobre
///    esse fundo reprova a guideline em HC, e a variante heading
///    (estática, layout próprio) herdava a cor do corpo
///    (`onSurface`) sobre o mesmo fundo. Vale para título, subtítulo,
///    trailing/status e o texto "Selecionado", nos dois HC
///    (claro/escuro) e também nos temas normais.
/// 2. Reflow 320x568 com texto a 200%: o trailing de status
///    ("Em atendimento") ao lado do título consumia o tile e
///    espremia o título a poucas letras por linha. Em largura
///    estreita com texto ampliado o status desce para baixo do
///    subtítulo (como já faz a variante heading) e o título fica
///    com a largura inteira; as ações de status, que já ficam
///    abaixo do tile, continuam alcançáveis sem overflow.
///
/// A guideline de contraste HC nas 39 telas e o reflow 320/200%
/// rolando nas 39 telas vivem em
/// accessibility_guidelines_reflow_test.dart; aqui ficam as
/// variantes sintéticas que as fixtures não exercitam (heading
/// selecionado) e a geometria do tile espremido.

const String _imports = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;
''';

Future<void> _pumpRfw(
  WidgetTester tester,
  String rfwtxt, {
  ThemeData? theme,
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

  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? acessiliaTestTheme(platform: TargetPlatform.linux),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            RemoteWidget(
              runtime: runtime,
              data: DynamicContent(const <String, Object>{}),
              widget: const FullyQualifiedWidgetName(
                LibraryName(<String>['main']),
                'root',
              ),
              onEvent: (String name, DynamicMap arguments) {},
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('item selecionado: contraste em alto contraste e normal', () {
    for (final highContrast in <bool>[true, false]) {
      for (final brightness in Brightness.values) {
        final theme = acessiliaTestTheme(
          brightness: brightness,
          highContrast: highContrast,
          platform: TargetPlatform.linux,
        );
        final scheme = theme.colorScheme;
        final context =
            '${highContrast ? 'HC' : 'normal'} '
            '${brightness == Brightness.dark ? 'escuro' : 'claro'}';

        testWidgets('acionável selecionado usa onPrimaryContainer ($context)', (
          WidgetTester tester,
        ) async {
          ensureSemantics(tester);
          await _pumpRfw(tester, '''
$_imports
widget root = AccessibleListTile(
  title: "Cálculo Diferencial e Integral (selecionado)",
  subtitle: "Turma de 2026",
  trailing: Text(text: "Solicitada", style: { fontWeight: "w600" }),
  selected: true,
  onTap: event "navigate" { screenId: "accessibility_requests" },
);
''', theme: theme);

          final tile = tester.widget<ListTile>(find.byType(ListTile));
          expect(tile.selected, isTrue);
          expect(tile.selectedTileColor, scheme.primaryContainer);
          expect(
            tile.selectedColor,
            scheme.onPrimaryContainer,
            reason:
                '$context: texto do selecionado tem de ser '
                'onPrimaryContainer sobre primaryContainer, não o '
                'primary padrão do ListTile',
          );
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        });

        testWidgets('heading selecionado usa onPrimaryContainer ($context)', (
          WidgetTester tester,
        ) async {
          ensureSemantics(tester);
          await _pumpRfw(tester, '''
$_imports
widget root = AccessibleListTile(
  title: "Apostila de Física Moderna",
  subtitle: "Solicitado em 05/03/2026",
  trailing: Text(text: "Em atendimento", style: { fontWeight: "w600" }),
  selected: true,
  headingLevel: 3,
);
''', theme: theme);

          // Título, subtítulo, status e "Selecionado": todos sobre o
          // fundo primaryContainer, todos em onPrimaryContainer.
          for (final text in <String>[
            'Apostila de Física Moderna',
            'Solicitado em 05/03/2026',
            'Em atendimento',
            'Selecionado',
          ]) {
            final element = tester.element(find.text(text));
            final style = DefaultTextStyle.of(element).style;
            final own = tester.widget<Text>(find.text(text)).style;
            expect(
              own?.color ?? style.color,
              scheme.onPrimaryContainer,
              reason: '$context: "$text" sobre primaryContainer',
            );
          }
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        });
      }
    }
  });

  group('reflow 320x568 a 200%: status não espreme o título', () {
    testWidgets('trailing desce para baixo do subtítulo', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      useViewport(tester, const Size(320, 568), textScale: 2.0);
      await _pumpRfw(tester, '''
$_imports
widget root = Column(
  crossAxisAlignment: "start",
  children: [
    AccessibleListTile(
      title: "Apostila de Física Moderna",
      subtitle: "Solicitado em 05/03/2026",
      trailing: Text(text: "Em atendimento", style: { fontWeight: "w600" }),
    ),
    AccessibleButton(
      label: "Marcar solicitação como concluída",
      variant: "outlined",
      onPressed: event "submit" { endpoint: "/api/v1/x" },
    ),
  ],
);
''');

      expect(tester.takeException(), isNull);
      final titleRect = tester.getRect(find.text('Apostila de Física Moderna'));
      final subtitleRect = tester.getRect(
        find.text('Solicitado em 05/03/2026'),
      );
      final statusRect = tester.getRect(find.text('Em atendimento'));
      // Título com a largura útil do tile (320 - padding da tela e do
      // tile), não espremido ao lado do status ampliado.
      expect(
        titleRect.width,
        greaterThan(200),
        reason: 'título espremido pelo trailing: $titleRect',
      );
      // Status empilhado abaixo do subtítulo, alinhado à esquerda.
      expect(statusRect.top, greaterThanOrEqualTo(subtitleRect.bottom - 1));
      expect(statusRect.left, closeTo(titleRect.left, 1));
      // Ação de status continua presente e alcançável rolando.
      await tester.scrollUntilVisible(
        find.text('Marcar solicitação como concluída'),
        200,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('largura larga mantém status ao lado do título', (
      WidgetTester tester,
    ) async {
      ensureSemantics(tester);
      useViewport(tester, const Size(1200, 800), textScale: 2.0);
      await _pumpRfw(tester, '''
$_imports
widget root = AccessibleListTile(
  title: "Apostila de Física Moderna",
  subtitle: "Solicitado em 05/03/2026",
  trailing: Text(text: "Em atendimento", style: { fontWeight: "w600" }),
);
''');

      expect(tester.takeException(), isNull);
      final titleRect = tester.getRect(find.text('Apostila de Física Moderna'));
      final statusRect = tester.getRect(find.text('Em atendimento'));
      expect(statusRect.left, greaterThan(titleRect.right));
    });
  });
}
