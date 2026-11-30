-- Additive. Owner batch D: events beyond tournaments (runs, camps, trials) with a description and a place,
-- and entry classes whose fee is collected at the event (the organiser confirms the entry once paid).
SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tournaments' AND COLUMN_NAME = 'kind') = 0,
    'ALTER TABLE tournaments ADD COLUMN kind VARCHAR(20) NOT NULL DEFAULT ''tournament'', ADD COLUMN description TEXT NULL, ADD COLUMN place VARCHAR(160) NULL, ADD COLUMN lat DECIMAL(10,7) NULL, ADD COLUMN lng DECIMAL(10,7) NULL, ADD INDEX idx_tournament_listing (status, visibility, start_time)',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;

SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tournament_categories' AND COLUMN_NAME = 'pay_at_event') = 0,
    'ALTER TABLE tournament_categories ADD COLUMN pay_at_event TINYINT(1) NOT NULL DEFAULT 0',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;
