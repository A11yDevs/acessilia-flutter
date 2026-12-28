# API do servidor — referência (OpenAPI gerado)

A lista de endpoints **não é mantida à mão neste arquivo**. A
referência autoritativa é a especificação OpenAPI gerada das
rotas reais do código:

- Arquivo: [`server/lib/src/data/openapi.json`](../../server/lib/src/data/openapi.json)
  (165 operações em 119 caminhos na última geração)
- Servida em `GET /openapi.json`, com Swagger UI em `GET /docs`
  (em produção: `https://www.acessilia3.inf.ufg.br/app/docs`)
- Gerador: `server/tool/generate_openapi.dart` — rode
  `dart tool/generate_openapi.dart` dentro de `server/` depois de
  criar/alterar/remover rota (`--check` só confere). O teste
  `server/test/etapa11_contrato_senha_test.dart` falha se o
  OpenAPI dessincronizar das rotas, então número de endpoints em
  documento manual é sempre suspeito: confie no JSON.

> Histórico: até a etapa 11 este arquivo era uma tabela manual da
> época em que a API tinha dezenas de endpoints a menos; ela
> divergia do código (rotas documentadas inexistentes e rotas
> reais sem documentação) e foi substituída por este ponteiro na
> etapa 14. O conteúdo antigo continua no histórico do git.

## Convenções que o OpenAPI não conta sozinho

- **Base:** local `http://localhost:8081`; produção
  `https://www.acessilia3.inf.ufg.br/app` (Apache remove o
  prefixo `/app/` antes de entregar ao servidor).
- **Autenticação:** sessão do usuário — cookie HTTP-only
  `acessilia_session` no navegador ou `Authorization: Bearer
  <token>` nos clientes. Não existe token de serviço para a API
  normal; o único bearer de serviço é o do webhook do bot-acess
  (`SDUI_WEBHOOK_TOKEN`, fail-closed sem ele).
- **Autorização:** permissão por rota + escopo por papel/turma;
  mutação e leitura sensível sem permissão respondem `403`, sem
  sessão `401`. Tela SDUI é shell público, dado não é.
- **CSRF:** mutação via navegador exige o token `_csrf`; cliente
  com Bearer não usa cookie e não entra nessa regra.
- **Erros:** JSON (`{"error": "..."}`), inclusive `500` de
  exceção não tratada. Senha é Argon2id no SQLite; hash
  pré-calculado vindo do cliente nunca é aceito.
- **Telas SDUI:** `GET /api/v1/screens/<screenId>` devolve o
  envelope `{screenId, title, rfwtxt, initialData}` — contrato em
  [`sdui-contract.md`](./sdui-contract.md). São 36 telas.
- **Tempo real:** `GET /api/v1/notifications/stream` (SSE,
  autenticado, filtrado por usuário).

Detalhe de carga, parâmetros e respostas de cada operação:
OpenAPI acima. Configuração do servidor (variáveis de ambiente):
[`server-api.md`](./server-api.md).
