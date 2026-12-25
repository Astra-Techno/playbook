-- Schema v48: one booking profile for every place booked by the session (halls, farm
-- houses, studios). What differs by kind of business sits in `details` (JSON), checked
-- against BusinessCategory. hall_profiles (054) stays unused: nothing was stored in it.

CREATE TABLE IF NOT EXISTS booking_profiles (
  court_id          INT NOT NULL PRIMARY KEY,
  capacity          INT NULL DEFAULT NULL,
  details           LONGTEXT NULL,
  advance_percent   DECIMAL(5,2) NOT NULL DEFAULT 25.00,
  balance_due_days  INT NOT NULL DEFAULT 7,
  balance_online    TINYINT(1) NOT NULL DEFAULT 0,
  instant_booking   TINYINT(1) NOT NULL DEFAULT 0,
  updated_at        DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
