import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Esconde uma parte em HTML do leitor enquanto outra tela ou diálogo do app
/// está por cima.
///
/// O Flutter tira da árvore de acessibilidade só o que é dele. O HTML de uma
/// tela coberta continuava exposto, e o leitor de tela lia as opções e a
/// estrutura do código no meio do diálogo ou da tela nova. `inert` tira o
/// trecho da leitura, do Tab e do mouse.
class HtmlRouteGuard {
  web.HTMLElement? _host;
  JSFunction? _onFocusOut;
  bool _active = true;

  void attach(web.HTMLElement host) {
    _host = host;
    final listener = ((web.Event _) => _update()).toJS;
    _onFocusOut = listener;
    host.addEventListener('focusout', listener);
    _update();
  }

  /// A tela do leitor é a de cima?
  set active(bool value) {
    _active = value;
    _update();
  }

  void _update() {
    final host = _host;
    if (host == null) return;
    if (_active) {
      host.removeAttribute('inert');
      return;
    }
    // Com o foco ainda aqui dentro, `inert` o jogaria para o corpo da página e
    // o Flutter entenderia que perdeu o foco. Espera ele sair para o diálogo;
    // no `focusout` o elemento ativo já não é mais o daqui.
    if (!host.contains(web.document.activeElement)) host.setAttribute('inert', '');
  }

  void detach() {
    final host = _host;
    if (host == null) return;
    host.removeEventListener('focusout', _onFocusOut);
    host.setAttribute('inert', '');
    _host = null;
  }
}
