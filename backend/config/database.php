<?php

require_once __DIR__ . '/env.php';

// India time for PHP everywhere the database is used (API, cron scripts, migrations),
// whatever the server's own zone; the connection below does the same for MySQL.
date_default_timezone_set('Asia/Kolkata');

class Database {
    private static $instance = null;
    private $pdo;

    // Bump this number whenever migrate() adds new tables/columns/indexes
    private const SCHEMA_VERSION = 47;

    /** The schema version this code migrates to (the staging rehearsal checks against it). */
    public static function targetVersion(): int {
        return self::SCHEMA_VERSION;
    }

    private function __construct() {
        $host    = getenv('DB_HOST') ?: 'localhost';
        $port    = getenv('DB_PORT') ?: '3306';
        $db      = getenv('DB_NAME') ?: 'playbook';
        $user    = getenv('DB_USER') ?: 'root';
        $pass    = (getenv('DB_PASS') !== false) ? getenv('DB_PASS') : '';
        $charset = 'utf8mb4';

        // dbname in DSN — on shared hosting the DB must already exist (create via cPanel)
        $dsn = "mysql:host=$host;port=$port;dbname=$db;charset=$charset";
        $options = [
            PDO::ATTR_ERRMODE            => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES   => false,
        ];

        try {
            $this->pdo = new PDO($dsn, $user, $pass, $options);
            // KoCourt runs on India time: bookings are stored as IST wall-clock dates and
            // times, so NOW()/CURDATE() must be IST too (a UTC server made new posts read
            // "5h ago" and compared bookings against the wrong clock).
            $this->pdo->exec("SET time_zone = '+05:30'");
            $this->migrate();
        } catch (\PDOException $e) {
            die(json_encode(['status' => 'error', 'message' => 'Database Connection Failed: ' . $e->getMessage()]));
        }
    }

    private function migrate() {
        // Version guard — create version table and skip if already current
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS schema_version (version INT NOT NULL DEFAULT 0) ENGINE=InnoDB");
        $current = (int)$this->pdo->query("SELECT COALESCE(MAX(version),0) FROM schema_version")->fetchColumn();
        if ($current >= self::SCHEMA_VERSION) return;

        // Create tables if they don't exist
        $this->pdo->exec("
            CREATE TABLE IF NOT EXISTS users (
                id INT AUTO_INCREMENT PRIMARY KEY,
                name VARCHAR(255) NOT NULL,
                email VARCHAR(255) UNIQUE,
                password VARCHAR(255),
                phone VARCHAR(20) UNIQUE,
                role VARCHAR(20) DEFAULT 'user',
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
        ");

        $this->pdo->exec("
            CREATE TABLE IF NOT EXISTS courts (
                id INT AUTO_INCREMENT PRIMARY KEY,
                owner_id INT NOT NULL,
                name VARCHAR(255) NOT NULL,
                type VARCHAR(50) NOT NULL DEFAULT 'other',
                description TEXT,
                location VARCHAR(255),
                hourly_rate DECIMAL(10, 2) NOT NULL,
                image_url TEXT,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
            )
        ");

        $this->pdo->exec("
            CREATE TABLE IF NOT EXISTS plans (
                id INT AUTO_INCREMENT PRIMARY KEY,
                court_id INT NOT NULL,
                name VARCHAR(255) NOT NULL,
                description TEXT,
                duration_days INT NOT NULL,
                price DECIMAL(10, 2) NOT NULL,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                FOREIGN KEY (court_id) REFERENCES courts(id) ON DELETE CASCADE
            )
        ");

        $this->pdo->exec("
            CREATE TABLE IF NOT EXISTS bookings (
                id INT AUTO_INCREMENT PRIMARY KEY,
                user_id INT NOT NULL,
                court_id INT NOT NULL,
                start_time DATETIME NOT NULL,
                end_time DATETIME NOT NULL,
                type ENUM('hourly', 'subscription') NOT NULL,
                total_price DECIMAL(10, 2) NOT NULL,
                status ENUM('pending', 'confirmed', 'cancelled') DEFAULT 'confirmed',
                payment_status ENUM('pending', 'paid', 'failed') DEFAULT 'pending',
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
                FOREIGN KEY (court_id) REFERENCES courts(id) ON DELETE CASCADE
            )
        ");

        // Add avatar_url column to users
        try { $this->pdo->exec("ALTER TABLE users ADD COLUMN avatar_url VARCHAR(255) DEFAULT NULL"); } catch (\PDOException $e) {}

        // Migrate existing users table: make email and password nullable if they aren't
        try {
            $this->pdo->exec("ALTER TABLE users MODIFY email VARCHAR(255) NULL");
            $this->pdo->exec("ALTER TABLE users MODIFY password VARCHAR(255) NULL");
            // Add unique constraint on phone if missing
            $this->pdo->exec("ALTER TABLE users ADD UNIQUE INDEX IF NOT EXISTS idx_phone (phone)");
        } catch (\PDOException $e) {
            // Ignore — column may already be nullable or index may already exist
        }

        // Migrate existing courts table: change type from ENUM to VARCHAR so all sport types work
        try {
            $this->pdo->exec("ALTER TABLE courts MODIFY type VARCHAR(50) NOT NULL DEFAULT 'other'");
        } catch (\PDOException $e) {
            // Ignore — already migrated
        }

        // GPS + operating hours + peak config columns for courts
        foreach ([
            "ALTER TABLE courts ADD COLUMN lat                DECIMAL(10,7) NULL",
            "ALTER TABLE courts ADD COLUMN lng                DECIMAL(10,7) NULL",
            "ALTER TABLE courts ADD COLUMN open_time          TIME DEFAULT '06:00:00'",
            "ALTER TABLE courts ADD COLUMN close_time         TIME DEFAULT '22:00:00'",
            "ALTER TABLE courts ADD COLUMN morning_peak_start TIME DEFAULT '05:00:00'",
            "ALTER TABLE courts ADD COLUMN morning_peak_end   TIME DEFAULT '09:00:00'",
            "ALTER TABLE courts ADD COLUMN evening_peak_start TIME DEFAULT '17:00:00'",
            "ALTER TABLE courts ADD COLUMN evening_peak_end   TIME DEFAULT '21:00:00'",
            "ALTER TABLE courts ADD COLUMN peak_members_only  TINYINT(1) DEFAULT 0",
            "ALTER TABLE courts ADD COLUMN claim_status       VARCHAR(20) DEFAULT NULL",
            "ALTER TABLE courts ADD COLUMN amenities          TEXT DEFAULT NULL",
        ] as $s) { try { $this->pdo->exec($s); } catch(\PDOException $e){} }

        // slot_type on plans (morning / evening / full_day / unlimited)
        try { $this->pdo->exec("ALTER TABLE plans ADD COLUMN slot_type VARCHAR(20) DEFAULT 'unlimited'"); } catch(\PDOException $e){}

        // user_subscriptions table
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS user_subscriptions (
            id INT AUTO_INCREMENT PRIMARY KEY,
            user_id    INT NOT NULL,
            plan_id    INT NOT NULL,
            court_id   INT NOT NULL,
            slot_type  VARCHAR(20) DEFAULT 'unlimited',
            start_date DATE NOT NULL,
            end_date   DATE NOT NULL,
            status     ENUM('active','expired','cancelled') DEFAULT 'active',
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (user_id)  REFERENCES users(id)  ON DELETE CASCADE,
            FOREIGN KEY (plan_id)  REFERENCES plans(id)  ON DELETE CASCADE,
            FOREIGN KEY (court_id) REFERENCES courts(id) ON DELETE CASCADE
        )");
        foreach ([
            "ALTER TABLE user_subscriptions ADD COLUMN court_id  INT NOT NULL DEFAULT 0",
            "ALTER TABLE user_subscriptions ADD COLUMN slot_type VARCHAR(20) DEFAULT 'unlimited'",
        ] as $s) { try { $this->pdo->exec($s); } catch(\PDOException $e){} }

        // reviews table
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS reviews (
            id         INT AUTO_INCREMENT PRIMARY KEY,
            court_id   INT NOT NULL,
            user_id    INT NOT NULL,
            booking_id INT NOT NULL,
            rating     TINYINT NOT NULL,
            comment    TEXT,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY idx_booking_review (booking_id),
            FOREIGN KEY (court_id)   REFERENCES courts(id)   ON DELETE CASCADE,
            FOREIGN KEY (user_id)    REFERENCES users(id)    ON DELETE CASCADE,
            FOREIGN KEY (booking_id) REFERENCES bookings(id) ON DELETE CASCADE
        )");

        // v19: retain legacy payments rather than deleting them at request time.
        // The pre-Cashfree table used a structurally incompatible schema.
        $paymentsExist = (bool)$this->pdo->query("SHOW TABLES LIKE 'payments'")->fetchColumn();
        $paymentColumns = $paymentsExist
            ? $this->pdo->query("SHOW COLUMNS FROM payments")->fetchAll(PDO::FETCH_COLUMN)
            : [];
        $legacyTable = null;
        if ($paymentColumns && !in_array('cf_order_id', $paymentColumns, true)) {
            $legacyTable = 'payments_legacy_v1';
            $legacyExists = (bool)$this->pdo->query("SHOW TABLES LIKE '$legacyTable'")->fetchColumn();
            if ($legacyExists) {
                throw new RuntimeException('Legacy payments table exists; manual payment migration is required.');
            }
            $this->pdo->exec("RENAME TABLE payments TO $legacyTable");
        }

        // payments table — Cashfree orders linked to bookings/subscriptions
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS payments (
            id              INT AUTO_INCREMENT PRIMARY KEY,
            user_id         INT NOT NULL,
            cf_order_id     VARCHAR(100) NOT NULL,
            cf_payment_id   VARCHAR(100) DEFAULT NULL,
            amount          DECIMAL(10,2) NOT NULL,
            type            ENUM('booking','subscription') NOT NULL DEFAULT 'booking',
            payload         JSON,
            status          ENUM('created','demo','paid','refund_pending','failed') NOT NULL DEFAULT 'created',
            reference_id    INT DEFAULT NULL,
            created_at      DATETIME DEFAULT CURRENT_TIMESTAMP,
            updated_at      DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            UNIQUE KEY idx_cf_order (cf_order_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

        // Make historic booking payments visible in the new ledger while the
        // original table remains available as payments_legacy_v1 for audit.
        if ($legacyTable !== null) {
            $this->pdo->exec("INSERT INTO payments (user_id, cf_order_id, amount, type, payload, status, reference_id, created_at)
                SELECT b.user_id, CONCAT('legacy_', lp.id), lp.amount, 'booking',
                       JSON_OBJECT('legacy_payment_id', lp.id, 'transaction_id', lp.transaction_id),
                       CASE WHEN lp.status = 'success' THEN 'paid' WHEN lp.status = 'failed' THEN 'failed' ELSE 'created' END,
                       lp.booking_id, lp.created_at
                FROM $legacyTable lp
                JOIN bookings b ON b.id = lp.booking_id
                WHERE lp.booking_id IS NOT NULL
                UNION ALL
                SELECT us.user_id, CONCAT('legacy_subscription_', lp.id), lp.amount, 'subscription',
                       JSON_OBJECT('legacy_payment_id', lp.id, 'transaction_id', lp.transaction_id),
                       CASE WHEN lp.status = 'success' THEN 'paid' WHEN lp.status = 'failed' THEN 'failed' ELSE 'created' END,
                       lp.subscription_id, lp.created_at
                FROM $legacyTable lp
                JOIN user_subscriptions us ON us.id = lp.subscription_id
                WHERE lp.subscription_id IS NOT NULL");
        }

        // payouts table — admin records manual payouts to owners
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS payouts (
            id          INT AUTO_INCREMENT PRIMARY KEY,
            owner_id    INT NOT NULL,
            amount      DECIMAL(10,2) NOT NULL,
            note        VARCHAR(255) DEFAULT NULL,
            recorded_by INT DEFAULT NULL,
            paid_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
        )");
        try { $this->pdo->exec("ALTER TABLE payouts ADD COLUMN recorded_by INT DEFAULT NULL AFTER note"); } catch (Exception $e) {}

        // favorites table
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS favorites (
            id         INT AUTO_INCREMENT PRIMARY KEY,
            user_id    INT NOT NULL,
            court_id   INT NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY idx_user_court (user_id, court_id),
            FOREIGN KEY (user_id)  REFERENCES users(id)  ON DELETE CASCADE,
            FOREIGN KEY (court_id) REFERENCES courts(id) ON DELETE CASCADE
        )");

        // New feature columns — courts
        foreach ([
            "ALTER TABLE courts ADD COLUMN amenities    JSON          NULL",
            "ALTER TABLE courts ADD COLUMN is_verified  TINYINT(1)    DEFAULT 0",
        ] as $s) { try { $this->pdo->exec($s); } catch(\PDOException $e){} }

        // New feature columns — users
        foreach ([
            "ALTER TABLE users ADD COLUMN bio               TEXT          NULL",
            "ALTER TABLE users ADD COLUMN skill_level       ENUM('beginner','intermediate','advanced') NULL",
            "ALTER TABLE users ADD COLUMN sport_preferences JSON          NULL",
        ] as $s) { try { $this->pdo->exec($s); } catch(\PDOException $e){} }

        // New feature columns — reviews
        foreach ([
            "ALTER TABLE reviews ADD COLUMN owner_reply    TEXT      NULL",
            "ALTER TABLE reviews ADD COLUMN owner_reply_at TIMESTAMP NULL",
        ] as $s) { try { $this->pdo->exec($s); } catch(\PDOException $e){} }

        // court_photos table
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS court_photos (
            id         INT AUTO_INCREMENT PRIMARY KEY,
            court_id   INT NOT NULL,
            url        VARCHAR(500) NOT NULL,
            sort_order INT DEFAULT 0,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (court_id) REFERENCES courts(id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        // ── Indexes on high-traffic columns ──────────────────────────────────────
        foreach ([
            "ALTER TABLE bookings          ADD INDEX idx_bookings_user   (user_id)",
            "ALTER TABLE bookings          ADD INDEX idx_bookings_court  (court_id)",
            "ALTER TABLE bookings          ADD INDEX idx_bookings_time   (start_time)",
            "ALTER TABLE user_subscriptions ADD INDEX idx_usub_user      (user_id)",
            "ALTER TABLE user_subscriptions ADD INDEX idx_usub_court     (court_id)",
            "ALTER TABLE courts            ADD INDEX idx_courts_owner    (owner_id)",
            "ALTER TABLE courts            ADD INDEX idx_courts_latng    (lat, lng)",
            "ALTER TABLE reviews           ADD INDEX idx_reviews_court   (court_id)",
            "ALTER TABLE reviews           ADD INDEX idx_reviews_user    (user_id)",
            "ALTER TABLE favorites         ADD INDEX idx_fav_user        (user_id)",
        ] as $s) { try { $this->pdo->exec($s); } catch(\PDOException $e){} }

        // messages table
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS messages (
            id          INT AUTO_INCREMENT PRIMARY KEY,
            booking_id  INT NOT NULL,
            sender_id   INT NOT NULL,
            receiver_id INT NOT NULL,
            body        TEXT NOT NULL,
            is_read     TINYINT(1) DEFAULT 0,
            created_at  TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (booking_id)  REFERENCES bookings(id) ON DELETE CASCADE,
            FOREIGN KEY (sender_id)   REFERENCES users(id)    ON DELETE CASCADE,
            FOREIGN KEY (receiver_id) REFERENCES users(id)    ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        // auth_token column for server-side token validation
        try { $this->pdo->exec("ALTER TABLE users ADD COLUMN auth_token VARCHAR(64) DEFAULT NULL"); } catch(\PDOException $e){}
        try { $this->pdo->exec("ALTER TABLE users ADD INDEX idx_auth_token (auth_token)"); } catch(\PDOException $e){}

        // Google Places / CDN image URLs exceed VARCHAR(255) (e.g. court claim from place photo_reference)
        try { $this->pdo->exec("ALTER TABLE courts MODIFY image_url TEXT NULL"); } catch(\PDOException $e){}

        // Sub-courts table (spaces within a venue)
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS sub_courts (
            id          INT AUTO_INCREMENT PRIMARY KEY,
            court_id    INT NOT NULL,
            name        VARCHAR(100) NOT NULL,
            description VARCHAR(255) DEFAULT NULL,
            hourly_rate DECIMAL(10,2) DEFAULT NULL,
            sort_order  INT DEFAULT 0,
            created_at  DATETIME DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_court (court_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

        // Blocked slots table
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS blocked_slots (
            id          INT AUTO_INCREMENT PRIMARY KEY,
            court_id    INT NOT NULL,
            start_time  DATETIME NOT NULL,
            end_time    DATETIME NOT NULL,
            reason      VARCHAR(255) DEFAULT NULL,
            blocked_by  INT NOT NULL,
            created_at  DATETIME DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_court_date (court_id, start_time)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

        // User notifications table
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS user_notifications (
            id         INT AUTO_INCREMENT PRIMARY KEY,
            user_id    INT NOT NULL,
            type       VARCHAR(50) NOT NULL,
            title      VARCHAR(255) NOT NULL,
            body       TEXT DEFAULT NULL,
            court_id   INT DEFAULT NULL,
            is_read    TINYINT(1) NOT NULL DEFAULT 0,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_user_notif (user_id, is_read)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        // Sub-court peak override + richer blocks (v15)
        foreach ([
            "ALTER TABLE sub_courts ADD COLUMN peak_members_override TINYINT(1) NULL DEFAULT NULL COMMENT 'NULL=inherit court,0=open at peak,1=members at peak'",
            "ALTER TABLE blocked_slots ADD COLUMN block_kind VARCHAR(32) NOT NULL DEFAULT 'other'",
            "ALTER TABLE blocked_slots ADD COLUMN repeat_annually TINYINT(1) NOT NULL DEFAULT 0",
        ] as $s) { try { $this->pdo->exec($s); } catch(\PDOException $e) {} }

        // Featured flag for stories row (v16)
        try { $this->pdo->exec("ALTER TABLE courts ADD COLUMN is_featured TINYINT(1) NOT NULL DEFAULT 0"); } catch(\PDOException $e){}
        try { $this->pdo->exec("ALTER TABLE courts ADD INDEX idx_courts_featured (is_featured)"); } catch(\PDOException $e){}
        // FCM token storage per user (v16)
        try { $this->pdo->exec("ALTER TABLE users ADD COLUMN fcm_token TEXT DEFAULT NULL"); } catch(\PDOException $e){}

        // v17 — OTP tokens table for ping4sms (self-managed OTP lifecycle)
        $this->pdo->exec("
            CREATE TABLE IF NOT EXISTS otp_tokens (
                id         INT AUTO_INCREMENT PRIMARY KEY,
                phone      VARCHAR(20) NOT NULL,
                otp        VARCHAR(10) NOT NULL,
                expires_at DATETIME NOT NULL,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                INDEX idx_otp_phone (phone)
            ) ENGINE=InnoDB
        ");

        // v18 — Slot group messages (same-slot players group chat)
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS slot_messages (
            id          INT AUTO_INCREMENT PRIMARY KEY,
            court_id    INT NOT NULL,
            slot_date   DATE NOT NULL,
            slot_time   TIME NOT NULL,
            sender_id   INT NOT NULL,
            body        TEXT NOT NULL,
            created_at  TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (court_id)  REFERENCES courts(id)  ON DELETE CASCADE,
            FOREIGN KEY (sender_id) REFERENCES users(id)   ON DELETE CASCADE,
            INDEX idx_slot_msg (court_id, slot_date, slot_time)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        // v21: Chat system (WhatsApp-style groups + DMs)
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS chat_groups (
            id          INT AUTO_INCREMENT PRIMARY KEY,
            name        VARCHAR(255) DEFAULT NULL,
            icon_url    VARCHAR(500) DEFAULT NULL,
            description TEXT DEFAULT NULL,
            type        ENUM('dm','group') NOT NULL DEFAULT 'group',
            created_by  INT DEFAULT NULL,
            created_at  TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        $this->pdo->exec("CREATE TABLE IF NOT EXISTS chat_members (
            id        INT AUTO_INCREMENT PRIMARY KEY,
            group_id  INT NOT NULL,
            user_id   INT NOT NULL,
            role      ENUM('admin','member') NOT NULL DEFAULT 'member',
            muted     TINYINT(1) NOT NULL DEFAULT 0,
            joined_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY idx_group_user (group_id, user_id),
            FOREIGN KEY (group_id) REFERENCES chat_groups(id) ON DELETE CASCADE,
            FOREIGN KEY (user_id)  REFERENCES users(id)       ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        $this->pdo->exec("CREATE TABLE IF NOT EXISTS chat_messages (
            id         INT AUTO_INCREMENT PRIMARY KEY,
            group_id   INT NOT NULL,
            sender_id  INT NOT NULL,
            content    TEXT NOT NULL,
            image_url  VARCHAR(500) DEFAULT NULL,
            reply_to   INT DEFAULT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (group_id)  REFERENCES chat_groups(id)    ON DELETE CASCADE,
            FOREIGN KEY (sender_id) REFERENCES users(id)          ON DELETE CASCADE,
            FOREIGN KEY (reply_to)  REFERENCES chat_messages(id)  ON DELETE SET NULL,
            INDEX idx_chatmsg_group (group_id, created_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        $this->pdo->exec("CREATE TABLE IF NOT EXISTS chat_read_status (
            group_id           INT NOT NULL,
            user_id            INT NOT NULL,
            last_read_msg_id   INT NOT NULL DEFAULT 0,
            PRIMARY KEY (group_id, user_id),
            FOREIGN KEY (group_id) REFERENCES chat_groups(id) ON DELETE CASCADE,
            FOREIGN KEY (user_id)  REFERENCES users(id)       ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        $this->pdo->exec("CREATE TABLE IF NOT EXISTS chat_reactions (
            id         INT AUTO_INCREMENT PRIMARY KEY,
            message_id INT NOT NULL,
            user_id    INT NOT NULL,
            emoji      VARCHAR(10) NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY idx_reaction_unique (message_id, user_id, emoji),
            FOREIGN KEY (message_id) REFERENCES chat_messages(id) ON DELETE CASCADE,
            FOREIGN KEY (user_id)    REFERENCES users(id)         ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        // v22: App config key-value store (Cashfree keys, SMS keys, etc.)
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS config (
            `key`      VARCHAR(100) NOT NULL PRIMARY KEY,
            `value`    TEXT DEFAULT NULL,
            updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        // v23: Vendor profiles for Cashfree Easy Split (owner payouts)
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS vendor_profiles (
            id               INT AUTO_INCREMENT PRIMARY KEY,
            user_id          INT NOT NULL UNIQUE,
            cf_vendor_id     VARCHAR(100) DEFAULT NULL,
            cf_vendor_status ENUM('pending','active','blocked') DEFAULT 'pending',
            account_type     ENUM('bank_account','upi') NOT NULL DEFAULT 'bank_account',
            account_holder   VARCHAR(255) DEFAULT NULL,
            account_number   VARCHAR(50) DEFAULT NULL,
            ifsc_code        VARCHAR(20) DEFAULT NULL,
            upi_vpa          VARCHAR(100) DEFAULT NULL,
            pan_number       VARCHAR(20) DEFAULT NULL,
            commission_pct   DECIMAL(5,2) DEFAULT NULL,
            created_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            updated_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

        // v20: Simplify roles — only 'admin' and 'user'. Merge player/owner into user.
        try { $this->pdo->exec("ALTER TABLE users MODIFY COLUMN role VARCHAR(20) DEFAULT 'user'"); } catch (Exception $e) {}
        try { $this->pdo->exec("UPDATE users SET role = 'user' WHERE role IN ('player', 'owner')"); } catch (Exception $e) {}

        // v24: Central commercial policy, audit history and immutable booking terms.
        require_once __DIR__ . '/../src/CommerceSettings.php';
        $seed = $this->pdo->prepare('INSERT IGNORE INTO config (`key`, `value`) VALUES (?, ?)');
        $defaults = CommerceSettings::defaults();
        $legacyCommission = $this->pdo->query("SELECT `value` FROM config WHERE `key` = 'platform_commission_pct'")->fetchColumn();
        if ($legacyCommission !== false && is_numeric($legacyCommission)) $defaults['settlement.commission_percent'] = max(0, min(100, (float)$legacyCommission));
        $seed->execute([CommerceSettings::KEY, json_encode($defaults)]);
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS config_audit (
            id BIGINT AUTO_INCREMENT PRIMARY KEY, config_key VARCHAR(100) NOT NULL,
            old_value LONGTEXT, new_value LONGTEXT, actor_id INT NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        foreach (['bookings', 'payments'] as $table) {
            $exists = $this->pdo->query("SHOW COLUMNS FROM `$table` LIKE 'commerce_snapshot'")->fetch();
            if (!$exists) $this->pdo->exec("ALTER TABLE `$table` ADD COLUMN commerce_snapshot LONGTEXT DEFAULT NULL");
        }
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS booking_refunds (
            id BIGINT AUTO_INCREMENT PRIMARY KEY, booking_id INT NOT NULL UNIQUE,
            amount_paise BIGINT NOT NULL, breakdown LONGTEXT NOT NULL,
            status VARCHAR(30) NOT NULL DEFAULT 'manual_review',
            requested_by INT NOT NULL, created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (booking_id) REFERENCES bookings(id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

        // v25: Durable refund outbox and direct booking/payment association.
        if (!$this->pdo->query("SHOW COLUMNS FROM bookings LIKE 'payment_id'")->fetch()) {
            $this->pdo->exec('ALTER TABLE bookings ADD COLUMN payment_id INT DEFAULT NULL, ADD INDEX idx_booking_payment (payment_id)');
        }
        if (!$this->pdo->query("SHOW COLUMNS FROM bookings LIKE 'collection_method'")->fetch()) {
            $this->pdo->exec('ALTER TABLE bookings ADD COLUMN collection_method VARCHAR(32) NULL DEFAULT NULL');
        }
        if (!$this->pdo->query("SHOW COLUMNS FROM bookings LIKE 'attendance'")->fetch()) {
            $this->pdo->exec('ALTER TABLE bookings ADD COLUMN attendance VARCHAR(20) NULL DEFAULT NULL');
        }
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS booking_holds (
            id INT AUTO_INCREMENT PRIMARY KEY,
            hold_key VARCHAR(64) NOT NULL,
            user_id INT NOT NULL,
            payment_id INT NULL,
            court_id INT NOT NULL,
            sub_court_id INT NULL,
            start_time DATETIME NOT NULL,
            end_time DATETIME NOT NULL,
            expires_at DATETIME NOT NULL,
            released_at DATETIME NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_hold_key (hold_key),
            INDEX idx_hold_court (court_id, start_time, end_time)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        if (!$this->pdo->query("SHOW COLUMNS FROM booking_refunds LIKE 'refund_request_id'")->fetch()) {
            $this->pdo->exec('ALTER TABLE booking_refunds ADD COLUMN refund_request_id BIGINT DEFAULT NULL');
        }
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS refund_requests (
            id BIGINT AUTO_INCREMENT PRIMARY KEY,
            request_key VARCHAR(100) NOT NULL UNIQUE, payment_id INT NOT NULL,
            booking_id INT DEFAULT NULL, reason VARCHAR(50) NOT NULL,
            amount_paise BIGINT NOT NULL, venue_paise BIGINT NOT NULL, fee_paise BIGINT NOT NULL,
            vendor_paise BIGINT NOT NULL DEFAULT 0,
            refund_id VARCHAR(40) NOT NULL UNIQUE, idempotency_key VARCHAR(36) NOT NULL UNIQUE,
            request_body LONGTEXT DEFAULT NULL, environment VARCHAR(20) NOT NULL,
            status VARCHAR(30) NOT NULL, provider_status VARCHAR(30) DEFAULT NULL,
            cf_refund_id VARCHAR(100) DEFAULT NULL, bank_reference VARCHAR(150) DEFAULT NULL,
            error_code VARCHAR(100) DEFAULT NULL, attempts INT NOT NULL DEFAULT 0,
            polls INT NOT NULL DEFAULT 0, next_attempt_at DATETIME DEFAULT NULL,
            lease_token VARCHAR(64) DEFAULT NULL, lease_until DATETIME DEFAULT NULL,
            requested_by INT DEFAULT NULL, created_at DATETIME NOT NULL, updated_at DATETIME NOT NULL,
            INDEX idx_refund_work (status, next_attempt_at), INDEX idx_refund_payment (payment_id),
            INDEX idx_refund_booking (booking_id), FOREIGN KEY (payment_id) REFERENCES payments(id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS refund_events (
            id BIGINT AUTO_INCREMENT PRIMARY KEY, refund_request_id BIGINT NOT NULL,
            status VARCHAR(30) NOT NULL, source VARCHAR(30) NOT NULL, detail VARCHAR(150) DEFAULT NULL,
            created_at DATETIME NOT NULL, INDEX idx_refund_event (refund_request_id),
            FOREIGN KEY (refund_request_id) REFERENCES refund_requests(id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS refund_webhook_events (
            fingerprint VARCHAR(64) PRIMARY KEY, processed_at DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

        $this->applySqlFile(__DIR__ . '/../migrations/022_tournaments.sql');
        if (!$this->pdo->query("SHOW COLUMNS FROM blocked_slots LIKE 'tournament_id'")->fetch()) {
            $this->pdo->exec('ALTER TABLE blocked_slots ADD COLUMN tournament_id INT NULL DEFAULT NULL, ADD INDEX idx_block_tournament (tournament_id)');
        }
        $paymentType = $this->pdo->query("SHOW COLUMNS FROM payments LIKE 'type'")->fetch(PDO::FETCH_ASSOC);
        if ($paymentType && !str_contains((string)$paymentType['Type'], 'tournament')) {
            $this->pdo->exec("ALTER TABLE payments MODIFY type ENUM('booking','subscription','tournament') NOT NULL DEFAULT 'booking'");
        }
        if (!$this->pdo->query("SHOW COLUMNS FROM tournament_registrations LIKE 'checked_in_at'")->fetch()) {
            $this->pdo->exec('ALTER TABLE tournament_registrations ADD COLUMN checked_in_at DATETIME NULL DEFAULT NULL');
        }
        if (!$this->pdo->query("SHOW COLUMNS FROM tournament_registrations LIKE 'check_in_code'")->fetch()) {
            $this->pdo->exec('ALTER TABLE tournament_registrations ADD COLUMN check_in_code VARCHAR(8) NULL DEFAULT NULL, ADD UNIQUE KEY uq_registration_code (check_in_code)');
        }
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS tournament_announcements (
            id INT AUTO_INCREMENT PRIMARY KEY,
            tournament_id INT NOT NULL,
            title VARCHAR(120) NOT NULL,
            body VARCHAR(500) NOT NULL,
            created_by INT NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_announcement_event (tournament_id, id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        if (!$this->pdo->query("SHOW COLUMNS FROM tournament_categories LIKE 'approval'")->fetch()) {
            $this->pdo->exec('ALTER TABLE tournament_categories ADD COLUMN approval TINYINT(1) NOT NULL DEFAULT 0');
        }
        if (!$this->pdo->query("SHOW COLUMNS FROM tournaments LIKE 'sponsor_name'")->fetch()) {
            $this->pdo->exec('ALTER TABLE tournaments ADD COLUMN sponsor_name VARCHAR(120) NULL DEFAULT NULL');
        }
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS tournament_matches (
            id INT AUTO_INCREMENT PRIMARY KEY,
            category_id INT NOT NULL,
            round_label VARCHAR(40) NOT NULL DEFAULT 'Match',
            status VARCHAR(20) NOT NULL DEFAULT 'scheduled',
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_match_category (category_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS tournament_match_participants (
            id INT AUTO_INCREMENT PRIMARY KEY,
            match_id INT NOT NULL,
            registration_id INT NOT NULL,
            side VARCHAR(10) NOT NULL,
            UNIQUE KEY uq_match_side (match_id, side),
            UNIQUE KEY uq_match_entry (match_id, registration_id),
            INDEX idx_participant_registration (registration_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS tournament_results (
            id INT AUTO_INCREMENT PRIMARY KEY,
            match_id INT NOT NULL,
            winner_registration_id INT NOT NULL,
            home_score INT NOT NULL,
            away_score INT NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY uq_match_result (match_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        if (!$this->pdo->query("SHOW COLUMNS FROM blocked_slots LIKE 'coaching_session_id'")->fetch()) {
            $this->pdo->exec('ALTER TABLE blocked_slots ADD COLUMN coaching_session_id INT NULL DEFAULT NULL, ADD INDEX idx_block_coaching (coaching_session_id)');
        }
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS coaching_sessions (
            id INT AUTO_INCREMENT PRIMARY KEY,
            court_id INT NOT NULL,
            sub_court_id INT NULL,
            title VARCHAR(120) NOT NULL,
            instructor_name VARCHAR(80) NOT NULL,
            capacity INT NOT NULL,
            start_time DATETIME NOT NULL,
            end_time DATETIME NOT NULL,
            status VARCHAR(20) NOT NULL DEFAULT 'scheduled',
            created_by INT NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_coaching_court (court_id, start_time)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS coaching_enrollments (
            id INT AUTO_INCREMENT PRIMARY KEY,
            session_id INT NOT NULL,
            user_id INT NULL,
            display_name VARCHAR(80) NOT NULL,
            state VARCHAR(20) NOT NULL DEFAULT 'enrolled',
            attendance VARCHAR(20) NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_enrollment_session (session_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS equipment_items (
            id INT AUTO_INCREMENT PRIMARY KEY,
            court_id INT NOT NULL,
            name VARCHAR(80) NOT NULL,
            quantity_on_hand INT NOT NULL,
            deposit_rupees INT NOT NULL DEFAULT 0,
            status VARCHAR(20) NOT NULL DEFAULT 'active',
            created_by INT NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_equipment_court (court_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS equipment_rentals (
            id INT AUTO_INCREMENT PRIMARY KEY,
            item_id INT NOT NULL,
            display_name VARCHAR(80) NOT NULL,
            quantity INT NOT NULL,
            deposit_rupees INT NOT NULL DEFAULT 0,
            deposit_status VARCHAR(20) NOT NULL DEFAULT 'held',
            state VARCHAR(20) NOT NULL DEFAULT 'out',
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_rental_item (item_id, state)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        if (!$this->pdo->query("SHOW COLUMNS FROM user_notifications LIKE 'event_key'")->fetch()) {
            $this->pdo->exec('ALTER TABLE user_notifications ADD COLUMN event_key VARCHAR(80) NULL DEFAULT NULL, ADD UNIQUE KEY uq_user_event_key (user_id, event_key)');
        }
        // v37: QR door code for bookings (migrations/035_booking_check_in_code.sql).
        if (!$this->pdo->query("SHOW COLUMNS FROM bookings LIKE 'check_in_code'")->fetch()) {
            $this->pdo->exec('ALTER TABLE bookings ADD COLUMN check_in_code VARCHAR(8) NULL DEFAULT NULL, ADD UNIQUE KEY uq_booking_check_in_code (check_in_code)');
        }

        // v38: player add-ons at checkout (migrations/036_booking_addons.sql).
        if (!$this->pdo->query("SHOW COLUMNS FROM equipment_items LIKE 'rental_rupees'")->fetch()) {
            $this->pdo->exec('ALTER TABLE equipment_items ADD COLUMN rental_rupees INT NOT NULL DEFAULT 0');
        }
        if (!$this->pdo->query("SHOW COLUMNS FROM equipment_rentals LIKE 'booking_id'")->fetch()) {
            $this->pdo->exec('ALTER TABLE equipment_rentals ADD COLUMN booking_id INT NULL DEFAULT NULL, ADD COLUMN rental_rupees INT NOT NULL DEFAULT 0, ADD COLUMN reserved_start DATETIME NULL DEFAULT NULL, ADD COLUMN reserved_end DATETIME NULL DEFAULT NULL, ADD INDEX idx_rental_booking (booking_id)');
        }

        // v39: schema that controllers used to create lazily on first use. A fresh
        // install failed bookings (pricing_rules, blocked_slots.sub_court_id) and
        // notifications (read_at) until an owner happened to open those screens, and the
        // admin claims list failed until someone had submitted a claim.
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS pricing_rules (
            id            INT AUTO_INCREMENT PRIMARY KEY,
            court_id      INT NOT NULL,
            sub_court_id  INT DEFAULT NULL,
            name          VARCHAR(100) NOT NULL,
            day_type      ENUM('all','weekday','weekend') DEFAULT 'all',
            start_hour    TINYINT DEFAULT 0,
            end_hour      TINYINT DEFAULT 23,
            price         DECIMAL(10,2) NOT NULL,
            valid_from    DATE DEFAULT NULL,
            valid_to      DATE DEFAULT NULL,
            priority      INT DEFAULT 0,
            created_at    DATETIME DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_court (court_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        foreach ([
            ['pricing_rules', 'sub_court_id', 'INT DEFAULT NULL'],
            ['blocked_slots', 'sub_court_id', 'INT DEFAULT NULL'],
            ['blocked_slots', 'block_kind', "VARCHAR(32) NOT NULL DEFAULT 'other'"],
            ['blocked_slots', 'repeat_annually', 'TINYINT(1) NOT NULL DEFAULT 0'],
            ['blocked_slots', 'tournament_id', 'INT NULL DEFAULT NULL'],
            ['user_notifications', 'read_at', 'DATETIME NULL DEFAULT NULL'],
            ['user_notifications', 'data_json', 'TEXT NULL DEFAULT NULL'],
            ['courts', 'claim_proof_url', 'TEXT NULL'],
            ['courts', 'claim_rejection_reason', 'TEXT NULL'],
            // v40: more columns that controllers added on first use. A player could open
            // Explore before any owner opened sub-courts, and day-strip failed with
            // "Unknown column 'booking_mode'".
            ['sub_courts', 'image_url', 'VARCHAR(500) DEFAULT NULL'],
            ['sub_courts', 'capacity', 'INT DEFAULT 1'],
            ['sub_courts', 'booking_mode', "VARCHAR(20) DEFAULT 'exclusive'"],
            ['sub_courts', 'peak_members_override', 'TINYINT(1) NULL DEFAULT NULL'],
            ['sub_courts', 'sport', 'VARCHAR(30) NULL DEFAULT NULL'],
            ['bookings', 'sub_court_id', 'INT DEFAULT NULL'],
            ['bookings', 'guest_name', 'VARCHAR(100) DEFAULT NULL'],
            ['bookings', 'guest_phone', 'VARCHAR(20) DEFAULT NULL'],
            ['bookings', 'notes', 'TEXT DEFAULT NULL'],
            ['blocked_slots', 'coaching_session_id', 'INT NULL DEFAULT NULL'],
            ['courts', 'claim_status', "ENUM('pending','approved','rejected') NULL DEFAULT NULL"],
            ['match_requests', 'booking_id', 'INT NULL DEFAULT NULL'],
            ['user_notifications', 'is_read', 'TINYINT(1) NOT NULL DEFAULT 0'],
            ['posts', 'images', 'TEXT'],
            ['posts', 'tags', 'TEXT'],
            ['posts', 'visibility', "VARCHAR(20) NOT NULL DEFAULT 'public'"],
            ['posts', 'booking_id', 'INT DEFAULT NULL'],
            ['user_subscriptions', 'cancelled_at', 'DATETIME DEFAULT NULL'],
            // v41: a membership sold at the desk records what was taken and how,
            // so the venue report and desk takings include it (never payouts).
            ['user_subscriptions', 'desk_amount', 'DECIMAL(10,2) NULL DEFAULT NULL'],
            ['user_subscriptions', 'desk_method', 'VARCHAR(20) NULL DEFAULT NULL'],
            ['user_subscriptions', 'desk_collected_at', 'DATETIME NULL DEFAULT NULL'],
        ] as [$table, $column, $definition]) {
            if (!$this->pdo->query("SHOW TABLES LIKE '$table'")->fetch()) continue;
            if (!$this->pdo->query("SHOW COLUMNS FROM `$table` LIKE '$column'")->fetch()) {
                $this->pdo->exec("ALTER TABLE `$table` ADD COLUMN `$column` $definition");
            }
        }

        // v40: court_staff was only created when an owner first opened Staff, but every
        // venue permission check (StaffAccess) reads it, so booking-players failed with
        // "Table 'court_staff' doesn't exist" on a venue nobody had added staff to yet.
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS court_staff (
            id         INT AUTO_INCREMENT PRIMARY KEY,
            court_id   INT NOT NULL,
            user_id    INT NOT NULL,
            added_by   INT NOT NULL,
            role       ENUM('manager','viewer') DEFAULT 'manager',
            created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY uq_court_user (court_id, user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

        // OTP sends per phone, for the send-otp rate limit.
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS otp_sends (
            id      INT AUTO_INCREMENT PRIMARY KEY,
            phone   VARCHAR(20) NOT NULL,
            sent_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_otp_sends_phone (phone, sent_at)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

        // v42: one sign-in per device. users.auth_token held a single token, so signing
        // in on a second phone logged the first one out.
        $this->pdo->exec("CREATE TABLE IF NOT EXISTS user_sessions (
            id           INT AUTO_INCREMENT PRIMARY KEY,
            user_id      INT NOT NULL,
            token        CHAR(64) NOT NULL,
            created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            last_used_at DATETIME NULL DEFAULT NULL,
            UNIQUE KEY uq_user_sessions_token (token),
            INDEX idx_user_sessions_user (user_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

        // v42: players can block and report each other from chat.
        require_once __DIR__ . '/../src/UserBlocks.php';
        \UserBlocks::ensureTables($this->pdo);

        // v43: venue publication state (onboarding plan PR 1). New venues start private;
        // every venue that existed before this version keeps its current listing rules.
        require_once __DIR__ . '/../src/VenuePublicationSchema.php';
        \VenuePublicationSchema::ensure($this->pdo);

        // v44+: onboarding cases, grants and audit (plan PR 2 onward).
        require_once __DIR__ . '/../src/OnboardingSchema.php';
        \OnboardingSchema::ensure($this->pdo);

        // v47: day booking for mahals and halls (docs/day-booking/DESIGN.md, PR 1).
        require_once __DIR__ . '/../src/DayBookingSchema.php';
        \DayBookingSchema::ensure($this->pdo);

        // Stamp schema version
        $this->pdo->exec("DELETE FROM schema_version");
        $this->pdo->exec("INSERT INTO schema_version (version) VALUES (" . self::SCHEMA_VERSION . ")");
    }

    private function applySqlFile(string $path): void
    {
        $sql = preg_replace('/^--.*$/m', '', (string)file_get_contents($path));
        foreach (array_filter(array_map('trim', explode(';', $sql))) as $statement) {
            $this->pdo->exec($statement);
        }
    }

    public static function getConnection() {
        if (self::$instance == null) {
            self::$instance = new Database();
        }
        return self::$instance->pdo;
    }
}
