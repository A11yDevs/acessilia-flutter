// Validação compartilhada de campos (etapa 12: antes a mesma regra
// vivia duplicada como `_looksLikeEmail` em acessilia_local_widgets
// e em rfw_screen_page, com implementação idêntica).

/// True quando [text] parece um e-mail: algo antes do `@`, ponto
/// depois dele com algo entre o `@` e o ponto e depois do ponto, e
/// nenhum espaço. É só uma checagem de formato para a mensagem de
/// erro do campo — quem valida de verdade é o servidor.
bool looksLikeEmail(String text) {
  final at = text.indexOf('@');
  return at > 0 &&
      at < text.length - 1 &&
      text.indexOf('.', at) > at + 1 &&
      !text.contains(' ');
}
