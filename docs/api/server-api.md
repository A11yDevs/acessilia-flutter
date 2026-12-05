# Servidor RFW (`server/`)

O servidor (`acessilia_sdui_server`) é implementado em **Dart** puro utilizando `shelf` e `shelf_router`, servindo templates `.rfwtxt`, processando formulários e espelhando os endpoints principais do backend `acessilia-ufg`.

## Rede em produção

O servidor escuta em `0.0.0.0:${PORT}` **dentro do container** (necessário para o mapeamento do Docker) e o `docker-compose.yml` publica a porta apenas em `127.0.0.1` do host. O Apache do host faz o reverse proxy do subcaminho `/app/`, removendo o prefixo:

`https://www.acessilia3.inf.ufg.br/app/api/v1/screens/home` → `http://127.0.0.1:8080/api/v1/screens/home`

Nenhuma porta nova é liberada no firewall. Para executar fora do Docker, use `SDUI_BIND_ADDRESS=127.0.0.1`.

## Configuração (variáveis de ambiente)

| Variável | Efeito |
| :--- | :--- |
| `PORT` | Porta HTTP (padrão `8080`); também aceito `-p`, `-port` ou `--port` na linha de comando. |
| `DATA_FILE` | Caminho do JSON persistente (padrão `data/acessilia_db.json`). |
| `SDUI_BIND_ADDRESS` | Endereço de escuta (padrão `0.0.0.0`). |
| `SDUI_ALLOWED_ORIGINS` | Origens CORS permitidas, separadas por vírgula. Vazio = `*` (desenvolvimento). |
| `SDUI_API_TOKEN` | Quando definido, exige `Authorization: Bearer <token>` em preferências e SSE. |
| `SDUI_WEBHOOK_TOKEN` | Quando definido, exige `Authorization: Bearer <token>` no webhook. |
| `BOT_ACESS_API_URL` | Base URL do bot-acess (`https://www.acessilia3.inf.ufg.br`), origem dos webhooks de processamento. |

Respostas de erro são sempre JSON (`{"error": "..."}`), inclusive para exceções não tratadas (`500`).

## Arquivos principais

- `server/bin/server.dart`: entry point (porta, bind, CORS, erros, shutdown).
- `server/lib/src/routes/sdui_routes.dart`: rotas em `createSduiRouter()`.
- `server/lib/src/screens/screen_builders.dart`: `RfwScreenPayload` e `ScreenBuilders`.
- `server/lib/src/store/acessilia_store.dart`: store persistente em JSON.
- `server/test/sdui_routes_test.dart`: testes das rotas.

## Endpoints

### `GET /health`
`200 {"status": "ok", "service": "acessilia-rfw-server"}`

### `GET /api/v1/screens/<screenId>`
`200` com `{screenId, title, rfwtxt, initialData}` para `home`, `login`, `details` (`?id=accessibility|forms`) e `form`. Tela desconhecida → `404`.

### `POST /api/v1/actions/submit`
Corpo `{name, message, highContrast?}`.
- `200` com `{ok: true, received: {name, message, highContrast?}, message: "Obrigado, <name>!..."}` — apenas campos conhecidos são devolvidos; senhas nunca são ecoadas.
- `422` se `name` ou `message` vazios/não-string; `400` se o corpo for inválido.

### `POST /api/v1/actions/login`
Corpo `{email, password}`. `200` com `{ok: true, email, message}` sem devolver a senha; `422` para campos inválidos; `400` para corpo inválido. É um stub de autenticação — não substitui um provedor de identidade.

### `GET/POST /api/v1/usuarios/preferencias?userId=`
Leitura e escrita de `contrastMode`, `fontSize`, `dyslexiaFont`, `preferredDownloadFormat`. Exige o token de API quando configurado.

### `GET /api/v1/materials`
Lista os materiais de demonstração.

### `GET /api/v1/materials/<id>/tts/chunks`
Divide o HTML em `{index, text}` e devolve também as vozes disponíveis. `400` para ID inválido, `404` para material inexistente.

### `GET /api/v1/notifications/stream`
SSE (`text/event-stream`) com evento inicial `CONNECTED`, notificações de jobs e keep-alive a cada 30 s. Exige o token de API quando configurado.

### `POST /api/v1/webhooks/bot-acess`
Corpo `{externalJobId, status}` com `status` em `COMPLETED`/`FAILED`. Idempotente para jobs já concluídos. Exige o token de webhook quando configurado.
