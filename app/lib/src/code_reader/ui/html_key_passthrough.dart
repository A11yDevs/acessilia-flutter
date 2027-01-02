import 'html_key_passthrough_stub.dart' if (dart.library.js_interop) 'html_key_passthrough_web.dart' as impl;

/// Atributo que marca as partes em HTML do leitor (barra de opções e árvore).
const String htmlKeysAttribute = 'data-acr-html-keys';

/// Na web, faz o Flutter deixar o teclado para o navegador enquanto o foco
/// está num elemento marcado com [htmlKeysAttribute]. Sem isso, o Flutter
/// captura Tab, setas e Espaço antes do HTML e cancela a ação padrão: o Tab
/// não passa de um controle a outro e os botões de opção não mudam.
/// Fora da web não faz nada. Pode ser chamado várias vezes.
void installHtmlKeyPassthrough() => impl.installHtmlKeyPassthrough(htmlKeysAttribute);

/// O foco do navegador está numa parte em HTML do leitor? Nesse caso as teclas
/// são tratadas lá. Fora da web é sempre falso.
bool htmlPartHasFocus() => impl.htmlPartHasFocus(htmlKeysAttribute);
