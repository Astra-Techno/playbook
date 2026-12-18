-- Additive. Players can block and report each other from chat.
CREATE TABLE IF NOT EXISTS user_blocks (
  id         INT AUTO_INCREMENT PRIMARY KEY,
  blocker_id INT NOT NULL,
  blocked_id INT NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_user_blocks (blocker_id, blocked_id),
  INDEX idx_user_blocks_blocked (blocked_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS user_reports (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  reporter_id INT NOT NULL,
  reported_id INT NOT NULL,
  group_id    INT NULL DEFAULT NULL,
  reason      VARCHAR(20) NOT NULL,
  details     VARCHAR(500) NULL DEFAULT NULL,
  status      VARCHAR(20) NOT NULL DEFAULT 'open',
  created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_user_reports_reported (reported_id),
  INDEX idx_user_reports_status (status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
