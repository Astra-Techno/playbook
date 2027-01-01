-- Schema v64. Once a business is listed, changes to its main details (name, location,
-- photos, description, contact number) wait for the KoCourt team. Prices, offers, the
-- calendar and opening hours still change at once. The business type cannot change.
CREATE TABLE IF NOT EXISTS court_change_requests (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    court_id    INT          NOT NULL,
    user_id     INT          NOT NULL,
    changes     JSON         NOT NULL,
    before_values JSON       NOT NULL,
    status      ENUM('pending', 'approved', 'rejected') NOT NULL DEFAULT 'pending',
    note        VARCHAR(255) NULL DEFAULT NULL,
    created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    decided_at  DATETIME     NULL DEFAULT NULL,
    decided_by  INT          NULL DEFAULT NULL,
    INDEX idx_change_court (court_id, status),
    INDEX idx_change_status (status, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- A gallery photo added after listing shows once the team approves it.
ALTER TABLE court_photos ADD COLUMN pending TINYINT(1) NOT NULL DEFAULT 0;
