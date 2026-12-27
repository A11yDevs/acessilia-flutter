# Servidor RFW (`server/`)

O servidor (`acessilia_sdui_server`) é implementado em **Dart** puro utilizando `shelf` e `shelf_router`, servindo templates `.rfwtxt`, processando formulários e espelhando os endpoints principais do backend `acessilia-flutter`.

## Rede em produção

O servidor escuta em `0.0.0.0:${PORT}` **dentro do container** (necessário para o mapeamento do Docker) e o `docker-compose.yml` publica a porta apenas em `127.0.0.1` do host. O Apache do host faz o reverse proxy do subcaminho `/app/`, removendo o prefixo:

`https://www.acessilia3.inf.ufg.br/app/api/v1/screens/home` → `http://127.0.0.1:8081/api/v1/screens/home`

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

Respostas de erro são sempre JSON (`{"error": "..."}`), inclusive para exceções não tratadas (`500`).

## Arquivos principais

- `server/bin/server.dart`: entry point (porta, bind, CORS, erros, shutdown).
- `server/lib/src/routes/sdui_routes.dart`: rotas em `createSduiRouter()`.
- `server/lib/src/screens/screen_builders.dart`: `RfwScreenPayload` e `ScreenBuilders`.
- `server/lib/src/data/database.dart`: SQLite + migrations transacionais com checksum; repositórios em `server/lib/src/data/repositories/`.
- `server/test/sdui_routes_test.dart`: testes das rotas.

## Endpoints

A lista completa e autoritativa de todos os **58 endpoints** (método, path, carga, parâmetros e respostas) está documentada em **[`API_DART.md`](./API_DART.md)**.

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

> Detalhes de carga útil, códigos de erro e formatos de resposta: consulte `API_DART.md`.
