-- Schema v57: the admin dashboard (docs/admin/DASHBOARD.md).
-- admin_log keeps every change an admin or admin staff member makes: who, which business or
-- user, what, when. users.admin_permissions lists what an admin staff member may do
-- (comma separated, see AdminAccess::PERMISSIONS); full admins have role 'admin' and need none.
CREATE TABLE IF NOT EXISTS admin_log (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    admin_id INT NOT NULL,
    action VARCHAR(40) NOT NULL,
    court_id INT NULL DEFAULT NULL,
    user_id INT NULL DEFAULT NULL,
    detail VARCHAR(1000) NULL DEFAULT NULL,
    created_at DATETIME NOT NULL,
    INDEX idx_admin_log_court (court_id, created_at),
    INDEX idx_admin_log_admin (admin_id, created_at),
    INDEX idx_admin_log_time (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

ALTER TABLE users ADD COLUMN admin_permissions VARCHAR(200) NULL DEFAULT NULL;
