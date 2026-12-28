# Checklist de paridade Acessília UFG → Acessília Flutter

Verificação de 25/12/2026 (passo 1 do plano de portagem).

> **Atualização 27/12/2026 (etapa 14 — higiene/docs):** o retrato
> abaixo é o de 25/12 e fica como registro; o que mudou desde
> então: etapas 1/3/4/5/6/8/9/10/11 commitadas (exposição pública
> fechada, gate de deploy, chave Android fixa, matriz de
> autorização, upload/Core robusto, telas forbidden/not-found +
> SSE filtrado + disciplinas, persistência/backup, CI
> reprodutível, OpenAPI regenerado com 165 operações + troca de
> senha self-service) e etapa 7 com E2E Linux automatizado +
> roteiro manual de leitores de tela. Continua pendente de humano:
> executar o roteiro com NVDA/Orca/TalkBack/VoiceOver reais.
> Telas SDUI hoje: 36. Binários antigos (zips/`server.exe`)
> removidos do HEAD na etapa 14, sem rewrite de histórico.
> Produção testada em 25/12:
https://www.acessilia3.inf.ufg.br/app (commit 41a68d9, build 17/12/2026).
Sem credenciais: endpoints públicos, Swagger/OpenAPI, telas SDUI e testes
locais do servidor. Fluxos autenticados **não** foram exercitados.

## Tela a tela (views EJS do UFG → telas SDUI do Flutter)

| UFG (view) | Flutter (screenId) | Produção sem auth | Observação |
|---|---|---|---|
| auth/login | login | 200 | — |
| auth/forbidden | forbidden | 403 com tela SDUI | etapa 8: destino de recusa por permissão/escopo, saída acessível |
| auth/not-found | not_found | 404 com tela SDUI | etapa 8: tela desconhecida e detalhe inexistente; cliente renderiza |
| dashboard/index | dashboard, home | 200 | métrica de cobertura/gráfico não verificados |
| materials/index | materials | 200 | upload com progresso não comprovado |
| materials/detail | material_detail, tts_player | 200 | Web Reader raso (audiodescrição, matemática, régua) |
| reviews/index | reviews | 200 | — |
| reviews/compare | — | — | diff de versões real na API (etapa 11: GET /api/v1/materials/<id>/diff), ainda sem tela própria |
| requests/index | accessibility_requests | 200 | — |
| academic/courses | courses | 200 | — |
| academic/course-detail | course_detail | 200 | — |
| academic/classes | classes | 200 | — |
| academic/subjects | subjects | 200 (login se anônimo) | etapa 8: fora do admin, permissão + escopo por vínculo; turmas por subjectId |
| users/index | admin_users (+form) | 200 | — |
| audit/index | admin_audit_logs | 200 | — |
| monitoring/index | admin_backups, admin_processing_jobs, admin_system_config | 200 | — |
| reports/lbi-compliance | — (endpoint HTML) | 401 no endpoint | sem tela SDUI |
| certificates/show | certificates, certificate_detail | 200 | QR público: rota real é /certificados/<id> |
| layouts/base (barra de acessibilidade) | preferences | 200 | preferências sincronizadas não verificadas |

Telas Flutter sem equivalente direto no UFG: enrollments, notifications,
admin_institutions/campuses/departments/roles/permissions/user_roles/
academic_periods (+ formulários criar/editar).

Todas as 28 telas SDUI testadas em produção responderam 200 sem autenticação
(são shells; os dados vêm de endpoints protegidos). Tela inexistente: 404 JSON.

## Endpoints (OpenAPI × código × produção)

> **Etapa 11 (27/12/2026):** OpenAPI regenerado das rotas reais por
> `server/tool/generate_openapi.dart` — 165 operações em 119 caminhos,
> conjuntos idênticos aos do código, travado por
> `server/test/etapa11_contrato_senha_test.dart`. Os números abaixo são
> o retrato histórico de 25/12/2026. A mesma etapa entregou troca de
> senha self-service (`POST /api/v1/auth/change-password`, seção Senha
> em Preferências) com política de senha e revogação de sessões, e
> corrigiu `POST /api/v1/academic/institutions` (criava curso) e
> `POST /api/v1/usuarios` (hash literal + função inexistente).

- OpenAPI documenta 113 operações; o código registra 149 rotas únicas.
- **21 operações documentadas não existem** (404 em produção): /api/v1/health,
  /api/v1/healthz (corrigidos localmente), /api/v1/backups (GET/POST),
  /api/v1/monitoring/database, /api/v1/monitoring/jobs (POST),
  /api/v1/notifications, /api/v1/system/config (GET/POST),
  /api/v1/admin/{audit-logs,campuses,departments,institutions,roles,users}/csv,
  /api/v1/certificates/{id}/public, /api/v1/certificates/validate (POST),
  /api/v1/solicitacoes/{id} (GET/PUT/DELETE), DELETE /api/v1/admin/user-roles/{id}.
  Em vários casos a rota real tem outro nome (ex.: /api/v1/monitoring/backups,
  /api/v1/notificacoes, /api/v1/admin/system-config, /certificados/<id>,
  GET /api/v1/certificates/validate/<id>).
- **57 rotas reais não estão documentadas** no OpenAPI.
- Autenticação: endpoints de dados responderam 401/403 sem credencial, como
  esperado — **exceto** GET /api/v1/materials, que respondia 200 público
  (comentário no código: "sem auth para compatibilidade RFW"). Em produção a
  lista estava vazia; se houver materiais, títulos/metadados ficam públicos.
  **Corrigido localmente em 25/12/2026** (ver abaixo), ainda não em produção.
- /health e /healthz: 200, banco ok, uptime ~7,9 dias em 25/12/2026.
- SSE /api/v1/notifications/stream: conexão aberta sem auth (timeout de
  leitura, comportamento de stream); conteúdo não verificado.
  **Corrigido localmente em 25/12/2026**: exige identidade autenticada ou o
  token de serviço configurado; ainda não em produção.

## Quebra principal: 24 rotas registradas em duplicidade — CORRIGIDO localmente

shelf_router mantém a **primeira** rota registrada (verificado localmente);
a segunda vira código morto. Duplicadas (método + caminho):
GET/POST academic/{classes,courses,subjects}, GET academic/enrollments,
POST academic/enroll, GET/POST admin/{campuses,departments,institutions,users},
GET admin/{audit-logs,permissions,roles},
GET materials, GET materials/<id>, GET materials/<id>/download,
GET materials/<id>/versions, POST materials.

Consequência mais grave: **POST /api/v1/materials** — o handler ativo era o de
criação via JSON (permissão materiais.editar); o handler de **upload
multipart** (materiais.enviar, com auditoria MATERIAL_UPLOADED) estava morto.
Idem GET /api/v1/materials: valia a versão pública sem filtros; a versão
autenticada com filtros (status/subjectId/classId) estava morta.

### Correção local de 25/12/2026 (sem commit/push)

Comparação par a par mostrou que **não** era simplesmente "o segundo conjunto
vale": em academic/admin o primeiro conjunto era o mais estrito (permissões
específicas disciplinas/turmas.gerenciar, escopo próprio em enrollments,
roleCodes no POST admin/users), enquanto o segundo tinha filtros/aliases
melhores mas GETs acadêmicos só com identidade (sem permissão), POST
subjects/classes com cursos.gerenciar e enroll/enrollments aceitando
studentUserId arbitrário. Em materials o segundo era o correto (auth, escopo,
upload multipart com auditoria, download multi-formato).

Mescla aplicada em `server/lib/src/routes/sdui_routes.dart`:

- **Materials (5 rotas)**: mantido o segundo conjunto; removido o primeiro
  (público). GET lista/detalhe/download/versions agora exigem auth+escopo;
  POST é o upload multipart (materiais.enviar + auditoria). Compatibilidade:
  o cliente nativo (`app/lib/src/data/api_service.dart`) já manda headers de
  auth e espera `materials`/`material` do segundo conjunto; lista/detalhe
  ganharam aliases `status`/`subject` e o detalhe campos planos
  (title/description/status) para as telas RFW. Ressalva RFW: as telas usam
  `httpGet(...)` sem mecanismo de auth no cliente (não implementado em
  `app/lib`) e já chamavam endpoints autenticados do mesmo jeito
  (courses/admin/reviews) — fechar materials não regride tela que funcionava,
  mas o RFW precisa de httpGet autenticado para essas telas funcionarem.
- **Academic (8 rotas)**: mantido o primeiro (permissões específicas),
  incorporando filtros (departmentId/status), alias `code`, parsing numérico
  tolerante e `success`/`id` nas respostas. Enroll: matrícula própria
  permitida, matricular outro exige usuarios.visualizar; enrollments: padrão
  é o próprio usuário, consultar outro exige usuarios.visualizar.
- **Admin (11 rotas)**: mantido o primeiro (mesmas permissões), incorporando
  filtros (isActive, status/q/institutionId/limit/offset em users, alias
  resource/module em permissions), `success` nas listas e `id` numérico
  adicional no POST users (roleCodes preservado).
- **SSE**: `/api/v1/notifications/stream` exige identidade autenticada
  (sessão do usuário).
- Nenhuma rota única foi removida: 151 registros únicos (149 + 2 aliases de
  health), zero duplicidades — travado por teste.

## Testes locais do servidor (Dart 3.14.5)

- `dart analyze`: sem issues.
- `dart test`: 74 passaram, 6 falharam — todos de TTS (Piper), por ausência
  do binário/modelos Piper nesta máquina (bin/piper). Não é regressão de
  código; em produção/CI com Piper precisa ser confirmado.
- Novos testes: test/parity_routes_test.dart (aliases de health, zero
  duplicidades, materials/SSE exigindo auth, upload multipart ativo, detalhe
  com campos planos). test/sdui_routes_test.dart atualizado (lista de
  materiais e SSE sem auth agora 401).

## Correções locais (sem push)

1. Aliases GET /api/v1/health e /api/v1/healthz (documentados no OpenAPI,
   retornavam 404 em produção) — server/lib/src/routes/sdui_routes.dart.
2. Remoção/mescla das 24 rotas duplicadas + fechamento de GET materials
   público e do SSE sem auth (detalhes acima).
3. server/test/parity_routes_test.dart (novo) e ajustes em
   server/test/sdui_routes_test.dart.
4. Este checklist — docs/PARIDADE_CHECKLIST.md.

## Pendente de credencial/decisão

> Lista de 25/12/2026, com o desfecho anotado na etapa 14:

1. ~~E2E autenticado~~ — coberto por `app/integration_test/` (job
   E2E Linux no CI, etapa 7) e pelas suítes de rota do servidor.
2. ~~Autorização para commit/push~~ — correções commitadas e
   deployadas pelo fluxo normal (gate de CI, etapa 3).
3. ~~Regenerar o OpenAPI a partir das rotas reais~~ — feito na etapa 11 (ver acima).
4. Confirmar TTS/Piper em produção e **teste com leitores de tela
   reais** — roteiro pronto em
   `docs/guides/roteiro-leitores-de-tela.md`, execução humana
   ainda pendente. É o item que segue aberto.
