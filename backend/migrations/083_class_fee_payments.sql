-- Schema v76: each class fee marked paid (a month, a plan or a course), with the amount as it was that day, so the
-- owner's desk total can count it (docs/services/CLASSES.md). class_students.paid_until still says
-- up to when a student has paid. A due day can be paid once per student.
CREATE TABLE IF NOT EXISTS class_fee_payments (
    id INT AUTO_INCREMENT PRIMARY KEY,
    student_id INT NOT NULL,
    court_id INT NOT NULL,
    amount_paise INT NOT NULL,
    due_on DATE NOT NULL,
    paid_at DATETIME NOT NULL,
    recorded_by INT NOT NULL,
    UNIQUE KEY uq_class_fee_month (student_id, due_on),
    INDEX idx_class_fee_court (court_id, paid_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
