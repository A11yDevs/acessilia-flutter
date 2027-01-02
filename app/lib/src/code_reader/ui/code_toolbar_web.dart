import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../controller/code_reader_controller.dart';
import '../model/semantic_node.dart';
import '../navigation/tree_navigator.dart';
import '../semantic/code_language.dart';
import '../settings/code_reader_settings.dart';
import 'html_key_passthrough.dart';
import 'html_route_guard_web.dart';
import 'html_theme_web.dart';
import 'shortcuts_dialog_web.dart';
import 'tree_focus_bridge.dart';

Widget? buildPlatformToolbar({
  required CodeReaderController controller,
  required List<CodeLanguage> languages,
  required CodeLanguage? language,
  required ValueChanged<String> onLanguage,
  required TreeFocusBridge bridge,
}) =>
    DomToolbar(
      controller: controller,
      languages: languages,
      language: language,
      onLanguage: onLanguage,
      bridge: bridge,
    );

/// Barra de opções em HTML: cada controle tem nome e estado que o leitor de
/// tela lê ("Linguagem, Python, caixa de combinação"; "Modo de leitura, grupo
/// de opções, Estrutural, selecionado"), e o Tab segue a ordem do DOM.
class DomToolbar extends StatefulWidget {
  const DomToolbar({
    super.key,
    required this.controller,
    required this.languages,
    required this.language,
    required this.onLanguage,
    required this.bridge,
  });

  final CodeReaderController controller;
  final List<CodeLanguage> languages;
  final CodeLanguage? language;
  final ValueChanged<String> onLanguage;
  final TreeFocusBridge bridge;

  @override
  State<DomToolbar> createState() => _DomToolbarState();
}

class _DomToolbarState extends State<DomToolbar> {
  static const String _css = '''
.acr-bar{display:flex;flex-wrap:wrap;align-items:center;gap:10px 22px;padding:8px 12px;box-sizing:border-box;line-height:1.4;color:var(--acr-fg)}
.acr-bar label{display:inline-flex;flex-wrap:wrap;align-items:center;gap:6px;max-width:100%}
.acr-bar .acr-group{display:inline-flex;align-items:center;gap:14px;border:1px solid var(--acr-border);border-radius:8px;padding:4px 10px}
.acr-bar select,.acr-bar button{font:inherit;padding:5px 8px;border:1px solid var(--acr-border);border-radius:6px;background:var(--acr-bg);color:inherit;max-width:100%}
.acr-bar button{cursor:pointer}
.acr-bar input[type=radio],.acr-bar input[type=checkbox]{width:18px;height:18px;margin:0}
.acr-bar input[type=range]{width:120px}
.acr-bar :focus-visible{outline:3px solid var(--acr-focus);outline-offset:2px}
''';

  web.HTMLSelectElement? _lang;
  web.HTMLInputElement? _structural;
  web.HTMLInputElement? _literal;
  web.HTMLInputElement? _sounds;
  web.HTMLInputElement? _volume;
  web.HTMLSelectElement? _vertical;
  web.HTMLSelectElement? _font;
  web.HTMLSpanElement? _parser;
  web.HTMLDivElement? _host;
  final HtmlRouteGuard _guard = HtmlRouteGuard();
  web.ResizeObserver? _observer;
  double _height = 60;

  CodeReaderController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_sync);
    installHtmlKeyPassthrough();
    // F8 (no Flutter ou na árvore) coloca o foco aqui, no primeiro controle.
    widget.bridge.focusToolbar = _focusFirst;
    if (widget.bridge.refocusToolbar) {
      widget.bridge.refocusToolbar = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusFirst());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tema, tamanho de texto ou fonte mudaram nas preferências do app.
    _applyTheme();
    _guard.active = ModalRoute.isCurrentOf(context) ?? true;
  }

  void _applyTheme() {
    final host = _host;
    if (host != null) applyHtmlTheme(host, context, fontSize: CodeReaderSettings.defaultFontSize);
  }

  @override
  void dispose() {
    _observer?.disconnect();
    _guard.detach();
    c.removeListener(_sync);
    super.dispose();
  }

  void _focusFirst() => (_lang ?? _structural)?.focus();

  web.HTMLElement _el(String tag, {String? cls}) {
    final e = web.document.createElement(tag) as web.HTMLElement;
    if (cls != null) e.className = cls;
    return e;
  }

  web.HTMLSpanElement _text(String text) {
    final s = web.document.createElement('span') as web.HTMLSpanElement;
    s.textContent = text;
    return s;
  }

  web.HTMLSelectElement _select(List<(String value, String text)> options) {
    final sel = web.document.createElement('select') as web.HTMLSelectElement;
    for (final (value, text) in options) {
      final o = web.document.createElement('option') as web.HTMLOptionElement;
      o.value = value;
      o.textContent = text;
      sel.append(o);
    }
    return sel;
  }

  web.HTMLInputElement _input(String type) {
    final i = web.document.createElement('input') as web.HTMLInputElement;
    i.type = type;
    return i;
  }

  void _onCreated(Object element) {
    final host = element as web.HTMLDivElement..setAttribute(htmlKeysAttribute, 'true');
    final style = web.document.createElement('style') as web.HTMLStyleElement;
    style.textContent = _css;

    final bar = _el('div', cls: 'acr-bar')
      ..setAttribute('role', 'group')
      ..setAttribute('aria-label', 'Opções do leitor de código');

    // Linguagem
    if (widget.languages.length > 1 && widget.language != null) {
      final sel = _select(<(String, String)>[for (final l in widget.languages) (l.id, l.name)]);
      sel.value = widget.language!.id;
      sel.addEventListener('change', ((web.Event _) => widget.onLanguage(sel.value)).toJS);
      final label = _el('label')
        ..append(_text('Linguagem'))
        ..append(sel);
      bar.append(label);
      _lang = sel;
    }

    // Modo de leitura (grupo de opções)
    final modeName = 'acr-mode-${identityHashCode(this)}';
    web.HTMLInputElement radio(String value, String text, web.HTMLElement into) {
      final input = _input('radio')
        ..name = modeName
        ..value = value;
      final label = _el('label')
        ..append(input)
        ..append(_text(text));
      into.append(label);
      return input;
    }

    final group = _el('div', cls: 'acr-group')
      ..setAttribute('role', 'radiogroup')
      ..setAttribute('aria-label', 'Modo de leitura');
    _structural = radio('structural', 'Estrutural', group);
    _literal = radio('literal', 'Literal', group);
    void onMode(web.Event _) {
      if (_structural!.checked) c.setMode(SpeechMode.structural);
      if (_literal!.checked) c.setMode(SpeechMode.literal);
    }

    _structural!.addEventListener('change', onMode.toJS);
    _literal!.addEventListener('change', onMode.toJS);
    bar.append(group);

    // Sons de navegação
    final sounds = _input('checkbox')..setAttribute('role', 'switch');
    sounds.addEventListener(
        'change',
        ((web.Event _) {
          c.setSoundsEnabled(sounds.checked);
        }).toJS);
    bar.append(_el('label')
      ..append(sounds)
      ..append(_text('Sons de navegação')));
    _sounds = sounds;

    // Volume (0 a 100, de 10 em 10). O leitor de tela fala o valor de
    // aria-valuetext; ao soltar, toca uma amostra no novo volume.
    final volume = _input('range')
      ..min = '0'
      ..max = '100'
      ..step = '10';
    volume.addEventListener(
        'change',
        ((web.Event _) {
          c.setVolume((int.tryParse(volume.value) ?? 100) / 100);
        }).toJS);
    volume.addEventListener(
        'input',
        ((web.Event _) {
          volume.setAttribute('aria-valuetext', '${volume.value}%');
        }).toJS);
    bar.append(_el('label')
      ..append(_text('Volume dos sons'))
      ..append(volume));
    _volume = volume;

    // Setas verticais
    final vertical = _select(const <(String, String)>[
      ('visible', 'Todos os itens (padrão)'),
      ('siblings', 'Só irmãos'),
    ]);
    vertical.addEventListener(
        'change',
        ((web.Event _) {
          c.verticalMode = VerticalMode.values.byName(vertical.value);
        }).toJS);
    bar.append(_el('label')
      ..append(_text('Setas verticais'))
      ..append(vertical));
    _vertical = vertical;

    // Tamanho da fonte do editor e da árvore
    final font = _select(<(String, String)>[
      for (final size in CodeReaderSettings.fontSizes)
        ('${size.round()}', '${size.round()}${size == CodeReaderSettings.defaultFontSize ? ' (padrão)' : ''}'),
    ]);
    font.addEventListener(
        'change',
        ((web.Event _) {
          c.setFontSize(double.tryParse(font.value) ?? CodeReaderSettings.defaultFontSize);
        }).toJS);
    bar.append(_el('label')
      ..append(_text('Tamanho da fonte'))
      ..append(font));
    _font = font;

    // Parser e atalhos
    final parser = web.document.createElement('span') as web.HTMLSpanElement;
    bar.append(parser);
    _parser = parser;
    final shortcuts = web.document.createElement('button') as web.HTMLButtonElement
      ..type = 'button'
      ..setAttribute('aria-haspopup', 'dialog')
      ..textContent = 'Atalhos de teclado';
    shortcuts.addEventListener('click', ((web.Event _) => showHtmlShortcutsDialog(host)).toJS);
    bar.append(shortcuts);

    // Tab, setas e Espaço ficam com o navegador (ver installHtmlKeyPassthrough).
    bar.addEventListener('keydown', _onKeyDown.toJS);

    host
      ..append(style)
      ..append(bar);
    _host = host;
    _guard.attach(host);
    _applyTheme();
    _sync();

    // Mede a barra sempre que ela muda de tamanho (largura da janela, zoom).
    final observer = web.ResizeObserver(((JSArray<web.ResizeObserverEntry> entries, web.ResizeObserver _) {
      final h = bar.offsetHeight.toDouble();
      if (mounted && h > 0 && (h - _height).abs() > 1) setState(() => _height = h);
    }).toJS);
    observer.observe(bar);
    _observer = observer;
  }

  void _onKeyDown(web.KeyboardEvent e) {
    if (e.key == 'F6') {
      e.preventDefault();
      e.stopPropagation();
      widget.bridge.focusTree?.call();
      return;
    }
    if (e.key == 'F8') {
      e.preventDefault();
      _focusFirst();
      return;
    }
    e.stopPropagation();
  }

  /// Reflete no HTML o que mudou no controlador (por exemplo, a tecla L).
  void _sync() {
    if (!mounted) return;
    _structural?.checked = c.mode == SpeechMode.structural;
    _literal?.checked = c.mode == SpeechMode.literal;
    _sounds?.checked = c.soundsEnabled;
    final vol = '${(c.volume * 100).round()}';
    if (_volume != null && _volume!.value != vol) _volume!.value = vol;
    _volume?.setAttribute('aria-valuetext', '$vol%');
    _volume?.disabled = !c.soundsEnabled;
    _vertical?.value = c.verticalMode.name;
    _font?.value = '${c.fontSize.round()}';
    final text = 'Parser: ${c.parserName}${c.readOnly ? ' (somente leitura)' : ''}';
    if (_parser != null && _parser!.textContent != text) _parser!.textContent = text;
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        // A altura acompanha a barra real (ela quebra linha conforme a largura).
        height: _height,
        child: HtmlElementView.fromTagName(tagName: 'div', onElementCreated: _onCreated),
      );
}
