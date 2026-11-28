# Servidor RFW (`server/`)

O servidor (`acessilia_sdui_server`) é implementado em **Dart** puro utilizando `shelf` e `shelf_router`, servindo templates `.rfwtxt` e processando envios de formulários.

Em produção, o servidor não é exposto diretamente: ele escuta em `127.0.0.1:${PORT}` e o **Apache** do host (o mesmo que já recebe o tráfego liberado pelo firewall) faz reverse proxy do subcaminho `/app/`, removendo o prefixo. Exemplo: `https://www.acessilia3.inf.ufg.br/app/api/v1/screens/home` → `http://127.0.0.1:8080/api/v1/screens/home`. Nenhuma porta nova é liberada no firewall.

## Arquivos Principais

- `server/bin/server.dart`: ponto de entrada HTTP (`InternetAddress.anyIPv4`, porta `PORT` ou `8080`), logs e CORS.
- `server/lib/src/routes/sdui_routes.dart`: rotas em `createSduiRouter()`.
- `server/lib/src/screens/screen_builders.dart`: `RfwScreenPayload` e `ScreenBuilders`.
- `server/test/sdui_routes_test.dart`: testes unitários das rotas.

## Endpoints

### `GET /health`
Retorna `200 OK` com `{"status": "ok", "service": "acessilia-rfw-server"}`.

### `GET /api/v1/screens/<screenId>`
Retorna `RfwScreenPayload` em JSON (`screenId`, `title`, `rfwtxt`, `initialData`) para:
- `home`
- `details` (aceita `?id=accessibility` ou `?id=forms`)
- `form`

Retorna `404 Not Found` para telas desconhecidas.

### `POST /api/v1/actions/submit`
Recebe o JSON do formulário (`name`, `message`, `highContrast`):
- `200 OK`: `{"ok": true, "received": {...}, "message": "Obrigado, <name>! Feedback recebido pelo servidor."}`
- `422 Unprocessable Entity`: quando `name` ou `message` estão vazios.
- `400 Bad Request`: corpo vazio ou JSON inválido.
