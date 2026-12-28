-- Migração 009: status SUPERADA em reviews.
-- Revisão cuja versão foi superada por reprocessamento do Core
-- durante a revisão é encerrada como SUPERADA, sem publicar nem
-- reprovar o material (a versão nova volta à fila). O CHECK da
-- 001 não aceitava o valor, então a tabela é recriada (mesmo
-- padrão da 004 para materials).
PRAGMA foreign_keys=OFF;

CREATE TABLE IF NOT EXISTS reviews_new (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    material_version_id INTEGER NOT NULL REFERENCES material_versions(id) ON DELETE CASCADE,
    reviewer_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    status TEXT NOT NULL DEFAULT 'EM_ANDAMENTO' CHECK (status IN ('EM_ANDAMENTO', 'APROVADO', 'REPROVADO', 'CORRECAO_SOLICITADA', 'SUPERADA')),
    general_notes TEXT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    finished_at TEXT NULL
);

INSERT INTO reviews_new (id, material_version_id, reviewer_user_id, status, general_notes, created_at, finished_at)
SELECT id, material_version_id, reviewer_user_id, status, general_notes, created_at, finished_at
FROM reviews;

DROP TABLE reviews;
ALTER TABLE reviews_new RENAME TO reviews;

CREATE INDEX IF NOT EXISTS idx_reviews_version ON reviews(material_version_id);
CREATE INDEX IF NOT EXISTS idx_reviews_reviewer ON reviews(reviewer_user_id);

PRAGMA foreign_keys=ON;
