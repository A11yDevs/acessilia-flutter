import 'dart:async';

import 'package:flutter/foundation.dart';

import '../audio/earcon_player.dart';
import '../audio/earcon_spec.dart';
import '../enrich/semantic_enricher.dart';
import '../model/cst_node.dart';
import '../model/semantic_node.dart';
import '../model/source_range.dart';
import '../navigation/tree_navigator.dart';
import '../parser/json_cst_parser.dart';
import '../parser/syntax_parser.dart';
import '../semantic/code_language.dart';
import '../semantic/navigation_policy.dart';
import '../semantic/semantic_serializer.dart';
import '../settings/code_reader_settings.dart';
import '../speech/literal_verbalizer.dart';
import '../speech/rule_pack.dart';

/// Comandos de teclado da árvore (independentes da tecla física).
enum TreeCommand {
  next,
  previous,
  nextSibling,
  previousSibling,
  whereAmI,
  right,
  left,
  first,
  last,
  activate,
  detail,
  toggleNodeMode,
  expandSiblings,
  typeInfo,
  declaration,
  references,
  toggleStale,
}

/// Orquestra parser, serializador, navegação, fala e earcons.
///
/// Os dois renderizadores (DOM ARIA na web e `Semantics` no nativo) e o editor
/// só conversam com este controlador.
class CodeReaderController extends ChangeNotifier {
  CodeReaderController({
    required this._source,
    required this.pack,
    this._parser,
    EarconPlayer? earcons,
    this.fallbackParser,
    this.enrichers = const <SemanticEnricher>[],
    this.title = 'código',
    this.language,
    this._verticalMode = VerticalMode.visible,
    CodeReaderSettings? settings,
    this.onSettingsChanged,
    this.reparseDelay = const Duration(milliseconds: 250),
    this.caretSyncDelay = const Duration(milliseconds: 150),
  })  : earcons = earcons ?? EarconPlayer(),
        serializer = SemanticSerializer(
          pack: pack,
          policy: language?.policy ?? NavigationPolicy.javascript,
          language: language?.id,
        ),
        literal = LiteralVerbalizer(pack) {
    // Preferências guardadas valem desde o primeiro anúncio.
    if (settings != null) {
      _mode = settings.mode;
      _verticalMode = settings.verticalMode;
      _fontSize = settings.fontSize;
      this.earcons
        ..enabled = settings.soundsEnabled
        ..masterGain = settings.volume;
    }
  }

  /// Chamado a cada mudança de preferência (para gravar).
  final void Function(CodeReaderSettings settings)? onSettingsChanged;

  final RulePack pack;
  final SemanticSerializer serializer;
  final LiteralVerbalizer literal;
  final EarconPlayer earcons;
  final List<SemanticEnricher> enrichers;
  final String title;

  /// Linguagem lida (política de navegação e nome falado). Sem ela, JavaScript.
  final CodeLanguage? language;
  final Duration reparseDelay;
  final Duration caretSyncDelay;

  /// Usado quando o parser da plataforma não carrega (somente leitura).
  final JsonCstParser? fallbackParser;

  SyntaxParser? _parser;
  String _source;

  /// Texto da última análise: é dele a árvore que o parser reaproveita.
  /// `null` = a próxima análise é completa.
  String? _parsedSource;
  CstNode? _cst;
  SemanticDocument? _document;
  SemanticDocument? _lastValid;
  TreeNavigator? _navigator;
  SpeechMode _mode = SpeechMode.structural;
  double _fontSize = CodeReaderSettings.defaultFontSize;
  VerticalMode _verticalMode;
  bool _showingStale = false;
  bool _readOnly = false;
  String? _status;
  final Set<String> _literalOverride = <String>{};
  Timer? _reparseTimer;
  Timer? _caretTimer;
  String _announcement = '';
  int _announcementSerial = 0;
  int _lastIndentWidth = 0;
  bool _disposed = false;
  SemanticDocument? _structuralCache;

  /// Pedido do controlador para o editor selecionar um trecho (tecla Enter).
  final ValueNotifier<SourceRange?> editorSelectionRequest = ValueNotifier<SourceRange?>(null);

  String get source => _source;
  SemanticDocument? get document => _showingStale ? _lastValid : _document;
  TreeNavigator? get navigator => _navigator;
  SpeechMode get mode => _mode;
  bool get readOnly => _readOnly;
  bool get showingStale => _showingStale;
  String? get status => _status;
  String get parserName => _parser?.name ?? fallbackParser?.name ?? 'nenhum';
  String get announcement => _announcement;
  int get announcementSerial => _announcementSerial;
  VerticalMode get verticalMode => _verticalMode;

  /// Tamanho da fonte do editor e da árvore.
  double get fontSize => _fontSize;

  /// Preferências atuais, no formato guardado entre sessões.
  CodeReaderSettings get settings => CodeReaderSettings(
        languageId: language?.id,
        mode: _mode,
        soundsEnabled: earcons.enabled,
        volume: earcons.masterGain,
        verticalMode: _verticalMode,
        fontSize: _fontSize,
      );
  CstNode? get cst => _cst;

  SemanticNode? get focusedNode => _navigator?.focused;

  /// Trecho destacado no editor: o nó focado (exceto na versão antiga).
  SourceRange? get highlight => _showingStale ? null : _navigator?.focused.range;

  // ---------------------------------------------------------------------------
  // Ciclo de vida
  // ---------------------------------------------------------------------------

  Future<void> init() async {
    final p = _parser;
    if (p != null) {
      try {
        await p.ensureReady();
      } on ParserUnavailableException catch (e) {
        _parser = null;
        _status = e.message;
      } catch (e) {
        _parser = null;
        _status = 'Falha ao carregar o Tree-sitter: $e';
      }
    }
    if (_parser == null) {
      if (fallbackParser != null && fallbackParser!.sources.contains(_source)) {
        _readOnly = true;
        _status = '${_status ?? 'Parser indisponível.'} Modo somente leitura com a CST pré-gerada.';
      } else {
        _status ??= 'Parser indisponível.';
      }
    }
    await _reparse();
  }

  SyntaxParser? get _activeParser => _parser ?? (_readOnly ? fallbackParser : null);

  Future<void> _reparse() async {
    final p = _activeParser;
    if (p == null) {
      _notify();
      return;
    }
    // A edição vai do texto da última análise ao atual. Uma tecla por vez não
    // serve: na digitação rápida várias entram antes da análise, e a árvore
    // anterior ficaria com as posições erradas.
    final before = _parsedSource;
    final edit = p.isIncremental && before != null ? TextEdit.diff(before, _source) : null;
    _parsedSource = null; // se a análise falhar, a próxima é completa
    try {
      _cst = p.parse(_source, edit: edit);
      _parsedSource = _source;
    } on ParserUnavailableException catch (e) {
      _status = e.message;
      _notify();
      return;
    }
    _rebuildDocument();
    final cst = _cst;
    final doc = _document;
    if (cst != null && doc != null && enrichers.isNotEmpty) {
      await applyEnrichers(doc, _source, cst, enrichers);
    }
    _notify();
  }

  void _rebuildDocument() {
    final cst = _cst;
    if (cst == null) return;
    final doc = serializer.serialize(_source, cst, mode: _mode);
    _document = doc;
    _structuralCache = null;
    if (!doc.hasErrors) {
      _lastValid = doc;
      _showingStale = false;
    }
    final nav = _navigator;
    if (nav == null) {
      _navigator = TreeNavigator(doc, verticalMode: _verticalMode);
    } else {
      nav.replaceDocument(doc);
    }
  }

  // ---------------------------------------------------------------------------
  // Editor → controlador
  // ---------------------------------------------------------------------------

  /// O texto mudou no editor. O reparse acontece após [reparseDelay].
  void updateSource(String text) {
    if (_readOnly || text == _source) return;
    _source = text;
    _reparseTimer?.cancel();
    _reparseTimer = Timer(reparseDelay, _reparse);
  }

  /// O cursor do editor mudou. A árvore segue após [caretSyncDelay], sem
  /// roubar o foco do editor.
  void onCaretMoved(int offset) {
    _caretTimer?.cancel();
    _caretTimer = Timer(caretSyncDelay, () {
      final nav = _navigator;
      if (nav == null || _showingStale) return;
      final before = nav.focusedId;
      nav.revealOffset(offset);
      if (nav.focusedId != before) _notify();
    });
  }

  // ---------------------------------------------------------------------------
  // Teclado da árvore
  // ---------------------------------------------------------------------------

  void focusNode(String id) {
    final nav = _navigator;
    if (nav == null) return;
    nav.reveal(id);
    _notify();
  }

  void handle(TreeCommand command) {
    final nav = _navigator;
    if (nav == null) return;
    NavOutcome? outcome;
    switch (command) {
      case TreeCommand.next:
        outcome = nav.next();
      case TreeCommand.previous:
        outcome = nav.previous();
      case TreeCommand.nextSibling:
        outcome = nav.nextSibling();
      case TreeCommand.previousSibling:
        outcome = nav.previousSibling();
      case TreeCommand.whereAmI:
        _announce(nav.breadcrumb());
      case TreeCommand.right:
        outcome = nav.right();
      case TreeCommand.left:
        outcome = nav.left();
      case TreeCommand.first:
        outcome = nav.first();
      case TreeCommand.last:
        outcome = nav.last();
      case TreeCommand.expandSiblings:
        outcome = nav.expandSiblings();
      case TreeCommand.activate:
        if (!_showingStale) {
          // null primeiro: Enter duas vezes no mesmo nó também seleciona.
          editorSelectionRequest.value = null;
          editorSelectionRequest.value = nav.focused.range;
          _play(Earcon.select);
        }
      case TreeCommand.detail:
        _announce(nav.detail(literal: (n) => literal.verbalize(n.rawCode)));
      case TreeCommand.toggleNodeMode:
        final id = nav.focusedId;
        if (!_literalOverride.remove(id)) _literalOverride.add(id);
        _play(Earcon.modeSwitch);
      case TreeCommand.typeInfo:
        _announce(_typeInfo(nav.focused));
      case TreeCommand.declaration:
        _announce(_declarationInfo(nav.focused));
      case TreeCommand.references:
        _announce(_referencesInfo(nav.focused));
      case TreeCommand.toggleStale:
        if (_lastValid != null && _document?.hasErrors == true) {
          _showingStale = !_showingStale;
          nav.replaceDocument(_showingStale ? _lastValid! : _document!);
          _play(Earcon.modeSwitch);
        }
    }
    if (outcome != null) _playFor(outcome, nav.focused);
    _notify();
  }

  void _playFor(NavOutcome outcome, SemanticNode node) {
    var earcon = outcome.earcon;
    var indentDelta = 0;
    if (outcome.moved) {
      if (node.flags.hasProblem) {
        earcon = Earcon.error;
      } else if (node.semantics?.diagnostics.isNotEmpty == true) {
        earcon = Earcon.diagnostic;
      } else if (_isLiteral(node) && earcon == Earcon.depth) {
        final width = LiteralVerbalizer.indentWidth(_lineOf(node));
        indentDelta = ((width - _lastIndentWidth) / 2).round();
        if (indentDelta != 0) earcon = Earcon.indent;
      }
      _lastIndentWidth = LiteralVerbalizer.indentWidth(_lineOf(node));
    }
    if (earcon != null) _play(earcon, level: outcome.level, indentDelta: indentDelta);
  }

  void _play(Earcon e, {int level = 0, int indentDelta = 0}) {
    unawaited(earcons.play(e, level: level, indentDelta: indentDelta));
  }

  // ---------------------------------------------------------------------------
  // Fala
  // ---------------------------------------------------------------------------

  bool _isLiteral(SemanticNode n) => (_mode == SpeechMode.literal) != _literalOverride.contains(n.id);

  String _lineOf(SemanticNode n) {
    final lines = _source.split('\n');
    return n.range.start.line < lines.length ? lines[n.range.start.line] : '';
  }

  /// Rótulo do item da árvore: o `speechSummary` no modo efetivo do nó,
  /// mais os sufixos da camada semântica.
  String labelFor(SemanticNode n) {
    String base;
    if (_isLiteral(n) == (_mode == SpeechMode.literal)) {
      base = n.speechSummary;
    } else if (_isLiteral(n)) {
      final line = _lineOf(n);
      final col = n.range.start.column.clamp(0, line.length);
      final before = line.substring(0, col);
      final first = n.rawCode.split('\n').first;
      base = literal.summary(n.rawCode, firstLineWithIndent: before.trim().isEmpty ? before + first : first);
    } else {
      final cst = _cst;
      base = cst == null ? n.speechSummary : _structuralSummaryFor(n, cst);
    }
    final extras = <String>[];
    final diags = n.semantics?.diagnostics ?? const <Diagnostic>[];
    if (diags.isNotEmpty) {
      final key = diags.length == 1 ? 'diagnosticOne' : 'diagnosticMany';
      extras.add(pack.word(key).replaceFirst('#', '${diags.length}').replaceFirst('{message}', diags.first.message));
    }
    if (_showingStale) extras.add(pack.word('stale'));
    return extras.isEmpty ? base : '$base, ${extras.join(', ')}';
  }

  /// Resumo estrutural de um nó quando o documento está no modo literal (tecla L).
  String _structuralSummaryFor(SemanticNode n, CstNode cst) {
    final doc = _structuralCache ??= serializer.serialize(_source, cst);
    return doc.byId(n.id)?.speechSummary ?? n.speechSummary;
  }

  String _typeInfo(SemanticNode n) {
    final t = n.semantics?.typeSignature;
    return t == null ? 'Tipo desconhecido; conecte o servidor de linguagem.' : pack.word('typeIs').replaceFirst('{type}', t);
  }

  String _declarationInfo(SemanticNode n) {
    final d = n.semantics?.declaration;
    return d == null ? 'Declaração não encontrada.' : pack.word('declaredAt').replaceFirst('#', '${d.start.line + 1}');
  }

  String _referencesInfo(SemanticNode n) {
    final c = n.semantics?.referenceCount;
    return c == null ? 'Sem dados de referências.' : pack.word('references').replaceFirst('#', '$c');
  }

  void _announce(String text) {
    _announcement = text;
    _announcementSerial++;
  }

  /// Anuncia um texto na região aria-live (usado pela interface).
  void announce(String text) {
    _announce(text);
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Preferências
  // ---------------------------------------------------------------------------

  void setMode(SpeechMode mode) {
    if (mode == _mode) return;
    _mode = mode;
    _literalOverride.clear();
    _rebuildDocument();
    _play(Earcon.modeSwitch);
    _settingsChanged();
    _notify();
  }

  /// Sons de navegação ligados ou desligados.
  bool get soundsEnabled => earcons.enabled;

  void setSoundsEnabled(bool on) {
    if (on == earcons.enabled) return;
    earcons.enabled = on;
    _announce(on ? 'Sons de navegação ligados' : 'Sons de navegação desligados');
    _settingsChanged();
    _notify();
  }

  /// Volume dos sons, de 0 a 1.
  double get volume => earcons.masterGain;

  /// Muda o volume e toca uma amostra, para a pessoa ouvir o novo nível.
  void setVolume(double value) {
    final v = value.clamp(0.0, 1.0);
    if (v == earcons.masterGain) return;
    earcons.masterGain = v;
    _play(Earcon.select);
    _settingsChanged();
    _notify();
  }

  set verticalMode(VerticalMode m) {
    if (m == _verticalMode) return;
    _verticalMode = m;
    _navigator?.verticalMode = m;
    _settingsChanged();
    _notify();
  }

  /// Muda o tamanho da fonte (limitado a 12–32).
  void setFontSize(double size) {
    final v = size.clamp(CodeReaderSettings.minFontSize, CodeReaderSettings.maxFontSize);
    if (v == _fontSize) return;
    _fontSize = v;
    _settingsChanged();
    _notify();
  }

  void _settingsChanged() => onSettingsChanged?.call(settings);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _reparseTimer?.cancel();
    _caretTimer?.cancel();
    editorSelectionRequest.dispose();
    _parser?.dispose();
    earcons.dispose();
    super.dispose();
  }
}
