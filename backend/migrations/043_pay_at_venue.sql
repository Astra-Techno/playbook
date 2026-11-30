-- Additive. A venue can let players book now and pay at the venue (cash or UPI at the desk).
SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'courts' AND COLUMN_NAME = 'pay_at_venue') = 0,
    'ALTER TABLE courts ADD COLUMN pay_at_venue TINYINT(1) NOT NULL DEFAULT 0',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;
