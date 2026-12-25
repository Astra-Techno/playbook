-- Schema v55: classes (tuition, music, dance, abacus…): batches that meet on the same weekdays
-- every week, with seats and a monthly fee paid at the class (docs/services/CLASSES.md).
-- A student's fee is paid up to paid_until (null until the first month is paid).
CREATE TABLE IF NOT EXISTS class_batches (
    id INT AUTO_INCREMENT PRIMARY KEY,
    court_id INT NOT NULL,
    name VARCHAR(60) NOT NULL,
    for_whom VARCHAR(60) NULL DEFAULT NULL,
    weekdays VARCHAR(20) NOT NULL,
    start_time TIME NOT NULL,
    end_time TIME NOT NULL,
    seats INT NOT NULL,
    fee_paise INT NOT NULL,
    mode VARCHAR(10) NOT NULL DEFAULT 'place',
    starts_on DATE NULL DEFAULT NULL,
    status VARCHAR(10) NOT NULL DEFAULT 'open',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_class_batches_court (court_id, status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS class_students (
    id INT AUTO_INCREMENT PRIMARY KEY,
    batch_id INT NOT NULL,
    user_id INT NULL DEFAULT NULL,
    parent_name VARCHAR(60) NULL DEFAULT NULL,
    phone VARCHAR(15) NULL DEFAULT NULL,
    student_name VARCHAR(60) NOT NULL,
    student_age INT NULL DEFAULT NULL,
    source VARCHAR(10) NOT NULL DEFAULT 'app',
    state VARCHAR(10) NOT NULL DEFAULT 'active',
    reason VARCHAR(200) NULL DEFAULT NULL,
    joined_on DATE NOT NULL,
    paid_until DATE NULL DEFAULT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_class_students_batch (batch_id, state),
    INDEX idx_class_students_user (user_id, state)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
