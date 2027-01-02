import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Passa ao HTML do leitor (barra de opções e árvore) o que o app aplica ao
/// resto da tela: cores do tema (claro, escuro, alto contraste), tamanho de
/// texto das preferências e fonte para dislexia. O CSS usa as variáveis
/// `--acr-*`, então nenhuma cor fica fixa nele.
void applyHtmlTheme(web.HTMLElement host, BuildContext context, {required double fontSize}) {
  final theme = Theme.of(context);
  final s = theme.colorScheme;
  void color(String name, Color c) => host.style.setProperty('--acr-$name', _css(c));
  color('fg', s.onSurface);
  color('bg', s.surface);
  color('border', s.outline);
  color('focus', s.primary);
  color('selected-bg', s.primaryContainer);
  color('selected-fg', s.onPrimaryContainer);
  color('error', s.error);
  // Controles nativos (select, checkbox) acompanham claro/escuro.
  host.style.setProperty('color-scheme', theme.brightness == Brightness.dark ? 'dark' : 'light');
  host.style.setProperty('accent-color', _css(s.primary));

  final dyslexia = usesDyslexiaFont(theme);
  if (dyslexia) _installDyslexiaFont();
  host.style.fontFamily = dyslexia ? 'OpenDyslexic, system-ui, sans-serif' : 'system-ui, sans-serif';
  host.style.fontSize = '${MediaQuery.textScalerOf(context).scale(fontSize)}px';
}

bool usesDyslexiaFont(ThemeData theme) => theme.textTheme.bodyMedium?.fontFamily == 'OpenDyslexic';

String _css(Color c) {
  final v = c.toARGB32();
  return 'rgb(${(v >> 16) & 0xff} ${(v >> 8) & 0xff} ${v & 0xff} / ${((v >> 24) & 0xff) / 255})';
}

bool _fontInstalled = false;

/// O Flutter desenha com a fonte empacotada, mas não a oferece ao CSS. O
/// `@font-face` fica no documento: dentro de shadow root ele não vale.
void _installDyslexiaFont() {
  if (_fontInstalled) return;
  _fontInstalled = true;
  final style = web.document.createElement('style') as web.HTMLStyleElement;
  style.textContent = '''
@font-face{font-family:OpenDyslexic;font-weight:400;src:url(assets/assets/fonts/OpenDyslexic-Regular.otf)}
@font-face{font-family:OpenDyslexic;font-weight:700;src:url(assets/assets/fonts/OpenDyslexic-Bold.otf)}
''';
  web.document.head?.append(style);
}
