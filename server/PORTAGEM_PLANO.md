# Plano de Portagem — acessilia-ufg → acessilia-flutter

> **Documento histórico** (portagem concluída). Estado atual do
> projeto: [`../README.md`](../README.md) e [`../docs/`](../docs/README.md).
> Não use os números daqui como referência corrente.

## Status atual

O servidor Dart (`acessilia_sdui_server`) já está ~80% portado do `acessilia-ufg` (Node.js/Fastify). O que já existe:

| Componente | Status no Dart | Observações |
|---|---|---|
| SQLite + migrações (7 arquivos SQL) | ✅ Completo | WAL, foreign_keys, schema_migrations |
| Seed (roles, permissões, usuários demo) | ✅ Completo | `Temp@123456` Argon2id, UFG/Samambaia/INF |
| Auth (login, logout, sessão, CSRF, rate limit) | ✅ Completo | `auth_service.dart`, `sessions.dart`, `rate_limiter.dart` |
| RBAC granular | ✅ Completo | `user.can(permission)`, admin bypass |
| Materiais (upload, download, versões, SHA-256) | ✅ Completo | `material_service.dart`, `material_repository.dart` |
| Reviews (iniciar, concluir, comentários) | ✅ Completo | `review_service.dart` |
| Solicitações de acessibilidade | ✅ Completo | `request_notification_service.dart` |
| Notificações (listar, marcar lida, contar não-lidas) | ✅ Completo | `request_notification_service.dart` |
| Acadêmico (instituições, campi, departamentos, cursos, disciplinas, turmas, matrículas, perfis) | ✅ Completo | `academic_repository.dart` |
| Admin (usuários, roles, permissões, auditoria) | ✅ Completo | `admin_repository.dart` |
| Certificados (gerar, validar, revogar, renovar, QR Code SVG) | ✅ Completo | `certificate_service.dart` |
| Backup a quente (VACUUM INTO, rotação, stats) | ✅ Completo | `backup_service.dart` |
| Relatórios CSV (auditoria, materiais) + HTML LBI | ✅ Completo | `report_service.dart` |
| SSE notifications stream | ✅ Completo | `notifications/stream` |
| Webhook bot-acess (idempotente, COMPLETED/FAILED) | ✅ Completo | `webhooks/bot-acess` |
| Health check (`/healthz`, `/api/v1/monitoring/health`) | ✅ Completo | DB, core, uptime |
| Monitoramento (jobs stats, DB size, backups, system config) | ✅ Completo | `monitoring_repository.dart` |
| Swagger UI + OpenAPI | ✅ Completo | `/openapi.json`, `/docs` |
| 36 telas SDUI RFW | ✅ Completo | `screen_builders.dart` (inclui `tts_player`) |
| Cliente Flutter RFW | ✅ Completo | `RfwScreenPage`, `rfw_repository.dart`, acessibilidade widgets, suporte TTS/áudio |

## O que ainda falta portar do acessilia-ufg

Todas as fases do plano de portagem estão implementadas.

### Fase 1 — Serviços de backend (Dart) ✅ Completa

| # | Componente | Status |
|---|---|---|
| 1 | Piper TTS Service | ✅ Implementado (`piper_tts_service.dart`) |
| 2 | Bot-acess Client | ✅ Implementado (`bot_acess_client.dart`) |
| 3 | Bot-acess Service (integração) | ✅ Implementado (`bot_acess_service.dart`) |
| 4 | Meta-parser | ✅ Implementado (`meta_parser_service.dart`) |
| 5 | Processed-document Service | ✅ Implementado (`processed_document_service.dart`) |

### Fase 2 — Endpoints adicionais (Dart) ✅ Completa

| # | Endpoint | Status |
|---|---|---|
| 6 | `GET/POST /api/v1/tts/synthesize` | ✅ Implementado |
| 7 | `GET /api/v1/materials/:id/tts/audio` | ✅ Implementado |
| 8 | `POST /api/v1/materials/:id/process` | ✅ Implementado |
| 9 | `GET /api/v1/materials/:id/processed` | ✅ Implementado |

### Fase 3 — Testes ✅ Completa

| # | Teste | Status |
|---|---|---|
| 10 | `server/test/tts_test.dart` | ✅ 3 testes passando |
| 11 | `server/test/bot_acess_test.dart` | ✅ 14 testes passando |
| 12 | `server/test/meta_parser_test.dart` | ✅ 14 testes passando |

### Fase 4 — Cliente Flutter (adaptações) ✅ Completa

| # | Componente | Status |
|---|---|---|
| 13 | `RfwRepository` | ✅ `downloadBytes` / `downloadAudio` adicionados |
| 14 | `api_service.dart` | ✅ `synthesizeTts`, `processMaterial`, `getProcessedMaterial` adicionados |
| 15 | Telas SDUI | ✅ `tts_player` tela revisada para usar eventos `tts`/`playAudio` do cliente |

## Próximos passos (opcionais, além do plano de portagem)

- Verificar compilação completa do cliente Flutter (`flutter analyze` sem erros)
- Testar fluxo end-to-end: servidor + cliente com tela `tts_player`
- Considerar adicionar pacote de áudio ao cliente para reprodução real de WAV TTS
