-- Preparation notes and "book before" times for services (docs/services/APPOINTMENTS.md §9):
-- a lab's fasting blood test says "12 hours fasting, water is fine" and is only offered until 10:30.
ALTER TABLE appointment_services ADD COLUMN prep VARCHAR(200) NULL;
ALTER TABLE appointment_services ADD COLUMN latest_start TIME NULL;
