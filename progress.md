# Progress

## Session: Porting completo — Acessilia Flutter vs Acessilia UFG

### 2026-12-05 — Session Start

#### Completed
- [x] Analyzed old repo structure (`/c/Users/fjhon/acessilia-ufg`)
  - Node.js/Fastify + SQLite + EJS
  - 719 files total (excluding .git, node_modules)
  - 4 migrations (001 institutional/RBAC/users, 002 alt-texts/feedback, 003 material status FALHA_PROCESSAMENTO, 004 job_token)
  - 7 services: academic, auth, backup, certificate, material, piper-tts, processed-document
  - Routes: 12 API routes, 10 web route files

- [x] Analyzed new repo structure (`C:/Users/fjhon/acessilia-flutter`)
  - Dart Shelf + RFW/SDUI + SQLite
  - 277 files total (excluding build, .dart_tool, .git, node_modules)
  - 58 API endpoints documented
  - 30+ RFW screens
  - 16/16 tests passing, dart analyze clean

- [x] Created task_plan.md with 8 phases:
  1. Requirements & Discovery (complete)
  2. Planning & Structure (pending)
  3. Data Layer (pending)
  4. Auth + Security Layer (pending)
  5. Core API Endpoints (pending)
  6. SDUI Templates + Frontend (pending)
  7. Testing & Verification (pending)
  8. Delivery (pending)

- [x] Created findings.md documenting:
  - Complete database schema mapping (institutions, campuses, departments, courses, subjects, course_subjects, material_versions, material_alt_texts, material_feedbacks, processing_jobs, audit_logs, users, user_roles, user_permissions)
  - Auth logic (Argon2id, failed attempts, locked_until, status)
  - Material statuses (12 states)
  - 58 API endpoints documented
  - Data seed info

- [x] Created progress.md for session tracking

#### Key Gaps Identified
1. **Auth migration**: Node form+CSRF+session → Dart Bearer token+cookie (needs Argon2id Dart lib)
2. **Views HTML**: Old has EJS views; new is 100% SDUI/RFW — need templates for turmas detail, material detail, certificates public
3. **Academic granular**: Old has turmas/:id/detalhes, professores, alunos add/remove; new has basic classes/enrollments
4. **Material operations**: Old has alt-texts, feedback, diff, bulk; new has download/tts/versions
5. **Monitoring**: Old has monitoramento/backup; new has admin/backups
6. **Certificates public page**: Old has /certificados/:hash (public); new has API list/emit

#### Next Steps
- Phase 2: Map each table to Dart Drift models
- Phase 3: Implement repositories in Dart
- Phase 4: Port auth with Argon2id
- Phase 5: Port all remaining API endpoints
- Phase 6: Adjust SDUI templates for new endpoints
- Phase 7: Test all endpoints + build APK/Windows/web
- Phase 8: Commit, push, release

#### Errors
- None yet.

#### Notes
- Old repo clone: `/c/Users/fjhon/acessilia-ufg`
- New repo: `C:/Users/fjhon/acessilia-flutter`
- Base URL prod: `https://www.acessilia3.inf.ufg.br/app/api/v1/...`
- Port local: 8081