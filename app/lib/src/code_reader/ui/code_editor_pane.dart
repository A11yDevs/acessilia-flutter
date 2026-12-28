import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/code_reader_controller.dart';
import '../model/source_range.dart';
import '../settings/code_reader_settings.dart';
import 'tree_focus_bridge.dart';

/// Controlador de texto que pinta o fundo do trecho do nó focado na árvore.
class HighlightingTextController extends TextEditingController {
  HighlightingTextController({super.text});

  SourceRange? highlight;
  Color highlightColor = const Color(0x553D7BFD);

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final h = highlight;
    final t = text;
    if (h == null ||
        h.startOffset >= h.endOffset ||
        h.endOffset > t.length ||
        (withComposing && value.composing.isValid)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    return TextSpan(style: style, children: <TextSpan>[
      TextSpan(text: t.substring(0, h.startOffset)),
      TextSpan(text: t.substring(h.startOffset, h.endOffset), style: TextStyle(backgroundColor: highlightColor)),
      TextSpan(text: t.substring(h.endOffset)),
    ]);
  }
}

/// Editor de código com destaque sincronizado com a árvore.
///
/// - Árvore → editor: destaca `range` do nó focado e rola até ele. O cursor só
///   se move com Enter na árvore (pedido explícito).
/// - Editor → árvore: cada movimento do cursor (com debounce no controlador)
///   torna atual o nó mais profundo que contém o offset.
class CodeEditorPane extends StatefulWidget {
  const CodeEditorPane({super.key, required this.controller, required this.bridge});

  final CodeReaderController controller;
  final TreeFocusBridge bridge;

  @override
  State<CodeEditorPane> createState() => _CodeEditorPaneState();
}

class _CodeEditorPaneState extends State<CodeEditorPane> {
  static const double _lineHeightFactor = 1.5;

  /// Tamanho escolhido nas opções do leitor.
  double get _fontSize => c.fontSize;

  /// Tamanho na tela: o app amplia todo texto conforme as preferências.
  double get _scaledFontSize => MediaQuery.textScalerOf(context).scale(_fontSize);
  double get _lineHeight => _scaledFontSize * _lineHeightFactor;

  late final HighlightingTextController _text = HighlightingTextController(text: c.source);
  final FocusNode _focus = FocusNode(debugLabel: 'code-editor');
  final ScrollController _scroll = ScrollController();
  TextSelection? _lastSelection;
  SourceRange? _lastHighlight;

  CodeReaderController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _text.addListener(_onTextChanged);
    c.addListener(_onControllerChanged);
    c.editorSelectionRequest.addListener(_onSelectionRequest);
    widget.bridge.focusEditor = _focus.requestFocus;
  }

  @override
  void dispose() {
    c.removeListener(_onControllerChanged);
    c.editorSelectionRequest.removeListener(_onSelectionRequest);
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (_text.text != c.source) c.updateSource(_text.text);
    final sel = _text.selection;
    // Só movimentos reais do cursor sincronizam a árvore; repinturas do
    // destaque também notificam este listener e não podem puxar o foco.
    if (sel.isValid && sel != _lastSelection) {
      _lastSelection = sel;
      if (_focus.hasFocus) c.onCaretMoved(sel.extentOffset);
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final h = c.highlight;
    setState(() => _text.highlight = h);
    if (h != null && h != _lastHighlight) {
      _lastHighlight = h;
      _scrollToLine(h.start.line);
    }
  }

  void _onSelectionRequest() {
    final r = c.editorSelectionRequest.value;
    if (r == null || r.endOffset > _text.text.length) return;
    _lastSelection = TextSelection(baseOffset: r.startOffset, extentOffset: r.endOffset);
    _text.selection = _lastSelection!;
    _scrollToLine(r.start.line);
  }

  void _scrollToLine(int line) {
    if (!_scroll.hasClients) return;
    final viewport = _scroll.position.viewportDimension;
    final top = line * _lineHeight;
    final current = _scroll.offset;
    if (top < current || top > current + viewport - _lineHeight * 2) {
      final target = (top - viewport / 3).clamp(0.0, _scroll.position.maxScrollExtent);
      _scroll.animateTo(target, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    _text.highlightColor = theme.colorScheme.primary.withValues(alpha: 0.28);
    final style = TextStyle(
      // A fonte para dislexia, quando ligada nas preferências, vale aqui também.
      fontFamily: theme.textTheme.bodyMedium?.fontFamily == 'OpenDyslexic' ? 'OpenDyslexic' : 'monospace',
      fontFamilyFallback: const <String>['Consolas', 'Menlo', 'DejaVu Sans Mono'],
      fontSize: _fontSize,
      height: _lineHeightFactor,
      color: theme.colorScheme.onSurface,
    );
    final strut = StrutStyle(fontSize: _fontSize, height: _lineHeightFactor, forceStrutHeight: true);
    final lineCount = '\n'.allMatches(_text.text).length + 1;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.f6): () => widget.bridge.focusTree?.call(),
      },
      child: Container(
        color: theme.colorScheme.surfaceContainerLowest,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // Números de linha: o leitor de tela já anuncia a linha do editor.
              ExcludeSemantics(
                child: Container(
                  width: 48 * _scaledFontSize / CodeReaderSettings.defaultFontSize,
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      for (var i = 1; i <= lineCount; i++)
                        Text('$i',
                            strutStyle: strut,
                            style: style.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Semantics(
                  label: 'Editor de código: ${c.title}. F6 volta para a estrutura.',
                  child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  readOnly: c.readOnly,
                  maxLines: null,
                  style: style,
                  strutStyle: strut,
                  keyboardType: TextInputType.multiline,
                  autocorrect: false,
                  enableSuggestions: false,
                  smartDashesType: SmartDashesType.disabled,
                  smartQuotesType: SmartQuotesType.disabled,
                  decoration: const InputDecoration.collapsed(hintText: null),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
