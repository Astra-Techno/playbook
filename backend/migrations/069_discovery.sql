-- Schema v62. -- Step 5: discovery and reminders (docs/discovery/DISCOVERY.md).
-- "Tell me when it frees up": a customer watches a full hour (or a few) at a sports place.
-- When a booking there is cancelled and the hours are free again, every watcher gets one
-- message; the first to book gets the slot. A watch ends once it has told its customer.
CREATE TABLE IF NOT EXISTS slot_watches (
    id           INT AUTO_INCREMENT PRIMARY KEY,
    user_id      INT          NOT NULL,
    court_id     INT          NOT NULL,
    sub_court_id INT          NULL DEFAULT NULL,
    day          DATE         NOT NULL,
    start_hour   TINYINT      NOT NULL,
    end_hour     TINYINT      NOT NULL,
    created_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    notified_at  DATETIME     NULL DEFAULT NULL,
    UNIQUE KEY uq_slot_watch (user_id, court_id, day, start_hour, end_hour),
    INDEX idx_slot_watch_court (court_id, day, notified_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- What a customer wants to hear about. reminder_minutes: how long before a booking to remind
-- them (0 for never); notify_watch: slots they watch; notify_offers: new offers at saved places.
ALTER TABLE users ADD COLUMN reminder_minutes SMALLINT NOT NULL DEFAULT 120;
ALTER TABLE users ADD COLUMN notify_watch TINYINT(1) NOT NULL DEFAULT 1;
ALTER TABLE users ADD COLUMN notify_offers TINYINT(1) NOT NULL DEFAULT 1
