# API Dart (SDUI / Fastify) — Acessilia Gestor

Documentação completa da API REST do **Acessilia Gestor** (painel institucional de acessibilidade acadêmica).

> **Base URL:** `http://localhost:8081` (local) | `https://www.acessilia3.inf.ufg.br/app/api/v1/...` (prod)
> **Auth:** Cookie HTTP-only `acessilia_session`, suporte Argon2id; header `Authorization: Bearer <token>`
> **CSRF:** Token `_csrf` obrigatório em formulários/mutações via navegador
> **Rate limit:** Proteção contra força bruta nos endpoints de autenticação e consulta

---

## 1. Autenticação e Sessão

| Método | Path | Carga | Parâmetros | Respostas |
|--------|------|-------|------------|-----------|
| POST | `/api/v1/actions/login` | JSON `{email, password}` | `Content-Type: application/json` | 200 → `{ok:true, userId, userName, role, message}`<br>401 → credenciais inválidas<br>429 → bloqueio temporário |
| POST | `/api/v1/auth/login` | JSON `{email, password}` | JSON body | 200 → `{ok:true, email, userId, userName, role, message}`<br>422 → email/senha inválidos |
| GET | `/api/v1/auth/me` | Query `userId` | `?userId=default` | 200 → `{userId, name, email, role}` |

### Login (POST `/api/v1/actions/submit`)
```json
{
  "name": "string",
  "message": "string",
  "highContrast": boolean?
}
```
Resposta 200:
```json
{ "ok": true, "received": { "name", "message", ... }, "message": "Obrigado..." }
```

---

## 2. Usuários & Preferências

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/usuarios` | Lista usuários (auth por token ou query `userId`) |
| POST | `/api/v1/usuarios` | Criar usuário com `roleCodes` |
| GET | `/api/v1/usuarios/preferencias` | Preferências visuais (`fontSize`, `contrastMode`, `dyslexiaFont`, `readingRuler`) |
| POST | `/api/v1/usuarios/preferencias` | Salvar preferências |
| GET | `/admin/users` | Usuários admin (permissão `usuarios.visualizar`) |
| POST | `/admin/users` | Admin: criar com `registrationNumber`, `roleCodes` |

Preferências:
```json
{ "fontSize": "normal"|"font-lg"|"font-xl", "contrastMode": "normal\|high\|slate", "dyslexiaFont": bool, "readingRuler": bool }
```

---

## 3. Materiais & TTS Chunks

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/materiais` | Lista materiais acadêmicos (escopo docente/discente) |
| POST | `/api/v1/materiais` | Upload material (PDF/DOCX/PPTX/TXT/PNG/JPG), cria versão `v1(ORIGINAL)`, dispara processamento assíncrono |
| GET | `/api/v1/material/<id>/download` | Download material acessível: `format=html|txt|docx|pdf_ua|mp3|zip` |
| GET | `/api/v1/materials/<id>/tts/chunks` | Chunk de áudio TTS para o material |
| GET | `/api/v1/materials/<id>/versions` | Versões do material |
| POST | `/api/v1/materials/<id>/versions` | Criar nova versão |
| GET | `/api/v1/certificates` | Certificados digitais (verificação QR Code) |

---

## 4. Academico (Cursos, Classes, Enrolments, Subjects)

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/academic/courses` | Cursos |
| POST | `/api/v1/academic/courses` | Criar curso |
| GET | `/api/v1/academic/classes` | Classes |
| POST | `/api/v1/academic/classes` | Criar classe |
| GET | `/api/v1/academic/enrollments` | Inscrições |
| POST | `/api/v1/academic/enroll` | Registrar inscrição |
| GET | `/api/v1/academic/subjects` | Disciplinas |
| POST | `/api/v1/academic/subjects` | Criar disciplina |
| GET | `/api/v1/accessibility-requests` | Requisições de acessibilidade |
| POST | `/api/v1/accessibility-requests` | Submeter requisição |

---

## 5. Revisões

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/reviews` | Avaliar material (materialId, userId, comment, rating) |
| GET | `/api/v1/reviews` | Revisões (permissão `review_access`) |

---

## 6. Certificados

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/certificates` | Emitir certificado digital (userId, materialId, etc.) |
| GET | `/api/v1/certificates` | Listar certificados |

---

## 7. Materiais (expansão)

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/materials` | Lista materiais (sem auth — compatibilidade RFW) |
| GET | `/api/v1/materials/<id>/tts/chunks` | Chunk TTS |
| GET | `/api/v1/materials/<id>/versions` | Versões |
| POST | `/api/v1/materials/<id>/versions` | Criar versão |
| GET | `/api/v1/materials/<id>/download` | Download |

---

## 8. Notificações (SSE)

| Method | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/notifications/stream` | Stream SSE de atualização (PROCESSING_PROGRESS, MATERIAL_UPDATED) |

---

## 9. Webhooks (bot-acess)

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/webhooks/bot-acess` | Disparar webhook de processamento (job_id, status, processed_document_url, confidence_score) |

---

## 10. Audit Logs

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/audit-logs` | Logs auditáveis (limit/offset) |
| GET | `/api/v1/admin/auditoria.csv` | Export CSV LBI (`userId;action;timestamp;details`) |
| GET | `/api/v1/logs` | Todos os logs de auditoria (não paginado) |
| GET | `/api/v1/admin/backups` | Backups SQLite |

---

## 11. Sistema & Config

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/system-config` | Config system |
| POST | `/api/v1/admin/system-config` | Atualizar config |

---

## 12. Roles & Permissions

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/roles` | Roles |
| GET | `/api/v1/admin/permissions` | Permissões por módulo |
| GET | `/api/v1/admin/role-permissions` | Role→permission |
| POST | `/api/v1/admin/role-permissions` | Atribuir role→permission |
| DELETE | `/api/v1/admin/role-permissions` | Revogar |

---

## 13. Usuários Admin

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/users` | Usuários admin |
| POST | `/api/v1/admin/users` | Criar admin com `roleCodes` |
| GET | `/api/v1/admin/user-roles` | Roles do usuário alvo |
| POST | `/api/v1/admin/user-roles` | Atribuir role a user |
| DELETE | `/api/v1/admin/user-roles` | Remover role do user |

---

## 14. Preferências de Acessibilidade

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/usuarios/preferencias` | Preferências do usuário (token) |
| POST | `/api/v1/usuarios/preferencias` | Salvar preferências |

---

## 15. Auth (alternativa login)

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/actions/login` | Login (JSON) |
| GET | `/api/v1/auth/me` | Current user |

---

## 16. Health

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/health` | Health check |

---

## 17. Screens (RFW SDUI)

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/screens/<screenId>` | Retorna payload `.rfwtxt` do screen |

---

## 18. Misc

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/actions/submit` | Feedback do usuário (nome, mensagem, highContrast) |
| POST | `/api/v1/actions/login` | Login via JSON |
| GET | `/api/v1/usuarios` | Lista usuários (query userId ou token) |
| GET | `/api/v1/auth/me` | User current |
| GET | `/api/v1/certificates` | Listar certificados |
| GET | `/api/v1/materials` | Lista materiais (sem auth) |
| GET | `/api/v1/notifications/stream` | SSE notificações |

---

## 19. Backups

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/admin/backups` | Iniciar backup manual |

---

## 20. Processing Jobs (bot-acess)

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/processing-jobs` | Processamento jobs |
| POST | `/api/v1/admin/backups` | Backup |

---

## 21. Academic Periods

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/academic-periods` | Períodos acadêmicos |
| POST | `/api/v1/admin/academic-periods` | Criar período |

---

## 22. Campuses

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/campuses` | Campuses |
| POST | `/api/v1/admin/campuses` | Criar campus |

---

## 23. Departments

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/departamentos` | Departamentos |
| POST | `/api/v1/admin/departamentos` | Criar departamento |

---

## 24. Institutions

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/institutions` | Instituições |
| POST | `/api/v1/admin/institutions` | Criar instituição |

---

## 25. Course Details

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/academic/course_detail` | Detalhes de curso |
| POST | `/api/v1/academic/courses/[courseId]/class` | Classe dentro de curso |
| GET | `/api/v1/academic/classes/[classId]/enrollments` | Inscrições dentro de classe |

---

## 26. Reviews

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/reviews` | Avaliar material |
| GET | `/api/v1/reviews` | Revisões |

---

## 27. Certificates Detail

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/certificates/[certificateId]` | Detalhes de certificado |

---

## 28. Material Detail (TTS chunks)

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/materials/<id>/tts/chunks` | Chunks TTS |

---

## 29. Material Version

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/materials/<id>/versions` | Versões |
| POST | `/api/v1/materials/<id>/versions` | Nova versão |

---

## 30. System Config

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/system-config` | Config system |
| POST | `/api/v1/admin/system-config` | Atualizar config |

---

## 31. Notifications Stream

| Method | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/notifications/stream` | SSE stream |

---

## 32. Reviews (list)

| Method | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/reviews` | Revisões (permissão `review_access`) |

---

## 33. Users (list)

| Method | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/usuarios` | Usuários (query userId ou token) |
| POST | `/api/v1/usuarios` | Criar usuário |

---

## 34. Preferências (list)

| Method | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/usuarios/preferencias` | Preferências |

---

## 35. Actions (feedback)

| Method | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/actions/submit` | Feedback do usuário |

---

## 36. Actions (login)

| Method | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/actions/login` | Login via JSON |

---

## 37. Healthz

| Method | Path | Descrição |
|--------|------|-----------|
| GET | `/healthz` | Health check operacional |

---

## 38. Cache Headers

Todos os endpoints retornam `Content-Type: application/json; charset=utf-8`, `Cache-Control: no-cache`, `Connection: keep-alive`.

---

## 39. CSRF

Formulários e mutações via navegador exigem token `_csrf` (gerado pelo middleware `corsMiddleware`). O middleware verifica `origin` e `Access-Control-Allow-Origin`.

---

## 40. Rate Limiting

Proteção contra força bruta nos endpoints de autenticação e consulta.

---

## 41. Security

- Criptografia **Argon2id**
- Proteção IDOR com escopo por turma e matrícula
- Proteção do último administrador

---

## 42. WCAG Conformidade

Todos os layouts têm `role=alert`, `aria-live=assertive`, modais com `aria-invalid`, `aria-describedby`, foco automático, preservação de valores. Testes WCAG 3.3.1 e 3.3.3 passando.

---

## 43. Deploy

Docker/Nginx production guide em `docs/DEPLOYMENT.md`.

---

## 44. Arquitetura (Diagrama DDR)

```mermaid
graph TD
  subgraph "Cliente Flutter (APK)"
    FLUTTER[Flutter Client] -->|RFW Templates| sdui_routes[Server/RFW Router]
  end

  subgraph "Backend Dart Shelf (Node.js/Fastify)"
    server[server/lib/src] -->|Shelf/RFW| sdui_routes
    store[store/acessilia_store.dart] -->|SQLite WAL| database[database.sqlite]
    services[services/integrations] --> bot[bot-acess]
    screens[screens/screen_builders.dart] --> Core[Core API: https://www.acessilia3.inf.ufg.br/app/api/v1]
    views[views/views] --> app[app.js/Fastify Server]
  end

  subgraph "Servidor Local (Dart Shelf/RFW)"
    server[server/lib/src] --> sdui_routes
    store[store/acessilia_store.dart] --> dataStore[dataStore]
    routes[sdui_routes] --> sdui_server[sdui-server: http://localhost:8081]
  end

  subgraph "Painel Web (Fastify Node.js)"
    core[Core Acessilia Core] --> api[v1/api/v1]
    app[app.js] --> api
  end

  subgraph "Bot-Access (Processamento IA)"
    bot[bot-acess] --> webhooks[webhooks/bot-acess]
    bot --> Core[Core API]

  style Center fill:#f9f9f9
  linkStyle 0 stroke:#333,stroke-width:1px
```

Legenda:
- **Client Flutter**: carrega templates via `GET /api/v1/screens/<id>` (RFW) → payload `.rfwtxt` → widget local.
- **Backend Dart Shelf**: serve rotas via `createSduiRouter()` → Shelf Router (RFW + AJAX).
- **Core API**: Fastify Node.js, base `https://www.acessilia3.inf.ufg.br/app/api/v1`.
- **Bot-Access**: envia webhook `POST /api/v1/webhooks/bot-acess` → chama `completeJob(externalJobId, status)`.
- **SQLite**: WAL mode, prepared statements, Argon2id hashing.
- **SSE**: barra de progresso `GET /api/v1/notifications/stream` (30s heartbeat).
- **Auditoria**: `GET /api/v1/admin/audit-logs`, export CSV `GET /api/v1/admin/auditoria.csv`, logs simples `GET /api/v1/logs`.

---

## 45. Licença

MIT — Acessilia UFG.

---

## 46. Contatos

Acessilia UFG • INF • LaMCAD. Jhonata Fernandes Cordeiro (jhonata192).
