import 'package:acessilia_app/main.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Etapa 4: a régua de leitura é overlay apenas visual
/// ([IgnorePointer]) — nunca bloqueia clique, toque ou rolagem do
/// conteúdo embaixo, inclusive diálogos (no app ela envolve o
/// Navigator inteiro via `builder` do MaterialApp, como aqui).
/// Atalhos de teclado e acompanhamento do foco continuam valendo.
void main() {
  Widget app({required Widget home}) {
    return MaterialApp(
      builder: (context, child) => ReadingRulerOverlay(
        enabled: true,
        child: child ?? const SizedBox.shrink(),
      ),
      home: home,
    );
  }

  Finder rulerOverlay() =>
      find.byKey(const ValueKey<String>('reading-ruler-overlay'));

  Finder rulerPaint() =>
      find.descendant(of: rulerOverlay(), matching: find.byType(CustomPaint));

  testWidgets('tap atravessa a régua e aciona o botão embaixo', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      app(
        home: Scaffold(
          // Botão no centro da tela: a régua nasce em 0.5 da altura,
          // ou seja, a faixa/linha cobre exatamente o botão.
          body: Center(
            child: ElevatedButton(
              onPressed: () => taps++,
              child: const Text('acionar'),
            ),
          ),
        ),
      ),
    );

    // Overlay presente e ignorando ponteiro.
    final ignorePointer = tester.widget<IgnorePointer>(rulerOverlay());
    expect(ignorePointer.ignoring, isTrue);
    expect(rulerPaint(), findsOneWidget);

    await tester.tap(find.text('acionar'));
    await tester.pump();
    expect(taps, 1);

    // Segundo toque também: nada de camada que "consome" o primeiro.
    await tester.tap(find.text('acionar'));
    await tester.pump();
    expect(taps, 2);
  });

  testWidgets('diálogo sob a régua abre e o botão dele responde ao tap', (
    tester,
  ) async {
    var confirmed = 0;
    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Confirmar?'),
                    actions: <Widget>[
                      TextButton(
                        onPressed: () {
                          confirmed++;
                          Navigator.of(dialogContext).pop();
                        },
                        child: const Text('confirmar'),
                      ),
                    ],
                  ),
                ),
                child: const Text('abrir diálogo'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('abrir diálogo'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmar?'), findsOneWidget);
    // A régua continua desenhada por cima do diálogo (builder envolve
    // o Navigator), mas não pode bloquear o botão dele.
    expect(rulerPaint(), findsOneWidget);

    await tester.tap(find.text('confirmar'));
    await tester.pumpAndSettle();
    expect(confirmed, 1);
    expect(find.text('Confirmar?'), findsNothing);
  });

  testWidgets('rolagem atravessa a régua (drag na lista move o offset)', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: ListView.builder(
            controller: controller,
            itemCount: 50,
            itemBuilder: (context, index) =>
                SizedBox(height: 60, child: Text('item $index')),
          ),
        ),
      ),
    );
    expect(controller.offset, 0);

    // Arrastar a partir do centro da tela, onde a régua está.
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();

    expect(controller.offset, greaterThan(0));
    expect(find.text('item 0'), findsNothing);
  });

  testWidgets('atalhos Alt+R e Alt+Seta continuam movendo/escondendo', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: Center(
            child: ElevatedButton(
              autofocus: true,
              onPressed: () {},
              child: const Text('foco aqui'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(rulerPaint(), findsOneWidget);
    // ignore: avoid_dynamic_calls
    final yBefore =
        (tester.widget<CustomPaint>(rulerPaint()).painter as dynamic).rulerY
            as double;

    // Alt+Seta para baixo move a régua (passo de 0.03 da altura).
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    // ignore: avoid_dynamic_calls
    final yAfter =
        (tester.widget<CustomPaint>(rulerPaint()).painter as dynamic).rulerY
            as double;
    expect(yAfter, greaterThan(yBefore));

    // Alt+R esconde; Alt+R de novo mostra.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(rulerPaint(), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(rulerPaint(), findsOneWidget);
  });

  double rulerY(WidgetTester tester) =>
      // ignore: avoid_dynamic_calls
      (tester.widget<CustomPaint>(rulerPaint()).painter as dynamic).rulerY
          as double;

  testWidgets('segue o mouse; clicar não a tira do lugar; o Tab a leva', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              SizedBox(
                height: 300,
                width: 300,
                child: ElevatedButton(
                  onPressed: () => taps++,
                  child: const Text('alto'),
                ),
              ),
              const SizedBox(height: 200),
              ElevatedButton(onPressed: () {}, child: const Text('baixo')),
            ],
          ),
        ),
      ),
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(150, 40));
    await tester.pump();
    expect(rulerY(tester), moreOrLessEquals(40, epsilon: 1));

    await mouse.down(const Offset(150, 40));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(taps, 1, reason: 'o clique continua chegando ao botão');
    expect(rulerY(tester), moreOrLessEquals(40, epsilon: 1));

    // Teclado de volta no comando: a faixa vai ao elemento focado.
    bool lowHasFocus() => Focus.of(tester.element(find.text('baixo'))).hasFocus;
    for (var i = 0; i < 5 && !lowHasFocus(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(lowHasFocus(), isTrue);
    expect(
      rulerY(tester),
      moreOrLessEquals(tester.getCenter(find.text('baixo')).dy, epsilon: 8),
    );
  });

  testWidgets('não desenha linha no meio da faixa', (tester) async {
    await tester.pumpWidget(app(home: const Scaffold(body: SizedBox.expand())));
    final y = rulerY(tester);
    expect(
      rulerPaint(),
      paints
        ..rect()
        ..line(p1: Offset(0, y - 22), p2: Offset(800, y - 22))
        ..line(p1: Offset(0, y + 22), p2: Offset(800, y + 22)),
    );
    expect(rulerPaint(), paintsExactlyCountTimes(#drawLine, 2));
  });
}
