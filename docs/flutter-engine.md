# Cliente Flutter com RFW (`app/`)

O aplicativo Flutter (`acessilia_app`) utiliza o pacote oficial **`rfw` (`^2.0.0`)** para compilar e renderizar templates `.rfwtxt` em tempo de execução.

## Estrutura

```text
app/lib/
├── main.dart                                   # AcessiliaApp (Material 3, abre RfwScreenPage('home'))
└── src/
    ├── data/
    │   └── rfw_repository.dart                 # Fetch HTTP, cache em SharedPreferences e fallback offline
    ├── presentation/
    │   └── rfw_screen_page.dart                # Runtime, DynamicContent, RemoteWidget e handler de eventos
    └── rfw/
        └── acessilia_local_widgets.dart        # Bibliotecas locais acessilia.accessibility e acessilia.forms
```

## Acessibilidade no RFW

O `rfw` padrão (`createCoreWidgets` / `createMaterialWidgets`) não expõe `Semantics` isoladamente. Por isso, o projeto registra a biblioteca local `acessilia.accessibility` em `acessilia_local_widgets.dart`, oferecendo `AccessibleSemantics`, `SemanticHeader` e `AccessibleCard` diretamente nos templates `.rfwtxt`.

## Cache, Fallback Offline e `SDUI_BASE_URL`

- **Cache:** Toda resposta `200 OK` é salva no `SharedPreferences` (`rfw_cache_<screenId>`).
- **Offline:** Se o servidor estiver inacessível, `RfwRepository` tenta o cache local; para a tela `home` sem cache, exibe um template `.rfwtxt` embutido de **Modo Offline**.
- **URL Base:** `http://10.0.2.2:8080` no Android e `http://localhost:8080` nas demais plataformas, configurável via `--dart-define=SDUI_BASE_URL=...`.
