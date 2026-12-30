-- Schema v67. Vehicles are left for the day (docs/services/APPOINTMENTS.md, "Drop-off"):
-- the customer picks a drop-off time, the business sets when it will be ready, and a
-- customer can ask for pickup from an address and for the vehicle to be brought back.
ALTER TABLE bookings ADD COLUMN ready_by DATETIME NULL;
ALTER TABLE bookings ADD COLUMN pickup_address VARCHAR(300) NULL;
ALTER TABLE bookings ADD COLUMN drop_back TINYINT(1) NOT NULL DEFAULT 0;
