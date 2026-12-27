-- Schema v58: users and reports in the admin dashboard (docs/admin/DASHBOARD.md, PR 10).
-- A blocked account (suspended_at set) cannot sign in, and its signed-in devices are signed
-- out. A chat report records who handled it, when and how.
ALTER TABLE users ADD COLUMN suspended_at DATETIME NULL DEFAULT NULL;
ALTER TABLE users ADD COLUMN suspended_reason VARCHAR(300) NULL DEFAULT NULL;
ALTER TABLE user_reports ADD COLUMN handled_by INT NULL DEFAULT NULL;
ALTER TABLE user_reports ADD COLUMN handled_at DATETIME NULL DEFAULT NULL;
ALTER TABLE user_reports ADD COLUMN handled_note VARCHAR(300) NULL DEFAULT NULL;
CREATE INDEX idx_admin_log_user ON admin_log (user_id, created_at);
