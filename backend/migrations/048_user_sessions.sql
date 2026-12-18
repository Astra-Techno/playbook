-- Additive. One sign-in token per device, so signing in on a second phone
-- no longer logs out the first. users.auth_token stays as a fallback for
-- tokens issued before this table existed.
CREATE TABLE IF NOT EXISTS user_sessions (
  id           INT AUTO_INCREMENT PRIMARY KEY,
  user_id      INT NOT NULL,
  token        CHAR(64) NOT NULL,
  created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_used_at DATETIME NULL DEFAULT NULL,
  UNIQUE KEY uq_user_sessions_token (token),
  INDEX idx_user_sessions_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
