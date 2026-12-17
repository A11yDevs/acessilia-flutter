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
| `semantic/` | `NavigationPolicy` (quais nós viram itens) e `SemanticSerializer` |
| `speech/` | `RulePack` (JSON por idioma), `SpeechRuleEngine` (templates), `LiteralVerbalizer` |
| `navigation/` | `TreeNavigator`: teclado, atributos ARIA, foco estável entre reparses |
| `audio/` | `EarconSpec` (dados acústicos), `EarconSynth` (PCM/WAV), players web e nativo |
| `enrich/` | `LocalScopeEnricher`, `JsonRpcLspTransport`, `LspEnricher` |
| `controller/` | `CodeReaderController`: orquestra tudo |
| `ui/` | `CodeNavigator` (tela), `AriaTreeDom` (web), `CodeTreeView` (nativo), `CodeEditorPane` |
| `code_reader_widgets.dart` | Biblioteca RFW `acessilia.code` (widget `CodeNavigator`) |
| `code_reader_core.dart` | Exporta só o núcleo em Dart puro (modelo, serializador, regras de fala, navegação, earcons), sem Flutter |
| `code_reader.dart` | Exporta o núcleo + UI, controlador e players de áudio |

Pacotes de regras: `assets/code_reader/rules/pt-BR.json`. A tela SDUI é
`code_reader` (servidor: `ScreenBuilders._buildCodeReaderScreen`), com botão na
tela inicial.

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

# Desktop: compile a biblioteca nativa (núcleo + gramática JavaScript)
tool/code_reader/build_native.sh           # gera build/native/libtree_sitter_acessilia.*
TREE_SITTER_LIB=$PWD/build/native/libtree_sitter_acessilia.so \
  flutter run -d linux --dart-define=SDUI_BASE_URL=http://localhost:8081
```

Na tela inicial, use **Leitor de código acessível**. A página inteira recebe o
foco ao abrir; use Tab até a árvore. Teclas da árvore: setas (todos os itens visíveis, inclusive de outros blocos), `]`/`[` (próximo/anterior irmão), `O` (onde estou: caminho do item), Home/End (primeiro/último item), Enter
(vai ao editor), Espaço (detalhe), L (modo literal), T/D/R (tipo, declaração,
referências), V (última árvore válida), * (expande irmãos). Combinações com
Ctrl, Alt ou Meta são ignoradas pela árvore, para não conflitar com atalhos do
app (como Alt+R da régua de leitura e F5 para recarregar).

Sem a biblioteca nativa, a tela abre o exemplo embutido em modo somente
leitura (CST pré-gerada em `assets/code_reader/samples/`).

## Testes

```bash
flutter test test/code_reader/
```

- `semantic_serializer_test.dart`: o serializador Dart gera exatamente o mesmo
  JSON que a implementação de referência, a partir de CSTs reais do Tree-sitter.
- `tree_navigator_test.dart`: setas, earcons, atributos ARIA, sincronização por offset.
- `literal_and_earcon_test.dart`: modo literal, limites acústicos dos earcons, WAV, análise local.
- `code_navigator_widget_test.dart`: teclado na árvore, rótulos semânticos, destaque e seleção no editor.
- `tree_sitter_ffi_test.dart`: roda só com a biblioteca nativa compilada
  (em `build/native/`); sem ela, é ignorado, inclusive na CI.

Os testes de núcleo importam `code_reader_core.dart` e não dependem do Flutter.

## Regenerar fixtures e assets web

```bash
cd tool/code_reader
npm install
npm run fixtures     # CSTs reais + JSON semântico de referência
npm run web-assets   # tree-sitter.js/.wasm e a gramática para web/code_reader/
python3 ffi_layout_check.py ../../build/native/libtree_sitter_acessilia.so  # confere structs da FFI
```
