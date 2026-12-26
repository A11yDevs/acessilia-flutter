# Contrato RFW e Bibliotecas Locais

O servidor entrega um envelope JSON contendo os metadados da tela e o template declarativo no formato oficial **`.rfwtxt`** do pacote `rfw`.

## Formato do Payload HTTP

```json
{
  "screenId": "details",
  "title": "Detalhes",
  "rfwtxt": "import core.widgets;\nimport core.material;\n...",
  "initialData": {
    "itemId": "accessibility",
    "heading": "Acessibilidade em Primeiro Lugar",
    "description": "..."
  }
}
```

## Bibliotecas Disponíveis nos Templates `.rfwtxt`

No `RfwScreenPage`, o `Runtime` registra quatro bibliotecas locais:

1. **`core.widgets`** (`createCoreWidgets()`): widgets básicos do Flutter (`Column`, `Row`, `Padding`, `Center`, `SizedBox`, `ListView`, `Text`, `Container`, etc.).
2. **`core.material`** (`createMaterialWidgets()`): componentes Material (`ElevatedButton`, `OutlinedButton`, `Card`, `AppBar`, `Switch`, etc.).
3. **`acessilia.accessibility`** (`createAcessiliaAccessibilityWidgets()`):
   - `AccessibleSemantics(label, hint, isHeader, isButton, child)` — envolve `child` em `Semantics`.
   - `SemanticHeader(text)` — título `headlineSmall` em negrito com `Semantics(header: true)`.
   - `AccessibleLongText(blocks, text, title)` — texto longo de leitura (material): um nó de semântica selecionável por parágrafo/cabeçalho/item a partir dos blocos estruturados `blocks` (`{kind, text, level, ordered, listIndex, listDepth}` do HTML processado, cabeçalhos sob o título da tela e sem repetir `title`); sem blocos, quebra o `text` corrido em parágrafos com cabeçalhos detectados. Nunca um `Text` gigante com o material inteiro.
   - `AccessibleCard(label, hint, elevation, onTap, child)` — `Card` + `InkWell` com `Semantics(button: true, container: true)`.
4. **`acessilia.forms`** (`createAcessiliaFormWidgets()`):
   - `AccessibleTextField(label, hint, maxLines, initialValue, obscureText, onChanged)` — dispara `{'value': text}`; `obscureText` oculta senhas.
   - `AccessibleSwitchTile(title, subtitle, value, onChanged)` — dispara `{'value': bool}`.

## Eventos Suportados pelo Cliente (`onEvent`)

| Evento | Argumentos | Comportamento no App |
| :--- | :--- | :--- |
| `navigate` | `screenId` + demais chaves viram query params | `Navigator.push` para nova `RfwScreenPage` |
| `back` | `{}` | `Navigator.pop()` se possível |
| `refresh` | `{}` | Recarrega o template atual do servidor |
| `fieldChanged` | `key`, `value` | Atualiza `_formValues[key]` e `_data.update('form', ...)` |
| `submit` | `endpoint` (padrão `/api/v1/actions/submit`) | Envia `_formValues` via `POST` e exibe `SnackBar` com a resposta. Endpoints permitidos: `/api/v1/actions/submit` e `/api/v1/actions/login`; respostas não-2xx viram `SnackBar` de erro. |

`fieldChanged` com `key: "highContrast"` também alterna o tema de alto contraste do aplicativo.
