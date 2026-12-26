import 'dart:ui' as ui;

import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sdui_test_harness.dart';

/// Formulário acessível: obrigatório anunciado (texto E flag
/// programática), erro associado ao campo (validationResult inválido
/// + mensagem uma vez) e foco levado ao campo inválido ao submeter.
///
/// O caso de submissão usa a tela de login REAL (fixture gerada do
/// servidor) dentro da página real: é o fluxo que o usuário cego
/// percorre. Se o foco não for para o campo, ele fica sabendo que
/// algo deu errado sem saber onde corrigir.

const String _imports = '''
import core.widgets;
import core.material;
import acessilia.accessibility;
import acessilia.forms;
''';

SduiFixturePayload _payload(String rfwtxt) => SduiFixturePayload(
  screenId: 'form-test',
  title: 'Formulário de teste',
  rfwtxt: rfwtxt,
  initialData: const <String, Object>{
    'form': <String, Object>{'email': '', 'name': '', 'nickname': ''},
  },
);

/// Rótulo do TextField que contém o foco primário, ou null.
String? _focusedFieldLabel(WidgetTester tester) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? label;
  context.visitAncestorElements((Element element) {
    final widget = element.widget;
    if (widget is TextField) {
      label = widget.decoration?.labelText;
      return false;
    }
    return true;
  });
  return label;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('required é anunciado em texto e na flag isRequired', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    await pumpFixture(
      tester,
      _payload('''
$_imports
widget root = Column(children: [
  AccessibleTextField(
    label: "E-mail",
    hint: "exemplo@ufg.br",
    required: true,
    initialValue: data.form.email,
    onChanged: event "fieldChanged" { key: "email" },
  ),
  AccessibleTextField(
    label: "Apelido",
    initialValue: data.form.nickname,
    onChanged: event "fieldChanged" { key: "nickname" },
  ),
]);
'''),
    );

    final email = singleAnnouncement(tester, 'E-mail');
    expect(email.flagsCollection.isTextField, isTrue);
    expect(
      email.label,
      contains('obrigatório'),
      reason: 'obrigatório tem de ser dito, não só asterisco/cor',
    );
    expect(
      email.flagsCollection.isRequired,
      ui.Tristate.isTrue,
      reason:
          'required também precisa da flag programática '
          '(aria-required), para o leitor anunciar "obrigatório" '
          'mesmo fora do texto do rótulo',
    );

    final nickname = singleAnnouncement(tester, 'Apelido');
    expect(nickname.label, isNot(contains('obrigatório')));
    expect(nickname.flagsCollection.isRequired, isNot(ui.Tristate.isTrue));
  });

  testWidgets('erro é associado ao campo e anunciado uma vez', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    await pumpFixture(
      tester,
      _payload('''
$_imports
widget root = Column(children: [
  AccessibleTextField(
    label: "Nome",
    required: true,
    errorText: "Preencha o campo Nome.",
    initialValue: data.form.name,
    onChanged: event "fieldChanged" { key: "name" },
  ),
  AccessibleTextField(
    label: "E-mail",
    initialValue: data.form.email,
    onChanged: event "fieldChanged" { key: "email" },
  ),
]);
'''),
    );

    expect(announcementCount(tester, 'Preencha o campo Nome.'), 1);
    final name = singleAnnouncement(tester, 'Nome');
    expect(name.flagsCollection.isTextField, isTrue);
    expect(
      name.validationResult,
      ui.SemanticsValidationResult.invalid,
      reason:
          'campo com erro precisa de validationResult=invalid '
          'associado ao próprio nó do campo; erro solto na tela não '
          'diz ao leitor QUAL campo está inválido',
    );

    final email = singleAnnouncement(tester, 'E-mail');
    expect(email.validationResult, isNot(ui.SemanticsValidationResult.invalid));
  });

  testWidgets('login real: E-mail e Senha são obrigatórios anunciados', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    await pumpFixture(tester, fixturePayload('login'));

    for (final label in <String>['E-mail', 'Senha']) {
      // Rótulo exato: a busca por substring casava "E-mail" também
      // com o texto introdutório ("Informe seu e-mail..."), que é
      // outro elemento, não leitura duplicada do campo.
      final field = exactAnnouncement(tester, '$label (obrigatório)');
      expect(field.flagsCollection.isTextField, isTrue, reason: label);
      expect(
        field.label,
        contains('obrigatório'),
        reason: 'login/$label: obrigatório não anunciado em texto',
      );
      expect(
        field.flagsCollection.isRequired,
        ui.Tristate.isTrue,
        reason: 'login/$label: sem flag isRequired',
      );
    }
  });

  testWidgets('login vazio: erro anunciado uma vez e foco no E-mail', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    useTallViewport(tester);
    final announcements = captureAnnouncements(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux, useMaterial3: true),
        home: RfwScreenPage(
          screenId: 'login',
          repository: repositoryServingFixtures(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Entrar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Erro associado ao campo (errorText junto dele, uma vez) e
    // resumo anunciado ao leitor de tela.
    expect(
      announcementCount(tester, 'Preencha o campo E-mail'),
      1,
      reason: 'erro do campo E-mail deveria estar associado a ele, uma vez',
    );
    // Resumo visível na tela (SnackBar com região viva), não só
    // anúncio invisível: quem vê a tela percebe a validação.
    expect(
      find.textContaining('campos com erro'),
      findsOneWidget,
      reason: 'resumo da validação deveria estar visível',
    );
    expect(
      _focusedFieldLabel(tester),
      contains('E-mail'),
      reason:
          'ao submeter inválido, o foco tem de ir para o primeiro '
          'campo inválido (E-mail); foco atual em: '
          '${_focusedFieldLabel(tester)}',
    );

    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('login com e-mail inválido: foco volta ao campo de e-mail', (
    WidgetTester tester,
  ) async {
    ensureSemantics(tester);
    useTallViewport(tester);
    final announcements = captureAnnouncements(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux, useMaterial3: true),
        home: RfwScreenPage(
          screenId: 'login',
          repository: repositoryServingFixtures(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.first, 'invalido');
    await tester.enterText(fields.last, 'segredo123');
    await tester.pump();

    await tester.tap(find.text('Entrar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      announcementCount(tester, 'Informe um e-mail válido'),
      1,
      reason: 'erro associado ao campo de e-mail, anunciado uma vez',
    );
    expect(
      announcements.any(
        (String a) =>
            a.toLowerCase().contains('erro') || a.contains('e-mail válido'),
      ),
      isTrue,
      reason:
          'erro deveria ser anunciado ao leitor de tela; '
          'anúncios capturados: $announcements',
    );
    expect(
      _focusedFieldLabel(tester),
      contains('E-mail'),
      reason:
          'foco deveria voltar ao campo de e-mail inválido; '
          'foco atual em: ${_focusedFieldLabel(tester)}',
    );

    await tester.pump(const Duration(seconds: 7));
  });
}
