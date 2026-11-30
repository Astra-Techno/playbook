<?php

require_once __DIR__ . '/PassCode.php';

/**
 * Door check-in for members (gym, pool, any membership plan). The member's pass shows
 * "KOCOURT-MEMBER:<subscription id>:<code>", where code is a random 8-character code stored
 * on the subscription. Each scan records one visit per member per day.
 */
final class MemberCheckIn
{
    public const PREFIX = 'KOCOURT-MEMBER';

    public static function payload(int $subscriptionId, string $code): string
    {
        return PassCode::payload(self::PREFIX, $subscriptionId, $code);
    }

    /** @return array{id:int,code:string}|null */
    public static function parse(string $payload): ?array
    {
        return PassCode::parse(self::PREFIX, $payload);
    }

    public static function matches(?string $stored, string $scanned): bool
    {
        return PassCode::matches($stored, $scanned);
    }

    /**
     * Whether a member may come in today. Dates are 'Y-m-d' in venue time.
     * @return array{ok:bool,message:string}
     */
    public static function decide(string $status, string $startDate, string $endDate, string $today): array
    {
        if ($status !== 'active') {
            return ['ok' => false, 'message' => 'This membership is not active.'];
        }
        if ($today < substr($startDate, 0, 10)) {
            return ['ok' => false, 'message' => 'This membership starts on ' . substr($startDate, 0, 10) . '.'];
        }
        if ($today > substr($endDate, 0, 10)) {
            return ['ok' => false, 'message' => 'This membership ended on ' . substr($endDate, 0, 10) . '. Renew it at the desk.'];
        }
        return ['ok' => true, 'message' => 'Welcome in.'];
    }

    /** Whole days left including today, never below zero. */
    public static function daysLeft(string $endDate, string $today): int
    {
        $end = new DateTimeImmutable(substr($endDate, 0, 10));
        $now = new DateTimeImmutable($today);
        return $now > $end ? 0 : (int)$now->diff($end)->days + 1;
    }

    /** Adds the pass code and freeze columns and the visits table. Safe to call on every request. */
    public static function ensureSchema(PDO $db): void
    {
        try { $db->exec('ALTER TABLE user_subscriptions ADD COLUMN check_in_code CHAR(8) NULL DEFAULT NULL'); } catch (PDOException $e) {}
        try { $db->exec('ALTER TABLE user_subscriptions ADD UNIQUE INDEX uq_sub_check_in_code (check_in_code)'); } catch (PDOException $e) {}
        try { $db->exec('ALTER TABLE user_subscriptions ADD COLUMN frozen_from DATE NULL DEFAULT NULL'); } catch (PDOException $e) {}
        try { $db->exec('ALTER TABLE user_subscriptions ADD COLUMN frozen_until DATE NULL DEFAULT NULL'); } catch (PDOException $e) {}
        try { $db->exec('ALTER TABLE user_subscriptions ADD COLUMN freeze_days_used INT NOT NULL DEFAULT 0'); } catch (PDOException $e) {}
        $db->exec("CREATE TABLE IF NOT EXISTS member_visits (
            id              INT AUTO_INCREMENT PRIMARY KEY,
            subscription_id INT NOT NULL,
            user_id         INT NOT NULL,
            court_id        INT NOT NULL,
            visit_date      DATE NOT NULL,
            visited_at      DATETIME NOT NULL,
            checked_in_by   INT NULL,
            UNIQUE KEY uq_member_visit_day (subscription_id, visit_date),
            INDEX idx_member_visits_court (court_id, visit_date)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
    }

    /** Existing code, or a new unique one saved on the row. */
    public static function ensureCode(PDO $db, int $subscriptionId, ?string $current): string
    {
        return PassCode::ensure($db, 'user_subscriptions', $subscriptionId, $current);
    }
}
