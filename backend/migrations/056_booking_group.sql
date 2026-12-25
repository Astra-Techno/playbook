-- Schema v49: bookings the venue enters from its own diary (PR 5a) have no payment to
-- group them, so every booking of a place booked by the session carries its group:
-- "p<payment id>" for orders paid in the app, "d<first booking id>" for diary entries.

ALTER TABLE bookings ADD COLUMN booking_group VARCHAR(64) NULL DEFAULT NULL;
ALTER TABLE bookings ADD INDEX idx_bookings_group (booking_group);
UPDATE bookings SET booking_group = CONCAT('p', payment_id) WHERE type = 'day' AND payment_id IS NOT NULL AND booking_group IS NULL;
