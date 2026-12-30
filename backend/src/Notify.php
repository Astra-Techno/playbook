<?php

require_once __DIR__ . '/Push.php';

/** In-app notification plus a push, sent at most once per user and event key. */
final class Notify
{
    /** @return bool false when this event key was already sent to the user */
    public static function once(PDO $db, int $userId, string $type, string $title, string $body, ?int $courtId, string $eventKey, array $data = []): bool
    {
        // The data rides on the in-app row too, so tapping it in the list opens the same place as the push.
        $ins = $db->prepare('INSERT IGNORE INTO user_notifications (user_id, type, title, body, court_id, event_key, data_json) VALUES (?,?,?,?,?,?,?)');
        $ins->execute([$userId, $type, $title, $body, $courtId, $eventKey, $data ? json_encode($data) : null]);
        if (!$ins->rowCount()) {
            return false;
        }
        Push::sendToUser($userId, $title, $body, ['type' => $type, 'court_id' => $courtId] + $data);
        return true;
    }

    /** In-app row and a push about the same thing. A failed push never undoes the change. */
    public static function send(PDO $db, int $userId, string $type, string $title, string $body, ?int $courtId, array $data = []): void
    {
        if ($userId <= 0) return;
        self::row($db, $userId, $type, $title, $body, $courtId, $data);
        Push::sendToUser($userId, $title, $body, ['type' => $type, 'court_id' => $courtId] + $data);
    }

    /**
     * In-app row that remembers what it is about (booking_id, group_id) in data_json,
     * so tapping it in the list opens that booking or chat, like the push does.
     */
    public static function row(PDO $db, int $userId, string $type, string $title, string $body, ?int $courtId, array $data = []): void
    {
        $sql = 'INSERT INTO user_notifications (user_id, type, title, body, court_id, data_json) VALUES (?,?,?,?,?,?)';
        $args = [$userId, $type, $title, $body, $courtId, $data ? json_encode($data) : null];
        try {
            $db->prepare($sql)->execute($args);
        } catch (PDOException $e) {
            if (strpos($e->getMessage(), 'data_json') === false) {
                throw $e;
            }
            // shortcut: the column is added on first use instead of a schema version bump; move it into migrate() at the next bump.
            $db->exec('ALTER TABLE user_notifications ADD COLUMN data_json TEXT NULL DEFAULT NULL');
            $db->prepare($sql)->execute($args);
        }
    }

    /** A list row with its data_json keys (booking_id, group_id) alongside, never over, its columns. */
    public static function withData(array $row): array
    {
        $data = isset($row['data_json']) && is_string($row['data_json']) ? json_decode($row['data_json'], true) : null;
        unset($row['data_json']);
        if (is_array($data)) {
            foreach ($data as $key => $value) {
                if (is_string($key) && !array_key_exists($key, $row) && is_scalar($value)) {
                    $row[$key] = $value;
                }
            }
        }
        return $row;
    }
}
