-- Schema v65. Push notifications reach every phone a person signs in on, in the right app:
-- the customer app (KoCourt) and the business app (KoCourt Partner) each keep their own token,
-- so signing in to one no longer stops pushes to the other. The website ('web') gets both kinds.
CREATE TABLE IF NOT EXISTS push_devices (
    token       VARCHAR(255) NOT NULL PRIMARY KEY,
    user_id     INT          NOT NULL,
    app         ENUM('customer', 'business', 'web') NOT NULL DEFAULT 'customer',
    platform    VARCHAR(16)  NOT NULL DEFAULT 'android',
    updated_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    INDEX idx_push_user (user_id, app)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
