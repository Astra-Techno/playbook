<?php

require_once __DIR__ . '/Push.php';

/** In-app notification plus a push, sent at most once per user and event key. */
final class Notify
{
    /** @return bool false when this event key was already sent to the user */
    public static function once(PDO $db, int $userId, string $type, string $title, string $body, ?int $courtId, string $eventKey, array $data = []): bool
    {
        $ins = $db->prepare('INSERT IGNORE INTO user_notifications (user_id, type, title, body, court_id, event_key) VALUES (?,?,?,?,?,?)');
        $ins->execute([$userId, $type, $title, $body, $courtId, $eventKey]);
        if (!$ins->rowCount()) {
            return false;
        }
        Push::sendToUser($userId, $title, $body, ['type' => $type, 'court_id' => $courtId] + $data);
        return true;
    }
}
