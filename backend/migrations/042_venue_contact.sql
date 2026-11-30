-- Additive. Venue page: a landmark ("Near the bus stand") and a phone players can call or WhatsApp.
SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'courts' AND COLUMN_NAME = 'landmark') = 0,
    'ALTER TABLE courts ADD COLUMN landmark VARCHAR(160) NULL DEFAULT NULL, ADD COLUMN contact_phone VARCHAR(20) NULL DEFAULT NULL',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;
