# acessilia_app

Cliente Flutter do Acessilia: telas Server-Driven UI renderizadas em tempo de
execução com o pacote oficial [Remote Flutter Widgets (rfw)](https://pub.dev/packages/rfw).

## Execução

> ⚠️ Sem `--dart-define`, o app aponta para **produção**
> (`https://www.acessilia3.inf.ufg.br/app`). Para desenvolvimento
> local, aponte para o seu servidor:

```powershell
flutter pub get
flutter run --dart-define=SDUI_BASE_URL=http://localhost:8081
# Emulador Android: http://10.0.2.2:8081
```

## Estrutura

- `lib/main.dart`: tema Material 3 (com modo alto contraste) e widget raiz.
- `lib/src/data/api_service.dart`: cliente REST (sessão, materiais, revisões, preferências).
- `lib/src/data/rfw_repository.dart`: busca HTTP das telas, cache em `SharedPreferences` e fallback offline.
- `lib/src/presentation/rfw_screen_page.dart`: runtime RFW, dados dinâmicos e eventos.
- `lib/src/rfw/acessilia_local_widgets.dart`: widgets locais de acessibilidade e formulário.

## Testes

```powershell
flutter analyze --no-fatal-infos
flutter test
```

A documentação completa está em [`../docs`](../docs/README.md).
