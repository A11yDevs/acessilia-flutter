import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sdui_test_harness.dart';

/// Semântica das 36 telas SDUI reais, renderizadas via RemoteWidget
/// a partir das fixtures geradas do servidor
/// (`test/fixtures/sdui_screens.json`, ver support/sdui_test_harness).
///
/// Para CADA tela e CADA estado que ela trata (ready/loading/error/
/// empty/listEmpty):
/// - nenhum texto anunciado duas vezes (nem inteiro dentro do anúncio
///   de outro nó, nem botão repetido por item sem dizer o alvo);
/// - cabeçalhos com nível real, no máximo um H1 no conteúdo, sem
///   salto de hierarquia (o H1 total da página, AppBar inclusa, é
///   assertado em semantics_navigation_test.dart);
/// - todo interativo com nome acessível e guideline de alvo rotulado;
/// - ícones rotulados ou decorativos fora da semântica;
/// - loading anunciado uma vez, como liveRegion, com rótulo no
///   indicador;
/// - erro com a mensagem do servidor anunciada uma vez e recuperação
///   rotulada/acionável.
///
/// Se uma tela reprovar aqui, é a tela (servidor ou widget local) que
/// precisa corrigir — não afrouxar o assert nem editar a fixture à
/// mão (regenere: cd server && dart test/sdui_fixture_data.dart).

void main() {
  final screens = loadSduiFixtures();

  test('fixtures cobrem as 36 telas', () {
    expect(screens, hasLength(36));
    expect(
      screens.map((SduiFixtureScreen s) => s.screenId).toSet(),
      hasLength(36),
      reason: 'screenId duplicado nas fixtures',
    );
    for (final screen in screens) {
      expect(
        screen.variants.keys,
        contains('ready'),
        reason: '${screen.screenId} sem variante ready',
      );
    }
  });

  for (final screen in screens) {
    group('tela ${screen.screenId}', () {
      for (final entry in screen.variants.entries) {
        final variant = entry.key;
        final payload = entry.value;
        final context = '${screen.screenId}/$variant';

        testWidgets('$variant: sem duplicação, headers, nomes, ícones', (
          WidgetTester tester,
        ) async {
          ensureSemantics(tester);
          await pumpFixture(tester, payload);

          expectNoDuplicateAnnouncements(tester, context);
          expectHeadersWellFormed(
            tester,
            context,
            // Loading é só o indicador anunciado; o título da página
            // vive na AppBar (assertado no teste de navegação).
            requireHeading: variant != 'loading',
          );
          expectInteractiveLabelled(tester, context);
          expectIconsLabelled(tester, context);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        });

        if (variant == 'loading') {
          testWidgets('loading: anunciado uma vez, liveRegion, rotulado', (
            WidgetTester tester,
          ) async {
            ensureSemantics(tester);
            await pumpFixture(tester, payload);

            final loadingNodes = allSemantics(tester)
                .where(
                  (SemanticsData d) =>
                      d.label.toLowerCase().contains('carregando'),
                )
                .toList();
            expect(
              loadingNodes,
              hasLength(1),
              reason:
                  '$context: "carregando" deveria ser anunciado uma '
                  'vez; nós: ${loadingNodes.map(describeNode).join(' | ')}',
            );
            expect(
              loadingNodes.single.flagsCollection.isLiveRegion,
              isTrue,
              reason:
                  '$context: loading precisa ser liveRegion para o '
                  'leitor de tela anunciar sem o usuário caçar o foco',
            );
            final indicators = tester.widgetList<CircularProgressIndicator>(
              find.byType(CircularProgressIndicator),
            );
            expect(
              indicators,
              isNotEmpty,
              reason: '$context: estado loading sem indicador',
            );
            for (final indicator in indicators) {
              expect(
                indicator.semanticsLabel?.trim(),
                isNotEmpty,
                reason:
                    '$context: CircularProgressIndicator sem '
                    'semanticsLabel (loading só visual)',
              );
            }
          });
        }

        if (variant == 'error') {
          testWidgets('error: mensagem uma vez e recuperação acionável', (
            WidgetTester tester,
          ) async {
            ensureSemantics(tester);
            await pumpFixture(tester, payload);

            final errorMessage =
                payload.initialData['errorMessage'] as String? ?? '';
            expect(errorMessage.trim(), isNotEmpty);
            expect(
              announcementCount(tester, errorMessage),
              1,
              reason: '$context: mensagem de erro anunciada != 1 vez',
            );
            final retry = singleAnnouncement(tester, 'Tentar Novamente');
            expect(retry.flagsCollection.isButton, isTrue);
            expect(retry.hasAction(SemanticsAction.tap), isTrue);
          });
        }
      }
    });
  }
}
