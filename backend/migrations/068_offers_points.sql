-- Schema v61: step 4, offers and loyalty (docs/offers/OFFERS.md).
-- An offer is the business's own discount: KoCourt's fee is worked out on the full price, so
-- the business gives the discount and KoCourt's fee stays the same. "Every Nth free" is a stamp card.
CREATE TABLE IF NOT EXISTS offers (
    id           INT AUTO_INCREMENT PRIMARY KEY,
    court_id     INT          NOT NULL,
    kind         ENUM('percent', 'flat', 'nth_free', 'first_visit') NOT NULL,
    value        INT          NOT NULL,
    max_off      INT          NULL DEFAULT NULL,
    days         CHAR(7)      NOT NULL DEFAULT '1111111',
    start_minute SMALLINT     NULL DEFAULT NULL,
    end_minute   SMALLINT     NULL DEFAULT NULL,
    starts_on    DATE         NOT NULL,
    ends_on      DATE         NULL DEFAULT NULL,
    audience     ENUM('everyone', 'new', 'code') NOT NULL DEFAULT 'everyone',
    code         VARCHAR(20)  NULL DEFAULT NULL,
    active       TINYINT(1)   NOT NULL DEFAULT 1,
    created_by   INT          NULL DEFAULT NULL,
    created_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    INDEX idx_offers_court (court_id, active)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- KoCourt points: KoCourt pays for them. 2 points for every Rs 10 paid, 100 points = Rs 10.
-- One row per change; the balance is the sum. (user, reason, ref) makes every change happen once.
CREATE TABLE IF NOT EXISTS point_ledger (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    user_id     INT          NOT NULL,
    delta       INT          NOT NULL,
    reason      VARCHAR(20)  NOT NULL,
    ref         INT          NOT NULL DEFAULT 0,
    created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY uq_point_once (user_id, reason, ref),
    INDEX idx_points_user (user_id, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Invite a friend: both get 1,000 points (Rs 100) when the friend's first booking is paid.
CREATE TABLE IF NOT EXISTS invites (
    invitee_id  INT      NOT NULL PRIMARY KEY,
    inviter_id  INT      NOT NULL,
    created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    rewarded_at DATETIME NULL DEFAULT NULL,
    INDEX idx_invites_inviter (inviter_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
