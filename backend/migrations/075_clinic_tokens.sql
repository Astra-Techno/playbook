-- Schema v68. Tokens for clinics (docs/services/TOKENS.md): a clinic can see patients by token
-- number in sessions instead of at exact times. A token is a booking with its number, session
-- and date; token_queue keeps who is in now, for "Call next" and the patient's ticket.
ALTER TABLE booking_profiles ADD COLUMN token_setup LONGTEXT NULL;
ALTER TABLE bookings ADD COLUMN token_no INT NULL;
ALTER TABLE bookings ADD COLUMN token_session TINYINT NULL;
ALTER TABLE bookings ADD COLUMN token_date DATE NULL;
ALTER TABLE bookings ADD INDEX idx_bookings_token (court_id, token_date, token_session, token_no);
CREATE TABLE IF NOT EXISTS token_queue (
    court_id    INT      NOT NULL,
    queue_date  DATE     NOT NULL,
    session_no  TINYINT  NOT NULL,
    serving     INT      NOT NULL DEFAULT 0,
    updated_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (court_id, queue_date, session_no)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
