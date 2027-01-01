<?php

require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../UserBlocks.php';

/** Block, unblock and report another player (chat safety). */
class UserBlockController
{
    /** GET /chat/blocks — players I have blocked. */
    public function index(): void
    {
        $me = (int)Auth::require()['id'];
        $db = Database::getConnection();
        UserBlocks::ensureTables($db);
        $stmt = $db->prepare("SELECT u.id, u.name, u.avatar_url, b.created_at AS blocked_at
                              FROM user_blocks b JOIN users u ON u.id = b.blocked_id
                              WHERE b.blocker_id = ? ORDER BY b.created_at DESC");
        $stmt->execute([$me]);
        echo json_encode(['users' => $stmt->fetchAll(PDO::FETCH_ASSOC)]);
    }

    /** POST /chat/blocks { user_id } */
    public function block(): void
    {
        $me = (int)Auth::require()['id'];
        $data = json_decode(file_get_contents('php://input'), true) ?: [];
        $other = (int)($data['user_id'] ?? 0);
        if ($other <= 0 || $other === $me) {
            http_response_code(422);
            echo json_encode(['message' => 'Choose a player to block.']);
            return;
        }
        $db = Database::getConnection();
        UserBlocks::ensureTables($db);
        $exists = $db->prepare("SELECT 1 FROM users WHERE id = ?");
        $exists->execute([$other]);
        if (!$exists->fetchColumn()) {
            http_response_code(404);
            echo json_encode(['message' => 'Player not found.']);
            return;
        }
        $db->prepare("INSERT IGNORE INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)")->execute([$me, $other]);
        echo json_encode(['message' => 'Blocked. You will not get messages from this player.', 'blocked' => true]);
    }

    /** DELETE /chat/blocks/:userId */
    public function unblock(int $other): void
    {
        $me = (int)Auth::require()['id'];
        $db = Database::getConnection();
        UserBlocks::ensureTables($db);
        $db->prepare("DELETE FROM user_blocks WHERE blocker_id = ? AND blocked_id = ?")->execute([$me, $other]);
        echo json_encode(['message' => 'Unblocked.', 'blocked' => false]);
    }

    /** POST /chat/reports { user_id, reason, details?, group_id?, block? } */
    public function report(): void
    {
        $me = (int)Auth::require()['id'];
        $data = json_decode(file_get_contents('php://input'), true) ?: [];
        $other = (int)($data['user_id'] ?? 0);
        $reason = (string)($data['reason'] ?? '');
        $details = trim(strip_tags((string)($data['details'] ?? '')));
        $problem = UserBlocks::reportProblem($me, $other, $reason, $details);
        if ($problem !== null) {
            http_response_code(422);
            echo json_encode(['message' => $problem]);
            return;
        }
        $db = Database::getConnection();
        UserBlocks::ensureTables($db);
        $groupId = (int)($data['group_id'] ?? 0);
        if ($groupId > 0) {
            // Only a chat the reporter is in may be attached.
            $member = $db->prepare("SELECT 1 FROM chat_members WHERE group_id = ? AND user_id = ?");
            $member->execute([$groupId, $me]);
            if (!$member->fetchColumn()) $groupId = 0;
        }
        $db->prepare("INSERT INTO user_reports (reporter_id, reported_id, group_id, reason, details) VALUES (?, ?, ?, ?, ?)")
           ->execute([$me, $other, $groupId ?: null, $reason, $details === '' ? null : $details]);
        $blocked = !empty($data['block']);
        if ($blocked) {
            $db->prepare("INSERT IGNORE INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?)")->execute([$me, $other]);
        }
        http_response_code(201);
        echo json_encode([
            'message' => $blocked ? 'Reported and blocked. Our team will review it.' : 'Reported. Our team will review it.',
            'blocked' => $blocked,
        ]);
    }

    /** GET /admin/user-reports — open reports for the KoCourt team. */
    public function adminIndex(): void
    {
        Auth::requireAdmin();
        $db = Database::getConnection();
        UserBlocks::ensureTables($db);
        $stmt = $db->query("SELECT r.*, a.name AS reporter_name, b.name AS reported_name
                            FROM user_reports r
                            JOIN users a ON a.id = r.reporter_id
                            JOIN users b ON b.id = r.reported_id
                            ORDER BY r.status = 'open' DESC, r.created_at DESC LIMIT 200");
        echo json_encode(['reports' => $stmt->fetchAll(PDO::FETCH_ASSOC)]);
    }
}
