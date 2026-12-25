-- Migração 008: régua de leitura nas preferências de UI.
-- O cliente já envia `readingRuler` no submit de preferências e a tela
-- SDUI de preferências expõe o interruptor; sem a coluna o valor era
-- descartado e a tela sempre reabria com a régua desligada.
ALTER TABLE user_ui_preferences
    ADD COLUMN reading_ruler INTEGER NOT NULL DEFAULT 0
    CHECK (reading_ruler IN (0, 1));
