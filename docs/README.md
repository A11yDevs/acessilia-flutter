# Documentação — Acessilia RFW (Server-Driven UI)

O projeto **Acessilia** utiliza o pacote oficial **[Remote Flutter Widgets (`rfw`)](https://pub.dev/packages/rfw)** da equipe Flutter combinado com um servidor HTTP em **Dart Shelf**, com foco em acessibilidade (`Semantics`), cache local e fallback offline.

## Índice

- [README da raiz](../README.md) — início rápido, releases, testes
- [Contrato RFW e Bibliotecas Locais](./api/sdui-contract.md)
- [Servidor RFW (Dart Shelf API)](./api/server-api.md)
- [API (OpenAPI gerado)](./api/API_DART.md)
- [Arquitetura](./architecture/ARCHITECTURE.md)
- [Cliente Flutter com RFW (`app/`)](./guides/flutter-engine.md)
- [Roteiro de leitores de tela](./guides/roteiro-leitores-de-tela.md)
- [Checklist de paridade](./PARIDADE_CHECKLIST.md)
- [Assinatura release do Android](./ANDROID_RELEASE_SIGNING.md)
- [Segurança](../SECURITY.md) · [Licença MIT](../LICENSE)

## Estrutura do Repositório

```text
acessilia-flutter/
├── server/   # Servidor Dart Shelf: 36 telas .rfwtxt + API (acessilia_sdui_server)
├── app/      # Cliente Flutter com rfw ^2.0.0 e acessibilidade (acessilia_app)
├── deploy/   # Auto-deploy com gate de CI, Apache, backup agendado
└── docs/     # Documentação do projeto
```

## Fluxo de Funcionamento

```mermaid
sequenceDiagram
    participant App as Flutter App (RfwScreenPage)
    participant Repo as RfwRepository
    participant Cache as SharedPreferences
    participant Server as Dart Shelf Server

    App->>Repo: fetchScreen("home")
    Repo->>Server: GET /api/v1/screens/home
    alt Servidor disponível (200 OK)
        Server-->>Repo: JSON { title, rfwtxt, initialData }
        Repo->>Cache: Salva resposta em cache
        Repo-->>App: RfwFetchResult(isFromCache: false)
    else Falha de rede / timeout
        Repo->>Cache: Busca último payload salvo
        alt Cache encontrado
            Cache-->>Repo: Payload em cache
            Repo-->>App: RfwFetchResult(isFromCache: true)
        else Sem cache (tela "home")
            Repo-->>App: RfwFetchResult(isOfflineFallback: true)
        end
    end
    App->>App: parseLibraryFile(rfwtxt) + Runtime.update()
    App->>App: Renderiza via RemoteWidget
```

## Início Rápido

### 1. Subir o servidor
```powershell
cd server
dart pub get
dart run bin/server.dart
```
O servidor sobe por padrão em `http://0.0.0.0:8081` (via Docker
Compose a porta padrão é `8080`, ver `.env.example`).

### 2. Executar o aplicativo Flutter

> ⚠️ Sem `--dart-define`, o app aponta para **produção**
> (`https://www.acessilia3.inf.ufg.br/app`). Para o servidor
> local, aponte explicitamente:

```powershell
cd app
flutter pub get
flutter run --dart-define=SDUI_BASE_URL=http://localhost:8081
# Emulador Android: http://10.0.2.2:8081
```

### 3. Produção (acesso externo via Apache)

O firewall libera apenas a porta **80** e ela já pertence ao Apache. O servidor RFW roda em `127.0.0.1:${PORT}` no host (`8080` no Compose padrão) e o Apache já existente publica o subcaminho `/app/`:

```bash
cp .env.example .env
# Ajuste PORT se 8080 estiver em uso; SDUI_ALLOWED_ORIGINS,
# SDUI_WEBHOOK_TOKEN é obrigatório para o webhook do bot-acess em produção
docker compose up -d --build
```

Adicione o bloco de [`deploy/apache-acessilia.conf`](../deploy/apache-acessilia.conf) ao VirtualHost que atende `www.acessilia3.inf.ufg.br` e recarregue o Apache. A URL pública fica `https://www.acessilia3.inf.ufg.br/app/`.

Gere o app apontando para esse endpoint (sem barra final):

```powershell
flutter build apk --release --dart-define=SDUI_BASE_URL=https://www.acessilia3.inf.ufg.br/app
```

Na prática ninguém precisa buildar à mão: push na `main` com CI
verde publica a release (APK, Windows/Web `.zip`, Linux `.deb`,
macOS `.dmg` ad-hoc). A pasta `app/ios/` existe, mas não há job
de release iOS no CI.

Detalhes de deploy contínuo e proxy em [`deploy/README.md`](../deploy/README.md).

### 4. Executar análises e testes
```powershell
# server
cd server
dart analyze --fatal-infos
dart test

# app
cd ..\app
flutter analyze --no-fatal-infos
flutter test
```

O `--no-fatal-infos` do app cobre só os infos de
`deprecated_member_use` do `material.dart`; qualquer outro info
é defeito.

## Credenciais de Demonstração

O sistema cria automaticamente 4 usuários de demonstração na primeira execução do servidor (seed idempotente). Todos usam a mesma senha:

| Perfil | Nome | E-mail | Matrícula | Role |
|--------|------|--------|-----------|------|
| **Administrador** | Administrador Central | `admin@acessilia.ufg.br` | `ADM-001` | `ADMINISTRADOR` |
| **Professor** | Prof. Carlos Eduardo Mendonça | `carlos.professor@acessilia.ufg.br` | `DOC-1020` | `PROFESSOR` |
| **Revisor** | Ana Beatriz Souza (Revisora) | `ana.revisora@acessilia.ufg.br` | `REV-3040` | `REVISOR` |
| **Aluno** | Lucas Gabriel Silveira (Estudante) | `lucas.aluno@acessilia.ufg.br` | `ALU-202601` | `ALUNO` |

**Senha para todos:** `Temp@123456`

> ⚠️ **Importante:** Estas credenciais são apenas para desenvolvimento e testes. Em produção, altere as senhas imediatamente ou desative os usuários demo via painel administrativo.
