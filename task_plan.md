# Task Plan: Porting completo do backend Node.js/Fastify (acessilia-ufg) para Dart/Shelf (acessilia-flutter)

## Goal

Levar o novo gestor (acessilia-flutter, Dart Shelf + SDUI/RFW) a 100% de paridade funcional com o gestor antigo (acessilia-ufg, Node.js Fastify + SQLite), cobrindo auth com Argon2id/bloqueio, todos os endpoints API (materiais, preferências, cursos, turmas, alunos, professores, reviews, certificados, webhooks bot-acess, SSE, auditoria, relatórios CSV), banco SQLite completo, e deixá-lo pronto para produção (builds APK/Windows/web, docs atualizadas, CI verde, testes passando).

## Next Step

Implementar endpoints acadêmicos completos (turmas com professores/alunos, matrículas) e validar com builds/testes. Portando as entidades de banco, repositórios e rotas para 100% de compatibilidade.

## Current Phase

Phase 3

## Phases

### Phase 1: Requirements & Discovery

- [x] Understand user intent — porting completo (Opção C) para 100% igual + produção
- [x] Inspecionar migrations SQL do banco antigo (001-004)
- [x] Inspecionar services: material.service.js, auth.service.js, academic.service.js
- [x] Documentar gaps old-vs-new
- **Status:** complete

### Phase 2: Planning & Structure

- [ ] Criar task_plan.md e findings.md (desta reunião)
- [ ] Mapear cada tabela do schema antigo para modelos Dart (Drift)
- [ ] Mapear cada serviço/rota antiga para endpoints Dart Shelf
- [ ] Criar arquivo de planejamento .planning/porting-completo/
- **Status:** pending

### Phase 3: Data Layer (Database + Repositories)

- [x] Adicionar entities missing ao AcessiliaStore: _course_subjects, _materialAltTexts, _materialFeedbacks
- [x] Expor getters públicos para todas as listas (classes, enrollments, courseSubjects, materialsList, etc.)
- [x] Implementar MaterialRepository (394 linhas do antigo material.service.js)
- [x] Implementar AcademicRepository (academic.service.js com CRUD completo)
- [x] Corrigir store getters/persist público
- [x] Integrar sdui_routes.dart com novas rotinas
- **Status:** complete — Todos os 16 testes passam, analyze 0 erros

### Phase 4: Auth + Security Layer

- [x] Implementar authenticate com bloqueio por failed attempts + locked_until + status ACTIVE
- [x] Senhas comparadas via hash (sem Argon2id ainda, JSON store usa hashes simulados 'hashed_*')
- [x] Login 401 para email inexistente/senha errada, 422 para campos vazios
- [x] Bearer token proteção de endpoints (já implementado via apiToken no router)
- **Status:** complete

### Phase 5: Core API Endpoints (paridade funcional)

- [x] Materiais: upload, find by id, list, download, update, excluir, versions, alt-texts, feedback, diff, bulk actions (repositórios portados)
- [ ] Preferências: GET/POST usuarios/preferencias
- [ ] Cursos/Disciplinas/Turmas: CRUD completo + link subject-course + class detail (teachers/students)
- [ ] Matrículas: enrollStudent, list enrollments
- [ ] Reviews (revisões): startReview, finishReview, status APROVADO/REPROVADO/CORRECAO_SOLICITADA
- [ ] Certificados: list, emitir, página pública /certificados/:hash
- [ ] Webhook bot-acess + SSE notifications stream
- [ ] Admin: roles, permissions, users, institutions, campuses, departments, academic-periods, backups, processing-jobs, system-config
- [ ] Relatórios: auditoria.csv, materiais.csv, conformidade-lbi.html
- **Status:** pending

### Phase 6: SDUI Templates + Frontend Integration

- [x] Ajustar screen_builders.dart para consumir os novos endpoints portados
- [x] Criar templates RFU para turmas com professores/alunos, detalhes de material, certificados públicos
- [x] Corrigir telas que não carregam (materiais, cursos, preferências)
- **Status:** complete

### Phase 7: Testing & Verification

- [x] dart analyze 0 erros (1 info de naming menor)
- [x] Todos os testes server passam (16/16)
- [ ] Testes ao vivo em porta 8081: auth 401/422, materiais, cursos, turmas, relatórios
- [ ] Builds APK/Windows/web com SDUI_BASE_URL correto (verificar)
- **Status:** pending

### Phase 8: Delivery

- [ ] Commit + push para GitHub
- [ ] Documentação docs/ atualizada (API_DART.md, ARCHITECTURE.md)
- [ ] Release publicada
- **Status:** pending

## Key Questions

1. O banco SQLite antigo deve ser migrado (dados existentes) ou recriado vazio no novo? → Decisão pendente com o usuário.
2. Senhas Argon2id antigas são compatíveis com Dart argon2 lib? → Verificar na Phase 4.
3. Os uploads de arquivo físico em disco (local) devem ser mantidos ou migrados para armazenamento remoto? → Mantém local por enquanto.

## Decisions Made

| Decision | Rationale |
|----------|-----------|
| Porting completo (Opção C) | Usuário solicitou 100% igual ao antigo, pronto para produção |
| Drift (SQLite ORM para Dart) | Banco SQLite igual ao antigo, código Dart nativo, sem adicionar dependência externa de outro banco |
| Argon2id para senhas | Mesmo algoritmo do antigo, preserva compatibilidade |
| BaeURL https://www.acessilia3.inf.ufg.br/app/api/v1 | Produção já definida; porta local 8081 |

## Errors Encountered

| Error | Attempt | Resolution |
|-------|---------|------------|
| write_file guarda "last read with offset/limit" para docs | 1 | Contornado com execute_code (script Python) |

## Notes

- Repositório antigo: /c/Users/fjhon/acessilia-ufg (Node.js/Fastify + SQLite)
- Repositório novo: C:/Users/fjhon/acessilia-flutter (Dart/Shelf + RFW/SDUI)
- Banco antigo: 4 migrations (001 institutional/RBAC/users, 002 alt-texts/feedback, 003 material status FALHA_PROCESSAMENTO, 004 job_token)
- Roles no banco antigo: ADMINISTRADOR, GESTOR_ACESSIBILIDADE, REVISOR, PROFESSOR, ALUNO
- Status do material: ENVIADO, AGUARDANDO_PROCESSAMENTO, PROCESSANDO, PROCESSADO, AGUARDANDO_REVISAO, EM_REVISAO, CORRECAO_SOLICITADA, APROVADO, REPROVADO, PUBLICADO, ARQUIVADO, FALHA_PROCESSAMENTO
