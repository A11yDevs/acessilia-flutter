import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

bool _installed = false;

/// O elemento focado de fato, entrando em shadow roots.
web.Element? _deepActiveElement() {
  web.Element? el = web.document.activeElement;
  while (el != null && el.shadowRoot?.activeElement != null) {
    el = el.shadowRoot!.activeElement;
  }
  return el;
}

bool htmlPartHasFocus(String attribute) =>
    _deepActiveElement()?.closest('[$attribute]') != null;

/// O Flutter web ouve as teclas na fase de captura da janela, antes de
/// qualquer elemento, e chama preventDefault quando um atalho seu trata a
/// tecla (Tab move o foco do Flutter, setas e Espaço também têm atalhos). Aqui
/// o tratador de mensagens de teclado do Flutter é envolvido: com o foco do
/// navegador num trecho HTML marcado, a tecla volta "não tratada" e o
/// navegador faz o que faria numa página comum.
void installHtmlKeyPassthrough(String attribute) {
  if (_installed) return;
  final manager = ServicesBinding.instance.keyEventManager;
  final previous = manager.keyMessageHandler;
  if (previous == null) return;
  _installed = true;
  manager.keyMessageHandler = (KeyMessage message) {
    if (htmlPartHasFocus(attribute)) return false;
    return previous(message);
  };
}
