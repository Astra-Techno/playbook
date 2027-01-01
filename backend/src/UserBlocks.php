<?php

/**
 * Player-to-player blocks and reports.
 *
 * A block works both ways for chat: neither player can start a DM with the
 * other or send a message in a DM they share. Reports are stored for the
 * KoCourt team to review; filing one can also block the player.
 */
class UserBlocks
{
    public const REASONS = ['spam', 'abuse', 'harassment', 'fake', 'other'];

    public static function ensureTables(PDO $db): void
    {
        $db->exec("CREATE TABLE IF NOT EXISTS user_blocks (
            id         INT AUTO_INCREMENT PRIMARY KEY,
            blocker_id INT NOT NULL,
            blocked_id INT NOT NULL,
            created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY uq_user_blocks (blocker_id, blocked_id),
            INDEX idx_user_blocks_blocked (blocked_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        $db->exec("CREATE TABLE IF NOT EXISTS user_reports (
            id          INT AUTO_INCREMENT PRIMARY KEY,
            reporter_id INT NOT NULL,
            reported_id INT NOT NULL,
            group_id    INT NULL DEFAULT NULL,
            reason      VARCHAR(20) NOT NULL,
            details     VARCHAR(500) NULL DEFAULT NULL,
            status      VARCHAR(20) NOT NULL DEFAULT 'open',
            created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_user_reports_reported (reported_id),
            INDEX idx_user_reports_status (status)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
    }

    /** True when either player has blocked the other. */
    public static function between(PDO $db, int $a, int $b): bool
    {
        try {
            $stmt = $db->prepare("SELECT 1 FROM user_blocks
                                  WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?) LIMIT 1");
            $stmt->execute([$a, $b, $b, $a]);
            return (bool)$stmt->fetchColumn();
        } catch (PDOException $e) {
            return false; // tables not migrated yet
        }
    }

    public static function blockedByMe(PDO $db, int $me, int $other): bool
    {
        try {
            $stmt = $db->prepare("SELECT 1 FROM user_blocks WHERE blocker_id = ? AND blocked_id = ? LIMIT 1");
            $stmt->execute([$me, $other]);
            return (bool)$stmt->fetchColumn();
        } catch (PDOException $e) {
            return false;
        }
    }

    /** Ids on either side of a block with [userId]. */
    public static function hiddenFrom(PDO $db, int $userId): array
    {
        try {
            $stmt = $db->prepare("SELECT blocked_id FROM user_blocks WHERE blocker_id = ?
                                  UNION SELECT blocker_id FROM user_blocks WHERE blocked_id = ?");
            $stmt->execute([$userId, $userId]);
            return array_map('intval', $stmt->fetchAll(PDO::FETCH_COLUMN));
        } catch (PDOException $e) {
            return [];
        }
    }

    /** The other member of a DM, or null for a group chat. */
    public static function dmPartner(PDO $db, int $groupId, int $userId): ?int
    {
        $stmt = $db->prepare("SELECT g.type, cm.user_id FROM chat_groups g
                              JOIN chat_members cm ON cm.group_id = g.id AND cm.user_id <> ?
                              WHERE g.id = ?");
        $stmt->execute([$userId, $groupId]);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
        if (count($rows) !== 1 || ($rows[0]['type'] ?? '') !== 'dm') return null;
        return (int)$rows[0]['user_id'];
    }

    /** Validation for a report body; returns an error message or null. */
    public static function reportProblem(int $reporter, int $reported, string $reason, string $details): ?string
    {
        if ($reported <= 0) return 'Choose the player to report.';
        if ($reported === $reporter) return 'You cannot report yourself.';
        if (!in_array($reason, self::REASONS, true)) return 'Choose a reason.';
        if (mb_strlen($details) > 500) return 'Keep the details under 500 characters.';
        return null;
    }
}
