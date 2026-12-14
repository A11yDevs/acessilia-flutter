-- ============================================================================
-- MIGRAÇÃO 003: CORREÇÃO DE CÓDIGOS DE ROLES (PT-BR → EN/DART)
-- ============================================================================
-- Problema: Banco de produção usa códigos em português (ADMINISTRADOR, PROFESSOR,
-- REVISOR, ALUNO) mas o código Dart espera códigos em inglês (ADMIN, DOCENTE,
-- REVISORA, GESTOR, DISCENTE). Isso quebra todas as verificações de permissão.
-- Esta migração atualiza os códigos existentes e adiciona roles faltantes.
-- ============================================================================

-- 1. Atualizar códigos de roles existentes para corresponder ao que o Dart espera
UPDATE roles SET code = 'ADMIN' WHERE code = 'ADMINISTRADOR';
UPDATE roles SET code = 'DOCENTE' WHERE code = 'PROFESSOR';
UPDATE roles SET code = 'REVISORA' WHERE code = 'REVISOR';
UPDATE roles SET code = 'DISCENTE' WHERE code = 'ALUNO';

-- 2. Inserir role GESTOR se não existir (role de gestor de acessibilidade)
INSERT OR IGNORE INTO roles (code, name, description, is_system, created_at)
VALUES (
    'GESTOR',
    'Gestor de Acessibilidade',
    'Gestor responsável pela gestão de acessibilidade institucional',
    1,
    CURRENT_TIMESTAMP
);

-- 3. Atualizar permissões para GESTOR (copiar de ADMIN mas sem user_manage se necessário)
-- Primeiro, garantir que as permissões existam
INSERT OR IGNORE INTO permissions (code, name, description, module, created_at) VALUES
    ('user_manage', 'Gerenciar Usuários', 'Criar, editar e remover usuários', 'admin', CURRENT_TIMESTAMP),
    ('course_manage', 'Gerenciar Cursos', 'Criar, editar e remover cursos', 'academic', CURRENT_TIMESTAMP),
    ('material_manage', 'Gerenciar Materiais', 'Criar, editar e remover materiais', 'materials', CURRENT_TIMESTAMP),
    ('review_manage', 'Gerenciar Revisões', 'Criar, editar e remover revisões', 'reviews', CURRENT_TIMESTAMP),
    ('certificate_manage', 'Gerenciar Certificados', 'Criar, editar e remover certificados', 'certificates', CURRENT_TIMESTAMP),
    ('audit_logs', 'Visualizar Logs de Auditoria', 'Acessar logs de auditoria do sistema', 'admin', CURRENT_TIMESTAMP),
    ('admin_access', 'Acesso Administrativo', 'Acesso a endpoints administrativos', 'admin', CURRENT_TIMESTAMP),
    ('user_access', 'Acesso a Usuários', 'Visualizar informações de usuários', 'users', CURRENT_TIMESTAMP),
    ('material_access', 'Acesso a Materiais', 'Visualizar e baixar materiais', 'materials', CURRENT_TIMESTAMP),
    ('review_access', 'Acesso a Revisões', 'Visualizar e participar de revisões', 'reviews', CURRENT_TIMESTAMP),
    ('certificate_access', 'Acesso a Certificados', 'Visualizar e emitir certificados', 'certificates', CURRENT_TIMESTAMP);

-- 4. Associar permissões ao role GESTOR
INSERT OR IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r, permissions p
WHERE r.code = 'GESTOR' AND p.code IN (
    'user_manage', 'course_manage', 'material_manage', 'review_manage',
    'certificate_manage', 'audit_logs', 'admin_access', 'user_access',
    'material_access', 'review_access', 'certificate_access'
);

-- 5. Associar permissões ao role ADMIN (garantir que tenha todas)
INSERT OR IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r, permissions p
WHERE r.code = 'ADMIN' AND p.code IN (
    'user_manage', 'course_manage', 'material_manage', 'review_manage',
    'certificate_manage', 'audit_logs', 'admin_access', 'user_access',
    'material_access', 'review_access', 'certificate_access'
);

-- 6. Associar permissões ao role DOCENTE
INSERT OR IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r, permissions p
WHERE r.code = 'DOCENTE' AND p.code IN (
    'user_access', 'material_access', 'review_access', 'certificate_access', 'audit_logs'
);

-- 7. Associar permissões ao role REVISORA
INSERT OR IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r, permissions p
WHERE r.code = 'REVISORA' AND p.code IN (
    'user_access', 'material_access', 'review_access', 'certificate_access', 'audit_logs', 'user_manage'
);

-- 8. Associar permissões ao role DISCENTE
INSERT OR IGNORE INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r, permissions p
WHERE r.code = 'DISCENTE' AND p.code IN (
    'user_access', 'material_access', 'review_access', 'certificate_access', 'audit_logs'
);

-- 9. Atualizar descrições dos roles para padronização
UPDATE roles SET description = 'Administrador do sistema' WHERE code = 'ADMIN';
UPDATE roles SET description = 'Docente' WHERE code = 'DOCENTE';
UPDATE roles SET description = 'Revisora de acessibilidade' WHERE code = 'REVISORA';
UPDATE roles SET description = 'Discente' WHERE code = 'DISCENTE';
UPDATE roles SET description = 'Gestor de acessibilidade' WHERE code = 'GESTOR';

-- 10. Marcar roles de sistema
UPDATE roles SET is_system = 1 WHERE code IN ('ADMIN', 'GESTOR', 'DOCENTE', 'REVISORA', 'DISCENTE');

-- ============================================================================
-- VERIFICAÇÃO: Execute após a migração para confirmar
-- ============================================================================
-- SELECT code, name, description, is_system FROM roles ORDER BY code;
-- SELECT r.code as role_code, p.code as permission_code
-- FROM role_permissions rp
-- JOIN roles r ON rp.role_id = r.id
-- JOIN permissions p ON rp.permission_id = p.id
-- ORDER BY r.code, p.code;