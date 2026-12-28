-- Schema v60: the customer Home's banners and collections, set from the admin dashboard.
-- A banner is a big card in the carousel at the top; a collection is a small coloured card
-- ("Wedding season halls · 12 places"). Both open a section's page, and a collection counts
-- the places near the customer in that section (or one kind in it).
CREATE TABLE IF NOT EXISTS home_cards (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    place       ENUM('banner', 'collection') NOT NULL,
    title       VARCHAR(80)  NOT NULL,
    title_ta    VARCHAR(160) NULL DEFAULT NULL,
    line        VARCHAR(120) NULL DEFAULT NULL,
    line_ta     VARCHAR(240) NULL DEFAULT NULL,
    badge       VARCHAR(30)  NULL DEFAULT NULL,
    badge_ta    VARCHAR(60)  NULL DEFAULT NULL,
    cta         VARCHAR(30)  NULL DEFAULT NULL,
    cta_ta      VARCHAR(60)  NULL DEFAULT NULL,
    section     VARCHAR(20)  NOT NULL,
    kind        VARCHAR(40)  NULL DEFAULT NULL,
    art         VARCHAR(20)  NULL DEFAULT NULL,
    tone        VARCHAR(10)  NOT NULL DEFAULT 'navy',
    sort_order  INT          NOT NULL DEFAULT 0,
    active      TINYINT(1)   NOT NULL DEFAULT 1,
    starts_on   DATE         NULL DEFAULT NULL,
    ends_on     DATE         NULL DEFAULT NULL,
    created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    INDEX idx_home_cards_place (place, active, sort_order)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
