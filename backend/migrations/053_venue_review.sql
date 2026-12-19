-- Additive (schema v46, onboarding plan PR 5): admin review and going public.
-- approved_fingerprint records the venue exactly as approved (owner, name, address, pin,
-- courts); if it changes before the owner goes public, the venue goes back for review.
ALTER TABLE courts ADD COLUMN review_note TEXT NULL;
ALTER TABLE courts ADD COLUMN approved_fingerprint CHAR(64) NULL DEFAULT NULL;
ALTER TABLE courts ADD COLUMN setup_confirmed_at DATETIME NULL DEFAULT NULL;
