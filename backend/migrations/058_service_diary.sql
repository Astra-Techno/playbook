-- Schema v51: jobs a service business took by phone (diary entries) say where the event is.
-- Bookings from the app take it from their enquiry instead.
ALTER TABLE bookings ADD COLUMN venue_text VARCHAR(200) NULL DEFAULT NULL;
