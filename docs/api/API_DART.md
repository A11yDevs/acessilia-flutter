# API Dart (SDUI / Fastify) — Acessilia Gestor

Documentação completa da API REST do **Acessilia Gestor** (painel institucional de acessibilidade acadêmica).

> **Base URL:** `http://localhost:8081` (local) | `https://www.acessilia3.inf.ufg.br/app/api/v1/...` (prod)
> **Auth:** Cookie HTTP-only `acessilia_session`, suporte Argon2id; header `Authorization: Bearer <token>`
> **CSRF:** Token `_csrf` obrigatório em formulários/mutações via navegador
> **Rate limit:** Proteção contra força bruta nos endpoints de autenticação e consulta
> **Pagination:** `?limit=100&offset=0` (default 100, máximo 1000)
> **Responses:** JSON envelope `{success, data?, error?, message?}`; erros: 400 (validação), 401 (auth), 403 (perm), 404 (não encontrado), 422 (unprocessable), 429 (rate limit), 500 (server)

---

## 1. Autenticação e Sessão

| Método | Path | Carga | Parâmetros | Respostas |
|--------|------|-------|------------|-----------|
| POST | `/api/v1/actions/login` | JSON `{email, password}` | `Content-Type: application/json` | 200 → `{ok:true, userId, userName, role, message}`<br>401 → credenciais inválidas<br>429 → bloqueio temporário |
| POST | `/api/v1/auth/login` | JSON `{email, password}` | JSON body | 200 → `{ok:true, email, userId, userName, role, message}`<br>401 → e-mail/senha inválidos |
| GET | `/api/v1/auth/me` | Query `userId` | `?userId=default` | 200 → `{userId, name, email, role}` |

### Feedback (POST `/api/v1/actions/submit`)

```json
{
  "name": "string",
  "message": "string",
  "highContrast": boolean?
}
```

Resposta 200:

```json
{ "ok": true, "received": { "name", "message", ... }, "message": "Obrigado...\\n" }
```

---

## 2. Usuários & Preferências

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/usuarios` | Lista usuários (query `userId` ou Bearer token) |
| POST | `/api/v1/usuarios` | Criar usuário com `roleCodes` |
| GET | `/api/v1/usuarios/preferencias` | Preferências (`fontSize`, `contrastMode`, `dyslexiaFont`) — query `userId` |
| POST | `/api/v1/usuarios/preferencias` | Salvar preferências |

### Preferências (GET/POST `/api/v1/usuarios/preferencias`)

```json
{
  "contrastMode": "normal" | "high" | "slate",
  "fontSize": 16,
  "dyslexiaFont": false,
  "preferredDownloadFormat": "HTML"
}
```

> **Atenção:** o campo de contraste é `contrastMode` (string), **não** `highContrast` (boolean). O template da tela de preferências usa `contrastMode == 'high'` para o switch.

---

## 3. Materiais & TTS Chunks

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/materials` | Lista materiais → `{"materials":[...]}` |
| POST | `/api/v1/materials` | Upload material (PDF/DOCX/PPTX/TXT/PNG/JPG), cria versão `v1(ORIGINAL)`, dispara processamento assíncrono |
| GET | `/api/v1/materials/<id>` | Detalhe do material → `{materialId, title, description, status, htmlContent}` |
| GET | `/api/v1/materials/<id>/download` | Download acessível: `format=html|txt|docx|pdf_ua|mp3|zip` → `{materialId, format, contentType, body}` |
| GET | `/api/v1/materials/<id>/tts/chunks` | Chunks de áudio TTS → `{materialId, totalChunks, chunks, voices}` |
| GET | `/api/v1/materials/<id>/versions` | Versões do material |
| POST | `/api/v1/materials/<id>/versions` | Criar nova versão |

---

## 4. Acadêmico (Cursos, Classes, Matrículas, Disciplinas)

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/academic/courses` | Cursos → `{"courses":[...]}` |
| POST | `/api/v1/academic/courses` | Criar curso |
| GET | `/api/v1/academic/subjects` | Disciplinas → `{"subjects":[...]}` |
| POST | `/api/v1/academic/subjects` | Criar disciplina |
| GET | `/api/v1/academic/classes` | Classes → `{"classes":[...]}` |
| POST | `/api/v1/academic/classes` | Criar classe |
| POST | `/api/v1/academic/enroll` | Registrar matrícula |
| GET | `/api/v1/academic/enrollments` | Matrículas → `{"enrollments":[...]}` |

### Permissões para endpoints acadêmicos

- `course_manage` — cursos e classes (gerenciar)
- `user_access` — leitura de matrículas do usuário
- `material_access` — leitura de materiais
- `review_access` — leitura de reviews
- `certificate_access` — leitura de certificados

> **Nota:** ADMIN e GESTOR recebem automaticamente `user_access`, `material_access`, `review_access`, `certificate_access` além das permissões de gerenciamento, para que as telas das listas carreguem sem 403.

---

## 5. Revisões

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/reviews` | Avaliar material (materialId, userId, comment, rating) |
| GET | `/api/v1/reviews` | Lista de revisões → `{"reviews":[...]}` (permissão `review_access`) |

---

## 6. Certificados

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/certificates` | Emitir certificado → `{userId, materialId, ...}` |
| GET | `/api/v1/certificates` | Lista certificados → `{"certificates":[...]}` (permissão `certificate_access`) |

---

## 7. Requisições de Acessibilidade

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/accessibility-requests` | Submeter requisição de acessibilidade |
| GET | `/api/v1/accessibility-requests` | Lista → `{"accessibilityRequests":[...]}` |

> **Atenção:** o path usa **hífen** (`accessibility-requests`), não underscore. `/api/v1/accessibility_requests` retorna `Route not found`.

---

## 8. Notificações (SSE)

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/notifications/stream` | Stream SSE (PROCESSING_PROGRESS, MATERIAL_UPDATED, heartbeat 30s) |

---

## 9. Webhooks (bot-acess)

| Método | Path | Descrição |
|--------|------|-----------|
| POST | `/api/v1/webhooks/bot-acess` | Processamento (job_id, status, processed_document_url, confidence_score) |

---

## 10. Audit Logs e Relatórios

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/audit-logs` | Logs auditáveis (limit default 100, offset default 0) |
| GET | `/api/v1/logs` | Todos os logs (não paginados) → `{"logs":[...]}` |
| GET | `/api/v1/admin/auditoria.csv` | Export CSV LBI (`userId;action;timestamp;details`), requer Bearer + `auditoria.visualizar` |

---

## 11. Sistema & Config

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/system-config` | Configuração do sistema |
| POST | `/api/v1/admin/system-config` | Atualizar config |

---

## 12. Roles & Permissions

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/roles` | Roles |
| GET | `/api/v1/admin/permissions` | Permissões por módulo |
| GET | `/api/v1/admin/role-permissions` | Mapa role→permission |
| POST | `/api/v1/admin/role-permissions` | Atribuir role→permission |
| DELETE | `/api/v1/admin/role-permissions` | Revogar |

---

## 13. Usuários Admin

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/users` | Usuários admin |
| POST | `/api/v1/admin/users` | Criar admin (`registrationNumber`, `roleCodes`) |
| GET | `/api/v1/admin/user-roles` | Roles do usuário alvo |
| POST | `/api/v1/admin/user-roles` | Atribuir role |
| DELETE | `/api/v1/admin/user-roles` | Remover role |

---

## 14. Administração Institucional

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/institutions` | Instituições |
| POST | `/api/v1/admin/institutions` | Criar instituição |
| GET | `/api/v1/admin/campuses` | Campi |
| POST | `/api/v1/admin/campuses` | Criar campus |
| GET | `/api/v1/admin/departments` | Departamentos |
| POST | `/api/v1/admin/departments` | Criar departamento |
| GET | `/api/v1/admin/academic-periods` | Períodos acadêmicos |
| POST | `/api/v1/admin/academic-periods` | Criar período |

---

## 15. Telas SDUI (RFW)

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/screens/<screenId>` | Retorna payload do screen → `{screenId, title, rfwtxt, initialData}` |

### screenIds disponíveis

`home`, `dashboard`, `preferences`, `materials`, `material_detail`, `tts_player`, `login`, `details`, `form`, `courses`, `course_detail`, `classes`, `enrollments`, `reviews`, `certificates`, `certificate_detail`, `accessibility_requests`, `notifications`, `admin_institutions`, `admin_campuses`, `admin_departments`, `admin_academic_periods`, `admin_roles`, `admin_permissions`, `admin_users`, `admin_user_roles`, `admin_audit`, `admin_processing_jobs`, `admin_backups`, `admin_system_config`.

---

## 16. Health

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/health` | Status, commit hash, build time |
| GET | `/healthz` | Health check operacional |

---

## 17. Backups & Jobs

| Método | Path | Descrição |
|--------|------|-----------|
| GET | `/api/v1/admin/backups` | Listar backups |
| POST | `/api/v1/admin/backups` | Iniciar backup manual |
| GET | `/api/v1/admin/processing-jobs` | Jobs de processamento |

---

## 18. Segurança

- **Criptografia:** Argon2id
- **Proteção IDOR:** escopo por turma/matrícula; verificação de permissão em cada rota
- **Último Admin:** impede remoção do último administrador
- **Headers:** `Content-Security-Policy`, `X-Frame-Options`, `Referrer-Policy`
- **CSRF:** token `_csrf` obrigatório em formulários/mutações via navegador
- **Rate Limiting:** proteção contra força bruta em `/login`, `/auth/*`

---

## 19. WCAG Conformidade

- Todos os layouts têm `role=alert`, `aria-live=assertive`, modais com `aria-invalid`, `aria-describedby`, foco automático, preservação de valores
- Testes WCAG 3.3.1 e 3.3.3 passando

---

## 20. Cache Headers

Todos os endpoints retornam `Content-Type: application/json; charset=utf-8`, `Cache-Control: no-cache`, `Connection: keep-alive`.

---

## 21. Licença

MIT — Acessilia UFG.

---

## 22. Contatos

Acessilia UFG • INF • LaMCAD. Jhonata Fernandes Cordeiro (jhonata192).
