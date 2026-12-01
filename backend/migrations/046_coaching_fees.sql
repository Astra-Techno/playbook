-- Additive. A coaching class can have a fee, paid at the class; the desk marks each player's fee paid.
SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'coaching_sessions') = 1
      AND (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'coaching_sessions' AND COLUMN_NAME = 'fee') = 0,
    'ALTER TABLE coaching_sessions ADD COLUMN fee DECIMAL(10,2) NOT NULL DEFAULT 0',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;

SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'coaching_enrollments') = 1
      AND (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'coaching_enrollments' AND COLUMN_NAME = 'fee_amount') = 0,
    'ALTER TABLE coaching_enrollments ADD COLUMN fee_amount DECIMAL(10,2) NOT NULL DEFAULT 0, ADD COLUMN paid_method VARCHAR(20) NULL DEFAULT NULL, ADD COLUMN paid_at DATETIME NULL DEFAULT NULL',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;
