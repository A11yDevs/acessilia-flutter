# Acessília Flutter

Plataforma acadêmica acessível (materiais de estudo com leitura por
voz, alto contraste, fonte para dislexia e régua de leitura),
portada do Acessília UFG. O cliente é Flutter com **Server-Driven
UI**: as telas são templates `.rfwtxt`
([Remote Flutter Widgets](https://pub.dev/packages/rfw)) gerados
pelo servidor Dart Shelf deste repositório — mudar uma tela é
mudar o servidor, sem republicar o app.

## Estrutura

```text
acessilia-flutter/
├── app/      # Cliente Flutter (acessilia_app) — runtime RFW,
│             # widgets locais de acessibilidade, cache offline
├── server/   # Servidor Dart Shelf (acessilia_sdui_server) —
│             # 36 telas SDUI, API REST/SSE, SQLite (WAL, FK)
├── deploy/   # Auto-deploy com gate de CI, Apache, backup
└── docs/     # Arquitetura, API, guias e checklist de paridade
```

## Início rápido

### Servidor (desenvolvimento)

```bash
cd server
dart pub get
dart run bin/server.dart   # http://0.0.0.0:8081
```

### Cliente

> ⚠️ Sem `--dart-define`, o app aponta para **produção**
> (`https://www.acessilia3.inf.ufg.br/app`). Para desenvolvimento
> local, aponte explicitamente:

```bash
cd app
flutter pub get
flutter run --dart-define=SDUI_BASE_URL=http://localhost:8081
# Emulador Android: http://10.0.2.2:8081
```

### Produção

Docker Compose + Apache do host (proxy reverso do subcaminho
`/app/`), com auto-deploy que só implanta SHA com CI verde e
rollback se o health falhar. Passo a passo em
[`deploy/README.md`](deploy/README.md) e
[`docs/README.md`](docs/README.md).

## API

A referência autoritativa é o OpenAPI gerado das rotas reais
(165 operações em 119 caminhos):
[`server/lib/src/data/openapi.json`](server/lib/src/data/openapi.json),
servido em `/openapi.json` com Swagger UI em `/docs`. Depois de
mexer em rota, regenere com `dart tool/generate_openapi.dart`
(dentro de `server/`); a suíte trava a sincronia.

## Testes e análise

```bash
cd server && dart analyze --fatal-infos && dart test
cd app && flutter analyze --no-fatal-infos && flutter test
bash deploy/tests/test-auto-deploy.sh
bash deploy/tests/test-etapa14-higiene.sh
```

O `flutter analyze` usa `--no-fatal-infos` porque restam infos de
`deprecated_member_use` do `package:flutter/material.dart`
(deprecado no Flutter pinado em favor de um `material_ui` ainda
fora do SDK); qualquer outro info é defeito e deve ser corrigido,
não ignorado.

## Releases

Push na `main` com CI verde publica release com 5 pacotes: APK
Android (assinado com chave própria fixa), Windows `.zip`, Web
`.zip`, Linux `.deb` e macOS `.dmg` (assinatura ad-hoc, sem
notarização — o Gatekeeper pede liberação manual na primeira
abertura). A pasta `app/ios/` existe, mas não há job de release
iOS no CI. Pacote pronto vai para GitHub Releases, nunca
commitado no repositório (ver `.gitignore`).

## Documentação

- [`docs/README.md`](docs/README.md) — índice e início rápido
- [`docs/architecture/ARCHITECTURE.md`](docs/architecture/ARCHITECTURE.md)
- [`docs/api/server-api.md`](docs/api/server-api.md) ·
  [`docs/api/sdui-contract.md`](docs/api/sdui-contract.md)
- [`docs/guides/roteiro-leitores-de-tela.md`](docs/guides/roteiro-leitores-de-tela.md)
  — validação manual com NVDA/Orca/TalkBack/VoiceOver
- [`docs/PARIDADE_CHECKLIST.md`](docs/PARIDADE_CHECKLIST.md)
- [`SECURITY.md`](SECURITY.md) — como reportar vulnerabilidade

## Licença

MIT — ver [`LICENSE`](LICENSE). A fonte OpenDyslexic empacotada
no app é SIL OFL 1.1 (`app/assets/fonts/OpenDyslexic-LICENSE-OFL.txt`).
