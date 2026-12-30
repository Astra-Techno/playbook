-- Urgent visits today and repeat visits (docs/services/VISITS.md §8): a plumber can take
-- "as soon as possible" jobs for an extra charge; an RO or pest-control visit can repeat every 3 or 6 months.
ALTER TABLE booking_profiles ADD COLUMN urgent_minutes SMALLINT NULL;
ALTER TABLE booking_profiles ADD COLUMN urgent_fee_paise INT NOT NULL DEFAULT 0;
ALTER TABLE booking_profiles ADD COLUMN repeat_months VARCHAR(10) NOT NULL DEFAULT '';
ALTER TABLE bookings ADD COLUMN urgent TINYINT(1) NOT NULL DEFAULT 0;
ALTER TABLE bookings ADD COLUMN repeat_months TINYINT NULL;
