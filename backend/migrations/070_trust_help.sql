-- Schema v63. Step 6: trust and help (docs/trust/TRUST.md).
-- When KoCourt checked a place: shown as "Verified by KoCourt on ...".
ALTER TABLE courts ADD COLUMN verified_at DATETIME NULL DEFAULT NULL;

-- A customer asks for help about a booking (or anything else). KoCourt's team and the
-- business that was booked can both answer; the customer says when it is solved.
CREATE TABLE IF NOT EXISTS help_chats (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    user_id     INT          NOT NULL,
    court_id    INT          NULL DEFAULT NULL,
    booking_id  INT          NULL DEFAULT NULL,
    topic       ENUM('refund', 'closed', 'charge', 'change', 'other') NOT NULL,
    status      ENUM('open', 'answered', 'solved') NOT NULL DEFAULT 'open',
    created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_help_user (user_id, updated_at),
    INDEX idx_help_court (court_id, status),
    INDEX idx_help_status (status, updated_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS help_messages (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    chat_id     INT          NOT NULL,
    sender_id   INT          NOT NULL,
    side        ENUM('customer', 'kocourt', 'business') NOT NULL,
    body        TEXT         NOT NULL,
    created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_help_messages_chat (chat_id, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Sample offers an admin adds to chosen places to show how offers look; removed all at once.
ALTER TABLE offers ADD COLUMN is_sample TINYINT(1) NOT NULL DEFAULT 0
