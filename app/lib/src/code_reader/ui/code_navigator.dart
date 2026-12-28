import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey, rootBundle;

import '../audio/earcon_player.dart';
import '../controller/code_reader_controller.dart';
import '../enrich/semantic_enricher.dart';
import '../model/semantic_node.dart';
import '../navigation/tree_navigator.dart';
import '../parser/json_cst_parser.dart';
import '../parser/syntax_parser.dart';
import '../semantic/code_language.dart';
import '../settings/code_reader_settings.dart';
import '../settings/shared_preferences_settings_store.dart';
import '../speech/rule_pack.dart';
import 'code_editor_pane.dart';
import 'code_toolbar.dart';
import 'code_tree.dart';
import 'html_key_passthrough.dart';
import 'tree_focus_bridge.dart';

/// Leitor e navegador estrutural de código: árvore WAI-ARIA + editor.
class CodeNavigator extends StatefulWidget {
  const CodeNavigator({
    super.key,
    required this.source,
    this.title = 'código',
    this.language,
    this.locale = 'pt-BR',
    this.parser,
    this.earcons,
    this.pack,
    this.fallbackParser,
    this.settingsStore,
  });

  final String source;

  /// Nome do arquivo ou rótulo; a extensão (`.py`) escolhe a linguagem quando
  /// [language] não vem. Sem extensão, vale o shebang da primeira linha.
  final String title;

  /// Linguagem (`javascript`, `python`, `java`). Sem ela: pela extensão de [title],
  /// senão pelo shebang do código, senão JavaScript.
  final String? language;
  final String locale;

  /// Para testes: injeta parser, earcons, pacote de regras e CST pré-gerada.
  final SyntaxParser? parser;
  final EarconPlayer? earcons;
  final RulePack? pack;
  final JsonCstParser? fallbackParser;

  /// Onde as preferências ficam guardadas. Padrão: `SharedPreferences`.
  final CodeReaderSettingsStore? settingsStore;

  /// Exemplo embutido de cada linguagem (CST pré-gerada), usado quando nenhum
  /// parser real está disponível.
  static String sampleAssetFor(String languageId) => 'assets/code_reader/samples/exemplo.$languageId.cst.json';

  @override
  State<CodeNavigator> createState() => _CodeNavigatorState();
}

class _CodeNavigatorState extends State<CodeNavigator> {
  CodeReaderController? _controller;
  Object? _error;
  final TreeFocusBridge _bridge = TreeFocusBridge();
  final FocusNode _toolbarFocus = FocusNode(debugLabel: 'code-toolbar');
  Map<String, CodeLanguage> _languages = <String, CodeLanguage>{};
  CodeLanguage? _language;
  late final CodeReaderSettingsStore _store = widget.settingsStore ?? SharedPreferencesSettingsStore();
  CodeReaderSettings? _settings;

  @override
  void initState() {
    super.initState();
    _bridge.focusToolbar = _toolbarFocus.requestFocus;
    HardwareKeyboard.instance.addHandler(_onGlobalKey);
    _start(source: widget.source);
  }

  /// F6 vai à estrutura e F8 às opções, de qualquer ponto da tela. Ao abrir, o
  /// foco está no conteúdo da página, fora deste widget, e um atalho preso ao
  /// foco daqui não ouviria a tecla. Com um diálogo aberto não vale; com o foco
  /// no HTML (árvore e barra na web) a tecla é tratada lá.
  bool _onGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted || _controller == null) return false;
    final VoidCallback? go = switch (event.logicalKey) {
      LogicalKeyboardKey.f6 => _bridge.focusTree,
      LogicalKeyboardKey.f8 => _bridge.focusToolbar,
      _ => null,
    };
    if (go == null || htmlPartHasFocus()) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    go();
    return true;
  }

  /// Lê um asset sem o cache de `loadString`, que guarda a `Future`: ela fica
  /// presa à zona de quem pediu primeiro e, nos testes de widget, a segunda
  /// tela esperava para sempre.
  static Future<String> _readAsset(String key) async {
    final data = await rootBundle.load(key);
    return utf8.decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  }

  Future<Map<String, CodeLanguage>> _loadLanguages() async {
    if (_languages.isNotEmpty) return _languages;
    final out = <String, CodeLanguage>{};
    for (final id in CodeLanguage.builtInIds) {
      final json = jsonDecode(await _readAsset(CodeLanguage.assetPath(id))) as Map<String, dynamic>;
      out[id] = CodeLanguage.fromJson(json);
    }
    return out;
  }

  Future<JsonCstParser?> _sampleFor(String languageId) async {
    try {
      return JsonCstParser.fromFixture(await _readAsset(CodeNavigator.sampleAssetFor(languageId)));
    } catch (_) {
      return null;
    }
  }

  Future<RulePack> _loadPack(String languageId) async {
    if (widget.pack != null) return widget.pack!;
    final (common, lang) = RulePack.assetPaths(widget.locale, languageId);
    return RulePack.parseMerged(await _readAsset(common), await _readAsset(lang));
  }

  Future<void> _start({required String source, String? languageId, String? title}) async {
    try {
      final languages = await _loadLanguages();
      final settings = _settings ??= await _store.load();
      var language = languages[languageId] ??
          languages[widget.language] ??
          CodeLanguage.detect(languages.values, widget.title, source: source) ??
          languages[CodeLanguage.defaultId]!;
      // Linguagem preferida: só troca quando nada pediu outra e o texto é o
      // exemplo embutido (código de verdade nunca é relido com outra gramática).
      final preferred = languages[settings.languageId];
      if (languageId == null && widget.language == null && preferred != null && preferred.id != language.id) {
        final current = await _sampleFor(language.id);
        final next = await _sampleFor(preferred.id);
        if (current != null && next != null && current.sources.contains(source) && next.sources.isNotEmpty) {
          language = preferred;
          source = next.sources.first;
          title = _sampleTitle(preferred);
        }
      }
      final pack = await _loadPack(language.id);
      final fallback = widget.fallbackParser ?? await _sampleFor(language.id);
      final controller = CodeReaderController(
        source: source,
        pack: pack,
        language: language,
        parser: widget.parser ?? createPlatformParser(language: language.id),
        earcons: widget.earcons,
        fallbackParser: fallback,
        enrichers: <SemanticEnricher>[LocalScopeEnricher()],
        title: title ?? widget.title,
        settings: settings,
        onSettingsChanged: _saveSettings,
      );
      await controller.init();
      if (!mounted) {
        controller.dispose();
        return;
      }
      controller.addListener(_onChange);
      setState(() {
        _languages = languages;
        _language = language;
        _controller = controller;
      });
      if (languageId != null) {
        controller.announce('Linguagem: ${language.name}');
        _saveSettings(controller.settings); // a linguagem escolhida passa a ser a preferida
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Troca a linguagem. Se o texto ainda é o exemplo da linguagem anterior,
  /// passa para o exemplo da nova; senão relê o mesmo texto com a nova gramática.
  Future<void> _switchLanguage(String id) async {
    final old = _controller;
    final from = _language;
    if (old == null || from == null || from.id == id) return;
    var source = old.source;
    final oldSample = await _sampleFor(from.id);
    final newSample = await _sampleFor(id);
    String? title = old.title;
    if (oldSample != null && newSample != null && oldSample.sources.contains(source) && newSample.sources.isNotEmpty) {
      source = newSample.sources.first;
      final next = _languages[id];
      if (next != null) title = _sampleTitle(next);
    }
    if (!mounted) return;
    old.removeListener(_onChange);
    // Desmonta árvore e editor (que guardam o controlador antigo) antes de
    // descartá-lo, e só então abre o novo.
    setState(() => _controller = null);
    await WidgetsBinding.instance.endOfFrame;
    old.dispose();
    if (!mounted) return;
    _bridge.refocusToolbar = true;
    await _start(source: source, languageId: id, title: title);
  }

  /// Nome mostrado no editor para o exemplo de uma linguagem (`exemplo.py`).
  static String _sampleTitle(CodeLanguage language) =>
      'exemplo${language.extensions.isEmpty ? '' : language.extensions.first}';

  void _saveSettings(CodeReaderSettings settings) {
    _settings = settings;
    _store.save(settings);
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onGlobalKey);
    _controller?.removeListener(_onChange);
    _controller?.dispose();
    _toolbarFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (_error != null) return Center(child: Text('Não foi possível abrir o leitor de código: $_error'));
    if (c == null) {
      return const Center(child: CircularProgressIndicator(semanticsLabel: 'Carregando o leitor de código'));
    }
    final theme = Theme.of(context);
    // Ampliação pedida nas preferências do app (1 = tamanho padrão).
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // A chave por controlador recria árvore e editor ao trocar de linguagem:
    // os dois guardam o controlador no estado e não o releem sozinhos.
    return KeyedSubtree(
      key: ObjectKey(c),
      child: LayoutBuilder(
        builder: (context, page) {
          final wide = page.maxWidth >= 900 * scale;
          // Janela baixa ou texto muito ampliado: a barra de opções sozinha já
          // ocuparia a tela. Aí a página rola e os painéis têm altura própria.
          final compact = page.maxHeight < 560 * scale;
          final head = <Widget>[
            buildPlatformToolbar(
                  controller: c,
                  languages: _languages.values.toList(),
                  language: _language,
                  onLanguage: _switchLanguage,
                  onShortcuts: () => showShortcutsDialog(context),
                  bridge: _bridge,
                ) ??
                _Toolbar(
                  controller: c,
                  languages: _languages.values.toList(),
                  language: _language,
                  onLanguage: _switchLanguage,
                  focusNode: _toolbarFocus,
                  expanded: page.maxWidth < 600 * scale,
                ),
            if (c.status != null)
              Container(
                color: theme.colorScheme.tertiaryContainer,
                padding: const EdgeInsets.all(8),
                child: Text(c.status!, style: TextStyle(color: theme.colorScheme.onTertiaryContainer)),
              ),
          ];
          final panes = _panes(context, c, wide: wide, scale: scale);
          final foot = _Announcements(controller: c);
          if (compact) {
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[...head, SizedBox(height: (wide ? 320 : 600) * scale, child: panes), foot],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[...head, Expanded(child: panes), foot],
          );
        },
      ),
    );
  }

  Widget _panes(BuildContext context, CodeReaderController c, {required bool wide, required double scale}) {
    // No nativo a árvore é Flutter: o tamanho escolhido no leitor multiplica a
    // ampliação do app. Na web ela é HTML e o renderizador aplica os dois.
    final treeView = kIsWeb
        ? buildCodeTree(c, _bridge)
        : MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale * c.fontSize / CodeReaderSettings.defaultFontSize),
            ),
            child: buildCodeTree(c, _bridge),
          );
    final tree = _Pane(title: 'Estrutura', child: treeView);
    final editor = _Pane(title: 'Código', child: CodeEditorPane(controller: c, bridge: _bridge));
    return wide
        ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
            Expanded(flex: 2, child: tree),
            const VerticalDivider(width: 1),
            Expanded(flex: 3, child: editor),
          ])
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
            Expanded(child: tree),
            const Divider(height: 1),
            Expanded(child: editor),
          ]);
  }
}

class _Pane extends StatelessWidget {
  const _Pane({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Semantics(header: true, headingLevel: 2, child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          ),
          Expanded(child: child),
        ],
      );
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.controller,
    required this.languages,
    required this.language,
    required this.onLanguage,
    required this.focusNode,
    required this.expanded,
  });
  final CodeReaderController controller;
  final List<CodeLanguage> languages;
  final CodeLanguage? language;
  final ValueChanged<String> onLanguage;

  /// Foco do primeiro controle da barra (alvo da tecla F8).
  final FocusNode focusNode;

  /// Tela estreita: cada lista ocupa a linha inteira e o texto dela quebra ou
  /// encolhe, em vez de estourar a largura.
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Wrap(
        spacing: 16,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          if (languages.length > 1 && language != null)
            Semantics(
              label: 'Linguagem do código',
              child: DropdownButton<String>(
                isExpanded: expanded,
                focusNode: focusNode,
                value: language!.id,
                onChanged: (id) {
                  if (id != null) onLanguage(id);
                },
                items: <DropdownMenuItem<String>>[
                  for (final l in languages) DropdownMenuItem<String>(value: l.id, child: Text('Linguagem: ${l.name}')),
                ],
              ),
            ),
          SegmentedButton<SpeechMode>(
            segments: const <ButtonSegment<SpeechMode>>[
              ButtonSegment<SpeechMode>(value: SpeechMode.structural, label: Text('Estrutural')),
              ButtonSegment<SpeechMode>(value: SpeechMode.literal, label: Text('Literal')),
            ],
            selected: <SpeechMode>{c.mode},
            onSelectionChanged: (s) => c.setMode(s.first),
          ),
          MergeSemantics(
            child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
              Switch(value: c.soundsEnabled, onChanged: c.setSoundsEnabled),
              const Text('Sons de navegação'),
            ]),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
            const ExcludeSemantics(child: Text('Volume')),
            SizedBox(
              width: 140,
              child: Slider(
                value: c.volume,
                divisions: 10,
                // O `label` do Slider é o nome acessível do nó dele.
                label: 'Volume dos sons: ${(c.volume * 100).round()}%',
                semanticFormatterCallback: (v) => '${(v * 100).round()}%',
                onChanged: c.soundsEnabled ? c.setVolume : null,
              ),
            ),
          ]),
          DropdownButton<VerticalMode>(
            isExpanded: expanded,
            focusNode: (languages.length > 1 && language != null) ? null : focusNode,
            value: c.verticalMode,
            onChanged: (m) {
              if (m != null) c.verticalMode = m;
            },
            items: const <DropdownMenuItem<VerticalMode>>[
              DropdownMenuItem<VerticalMode>(value: VerticalMode.visible, child: Text('Setas verticais: todos os itens (padrão)')),
              DropdownMenuItem<VerticalMode>(value: VerticalMode.siblings, child: Text('Setas verticais: só irmãos')),
            ],
          ),
          Semantics(
            label: 'Tamanho da fonte',
            child: DropdownButton<double>(
              isExpanded: expanded,
              value: CodeReaderSettings.fontSizes.contains(c.fontSize) ? c.fontSize : null,
              hint: Text('Fonte: ${c.fontSize.round()}'),
              onChanged: (v) {
                if (v != null) c.setFontSize(v);
              },
              items: <DropdownMenuItem<double>>[
                for (final size in CodeReaderSettings.fontSizes)
                  DropdownMenuItem<double>(
                    value: size,
                    child: Text('Fonte: ${size.round()}'
                        '${size == CodeReaderSettings.defaultFontSize ? ' (padrão)' : ''}'),
                  ),
              ],
            ),
          ),
          Text('Parser: ${c.parserName}${c.readOnly ? ' (somente leitura)' : ''}'),
          const _ShortcutsHelp(),
        ],
      ),
    );
  }
}

const List<(String, String)> _shortcutKeys = <(String, String)>[
  ('Seta para baixo / para cima', 'Próximo / anterior item visível, mesmo de outro bloco'),
  ('] / [', 'Próximo / anterior item no mesmo nível'),
  ('O', 'Onde estou: caminho do item atual'),
  ('Seta para a direita', 'Expandir e entrar no bloco'),
  ('Seta para a esquerda', 'Recolher ou voltar ao pai'),
  ('Home / End', 'Primeiro / último item da árvore'),
  ('Enter', 'Selecionar o trecho no editor'),
  ('Espaço', 'Detalhe do nó'),
  ('L', 'Alternar Estrutural / Literal no nó'),
  ('T, D, R', 'Tipo, declaração, referências'),
  ('V', 'Ver a última versão sem erros'),
  ('*', 'Expandir todos os irmãos'),
  ('F6', 'Ir para a estrutura (da estrutura, vai ao editor)'),
  ('F8', 'Ir para as opções: linguagem, modo de leitura, sons'),
];

/// Janela com os atalhos do leitor (botão "Atalhos" da barra).
void showShortcutsDialog(BuildContext context) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Semantics(header: true, headingLevel: 2, child: const Text('Atalhos do leitor de código')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final (k, d) in _shortcutKeys) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('$k: $d')),
              const SizedBox(height: 8),
              const Text('VoiceOver no macOS: desligue a Navegação Rápida para as setas chegarem à árvore.'),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fechar')),
        ],
      ),
    );

class _ShortcutsHelp extends StatelessWidget {
  const _ShortcutsHelp();

  @override
  Widget build(BuildContext context) => TextButton.icon(
        icon: const Icon(Icons.keyboard),
        label: const Text('Atalhos'),
        onPressed: () => showShortcutsDialog(context),
      );
}

/// Último anúncio (detalhe, tipo, referências). No nativo é uma live region;
/// na web o DOM ARIA tem a sua, então aqui o texto é só visual.
class _Announcements extends StatelessWidget {
  const _Announcements({required this.controller});
  final CodeReaderController controller;

  @override
  Widget build(BuildContext context) {
    final text = controller.announcement;
    final visual = Padding(
      padding: const EdgeInsets.all(8),
      child: Text(text.isEmpty ? ' ' : text, style: Theme.of(context).textTheme.bodySmall),
    );
    if (kIsWeb) return ExcludeSemantics(child: visual);
    return Semantics(liveRegion: true, child: visual);
  }
}
