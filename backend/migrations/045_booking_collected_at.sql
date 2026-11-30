-- Additive. When a pay-at-venue or walk-in booking was paid at the desk (cash or UPI), for Earnings.
SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'bookings' AND COLUMN_NAME = 'collected_at') = 0,
    'ALTER TABLE bookings ADD COLUMN collected_at DATETIME NULL DEFAULT NULL',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;
