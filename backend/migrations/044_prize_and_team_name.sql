-- Additive. Events show a prize line; a doubles or team entry can carry a team name.
SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tournaments' AND COLUMN_NAME = 'prize') = 0,
    'ALTER TABLE tournaments ADD COLUMN prize VARCHAR(160) NULL DEFAULT NULL',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;

SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'tournament_registrations' AND COLUMN_NAME = 'team_name') = 0,
    'ALTER TABLE tournament_registrations ADD COLUMN team_name VARCHAR(80) NULL DEFAULT NULL',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;
