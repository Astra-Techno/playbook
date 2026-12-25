-- Schema v54: visits (home services): bookings of a type of their own, at the customer's
-- address, with the map spot used to check the business's travel distance
-- (docs/services/VISITS.md). The address goes in bookings.venue_text.
-- The full list of booking types: these files run again on each schema bump, so a shorter list would fail on later types.
ALTER TABLE bookings MODIFY COLUMN type ENUM('hourly', 'subscription', 'day', 'appointment', 'visit') NOT NULL;
ALTER TABLE bookings ADD COLUMN visit_lat DECIMAL(10,7) NULL DEFAULT NULL;
ALTER TABLE bookings ADD COLUMN visit_lng DECIMAL(10,7) NULL DEFAULT NULL;
-- The services of an appointment or visit are summed up in event_type ("Haircut, Shave, Hair
-- colour"); 30 characters was too short for three or more.
ALTER TABLE bookings MODIFY COLUMN event_type VARCHAR(120) NULL DEFAULT NULL;
