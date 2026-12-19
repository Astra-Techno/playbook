-- Additive (schema v45, onboarding plan PR 4): bringing members over from the ledger.
-- Imported memberships carry source = 'import' and reminders_paused = 1, keep the ledger's
-- dates and never count as income. "Still owes" becomes an opening balance; a desk
-- collection against it is a row with collected_at, counted in that day's income.
CREATE TABLE IF NOT EXISTS import_batches (
  id           INT AUTO_INCREMENT PRIMARY KEY,
  case_id      INT NULL DEFAULT NULL,
  court_id     INT NULL DEFAULT NULL,
  kind         VARCHAR(20) NOT NULL DEFAULT 'members',
  status       VARCHAR(20) NOT NULL DEFAULT 'draft',
  revision     INT NOT NULL DEFAULT 1,
  plan_map     TEXT NULL,
  summary      TEXT NULL,
  created_by   INT NOT NULL,
  approved_by  INT NULL DEFAULT NULL,
  committed_at DATETIME NULL DEFAULT NULL,
  undone_at    DATETIME NULL DEFAULT NULL,
  created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_import_batches_case (case_id, kind),
  INDEX idx_import_batches_court (court_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS import_rows (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  batch_id    INT NOT NULL,
  row_no      INT NOT NULL,
  data_json   TEXT NOT NULL,
  fingerprint CHAR(64) NOT NULL,
  result      VARCHAR(20) NOT NULL DEFAULT 'draft',
  reasons     TEXT NULL,
  target_type VARCHAR(30) NULL DEFAULT NULL,
  target_id   INT NULL DEFAULT NULL,
  UNIQUE KEY uq_import_rows_row (batch_id, row_no),
  INDEX idx_import_rows_fingerprint (fingerprint)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS opening_balances (
  id              INT AUTO_INCREMENT PRIMARY KEY,
  court_id        INT NOT NULL,
  user_id         INT NOT NULL,
  subscription_id INT NULL DEFAULT NULL,
  source_row_id   INT NULL DEFAULT NULL,
  kind            VARCHAR(20) NOT NULL,
  amount_paise    INT NOT NULL,
  method          VARCHAR(20) NULL DEFAULT NULL,
  collected_at    DATETIME NULL DEFAULT NULL,
  collected_by    INT NULL DEFAULT NULL,
  as_of           DATE NOT NULL,
  reversal_of     INT NULL DEFAULT NULL,
  created_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_opening_balances_row (source_row_id),
  INDEX idx_opening_balances_member (court_id, user_id),
  INDEX idx_opening_balances_collected (court_id, collected_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

ALTER TABLE user_subscriptions ADD COLUMN source VARCHAR(10) NULL DEFAULT NULL;
ALTER TABLE user_subscriptions ADD COLUMN import_row_id INT NULL DEFAULT NULL;
ALTER TABLE user_subscriptions ADD COLUMN reminders_paused TINYINT(1) NOT NULL DEFAULT 0;
ALTER TABLE user_subscriptions ADD COLUMN imported_paid_paise INT NULL DEFAULT NULL;
ALTER TABLE user_subscriptions ADD COLUMN imported_paid_on DATE NULL DEFAULT NULL;
ALTER TABLE user_subscriptions ADD COLUMN agreed_paise INT NULL DEFAULT NULL;
ALTER TABLE users ADD COLUMN placeholder_court_id INT NULL DEFAULT NULL;
ALTER TABLE courts ADD COLUMN import_reminders_on TINYINT(1) NOT NULL DEFAULT 0;
