-- Additive (schema v43, onboarding plan PR 1). The API adds these on connect too;
-- 1060 (duplicate column) and 1061 (duplicate key) are harmless here.
-- Existing venues are classified live so public listings stay as they are (their
-- claim status and pause switch still apply). Only after that does 'draft' become
-- the default, so new venues start private.
ALTER TABLE courts ADD COLUMN publication_state VARCHAR(20) NULL DEFAULT NULL;
ALTER TABLE courts ADD COLUMN approved_revision INT NULL DEFAULT NULL;
ALTER TABLE courts ADD COLUMN published_at DATETIME NULL DEFAULT NULL;
ALTER TABLE courts ADD COLUMN suspended_at DATETIME NULL DEFAULT NULL;
UPDATE courts SET publication_state = 'live' WHERE publication_state IS NULL;
ALTER TABLE courts ALTER COLUMN publication_state SET DEFAULT 'draft';
ALTER TABLE courts ADD INDEX idx_courts_publication (publication_state);
