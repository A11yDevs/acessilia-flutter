# acessilia_app

Cliente Flutter do Acessilia: telas Server-Driven UI renderizadas em tempo de
execução com o pacote oficial [Remote Flutter Widgets (rfw)](https://pub.dev/packages/rfw).

## Execução

```powershell
flutter pub get
flutter run
```

Para apontar para outro servidor:

```powershell
flutter run --dart-define=SDUI_BASE_URL=http://192.168.1.100:8080
```

## Estrutura

- `lib/main.dart`: tema Material 3 (com modo alto contraste) e widget raiz.
- `lib/src/data/rfw_repository.dart`: busca HTTP, cache em `SharedPreferences` e fallback offline.
- `lib/src/presentation/rfw_screen_page.dart`: runtime RFW, dados dinâmicos e eventos.
- `lib/src/rfw/acessilia_local_widgets.dart`: widgets locais de acessibilidade e formulário.

## Testes

```powershell
flutter analyze
flutter test
```

A documentação completa está em [`../docs`](../docs/README.md).
