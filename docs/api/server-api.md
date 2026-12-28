# Servidor RFW (`server/`)

O servidor (`acessilia_sdui_server`) é implementado em **Dart** puro utilizando `shelf` e `shelf_router`: serve as 36 telas `.rfwtxt`, a API REST/SSE completa e o processamento de materiais (dispatch ao serviço bot-acess/Core). Persistência em SQLite (WAL, FK, migrations transacionais com checksum).

## Rede em produção

O servidor escuta em `0.0.0.0:${PORT}` **dentro do container** (necessário para o mapeamento do Docker) e o `docker-compose.yml` publica a porta apenas em `127.0.0.1` do host. O Apache do host faz o reverse proxy do subcaminho `/app/`, removendo o prefixo:

`https://www.acessilia3.inf.ufg.br/app/api/v1/screens/home` → `http://127.0.0.1:${PORT}/api/v1/screens/home` (`8080` no Compose padrão; `8081` é o padrão rodando `dart run` direto)

Nenhuma porta nova é liberada no firewall. Para executar fora do Docker, use `SDUI_BIND_ADDRESS=127.0.0.1`.

## Configuração (variáveis de ambiente)

| Variável | Efeito |
| :--- | :--- |
| `PORT` | Porta HTTP (padrão `8081`); também aceito `-p`, `-port` ou `--port` na linha de comando. |
| `DATABASE_PATH` | Caminho do SQLite (padrão `data/database.sqlite`). |
| `MIGRATIONS_DIR` | Diretório das migrations SQL (padrão `migrations`). |
| `SDUI_UPLOAD_DIR` | Diretório de uploads/processados (padrão `uploads`). |
| `SDUI_BIND_ADDRESS` | Endereço de escuta (padrão `0.0.0.0`). |
| `SDUI_ALLOWED_ORIGINS` | Origens CORS permitidas, separadas por vírgula. Vazio = `*` (desenvolvimento). |
| `SDUI_WEBHOOK_TOKEN` | Obrigatório para o webhook: exige `Authorization: Bearer <token>`; sem ele, o webhook recusa todas as chamadas (fail-closed). |
| `BOT_ACESS_API_URL` | Base URL do bot-acess (`https://www.acessilia3.inf.ufg.br`), origem dos webhooks de processamento. |
| `BOT_ACESS_API_KEY` | Chave enviada ao bot-acess/Core nas chamadas de processamento. |
| `SDUI_SECURE_COOKIES` | `true` marca o cookie de sessão como `Secure` (produção atrás de HTTPS). |
| `SDUI_PATH_PREFIX` | Prefixo público removido pelo proxy (padrão `/gestor` no binário; o Apache de produção usa `/app/`). |
| `ACESSILIA_SUPPORT_EMAIL` | E-mail de suporte exibido nas páginas públicas de recuperação de senha. |

Respostas de erro são sempre JSON (`{"error": "..."}`), inclusive para exceções não tratadas (`500`).

## Arquivos principais

- `server/bin/server.dart`: entry point (porta, bind, CORS, erros, shutdown).
- `server/lib/src/routes/sdui_routes.dart`: composição em `createSduiRouter()`; registradores de rota por domínio nos arquivos `part` `sdui_routes_*.dart`, helpers em `sdui_helpers_*.dart`/`sdui_screen_data.dart` e contexto compartilhado em `sdui_context.dart` (etapa 12).
- `server/lib/src/screens/screen_builders.dart`: `RfwScreenPayload` e dispatch de `ScreenBuilders`; builders por domínio nos arquivos `part` `screen_builders_*.dart` (etapa 12).
- `server/lib/src/data/database.dart`: SQLite + migrations transacionais com checksum; repositórios em `server/lib/src/data/repositories/`.
- `server/test/sdui_routes_test.dart`: testes das rotas.

## Endpoints

A lista completa e autoritativa é o **OpenAPI gerado das rotas reais** (165 operações em 119 caminhos): [`server/lib/src/data/openapi.json`](../../server/lib/src/data/openapi.json), servido em `/openapi.json` com Swagger UI em `/docs`. Como ler/regenerar: **[`API_DART.md`](./API_DART.md)**.

Endpoints principais:

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/health` | Status, commit hash, build time |
| GET | `/api/v1/screens/<screenId>` | Payload `.rfwtxt` da tela SDUI |
| POST | `/api/v1/actions/submit` | Feedback do usuário |
| POST | `/api/v1/actions/login` | Login (JSON) — retorna 401 para credenciais inválidas |
| GET/POST | `/api/v1/usuarios/preferencias` | Preferências de acessibilidade |
| GET | `/api/v1/materials` | Lista materiais |
| GET | `/api/v1/materials/<id>/tts/chunks` | Chunks de áudio TTS |
| GET | `/api/v1/notifications/stream` | Stream SSE |
| POST | `/api/v1/webhooks/bot-acess` | Webhook do bot-acess (processamento) |

> Detalhes de carga útil, códigos de erro e formatos de resposta: consulte o OpenAPI (`/docs`).
