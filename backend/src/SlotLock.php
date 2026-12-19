<?php

/**
 * One MySQL named lock per venue so check-then-insert cannot run twice.
 * The lock is held on the shared PDO connection and must be released
 * on that same connection. GET_LOCK is not tied to transactions: release it
 * only after the transaction that wrote the booking has committed or rolled
 * back, or a competing request can check availability before the new row is
 * visible.
 */
class SlotLock
{
    public static function name(int $courtId): string
    {
        return 'kocourt-court-' . $courtId;
    }

    public static function hold(PDO $db, int $courtId, int $waitSeconds = 5): bool
    {
        $stmt = $db->prepare('SELECT GET_LOCK(?, ?)');
        $stmt->execute([self::name($courtId), max(0, $waitSeconds)]);
        return (int)$stmt->fetchColumn() === 1;
    }

    public static function release(PDO $db, int $courtId): void
    {
        $stmt = $db->prepare('SELECT RELEASE_LOCK(?)');
        $stmt->execute([self::name($courtId)]);
    }
}
