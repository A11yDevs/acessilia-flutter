import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'shortcuts_list.dart';

const String _css = '''
.acr-dialog{box-sizing:border-box;max-width:min(40rem,92vw);max-height:85vh;overflow:auto;padding:20px 24px;line-height:1.5;color:var(--acr-fg);background:var(--acr-bg);border:2px solid var(--acr-border);border-radius:12px}
.acr-dialog::backdrop{background:rgb(0 0 0 / .5)}
.acr-dialog h2{margin:0 0 12px;font-size:1.3em}
.acr-dialog h2:focus{outline:none}
.acr-dialog ul{margin:0 0 16px;padding:0;list-style:none}
.acr-dialog li{padding:1px 0}
.acr-dialog button{font:inherit;padding:6px 16px;border:1px solid var(--acr-border);border-radius:6px;background:var(--acr-bg);color:inherit;cursor:pointer}
.acr-dialog button:focus-visible{outline:3px solid var(--acr-focus);outline-offset:2px}
''';

/// Janela de atalhos em HTML, com o `<dialog>` do navegador.
///
/// O botão que a abre é HTML. Com um diálogo do Flutter, o foco ficava nesse
/// botão enquanto o diálogo aparecia, e o leitor de tela repetia o grupo de
/// opções antes de chegar aos atalhos. O `<dialog>` modal move o foco para
/// dentro, esconde o resto da página, fecha com Esc e devolve o foco ao botão.
///
/// Fica dentro de [host] para herdar as cores e o tamanho de texto do tema, mas
/// fora do grupo de opções, para o nome do grupo não ser lido de novo.
void showHtmlShortcutsDialog(web.HTMLElement host) {
  if (host.querySelector('dialog') != null) return;
  web.HTMLElement el(String tag, [String? text]) {
    final e = web.document.createElement(tag) as web.HTMLElement;
    if (text != null) e.textContent = text;
    return e;
  }

  final dialog = el('dialog') as web.HTMLDialogElement..className = 'acr-dialog';
  final title = el('h2', shortcutsTitle)
    ..id = 'acr-shortcuts-title'
    // Foco inicial no título: a leitura começa pelo começo, não pelo Fechar.
    ..tabIndex = -1
    ..setAttribute('autofocus', '');
  final list = el('ul')..id = 'acr-shortcuts-list';
  for (final (key, action) in shortcutKeys) {
    list.append(el('li', '$key: $action. '));
  }
  list.append(el('li', shortcutsNote));
  final close = el('button', 'Fechar') as web.HTMLButtonElement..type = 'button';
  dialog
    ..setAttribute('aria-labelledby', title.id)
    ..setAttribute('aria-describedby', list.id)
    ..append(el('style', _css))
    ..append(title)
    ..append(list)
    ..append(close);

  close.addEventListener('click', ((web.Event _) => dialog.close()).toJS);
  dialog.addEventListener('close', ((web.Event _) => dialog.remove()).toJS);
  // O diálogo está dentro da área do Flutter: sem isto, um clique em Fechar
  // chegaria também ao que estivesse embaixo dele.
  final stop = ((web.Event e) => e.stopPropagation()).toJS;
  for (final type in const <String>['pointerdown', 'pointerup', 'pointermove', 'click', 'wheel', 'keydown']) {
    dialog.addEventListener(type, stop);
  }

  host.append(dialog);
  dialog.showModal();
}
