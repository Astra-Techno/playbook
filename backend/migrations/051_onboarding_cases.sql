-- Additive (schema v44, onboarding plan PR 2): cases, executive grants, audit.
-- A case holds a venue's setup until its owner confirms it on their own phone.
CREATE TABLE IF NOT EXISTS onboarding_agents (
  user_id    INT NOT NULL PRIMARY KEY,
  active     TINYINT(1) NOT NULL DEFAULT 1,
  added_by   INT NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS onboarding_cases (
  id                   INT AUTO_INCREMENT PRIMARY KEY,
  source               VARCHAR(20) NOT NULL DEFAULT 'assisted',
  place_id             INT NULL DEFAULT NULL,
  assigned_user_id     INT NULL DEFAULT NULL,
  intended_owner_phone VARCHAR(20) NOT NULL,
  owner_id             INT NULL DEFAULT NULL,
  court_id             INT NULL DEFAULT NULL,
  lead_stage           VARCHAR(30) NOT NULL DEFAULT 'draft',
  draft_json           MEDIUMTEXT NULL,
  revision             INT NOT NULL DEFAULT 1,
  next_follow_up_at    DATETIME NULL DEFAULT NULL,
  accepted_at          DATETIME NULL DEFAULT NULL,
  cancelled_at         DATETIME NULL DEFAULT NULL,
  created_by           INT NOT NULL,
  created_at           DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at           DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_onb_cases_assigned (assigned_user_id, lead_stage),
  INDEX idx_onb_cases_phone (intended_owner_phone),
  INDEX idx_onb_cases_court (court_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS onboarding_grants (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  case_id     INT NOT NULL,
  user_id     INT NOT NULL,
  permissions VARCHAR(100) NOT NULL DEFAULT 'setup,members',
  granted_by  INT NOT NULL,
  expires_at  DATETIME NOT NULL,
  revoked_at  DATETIME NULL DEFAULT NULL,
  created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_onb_grants_case (case_id, user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS onboarding_events (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  case_id     INT NOT NULL,
  actor_id    INT NOT NULL,
  event       VARCHAR(60) NOT NULL,
  revision    INT NOT NULL DEFAULT 0,
  changes     TEXT NULL,
  occurred_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_onb_events_case (case_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
