-- Additive (schema v47, day booking PR 1): mahals and halls booked by the session.
-- See docs/day-booking/DESIGN.md. Nothing reads these until a venue has category 'hall'.

-- Which kind of business a venue is. Every existing venue stays 'sports'.
ALTER TABLE courts ADD COLUMN category VARCHAR(20) NOT NULL DEFAULT 'sports';
ALTER TABLE courts ADD INDEX idx_courts_category (category);

-- A session booking is its own booking type, with the event it is for.
-- The full list of booking types: these files run again on each schema bump, so a shorter list would fail on later types.
ALTER TABLE bookings MODIFY type ENUM('hourly', 'subscription', 'day', 'appointment', 'visit') NOT NULL;
ALTER TABLE bookings ADD COLUMN event_type VARCHAR(30) NULL DEFAULT NULL;
ALTER TABLE bookings ADD COLUMN guests INT NULL DEFAULT NULL;
ALTER TABLE bookings ADD COLUMN enquiry_id INT NULL DEFAULT NULL;

-- A balance payment settles an existing day booking.
ALTER TABLE payments MODIFY type ENUM('booking','subscription','tournament','balance') NOT NULL DEFAULT 'booking';

-- Facts players filter on, and how the venue takes money. One row per hall venue.
CREATE TABLE IF NOT EXISTS hall_profiles (
  court_id          INT NOT NULL PRIMARY KEY,
  seating_capacity  INT NOT NULL,
  dining_capacity   INT NULL DEFAULT NULL,
  ac                VARCHAR(10) NOT NULL DEFAULT 'none',
  rooms             INT NOT NULL DEFAULT 0,
  parking_cars      INT NULL DEFAULT NULL,
  generator_backup  TINYINT(1) NOT NULL DEFAULT 0,
  own_catering      VARCHAR(12) NOT NULL DEFAULT 'optional',
  outside_catering  TINYINT(1) NOT NULL DEFAULT 1,
  veg_only          TINYINT(1) NOT NULL DEFAULT 0,
  decoration        VARCHAR(12) NOT NULL DEFAULT 'allowed',
  advance_percent   DECIMAL(5,2) NOT NULL DEFAULT 25.00,
  balance_due_days  INT NOT NULL DEFAULT 7,
  balance_online    TINYINT(1) NOT NULL DEFAULT 0,
  instant_booking   TINYINT(1) NOT NULL DEFAULT 0,
  updated_at        DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- The sessions a hall sells (Morning, Evening, Full day). Sessions may overlap; the
-- booking times decide what is free, so booking Morning also takes Full day.
CREATE TABLE IF NOT EXISTS hall_sessions (
  id             INT AUTO_INCREMENT PRIMARY KEY,
  court_id       INT NOT NULL,
  sub_court_id   INT NULL DEFAULT NULL,
  name           VARCHAR(40) NOT NULL,
  start_time     TIME NOT NULL,
  end_time       TIME NOT NULL,
  ends_next_day  TINYINT(1) NOT NULL DEFAULT 0,
  price          DECIMAL(10,2) NOT NULL,
  sort_order     INT NOT NULL DEFAULT 0,
  active         TINYINT(1) NOT NULL DEFAULT 1,
  INDEX idx_hall_sessions_court (court_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Prices for particular dates: muhurtham days, the season, or a one-off.
CREATE TABLE IF NOT EXISTS hall_date_rates (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  court_id    INT NOT NULL,
  session_id  INT NULL DEFAULT NULL,
  date_from   DATE NOT NULL,
  date_to     DATE NOT NULL,
  price       DECIMAL(10,2) NULL DEFAULT NULL,
  percent     DECIMAL(6,2) NULL DEFAULT NULL,
  label       VARCHAR(40) NULL DEFAULT NULL,
  INDEX idx_hall_date_rates (court_id, date_from, date_to)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Advance and balance of one day booking (all the bookings one order made share a group).
CREATE TABLE IF NOT EXISTS booking_installments (
  id                 INT AUTO_INCREMENT PRIMARY KEY,
  booking_group      VARCHAR(64) NOT NULL,
  kind               VARCHAR(10) NOT NULL,
  amount_paise       BIGINT NOT NULL,
  due_at             DATETIME NULL DEFAULT NULL,
  status             VARCHAR(12) NOT NULL DEFAULT 'due',
  payment_id         INT NULL DEFAULT NULL,
  collection_method  VARCHAR(32) NULL DEFAULT NULL,
  paid_at            DATETIME NULL DEFAULT NULL,
  recorded_by        INT NULL DEFAULT NULL,
  created_at         DATETIME DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_installments_group (booking_group),
  INDEX idx_installments_due (status, due_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Enquiries and the owner's quote. An open quote holds the dates (booking_holds).
CREATE TABLE IF NOT EXISTS hall_enquiries (
  id                INT AUTO_INCREMENT PRIMARY KEY,
  court_id          INT NOT NULL,
  user_id           INT NOT NULL,
  sub_court_id      INT NULL DEFAULT NULL,
  ranges            LONGTEXT NOT NULL,
  event_type        VARCHAR(30) NOT NULL,
  guests            INT NULL DEFAULT NULL,
  message           VARCHAR(500) NULL DEFAULT NULL,
  status            VARCHAR(12) NOT NULL DEFAULT 'new',
  quote_paise       BIGINT NULL DEFAULT NULL,
  quote_note        VARCHAR(300) NULL DEFAULT NULL,
  quote_expires_at  DATETIME NULL DEFAULT NULL,
  hold_key          VARCHAR(64) NULL DEFAULT NULL,
  booking_group     VARCHAR(64) NULL DEFAULT NULL,
  created_at        DATETIME DEFAULT CURRENT_TIMESTAMP,
  updated_at        DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_enquiries_court (court_id, status),
  INDEX idx_enquiries_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
