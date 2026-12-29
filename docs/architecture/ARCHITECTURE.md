# Arquitetura DDR (Document-Driven Design) — Acessilia Gestor

Documento de arquitetura do **Acessilia Gestor** — Painel institucional de acessibilidade acadêmica.

---

## 1. Visão Geral do Sistema

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                         ACESSILIA GESTOR — ARQUITETURA DDR                  │
├─────────────────────────────────────────────────────────────────────────────┤
│  Cliente Flutter (APK)                    │  Painel Web (Fastify/Node.js)   │
│  ─────────────────────────               │  ─────────────────────────────  │
│  • SDUI 100% (RFW)                       │  • SSR EJS + CSS acessível      │
│  • Carrega templates via /screens        │  • Acessibilidade / LBI              │
│  • Consome Core API direto               │  • Web Reader + Piper TTS       │
└─────────────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                    BACKEND DART SHELF (SDUI Server)                         │
│  ─────────────────────────────────────────────────────────────────────────  │
│  • Server-Driven UI (RFW)          • REST + SSE + Webhooks                  │
│  • Porta 8081 (local) / 8080 (Compose) • CORS, Rate Limiting, CSRF              │
│  • SQLite WAL + Argon2id           • Health checks                          │
└─────────────────────────────────────────────────────────────────────────────┘
                                    │
                    ┌───────────────┼───────────────┐
                    ▼               ▼               ▼
            ┌─────────────┐ ┌─────────────┐ ┌─────────────┐
            │ Acessilia   │ │ Bot-Access  │ │ PostgreSQL/ │
            │ Core API    │ │ (Process.   │ │ SQLite WAL  │
            │ (Fastify)   │ │  IA)        │ │             │
            └─────────────┘ └─────────────┘ └─────────────┘
```

---

## 2. Componentes Principais

| Componente | Tech Stack | Responsabilidade |
|------------|------------|------------------|
| **Flutter Client** | Dart, RFW (`remote_flutter_widgets`) | Telas SDUI via `/api/v1/screens/<id>` (36 telas); sessão, player TTS, upload/download e preferências são nativos do cliente. Pacotes: APK, Windows/Web `.zip`, Linux `.deb`, macOS `.dmg` |
| **SDUI Server (Dart Shelf)** | Dart, `package:shelf`, `shelf_router` | Servidor RFW + REST — endpoints `/api/v1/*`, SSE, webhooks, admin panel |
| **Painel Web (Acessilia UFG)** | Node.js, Fastify, EJS (repositório separado, legado) | Origem da portagem; não faz parte deste repositório nem do deploy dele |
| **Acessilia Core API** | Fastify (Node.js), base `https://www.acessilia3.inf.ufg.br/app/api/v1` | Motor de acessibilidade (Docling, PDDL Planner, Síntese MP3) — processa docs assíncrono. GitHub: `https://github.com/a11yDevs/acessilia-core` |
| **Bot-Access (IA)** | Python/Node.js, desacoplado | Processamento de documentos → envia webhook `POST /api/v1/webhooks/bot-acess` |
| **Banco de Dados** | SQLite WAL mode (`database.sqlite`), Argon2id | Persistência local do SDUI server; WAL para concorrência; prepared statements |

---

## 3. Fluxo de Dados (Data Flow)

```mermaid
sequenceDiagram
  participant F as Flutter Client (APK)
  participant S as SDUI Server (Dart Shelf)
  participant C as Core API (Fastify)
  participant B as Bot-Access (IA)
  participant DB as SQLite WAL

  F->>S: GET /api/v1/screens/home
  S-->>F: .rfwtxt payload (JSON)
  F->>F: Renderiza UI via RFW

  F->>S: POST /api/v1/materials (upload)
  S->>DB: Cria material v1 (ORIGINAL)
  S->>C: POST /materiais (dispara processamento)
  C-->>B: Job assíncrono (ext_acessilia_*)
  B->>B: Processa (Docling, PDDL, MP3)
  B->>S: POST /api/v1/webhooks/bot-acess {job_id, status, url, confidence}
  S->>DB: Atualiza status → AGUARDANDO_REVISAO
  S->>S: Emite SSE PROCESSING_PROGRESS / MATERIAL_UPDATED
  S-->>F: SSE stream notifica UI
```

---

## 4. Camadas da Aplicação (Layered Architecture)

```
┌────────────────────────────────────────────────────────────────────────┐
│                        PRESENTATION LAYER                              │
│  ┌─────────────────┐    ┌─────────────────┐    ┌─────────────────┐    │
│  │ Flutter Client  │    │ Web Browser     │    │ Admin Panel UI  │    │
│  │ (SDUI/RFW)      │    │ (EJS SSR)       │    │ (EJS + JS)      │    │
│  └────────┬────────┘    └────────┬────────┘    └────────┬────────┘    │
└───────────┼──────────────────────┼──────────────────────┼─────────────┘
            │                      │                      │
            ▼                      ▼                      ▼
┌────────────────────────────────────────────────────────────────────────┐
│                          API GATEWAY / ROUTING                         │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │  createSduiRouter() — Shelf Router                             │   │
│  │  • Middleware: CORS, Error Handler, Auth (Bearer/cookie)      │   │
│  │  • RFW: /api/v1/screens/<id>                                   │   │
│  │  • REST: /api/v1/* (auth, materials, academic, admin, etc.)    │   │
│  │  • SSE: /api/v1/notifications/stream                           │   │
│  │  • Webhook: /api/v1/webhooks/bot-acess                         │   │
│  └─────────────────────────────────────────────────────────────────┘   │
└────────────────────────────────────────────────────────────────────────┘
            │
            ▼
┌────────────────────────────────────────────────────────────────────────┐
│                         SERVICE LAYER                                  │
│  ┌──────────────────────┐  ┌──────────────────────┐                   │
│  │ ScreenBuilders       │  │ AcessiliaDatabase    │                   │
│  │ (screens/screen_     │  │ (data/               │                   │
│  │  builders.dart)      │  │  database.dart)      │                   │
│  │  • buildScreen()     │  │  • CRUD: users,      │                   │
│  │  • 36 screens        │  │    materials,        │                   │
│  │  • .rfwtxt templates │  │    courses, classes, │                   │
│  │                      │  │    reviews, certs,   │                   │
│  │                      │  │    jobs, audit,      │                   │
│  │                      │  │    roles, permissions│                   │
│  │                      │  │  • TTS chunks        │                   │
│  │                      │  │  • SSE stream        │                   │
│  │                      │  │  • Webhook handling  │                   │
│  └──────────────────────┘  └──────────────────────┘                   │
└────────────────────────────────────────────────────────────────────────┘
            │
            ▼
┌────────────────────────────────────────────────────────────────────────┐
│                         DATA LAYER                                     │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │  SQLite WAL (database.sqlite)                                   │   │
│  │  • Tables: users, roles, permissions, materials, jobs,         │   │
│  │    courses, classes, enrollments, reviews, certificates,       │   │
│  │    audit_logs, backups, system_config, institutions,           │   │
│  │    campuses, departments, academic_periods,                    │   │
│  │    user_roles, role_permissions                                 │   │
│  │  • Argon2id password hashing                                    │   │
│  │  • Prepared statements, foreign keys, cascades                 │   │
│  └─────────────────────────────────────────────────────────────────┘   │
└────────────────────────────────────────────────────────────────────────┘
            │
            ▼
┌────────────────────────────────────────────────────────────────────────┐
│                    EXTERNAL INTEGRATIONS                               │
│  ┌─────────────────────┐  ┌─────────────────────┐                     │
│  │ Acessilia Core API  │  │ Bot-Access (IA)     │                     │
│  │ (Fastify/Node.js)   │  │ (Python/Node.js)    │                     │
│  │ Base:               │  │ Webhook:            │                     │
│  │ https://www.        │  │ POST /api/v1/       │                     │
│  │ acessilia3.inf.     │  │ webhooks/bot-acess  │                     │
│  │ ufg.br/app/api/v1   │  │                     │                     │
│  └─────────────────────┘  └─────────────────────┘                     │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 5. Padrões de Projeto Utilizados

| Padrão | Onde Aplicado | Benefício |
|--------|---------------|-----------|
| **Server-Driven UI (SDUI)** | Flutter Client + SDUI Server | Zero deploys mobile para mudança de UI; templates versionados no backend |
| **Remote Flutter Widgets (RFW)** | `screen_builders.dart` → `.rfwtxt` | Payload declarativo, seguro, versionável |
| **Repository Pattern** | `AcessiliaDatabase` | Abstração de persistência; testeável |
| **Middleware Pipeline** | `createSduiRouter()` (CORS, ErrorHandler, Auth) | Separação de preocupações cross-cutting |
| **Event Sourcing (SSE)** | `/api/v1/notifications/stream` | Notificações em tempo real sem polling |
| **Webhook Pattern** | `/api/v1/webhooks/bot-acess` | Integração assíncrona desacoplada |
| **RBAC Granular** | `hasPermission(userId, perm)` + roles/permissions tables | Controle de acesso por ação e módulo |
| **Acessibilidade por construção** | Semântica/foco/contraste nos componentes RFW + testes de widget | Meta WCAG; leitor de tela real só vale depois do roteiro manual (`docs/guides/roteiro-leitores-de-tela.md`) executado e registrado |

---

## 6. Segurança

| Camada | Medida |
|--------|--------|
| **Autenticação** | Cookie HTTP-only `acessilia_session` + Argon2id; header `Authorization: Bearer` |
| **CSRF** | Token `_csrf` obrigatório em formulários/mutações |
| **Rate Limiting** | Proteção força bruta em `/login`, `/auth/*` |
| **CORS** | `SDUI_ALLOWED_ORIGINS` configurável; `Vary: Origin` |
| **IDOR Prevention** | Escopo por turma/matrícula; verificação de permissão em cada rota |
| **Último Admin** | Impede remoção do último administrador |
| **Headers** | `Content-Security-Policy`, `X-Frame-Options`, `Referrer-Policy` |

---

## 7. Observabilidade

| Componente | Implementação |
|------------|---------------|
| **Health Check** | `GET /health` + `GET /healthz` — status, commit hash, build time, DB connectivity |
| **Audit Logs** | `GET /api/v1/admin/audit-logs` (paginado) + CSV export `GET /api/v1/admin/auditoria.csv` |
| **SSE Stream** | `/api/v1/notifications/stream` — PROCESSING_PROGRESS, MATERIAL_UPDATED (30s heartbeat) |
| **Logs** | Console + arquivo rotativo (Docker) |
| **Métricas** | Jobs de processamento (`/api/v1/admin/processing-jobs`), backups (`/api/v1/admin/backups`) |

---

## 8. Deploy & Infraestrutura

```mermaid
graph LR
  subgraph "Produção (www.acessilia3.inf.ufg.br)"
    Apache[Apache Reverse Proxy :443] -->|/app/| SDUI[SDUI Server :8080]
    SDUI --> SQLite[(SQLite WAL)]
    SDUI --> Core[Bot-Access/Core API]
    Core -.->|webhook| SDUI
  end

  subgraph "Local Dev"
    F[Flutter APK] -->|-DSDUI_BASE_URL| SDUI
    SDUI -.->|http://localhost:8081| Apache
  end
```

| Ambiente | URL | Portas |
|----------|-----|--------|
| **Produção** | `https://www.acessilia3.inf.ufg.br/app/` | 443 (Apache) → 8080 (SDUI no Compose) |
| **Local** | `http://localhost:8081` | 8081 (`dart run`) ou 8080 (Compose) |
| **Flutter Build** | CI na `main` (release com 5 pacotes); manual: `flutter build apk --release --dart-define=SDUI_BASE_URL=https://www.acessilia3.inf.ufg.br/app` | — |

---

## 9. Estrutura de Pastas (Backend Dart)

```
server/
├── bin/
│   └── server.dart                 # Entry point (shelf_io.serve)
├── lib/
│   └── src/
│       ├── routes/
│       │   ├── sdui_routes.dart    # createSduiRouter() — composição (OpenAPI gerado)
│       │   └── sdui_*.dart         # parts por domínio: rotas, helpers, contexto (etapa 12)
│       ├── screens/
│       │   ├── screen_builders.dart# ScreenBuilders — dispatch das 36 screens RFW
│       │   └── screen_builders_*.dart # parts por domínio (etapa 12)
│       └── data/
│           └── database.dart# AcessiliaDatabase — SQLite + migrations
├── data/
│   └── database.sqlite             # SQLite WAL (bind mount em prod)
├── migrations/                     # Migrations SQL (checksum, etapa 9)
├── Dockerfile
├── pubspec.yaml
└── analysis_options.yaml
```

---

## 10. Convenções de Código

| Item | Regra |
|------|-------|
| **Naming** | `snake_case` para rotas, `camelCase` para Dart |
| **Endpoints** | `/api/v1/<resource>` plural; IDs como path param `<id>` |
| **Responses** | JSON envelope `{success, data?, error?, message?}` |
| **Erros** | 400 (validação), 401 (auth), 403 (perm), 404 (não encontrado), 422 (unprocessable), 429 (rate limit), 500 (server) |
| **Dates** | ISO 8601 UTC (`DateTime.toIso8601String()`) |
| **Pagination** | `?limit=100&offset=0` (default 100, max 1000) |
| **Feature Flags** | `String.fromEnvironment('FLAG', defaultValue: '...')` |

---

## 11. Testes

| Tipo | Comando | Cobertura |
|------|---------|-----------|
| **Análise estática** | `dart analyze` | 0 issues |
| **Server tests** | `dart test` | 28 arquivos: rotas, autorização, upload/Core, contrato OpenAPI, acessibilidade |
| **App tests** | `flutter test` | 27 arquivos: semântica/foco das telas SDUI, cliente, player, upload |
| **E2E** | `flutter test integration_test` (Linux, job próprio no CI) | Fluxos login→material→revisão no app real |
| **Leitores reais** | Roteiro manual NVDA/Orca/TalkBack/VoiceOver | Não automatizável; estado honesto em `docs/guides/roteiro-leitores-de-tela.md` |

---

## 12. Versionamento & CI/CD

```mermaid
gitGraph
  commit id:"main"
  branch feature/sdui-api
  checkout feature/sdui-api
  commit id:"add download"
  commit id:"add auditoria.csv"
  commit id:"add logs endpoint"
  checkout main
  merge feature/sdui-api
  tag "v1.0.1"
  commit id:"CI green"
```

- **GitHub Actions**: `server-tests`, `app-tests`, `app-e2e-linux` e `deploy-tests` como checks obrigatórios do gate de deploy, mais CodeQL; builds de release só em push na `main`
- **Branch protection**: ruleset versionado em `deploy/github-ruleset-main.json`, aplicado manualmente pelo mantenedor (ver `deploy/README.md`); o auto-deploy re-verifica o CI no servidor de qualquer forma
- **Release**: push na `main` com CI verde → release com APK, Windows/Web `.zip`, Linux `.deb` e macOS `.dmg` (ad-hoc)

---

## 13. Referências

- `server/lib/src/data/openapi.json` — referência autoritativa de endpoints (gerada); `docs/api/API_DART.md` explica como ler/regenerar
- `docs/architecture/ARCHITECTURE.md` — Este documento (arquitetura DDR)
- `docs/api/sdui-contract.md` — Contrato SDUI (payloads RFW)
- `docs/guides/flutter-engine.md` — Cliente Flutter com RFW
- `docs/README.md` — Índice geral da documentação

---

## 14. Licença

MIT — ver [`LICENSE`](../../LICENSE) na raiz.

---

## 15. Contatos

Acessilia UFG • INF • LaMCAD.  
Jhonata Fernandes Cordeiro (jhonata192).
