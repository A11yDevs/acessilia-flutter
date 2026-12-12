-- Migração 006: Tabela de certificados de acessibilidade
CREATE TABLE IF NOT EXISTS certificates (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    material_id INTEGER NOT NULL REFERENCES materials(id) ON DELETE RESTRICT,
    material_version_id INTEGER NOT NULL REFERENCES material_versions(id) ON DELETE RESTRICT,
    review_id INTEGER NOT NULL REFERENCES reviews(id) ON DELETE RESTRICT,
    reviewer_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    certificate_hash TEXT NOT NULL UNIQUE,
    qr_code_url TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'EMITIDO' CHECK (status IN ('EMITIDO', 'VALIDO', 'REVOGADO', 'EXPIRADO')),
    issued_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at TEXT NULL,
    compliance_metadata TEXT NULL,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_certificates_material ON certificates(material_id);
CREATE INDEX IF NOT EXISTS idx_certificates_hash ON certificates(certificate_hash);
CREATE INDEX IF NOT EXISTS idx_certificates_status ON certificates(status);
