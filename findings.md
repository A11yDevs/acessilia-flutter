# Findings

## Schema (migrations 001-004)

### Tabelas principais do banco antigo

| ID | Tabela | Descrição |
|----|--------|-----------|
| institutions | institutions | Instituições (id, code, name, trade_name, cnpj, status) |
| campuses | campuses | Campuses (id, institution_id, code, name, city, state, status) |
| departments | departments | Departamentos (id, campus_id, code, name, status) |
| courses | courses | Cursos (id, department_id, code, name, modality, duration_semesters, status) |
| subjects | subjects | Disciplinas/Catálogo (id, department_id, code, name, description, workload_hours, status) |
| course_subjects | course_subjects | Matriz Curricular (course_id, subject_id, recommended_semester, is_mandatory) |
| material_versions | (material_versions table via material.service) | Versões de material (id, material_id, version_number, storage_provider, storage_key, storage_path, original_filename, mimeType, fileSizeBytes, sha256_hash, version_type, uploaded_by_user_id) |
| material_alt_texts | material_alt_texts | Alt text reviews (id, material_version_id, image_url_or_path, ai_suggested_alt, human_reviewed_alt, status, reviewed_by_user_id, created_at, updated_at) |
| material_feedbacks | material_feedbacks | Feedback discente (id, material_id, student_user_id, issue_type, description, status, created_at, updated_at) |
| processing_jobs | (job table via bot-acess) | Jobs de processamento (idempotencyKey, materialVersionId, provider: 'bot-acess') |
| audit_logs | auditRepository.createLog calls | Logs de auditoria (userId, action, resource, resourceId, details) |
| user_roles / user_permissions | (repositories/user.repository.js) | Roles e permissões por usuário |

### Usuários
- `default` → Admin
- `admin` → Carlos Silva
- Role codes: ADMINISTRADOR, GESTOR_ACESSIBILIDADE, REVISOR, PROFESSOR, ALUNO

### Materiais
- `materials(id, subject_id, class_id, teacher_user_id, title, description, category, current_status, publish_at, created_at, updated_at)`
- `material_versions(id, material_id, version_number, storage_provider, storage_key, storage_path, original_filename, mimeType, fileSizeBytes, sha256_hash, version_type, uploaded_by_user_id)`
- `material_alt_texts`, `material_feedbacks`

### Materiais Statuses
ENVIADO → AGUARDANDO_PROCESSAMENTO → PROCESSANDO → PROCESSADO → AGUARDANDO_REVISAO → EM_REVISAO → CORRECAO_SOLICITADA → APROVADO → REPROVADO → PUBLICADO → ARQUIVADO → FALHA_PROCESSAMENTO

### Processos
- `processing_jobs(idempotencyKey, materialVersionId, provider: 'bot-acess')`
- `bulkUpdateStatus(materialIds, newStatus)` — ação em lote (APPROVE, REPROCESS)
- `createProcessingJob(idempotencyKey, materialVersionId, provider)`

### Relatórios CSV
- `/api/v1/admin/auditoria.csv` → header `userId;action;timestamp;details`, filename `relatorio_auditoria_YYYY-MM-DD.csv`, content-type text/csv

### Webhooks
- POST /api/v1/webhooks/bot-acess

### SSE Stream
- GET /api/v1/notifications/stream (heartbeat 30s)

### Backup
- POST /api/v1/admin/backups, GET /api/v1/admin/backups/:filename

### Notificações
- POST /api/v1/notifications/stream (SSE), emit notifications on events

### Academic
- Courses, Subjects, Classes, Enrollments, Subjects per Course, Turmas (alunos, professores, remover)

### Material Upload
- uploadMaterial({subjectId, classId, title, description, category, ...}) → cria material + version ORIGINAL + job bot-acess

### Auth
- authenticate(email, password) → userRepository.findByEmail(email.trim())
- verifyPassword(user.password_hash, password) — Argon2id
- UserRepository: findByEmail, getLoginSuccess, getUserPermissions, incrementFailedAttempts, updateLoginSuccess, isStudentInClass, listClassTeachers, listClassStudents, removeClassTeacher, removeClassStudent, assignTeacherToClass, isTeacherOfClass

### Roles & Permissões
- _seedRoles() → ADMIN e GESTOR ganham user_access, material_access, review_access, certificate_access
- Permissões de leitura para telas carregarem sem 403 (ADMINISTRADOR, GESTOR_ACESSIBILIDADE, REVISOR, PROFESSOR, ALUNO com condições)

## Endpoints API (58 rotas documentadas)

**GET:**
- /healthz, /health
- /api/v1/screens/<screenId>
- /api/v1/auth/me
- /api/v1/usuarios
- /api/v1/usuarios/preferencias
- /api/v1/academic/courses
- /api/v1/academic/subjects
- /api/v1/academic/classes
- /api/v1/academic/enroll
- /api/v1/academic/enrollments
- /api/v1/materials
- /api/v1/materials/<id>/tts/chunks
- /api/v1/materials/<id>
- /api/v1/materials/<id>/download
- /api/v1/materials/<id>/versions
- /api/v1/reviews
- /api/v1/reviews/:id/analise
- /api/v1/revisoes
- /api/v1/certificates
- /api/v1/certificates
- /api/v1/accessibility-requests
- /api/v1/webhooks/bot-acess
- /api/v1/admin/institutions
- /api/v1/admin/campuses
- /api/v1/admin/departments
- /api/v1/admin/academic-periods
- /api/v1/admin/roles
- /api/v1/admin/permissions
- /api/v1/admin/role-permissions
- /api/v1/admin/users
- /api/v1/admin/user-roles
- /api/v1/admin/audit-logs (limit 100/offset 0)
- /api/v1/logs
- /api/v1/admin/auditoria.csv
- /api/v1/admin/processing-jobs
- /api/v1/admin/backups
- /api/v1/admin/system-config
- /api/v1/notifications/stream
- GET /api/v1/monitoramento
- /api/v1/monitoramento/backup
- /api/v1/monitoramento/backups/:filename
- POST /api/v1/actions/submit
- POST /api/v1/actions/login
- POST /api/v1/auth/login
- POST /api/v1/actions/submit (webhooks?)
- GET/POST /api/v1/admin/processing-jobs
- etc.

## Dados Seed
- Materiais: id 1 "Introdução à Acessibilidade Digital", id 2 "Documentos Acessíveis na UFG" (2 materiais)
- Cursos: 0
- Classes: 0
- TTS chunks material 1: 3 chunks
- Usuários seed: default (Admin), admin (Carlos Silva)
