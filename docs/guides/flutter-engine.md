# Cliente Flutter com RFW (`app/`)

O aplicativo Flutter (`acessilia_app`) utiliza o pacote oficial **`rfw` (`^2.0.0`)** para compilar e renderizar templates `.rfwtxt` em tempo de execução.

## Estrutura

```text
app/lib/
├── main.dart                                   # AcessiliaApp (Material 3, abre RfwScreenPage('home'))
└── src/
    ├── data/
    │   ├── api_service.dart                    # Cliente REST (sessão, materiais, revisões)
    │   └── rfw_repository.dart                 # Fetch das telas, cache em SharedPreferences e fallback offline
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
- **URL Base (padrão):** produção, `https://www.acessilia3.inf.ufg.br/app`, em todas as plataformas — `flutter run` sem define fala com o servidor real.
- **URL Base (desenvolvimento):** `--dart-define=SDUI_BASE_URL=http://localhost:8081` (emulador Android: `http://10.0.2.2:8081`), sem barra final; o repositório anexa `/api/v1/...`. Como produção usa HTTPS, não são necessárias exceções de ATS (iOS) nem cleartext (Android); o `INTERNET` do Android já está no manifest principal.
- **iOS local:** `NSAllowsLocalNetworking` está habilitado apenas para facilitar testes em `http://localhost`; para o domínio público o TLS padrão é usado.

## Formulários e acessibilidade

- O evento `fieldChanged` com `key: "highContrast"` aplica `ColorScheme.highContrastLight` ao `MaterialApp`; o valor não é persistido entre execuções.
- `AccessibleTextField` aceita `obscureText`, usado pelo campo de senha da tela `login`.
- `submitForm` aceita somente os endpoints declarados no contrato e converte respostas HTTP não-2xx em `RfwSubmitException`, exibida ao usuário.
- Falhas de rede, cache corrompido e payloads inválidos degradam para o template offline sem expor detalhes internos.
