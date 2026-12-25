-- Schema v53: appointments (salons, garages…): a business's menu of fixed-price services with
-- their length, the days it is closed each week, and bookings of a type of their own whose
-- services are kept on the booking as they were sold (docs/services/APPOINTMENTS.md).
CREATE TABLE IF NOT EXISTS appointment_services (
    id INT AUTO_INCREMENT PRIMARY KEY,
    court_id INT NOT NULL,
    name VARCHAR(60) NOT NULL,
    minutes SMALLINT NOT NULL,
    price_paise INT NOT NULL DEFAULT 0,
    active TINYINT(1) NOT NULL DEFAULT 1,
    sort_order INT NOT NULL DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_appointment_services_court (court_id)
);
-- The full list of booking types: these files run again on each schema bump, so a shorter list would fail on later types.
ALTER TABLE bookings MODIFY COLUMN type ENUM('hourly', 'subscription', 'day', 'appointment', 'visit') NOT NULL;
ALTER TABLE bookings ADD COLUMN items TEXT NULL DEFAULT NULL;
ALTER TABLE booking_profiles ADD COLUMN closed_days VARCHAR(20) NULL DEFAULT NULL;
