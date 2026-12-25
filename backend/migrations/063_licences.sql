-- Schema v56: licence checks for kinds that must show a licence or registration before customers
-- can find them: electricians, pest control and health care (docs/services/LICENCES.md).
-- The business sends the number and a photo of the certificate; a KoCourt admin approves it.
-- courts.licence_until is the approved licence's end date (9999-12-31 for none), else NULL.
CREATE TABLE IF NOT EXISTS place_licences (
    id INT AUTO_INCREMENT PRIMARY KEY,
    court_id INT NOT NULL,
    category VARCHAR(40) NOT NULL,
    number VARCHAR(40) NOT NULL,
    holder_name VARCHAR(80) NOT NULL,
    issued_by VARCHAR(120) NOT NULL,
    valid_until DATE NULL DEFAULT NULL,
    file_name VARCHAR(64) NOT NULL,
    file_type VARCHAR(40) NOT NULL,
    status VARCHAR(12) NOT NULL DEFAULT 'pending',
    reason VARCHAR(300) NULL DEFAULT NULL,
    submitted_by INT NOT NULL,
    reviewed_by INT NULL DEFAULT NULL,
    reviewed_at DATETIME NULL DEFAULT NULL,
    created_at DATETIME NOT NULL,
    INDEX idx_place_licences_court (court_id, status),
    INDEX idx_place_licences_status (status, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

ALTER TABLE courts ADD COLUMN licence_until DATE NULL DEFAULT NULL;
