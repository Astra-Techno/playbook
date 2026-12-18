-- Additive. A membership sold at the desk records the amount taken and how (cash or UPI),
-- so the venue report's Collected and the desk takings include it. Never part of payouts.
SET @sql = (
  SELECT IF(
    (SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'user_subscriptions') = 1
      AND (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'user_subscriptions' AND COLUMN_NAME = 'desk_amount') = 0,
    'ALTER TABLE user_subscriptions ADD COLUMN desk_amount DECIMAL(10,2) NULL DEFAULT NULL, ADD COLUMN desk_method VARCHAR(20) NULL DEFAULT NULL, ADD COLUMN desk_collected_at DATETIME NULL DEFAULT NULL',
    'SET @kocourt_skip = 1'
  )
);
PREPARE kocourt_stmt FROM @sql;
EXECUTE kocourt_stmt;
DEALLOCATE PREPARE kocourt_stmt;
