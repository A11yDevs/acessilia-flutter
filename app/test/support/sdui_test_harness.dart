import 'dart:convert';
import 'dart:io';

import 'package:acessilia_app/main.dart';
import 'package:acessilia_app/src/code_reader/code_reader_widgets.dart';
import 'package:acessilia_app/src/data/rfw_repository.dart';
import 'package:acessilia_app/src/presentation/rfw_screen_page.dart';
import 'package:acessilia_app/src/rfw/acessilia_local_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rfw/formats.dart';
import 'package:rfw/rfw.dart';

/// Harness compartilhado dos testes de semântica das telas SDUI.
///
/// As telas vêm de `test/fixtures/sdui_screens.json`, GERADAS a partir
/// do servidor (`server/test/sdui_fixture_data.dart` chama
/// `ScreenBuilders.buildScreen` com dados representativos no formato
/// das rotas). Nada de rfwtxt escrito à mão aqui: se o servidor mudar
/// uma tela, o teste de sincronia no servidor manda regenerar.
///
/// LIMITE HONESTO: widget test prova a árvore de semântica, ações,
/// ordem de Tab e foco — não a fala real de TalkBack/NVDA/VoiceOver.
/// E os dados das fixtures são representativos (não vêm do banco).

class SduiFixturePayload {
  const SduiFixturePayload({
    required this.screenId,
    required this.title,
    required this.rfwtxt,
    required this.initialData,
  });

  final String screenId;
  final String title;
  final String rfwtxt;
  final Map<String, Object> initialData;
}

class SduiFixtureScreen {
  const SduiFixtureScreen({required this.screenId, required this.variants});

  final String screenId;

  /// `ready` sempre; `loading`/`error`/`empty`/`listEmpty` quando a
  /// tela trata aquele estado.
  final Map<String, SduiFixturePayload> variants;
}

Object? _sanitize(Object? value) {
  if (value is Map) {
    final result = <String, Object>{};
    for (final entry in value.entries) {
      final sanitized = _sanitize(entry.value);
      if (sanitized != null) result[entry.key.toString()] = sanitized;
    }
    return result;
  }
  if (value is List) {
    return value.map(_sanitize).whereType<Object>().toList();
  }
  return value;
}

/// Telas cujo conteúdo é um widget do CLIENTE, não um template do
/// servidor: o rfwtxt é só a moldura. As varreduras genéricas não se
/// aplicam a elas — a árvore de código repete rótulos por natureza (o
/// mesmo `peso` em vários pontos do código), o que
/// `expectNoDuplicateAnnouncements` acusaria. Cada uma tem teste
/// próprio: `code_reader` em
/// `test/code_reader/code_reader_screen_test.dart`.
const Set<String> clientToolScreenIds = <String>{'code_reader'};

/// Telas para as varreduras genéricas. [includeClientTools] traz também
/// as de [clientToolScreenIds].
List<SduiFixtureScreen> loadSduiFixtures({bool includeClientTools = false}) {
  const candidates = <String>[
    'test/fixtures/sdui_screens.json',
    'app/test/fixtures/sdui_screens.json',
  ];
  File? file;
  for (final path in candidates) {
    final candidate = File(path);
    if (candidate.existsSync()) {
      file = candidate;
      break;
    }
  }
  if (file == null) {
    throw StateError(
      'fixtures não encontradas (${candidates.join(', ')}); gere com '
      'cd server && dart test/sdui_fixture_data.dart',
    );
  }
  final decoded = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final screens = decoded['screens'] as List<dynamic>;
  final loaded = screens.map((dynamic raw) {
    final screen = raw as Map<String, dynamic>;
    final variants = <String, SduiFixturePayload>{};
    for (final entry in (screen['variants'] as Map<String, dynamic>).entries) {
      final payload = entry.value as Map<String, dynamic>;
      variants[entry.key] = SduiFixturePayload(
        screenId: payload['screenId'] as String,
        title: payload['title'] as String,
        rfwtxt: payload['rfwtxt'] as String,
        initialData:
            _sanitize(payload['initialData']) as Map<String, Object>? ??
            const <String, Object>{},
      );
    }
    return SduiFixtureScreen(
      screenId: screen['screenId'] as String,
      variants: variants,
    );
  }).toList();
  if (includeClientTools) return loaded;
  return loaded
      .where((SduiFixtureScreen s) => !clientToolScreenIds.contains(s.screenId))
      .toList();
}

SduiFixturePayload fixturePayload(String screenId, [String variant = 'ready']) {
  for (final screen in loadSduiFixtures(includeClientTools: true)) {
    if (screen.screenId == screenId) {
      final payload = screen.variants[variant];
      if (payload != null) return payload;
    }
  }
  throw StateError('fixture $screenId/$variant não encontrada');
}

/// Garante a árvore de semântica ligada para o teste.
///
/// NÃO chamar `tester.ensureSemantics()` aqui: no Flutter atual o
/// `testWidgets` já liga a semântica por padrão
/// (`semanticsEnabled: true`), guarda o próprio SemanticsHandle e o
/// descarta ANTES da verificação de fim de teste. Um segundo handle
/// descartado via `addTearDown` só é liberado DEPOIS dessa
/// verificação, e todo teste reprova com "A SemanticsHandle was
/// active at the end of the test" mesmo com os asserts passando —
/// foi a causa da falha em massa da suíte no CI (589 de 603).
/// Se um teste um dia usar `semanticsEnabled: false`, ele precisa
/// descartar o handle dentro do próprio corpo, antes de terminar.
void ensureSemantics(WidgetTester tester) {
  assert(
    tester.binding.semanticsEnabled,
    'semântica desligada: testWidgets(semanticsEnabled: false) exige '
    'descartar o SemanticsHandle dentro do corpo do teste',
  );
}

/// Viewport alta: ListView só constrói o que está visível, e item
/// fora da tela não entra na árvore de semântica — sem isto o teste
/// aprovaria a tela sem enxergar metade dela.
void useTallViewport(WidgetTester tester) {
  useViewport(tester, const Size(1200, 5000));
}

/// Viewport explícita + escala de texto do sistema. A variante
/// estreita (360x640, texto a 200%) é a que expõe overflow/reflow:
/// a viewport alta acima mascara justamente isso, porque tudo cabe.
void useViewport(WidgetTester tester, Size size, {double textScale = 1.0}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Celular estreito com fonte do sistema a 200% (WCAG 1.4.4/1.4.10:
/// ampliar texto e reflow sem rolagem horizontal nem corte).
void useNarrowViewport(WidgetTester tester, {double textScale = 2.0}) {
  useViewport(tester, const Size(360, 640), textScale: textScale);
}

/// Tema o mais próximo do real (`AcessiliaApp._buildTheme` é privado):
/// mesma seed, Material 3 e mesmo estilo de botão acessível. LIMITE:
/// se `_buildTheme` mudar seed/estilos sem mudar aqui, a guideline de
/// contraste passa a medir um tema vizinho, não o do app — por isso
/// há também teste de contraste na página real das telas principais.
ThemeData acessiliaTestTheme({
  Brightness brightness = Brightness.light,
  bool highContrast = false,
  TargetPlatform platform = TargetPlatform.android,
}) {
  final isDark = brightness == Brightness.dark;
  final ColorScheme scheme;
  if (highContrast && isDark) {
    scheme = ColorScheme.highContrastDark(primary: const Color(0xFF8AB4F8));
  } else if (highContrast) {
    scheme = ColorScheme.highContrastLight(primary: const Color(0xFF0B57D0));
  } else {
    scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0B57D0),
      brightness: brightness,
    );
  }
  return ThemeData(
    platform: platform,
    colorScheme: scheme,
    useMaterial3: true,
    focusColor: scheme.primary.withValues(alpha: 0.22),
    hoverColor: scheme.primary.withValues(alpha: 0.10),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: accessibleButtonStyleForScheme(scheme),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: accessibleButtonStyleForScheme(scheme),
    ),
    textButtonTheme: TextButtonThemeData(
      style: accessibleButtonStyleForScheme(
        scheme,
        minimumSize: const Size(64, 48),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      contentTextStyle: TextStyle(color: scheme.onInverseSurface),
      actionTextColor: scheme.inversePrimary,
      closeIconColor: scheme.onInverseSurface,
    ),
  );
}

/// Repositório que serve as fixtures como o servidor serviria
/// (`GET /api/v1/screens/<id>`), para testar a página inteira
/// (AppBar, skip link, navegação) com telas reais.
/// Requer `SharedPreferences.setMockInitialValues` no setUp.
RfwRepository repositoryServingFixtures({String variant = 'ready'}) {
  final byId = <String, SduiFixturePayload>{
    for (final screen in loadSduiFixtures(includeClientTools: true))
      if (screen.variants[variant] != null)
        screen.screenId: screen.variants[variant]!,
  };
  return RfwRepository(
    baseUrl: 'http://localhost:8080',
    httpClient: MockClient((http.Request request) async {
      final segments = request.url.pathSegments;
      final screenId = segments.isEmpty ? '' : segments.last;
      final payload = byId[screenId];
      if (payload == null) return http.Response('Not found', 404);
      return http.Response(
        jsonEncode(<String, Object?>{
          'screenId': payload.screenId,
          'title': payload.title,
          'rfwtxt': payload.rfwtxt,
          'initialData': payload.initialData,
        }),
        200,
        headers: const <String, String>{
          'content-type': 'application/json; charset=utf-8',
        },
      );
    }),
  );
}

/// Captura anúncios de leitor de tela (`SemanticsService.announce` /
/// `sendAnnouncement`) enviados pelo canal de acessibilidade.
///
/// O canal real é `SystemChannels.accessibility`: um
/// BasicMessageChannel com StandardMessageCodec que recebe o mapa
/// `{type: 'announce', data: {message: ...}}` do
/// AnnounceSemanticsEvent. Registrar um MethodChannel com
/// JSONMethodCodec no mesmo nome fazia o mock tentar decodificar os
/// bytes do StandardMessageCodec como JSON: cada anúncio virava
/// FormatException e nenhum era capturado.
/// LIMITE: prova que o anúncio foi emitido, não que o TalkBack falou.
List<String> captureAnnouncements(WidgetTester tester) {
  final announcements = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<Object?>(
    SystemChannels.accessibility,
    (Object? message) async {
      if (message is Map && message['type'] == 'announce') {
        final data = message['data'];
        if (data is Map && data['message'] is String) {
          announcements.add(data['message'] as String);
        }
      }
      return null;
    },
  );
  addTearDown(() {
    messenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      null,
    );
  });
  return announcements;
}

typedef CapturedEvent = (String, Map<String, Object?>);

/// Renderiza a fixture via RemoteWidget com as MESMAS bibliotecas que
/// `rfw_screen_page.dart` registra no Runtime.
Future<List<CapturedEvent>> pumpFixture(
  WidgetTester tester,
  SduiFixturePayload payload, {
  TargetPlatform platform = TargetPlatform.android,
  Size? viewportSize,
  double textScale = 1.0,
  ThemeData? theme,
}) async {
  if (viewportSize == null) {
    useTallViewport(tester);
  } else {
    useViewport(tester, viewportSize, textScale: textScale);
  }
  final events = <CapturedEvent>[];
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
    )
    ..update(
      const LibraryName(<String>['acessilia', 'code']),
      createAcessiliaCodeWidgets(),
    );
  addTearDown(runtime.dispose);
  runtime.update(
    const LibraryName(<String>['main']),
    parseLibraryFile(payload.rfwtxt),
  );

  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? ThemeData(platform: platform, useMaterial3: true),
      builder: (BuildContext context, Widget? child) {
        // Escala explícita além da do platformDispatcher: o MediaQuery
        // da árvore é o que o layout realmente lê.
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: Scaffold(
        body: RemoteWidget(
          runtime: runtime,
          data: DynamicContent(payload.initialData),
          widget: const FullyQualifiedWidgetName(
            LibraryName(<String>['main']),
            'root',
          ),
          onEvent: (String name, DynamicMap arguments) {
            events.add((name, Map<String, Object?>.from(arguments)));
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return events;
}

/// Página COMPLETA (AppBar + skip link + conteúdo) servida das
/// fixtures, como o usuário a recebe. [variant] escolhe o estado que
/// o repositório entrega (`ready`/`error`/`errorAnonymous`/`empty`/
/// `listEmpty`/`loading`); [repository] sobrescreve para estados do
/// cliente (offline, erro de carga, envio).
/// Requer `SharedPreferences.setMockInitialValues` no setUp.
/// [settle] falso para loading (indicador animando nunca assenta).
Future<void> pumpScreenPage(
  WidgetTester tester,
  String screenId, {
  String variant = 'ready',
  RfwRepository? repository,
  Size? viewportSize,
  double textScale = 1.0,
  ThemeData? theme,
  bool settle = true,
}) async {
  if (viewportSize == null) {
    useTallViewport(tester);
  } else {
    useViewport(tester, viewportSize, textScale: textScale);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? acessiliaTestTheme(platform: TargetPlatform.linux),
      builder: (BuildContext context, Widget? child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: RfwScreenPage(
        screenId: screenId,
        repository: repository ?? repositoryServingFixtures(variant: variant),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }
}

List<SemanticsData> allSemantics(WidgetTester tester) {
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

  final rootNode = root;
  if (rootNode != null) visit(rootNode);
  return result;
}

int announcementCount(WidgetTester tester, String needle) {
  final lower = needle.toLowerCase();
  return allSemantics(tester)
      .where(
        (SemanticsData d) =>
            d.label.toLowerCase().contains(lower) ||
            d.hint.toLowerCase().contains(lower) ||
            d.value.toLowerCase().contains(lower) ||
            d.tooltip.toLowerCase().contains(lower),
      )
      .length;
}

SemanticsData singleAnnouncement(WidgetTester tester, String needle) {
  final lower = needle.toLowerCase();
  final matches = allSemantics(tester)
      .where(
        (SemanticsData d) =>
            d.label.toLowerCase().contains(lower) ||
            d.hint.toLowerCase().contains(lower) ||
            d.value.toLowerCase().contains(lower) ||
            d.tooltip.toLowerCase().contains(lower),
      )
      .toList();
  expect(
    matches,
    hasLength(1),
    reason:
        '"$needle" deveria ser anunciado exatamente uma vez; nós: '
        '${matches.map(describeNode).join(' | ')}',
  );
  return matches.single;
}

String describeNode(SemanticsData d) =>
    '[label="${d.label}" hint="${d.hint}" value="${d.value}" '
    'tooltip="${d.tooltip}" header=${d.flagsCollection.isHeader} '
    'level=${d.headingLevel} button=${d.flagsCollection.isButton}]';

String _normalize(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// Textos que um leitor de tela anuncia a partir de um nó.
List<String> _announcedTexts(SemanticsData d) {
  return <String>[
    d.label,
    d.hint,
    d.value,
    d.tooltip,
  ].map(_normalize).where((String t) => t.isNotEmpty).toList();
}

/// Um anúncio repete o outro quando são iguais, quando o menor é um
/// segmento inteiro do maior (separado por vírgula/dois-pontos/traço:
/// ex. título do item sozinho E como segmento do `label` do card que
/// o envolve), ou quando um texto longo (>= 16) está contido no
/// outro. Botão curto dentro de um título ("Entrar" em "Entrar na
/// sua conta") NÃO é duplicação: são elementos diferentes.
bool _repeats(String shorter, String longer) {
  if (shorter.length < 4 || longer.length <= shorter.length) return false;
  if (shorter.length >= 16 && longer.contains(shorter)) return true;
  final segments = longer.split(RegExp(r'[,;\n]|:\s|\s-\s')).map(_normalize);
  return segments.contains(shorter);
}

/// Leituras duplicadas entre nós de semântica. Botões repetidos por
/// item ("Abrir", "Abrir") também contam: sem dizer o que abrem, são
/// ambíguos na lista de botões do leitor de tela.
List<String> duplicateAnnouncements(WidgetTester tester) {
  final nodes = allSemantics(tester);
  final duplicates = <String>{};
  for (var i = 0; i < nodes.length; i++) {
    final textsI = _announcedTexts(nodes[i]);
    // Dentro do mesmo nó: hint repetindo o label também é leitura 2x.
    final label = _normalize(nodes[i].label);
    final hint = _normalize(nodes[i].hint);
    if (label.length >= 4 && hint.length >= 4 && label.contains(hint)) {
      duplicates.add('hint "$hint" repetido no label do mesmo nó');
    }
    for (var j = i + 1; j < nodes.length; j++) {
      for (final a in textsI) {
        for (final b in _announcedTexts(nodes[j])) {
          if (a == b && a.length >= 3) {
            duplicates.add('"$a" anunciado por 2 nós');
          } else if (_repeats(a, b)) {
            duplicates.add('"$a" também é anunciado dentro de "$b"');
          } else if (_repeats(b, a)) {
            duplicates.add('"$b" também é anunciado dentro de "$a"');
          }
        }
      }
    }
  }
  return duplicates.toList()..sort();
}

void expectNoDuplicateAnnouncements(WidgetTester tester, String context) {
  final duplicates = duplicateAnnouncements(tester);
  expect(
    duplicates,
    isEmpty,
    reason:
        '$context: leitura duplicada para o leitor de tela:\n'
        '${duplicates.join('\n')}',
  );
}

/// Cabeçalhos: nível real em todos, no máximo um H1 no conteúdo (o H1
/// da página pode ser o título da AppBar — o total da página é
/// assertado nos testes de navegação), primeiro cabeçalho no topo da
/// hierarquia (1 ou 2) e nenhum salto de nível (H2 -> H4).
void expectHeadersWellFormed(
  WidgetTester tester,
  String context, {
  bool requireHeading = true,
}) {
  final headers = allSemantics(tester)
      .where((SemanticsData d) => d.flagsCollection.isHeader)
      .toList();
  if (requireHeading) {
    expect(
      headers,
      isNotEmpty,
      reason: '$context: tela sem nenhum cabeçalho semântico',
    );
  }
  final h1 = headers.where((SemanticsData d) => d.headingLevel == 1).length;
  expect(
    h1,
    lessThanOrEqualTo(1),
    reason:
        '$context: $h1 cabeçalhos de nível 1 no conteúdo '
        '(${headers.map(describeNode).join(' | ')})',
  );
  var previousLevel = 0;
  for (final header in headers) {
    expect(
      header.label.trim(),
      isNotEmpty,
      reason: '$context: cabeçalho sem texto',
    );
    expect(
      header.headingLevel,
      inInclusiveRange(1, 6),
      reason:
          '$context: cabeçalho "${header.label}" sem nível real '
          '(headingLevel=${header.headingLevel})',
    );
    if (previousLevel == 0) {
      expect(
        header.headingLevel,
        lessThanOrEqualTo(2),
        reason:
            '$context: primeiro cabeçalho é nível '
            '${header.headingLevel} ("${header.label}"); a hierarquia '
            'tem de começar no topo (H1 da página + H2 do conteúdo, '
            'ou H1 do conteúdo)',
      );
    } else {
      expect(
        header.headingLevel,
        lessThanOrEqualTo(previousLevel + 1),
        reason:
            '$context: salto de nível H$previousLevel -> '
            'H${header.headingLevel} em "${header.label}"',
      );
    }
    previousLevel = header.headingLevel;
  }
}

/// Todo nó interativo (toque, botão, campo, slider, interruptor) tem
/// nome acessível NO LABEL. Tooltip sozinho não conta: no
/// Linux/AT-SPI ele não vira nome do nó e o Orca anuncia só "botão"
/// (Etapa 7, app real com Orca 46 — atalhos/recarregar/sair/mostrar
/// senha eram `push button ''`). Aceitar tooltip aqui mascarava
/// exatamente esse defeito.
void expectInteractiveLabelled(WidgetTester tester, String context) {
  for (final node in allSemantics(tester)) {
    final flags = node.flagsCollection;
    final interactive =
        node.hasAction(SemanticsAction.tap) ||
        flags.isButton ||
        flags.isTextField ||
        flags.isSlider;
    if (!interactive) continue;
    expect(
      node.label.trim().isNotEmpty,
      isTrue,
      reason:
          '$context: interativo sem label (tooltip não é nome no '
          'AT-SPI/Orca): ${describeNode(node)}',
    );
  }
}

/// Ícones: nenhum nó de imagem sem nome, e nenhum widget Icon solto
/// sem semanticLabel, sem Semantics rotulado em volta e fora de
/// ExcludeSemantics (decorativo tem de sair da árvore de propósito).
void expectIconsLabelled(WidgetTester tester, String context) {
  final unnamedImages = allSemantics(tester).where(
    (SemanticsData d) => d.flagsCollection.isImage && d.label.trim().isEmpty,
  );
  expect(
    unnamedImages,
    isEmpty,
    reason: '$context: imagem/ícone sem rótulo na semântica',
  );

  for (final element in tester.elementList(find.byType(Icon))) {
    final icon = element.widget as Icon;
    if (icon.semanticLabel != null && icon.semanticLabel!.trim().isNotEmpty) {
      continue;
    }
    var labelled = false;
    element.visitAncestorElements((Element ancestor) {
      final widget = ancestor.widget;
      if (widget is ExcludeSemantics) {
        labelled = true;
        return false;
      }
      if (widget is Semantics &&
          ((widget.properties.label?.trim().isNotEmpty ?? false) ||
              (widget.properties.tooltip?.trim().isNotEmpty ?? false))) {
        labelled = true;
        return false;
      }
      return true;
    });
    expect(
      labelled,
      isTrue,
      reason:
          '$context: Icon(${icon.icon}) sem semanticLabel, sem '
          'Semantics rotulado em volta e fora de ExcludeSemantics',
    );
  }
}

/// Nó cujo rótulo é EXATAMENTE [label] (sem casar substring: "Entrar"
/// não pode casar com a mensagem "Você precisa entrar na conta…").
SemanticsData exactAnnouncement(WidgetTester tester, String label) {
  final wanted = _normalize(label);
  final matches = allSemantics(tester)
      .where((SemanticsData d) => _normalize(d.label) == wanted)
      .toList();
  expect(
    matches,
    hasLength(1),
    reason:
        '"$label" deveria existir exatamente uma vez como rótulo; '
        'nós: ${matches.map(describeNode).join(' | ')}',
  );
  return matches.single;
}

bool _isH1(SemanticsData d) =>
    d.flagsCollection.isHeader && d.headingLevel == 1;

/// Página inteira (AppBar + conteúdo + diálogo aberto, o que estiver
/// na árvore): exatamente UM H1. Dois H1 = leitor anuncia dois títulos
/// de página; zero = página sem título programático.
void expectSingleH1(WidgetTester tester, String context) {
  final headers = allSemantics(tester)
      .where((SemanticsData d) => d.flagsCollection.isHeader)
      .toList();
  final h1 = headers.where(_isH1).toList();
  expect(
    h1,
    hasLength(1),
    reason:
        '$context: página inteira deveria ter exatamente um H1; '
        'cabeçalhos: ${headers.map(describeNode).join(' | ')}',
  );
}

/// Diálogo modal aberto: a página atrás sai da árvore de semântica
/// (BlockSemantics da rota), então o H1 da página NÃO está na árvore
/// — cobrar um H1 aqui reprova o comportamento correto. O que vale
/// no diálogo: exatamente um cabeçalho, de nível 2 (subordinado ao
/// H1 da página), com texto, e nenhum H1 competindo dentro dele.
void expectDialogHeading(WidgetTester tester, String context) {
  final headers = allSemantics(tester)
      .where((SemanticsData d) => d.flagsCollection.isHeader)
      .toList();
  expect(
    headers.where(_isH1),
    isEmpty,
    reason:
        '$context: diálogo não pode ter H1 próprio competindo com o '
        'da página; cabeçalhos: ${headers.map(describeNode).join(' | ')}',
  );
  final h2 = headers.where((SemanticsData d) => d.headingLevel == 2).toList();
  expect(
    h2,
    hasLength(1),
    reason:
        '$context: diálogo deveria ter exatamente um cabeçalho de '
        'nível 2 (o título); cabeçalhos: '
        '${headers.map(describeNode).join(' | ')}',
  );
  expect(
    h2.single.label.trim(),
    isNotEmpty,
    reason: '$context: título do diálogo sem texto',
  );
}

/// Rótulos dos nós liveRegion: cada um é uma FALA automática quando
/// aparece/muda, igual a um anúncio pelo canal de acessibilidade.
List<String> liveRegionLabels(WidgetTester tester) {
  return allSemantics(tester)
      .where((SemanticsData d) => d.flagsCollection.isLiveRegion)
      .map((SemanticsData d) => d.label)
      .where((String label) => label.trim().isNotEmpty)
      .toList();
}

/// Quantas vezes [needle] seria FALADO automaticamente: anúncios pelo
/// canal (`sendAnnouncement`, capturados com [captureAnnouncements])
/// MAIS nós liveRegion com o mesmo texto. Contar só um dos lados
/// aprova a duplicação clássica SnackBar liveRegion + announce.
int speechCount(
  WidgetTester tester,
  List<String> channelAnnouncements,
  String needle,
) {
  final lower = needle.toLowerCase();
  final viaChannel = channelAnnouncements
      .where((String a) => a.toLowerCase().contains(lower))
      .length;
  final viaLiveRegion = liveRegionLabels(tester)
      .where((String label) => label.toLowerCase().contains(lower))
      .length;
  return viaChannel + viaLiveRegion;
}

void expectSpokenOnce(
  WidgetTester tester,
  List<String> channelAnnouncements,
  String needle,
  String context,
) {
  expect(
    speechCount(tester, channelAnnouncements, needle),
    1,
    reason:
        '$context: "$needle" deveria ser falado exatamente uma vez '
        '(canal + liveRegion somados); canal: $channelAnnouncements; '
        'liveRegions: ${liveRegionLabels(tester)}',
  );
}

/// Sem overflow na renderização inicial NEM rolando até o fim: item
/// fora da viewport só é construído ao rolar, e é lá que o corte a
/// 200% de fonte costuma morar. Overflow de RenderFlex vira exceção
/// capturável; texto cortado em silêncio (ellipsis) NÃO é detectado
/// aqui — limite conhecido deste assert.
Future<void> expectNoOverflowScrolling(
  WidgetTester tester,
  String context,
) async {
  void check(String where) {
    final exception = tester.takeException();
    expect(
      exception,
      isNull,
      reason: '$context: exceção/overflow em $where: $exception',
    );
  }

  check('primeira renderização');
  // Maior Scrollable vertical da árvore (o conteúdo, não um campo).
  Finder? target;
  var bestArea = -1.0;
  for (final element in tester.elementList(find.byType(Scrollable))) {
    final widget = element.widget as Scrollable;
    if (widget.axisDirection != AxisDirection.down &&
        widget.axisDirection != AxisDirection.up) {
      continue;
    }
    final renderObject = element.renderObject;
    if (renderObject is! RenderBox || !renderObject.hasSize) continue;
    final area = renderObject.size.width * renderObject.size.height;
    if (area > bestArea) {
      bestArea = area;
      target = find.byWidget(widget);
    }
  }
  if (target == null) return;
  for (var step = 0; step < 60; step++) {
    final state = tester.state<ScrollableState>(target);
    final position = state.position;
    if (!position.hasContentDimensions ||
        position.pixels >= position.maxScrollExtent - 1) {
      break;
    }
    final next = position.pixels + position.viewportDimension / 2;
    position.jumpTo(
      next > position.maxScrollExtent ? position.maxScrollExtent : next,
    );
    await tester.pump(const Duration(milliseconds: 60));
    check('rolagem passo $step');
  }
  await tester.pump(const Duration(milliseconds: 120));
  check('fim da rolagem');
}
