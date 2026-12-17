import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../audio/earcon_player.dart';
import '../controller/code_reader_controller.dart';
import '../enrich/semantic_enricher.dart';
import '../model/semantic_node.dart';
import '../navigation/tree_navigator.dart';
import '../parser/json_cst_parser.dart';
import '../parser/syntax_parser.dart';
import '../speech/rule_pack.dart';
import 'code_editor_pane.dart';
import 'code_tree.dart';
import 'tree_focus_bridge.dart';

/// Leitor e navegador estrutural de código: árvore WAI-ARIA + editor.
class CodeNavigator extends StatefulWidget {
  const CodeNavigator({
    super.key,
    required this.source,
    this.title = 'código',
    this.locale = 'pt-BR',
    this.parser,
    this.earcons,
    this.pack,
    this.fallbackParser,
  });

  final String source;
  final String title;
  final String locale;

  /// Para testes: injeta parser, earcons, pacote de regras e CST pré-gerada.
  final SyntaxParser? parser;
  final EarconPlayer? earcons;
  final RulePack? pack;
  final JsonCstParser? fallbackParser;

  /// Exemplo embutido, usado quando nenhum parser real está disponível.
  static const String sampleAsset = 'assets/code_reader/samples/exemplo.cst.json';

  @override
  State<CodeNavigator> createState() => _CodeNavigatorState();
}

class _CodeNavigatorState extends State<CodeNavigator> {
  CodeReaderController? _controller;
  Object? _error;
  final TreeFocusBridge _bridge = TreeFocusBridge();

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final pack = widget.pack ?? RulePack.parse(await rootBundle.loadString(RulePack.assetPath(widget.locale)));
      var fallback = widget.fallbackParser;
      if (fallback == null) {
        try {
          fallback = JsonCstParser.fromFixture(await rootBundle.loadString(CodeNavigator.sampleAsset));
        } catch (_) {}
      }
      final controller = CodeReaderController(
        source: widget.source,
        pack: pack,
        parser: widget.parser ?? createPlatformParser(),
        earcons: widget.earcons,
        fallbackParser: fallback,
        enrichers: <SemanticEnricher>[LocalScopeEnricher()],
        title: widget.title,
      );
      await controller.init();
      if (!mounted) {
        controller.dispose();
        return;
      }
      controller.addListener(_onChange);
      setState(() => _controller = controller);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_onChange);
    _controller?.dispose();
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Toolbar(controller: c),
        if (c.status != null)
          Container(
            color: theme.colorScheme.tertiaryContainer,
            padding: const EdgeInsets.all(8),
            child: Text(c.status!, style: TextStyle(color: theme.colorScheme.onTertiaryContainer)),
          ),
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final tree = _Pane(title: 'Estrutura', child: buildCodeTree(c, _bridge));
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
          }),
        ),
        _Announcements(controller: c),
      ],
    );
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
            child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          ),
          Expanded(child: child),
        ],
      );
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.controller});
  final CodeReaderController controller;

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
          SegmentedButton<SpeechMode>(
            segments: const <ButtonSegment<SpeechMode>>[
              ButtonSegment<SpeechMode>(value: SpeechMode.structural, label: Text('Estrutural')),
              ButtonSegment<SpeechMode>(value: SpeechMode.literal, label: Text('Literal')),
            ],
            selected: <SpeechMode>{c.mode},
            onSelectionChanged: (s) => c.setMode(s.first),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
            Switch(
              value: c.earcons.enabled,
              onChanged: (v) {
                c.earcons.enabled = v;
                c.announce(v ? 'Sons de navegação ligados' : 'Sons de navegação desligados');
              },
            ),
            const Text('Sons de navegação'),
          ]),
          DropdownButton<VerticalMode>(
            value: c.verticalMode,
            onChanged: (m) {
              if (m != null) c.verticalMode = m;
            },
            items: const <DropdownMenuItem<VerticalMode>>[
              DropdownMenuItem<VerticalMode>(value: VerticalMode.visible, child: Text('Setas verticais: todos os itens (padrão)')),
              DropdownMenuItem<VerticalMode>(value: VerticalMode.siblings, child: Text('Setas verticais: só irmãos')),
            ],
          ),
          Text('Parser: ${c.parserName}${c.readOnly ? ' (somente leitura)' : ''}'),
          const _ShortcutsHelp(),
        ],
      ),
    );
  }
}

class _ShortcutsHelp extends StatelessWidget {
  const _ShortcutsHelp();

  static const List<(String, String)> _keys = <(String, String)>[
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
    ('F6', 'Alternar entre estrutura e editor'),
  ];

  @override
  Widget build(BuildContext context) => TextButton.icon(
        icon: const Icon(Icons.keyboard),
        label: const Text('Atalhos'),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Atalhos do leitor de código'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (final (k, d) in _keys) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('$k: $d')),
                  const SizedBox(height: 8),
                  const Text('VoiceOver no macOS: desligue a Navegação Rápida para as setas chegarem à árvore.'),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fechar')),
            ],
          ),
        ),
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
