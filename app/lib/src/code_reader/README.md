# Acessilia Code Reader (MVP)

Leitor e navegador estrutural de código-fonte para pessoas cegas ou com baixa
visão. Em vez de ler o arquivo linha a linha, a pessoa navega por uma árvore
semântica: ouve um resumo ("função calcularFrete, 2 parâmetros: peso, destino,
corpo com 4 instruções") e decide se entra no bloco.

```
código ─▶ Tree-sitter (FFI | WASM) ─▶ CstNode ─▶ SemanticSerializer + SpeechRuleEngine
       ─▶ SemanticDocument (JSON) ─▶ TreeNavigator ─▶ AriaTreeDom (web) | CodeTreeView (nativo)
                                                  └─▶ CodeEditorPane (destaque bidirecional)
                                                  └─▶ EarconPlayer (Web Audio | PCM + just_audio)
                                                  └─▶ SemanticEnricher (local | LSP | LSIF)
```

## Estrutura

| Pasta | Conteúdo |
| --- | --- |
| `model/` | `SourceRange`, `CstNode` (CST neutra), `SemanticNode`/`SemanticDocument` (JSON semântico) |
| `parser/` | `SyntaxParser`; adaptadores `TreeSitterFfiParser`, `TreeSitterWasmParser`, `JsonCstParser` |
| `semantic/` | `CodeLanguage` (linguagens suportadas), `NavigationPolicy` (quais nós viram itens, por linguagem) e `SemanticSerializer` |
| `speech/` | `RulePack` (JSON por idioma e linguagem), `SpeechRuleEngine` (templates), `LiteralVerbalizer` |
| `navigation/` | `TreeNavigator`: teclado, atributos ARIA, foco estável entre reparses |
| `audio/` | `EarconSpec` (dados acústicos), `EarconSynth` (PCM/WAV), players web e nativo |
| `enrich/` | `LocalScopeEnricher`, `JsonRpcLspTransport`, `LspEnricher` |
| `controller/` | `CodeReaderController`: orquestra tudo |
| `ui/` | `CodeNavigator` (tela), `AriaTreeDom` e `DomToolbar` (web, HTML real), `CodeTreeView` (nativo), `CodeEditorPane` |
| `code_reader_widgets.dart` | Biblioteca RFW `acessilia.code` (widget `CodeNavigator`) |
| `code_reader_core.dart` | Exporta só o núcleo em Dart puro (modelo, serializador, regras de fala, navegação, earcons), sem Flutter |
| `code_reader.dart` | Exporta o núcleo + UI, controlador e players de áudio |

## Linguagens

Suportadas: **JavaScript**, **Python** e **Java**. Cada uma tem três peças, todas em JSON
e lidas igualmente pelo Dart e pela referência em Node:

| Peça | Arquivo | O que define |
| --- | --- | --- |
| Linguagem e política | `assets/code_reader/languages/<id>.json` | extensões, gramática e quais nós viram itens da árvore |
| Regras de fala | `assets/code_reader/rules/pt-BR.<id>.json` | um template pt-BR por tipo de nó, mais operadores e rótulos próprios |
| Vocabulário comum | `assets/code_reader/rules/pt-BR.common.json` | palavras, papéis, operadores e pontuação que valem para qualquer linguagem |

A linguagem vem do parâmetro `language` do widget, senão da extensão do `title`
(`.py` abre Python, `.java` abre Java), senão JavaScript. A barra do leitor tem um seletor
"Linguagem": se o texto ainda é o exemplo da linguagem anterior, passa para o
exemplo da nova; senão relê o mesmo texto com a outra gramática.

Para acrescentar uma linguagem (C, C++): gramática Tree-sitter em
`web/code_reader/` (`npm run web-assets`) e em `build_native.sh` (variável
`GRAMMARS`), os dois JSON acima, o id em `CodeLanguage.builtInIds`, um exemplo
em `test/code_reader/fixtures/<id>/` e `npm run fixtures`. O teste de paridade
compara a saída do Dart com a da referência para cada fixture.

A tela SDUI é `code_reader` (servidor: `ScreenBuilders._buildCodeReaderScreen`),
com um botão na tela inicial. Ela abre em JavaScript; o parâmetro `language`
(`python`, `java`) escolhe outro exemplo inicial, e o seletor troca na tela.

## Rodar

O app aponta por padrão para o servidor de produção, que só terá a tela
`code_reader` depois do deploy desta branch. Para testar, suba o servidor local
e passe `SDUI_BASE_URL`:

```bash
# Terminal 1
cd server && dart pub get && dart run bin/server.dart     # http://localhost:8081

# Terminal 2
cd app
flutter pub get

# Web: Tree-sitter em WASM já vem em web/code_reader/
flutter run -d chrome --dart-define=SDUI_BASE_URL=http://localhost:8081

# Desktop: compile a biblioteca nativa (núcleo + gramáticas JavaScript, Python e Java)
tool/code_reader/build_native.sh           # gera build/native/libtree_sitter_acessilia.*
TREE_SITTER_LIB=$PWD/build/native/libtree_sitter_acessilia.so \
  flutter run -d linux --dart-define=SDUI_BASE_URL=http://localhost:8081
```

Na tela inicial, use **Leitor de código acessível**. O leitor recebe o foco ao
abrir. Sem passar por todo o Tab: **F6** vai à estrutura (e, de dentro dela, ao
editor) e **F8** vai às opções (linguagem, modo de leitura, sons). A árvore é
marcada como `role=application` na web, para o leitor de tela entregar as setas
à página. Na web a barra de opções também é HTML de verdade (`select`, `radio`,
`checkbox`), para o leitor de tela ler o nome e o estado de cada controle; no
nativo continua sendo widgets do Flutter. Teclas da árvore: setas (todos os itens visíveis, inclusive de outros blocos), `]`/`[` (próximo/anterior irmão), `O` (onde estou: caminho do item), Home/End (primeiro/último item), Enter
(vai ao editor), Espaço (detalhe), L (modo literal), T/D/R (tipo, declaração,
referências), V (última árvore válida), * (expande irmãos). Combinações com
Ctrl, Alt ou Meta são ignoradas pela árvore, para não conflitar com atalhos do
app (como Alt+R da régua de leitura e F5 para recarregar).

Sem a biblioteca nativa, a tela abre o exemplo embutido em modo somente
leitura (CST pré-gerada em `assets/code_reader/samples/`). Uma biblioteca
compilada antes do suporte a Python não tem a gramática dele: o leitor avisa e
pede para recompilar com `build_native.sh`.

## Testes

```bash
flutter test test/code_reader/
```

- `semantic_serializer_test.dart`: o serializador Dart gera exatamente o mesmo
  JSON que a implementação de referência, a partir de CSTs reais do Tree-sitter.
- `tree_navigator_test.dart`: setas, earcons, atributos ARIA, sincronização por offset.
- `literal_and_earcon_test.dart`: modo literal, limites acústicos dos earcons, WAV, análise local.
- `code_navigator_widget_test.dart`: teclado na árvore, rótulos semânticos, destaque e seleção no editor.
- `python_language_test.dart`: Python contra a referência, construções (classe,
  async, match, try, comprehensions), detecção por extensão, pacote de regras
  e paridade entre `NavigationPolicy.javascript` e o JSON.
- `java_language_test.dart`: Java contra a referência, modificadores, anotações,
  switch clássico e com setas, try com recursos, instanceof, registros e enumerações.
- `tree_sitter_ffi_test.dart`: roda só com a biblioteca nativa compilada
  (em `build/native/`); sem ela, é ignorado, inclusive na CI.

Os testes de núcleo importam `code_reader_core.dart` e não dependem do Flutter.

## Regenerar fixtures e assets web

```bash
cd tool/code_reader
npm install
npm run fixtures     # CSTs reais + JSON semântico de referência
npm run web-assets   # tree-sitter.js/.wasm e as gramáticas para web/code_reader/
npm run bridge-test  # ponte WASM no Node: as três linguagens juntas, reparse incremental
python3 ffi_layout_check.py ../../build/native/libtree_sitter_acessilia.so  # confere structs da FFI
```
