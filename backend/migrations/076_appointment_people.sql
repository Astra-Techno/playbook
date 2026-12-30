-- Schema v69. Picking a person, and a gap between customers (docs/services/APPOINTMENTS.md §8).
-- A salon, parlour, spa or barber lists the people who take bookings; a customer picks one or
-- "anyone free", and each person serves one customer at a time. gap_minutes is kept free after
-- every appointment for cleaning or setting up.
CREATE TABLE IF NOT EXISTS appointment_people (
    id INT AUTO_INCREMENT PRIMARY KEY,
    court_id INT NOT NULL,
    name VARCHAR(40) NOT NULL,
    active TINYINT(1) NOT NULL DEFAULT 1,
    sort_order INT NOT NULL DEFAULT 0,
    created_at DATETIME NOT NULL,
    INDEX idx_appointment_people_court (court_id, active, sort_order)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

ALTER TABLE bookings ADD COLUMN person_id INT NULL;
ALTER TABLE booking_profiles ADD COLUMN gap_minutes TINYINT NOT NULL DEFAULT 0;
