<?php

require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../Notify.php';

class NotificationController {

    private function ensureTable($db) {
        $db->exec("
            CREATE TABLE IF NOT EXISTS user_notifications (
                id INT AUTO_INCREMENT PRIMARY KEY,
                user_id INT NOT NULL, type VARCHAR(50) NOT NULL DEFAULT 'info',
                title VARCHAR(255) NOT NULL, body TEXT, court_id INT DEFAULT NULL,
                data_json TEXT DEFAULT NULL,
                is_read TINYINT(1) NOT NULL DEFAULT 0,
                read_at DATETIME DEFAULT NULL,
                created_at DATETIME DEFAULT CURRENT_TIMESTAMP
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
        ");
        // Migrate: add is_read column if missing
        try { $db->exec("ALTER TABLE user_notifications ADD COLUMN is_read TINYINT(1) NOT NULL DEFAULT 0"); } catch (\PDOException $e) {}
    }

    // GET /notifications/list
    public function list() {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $db = Database::getConnection();
        $this->ensureTable($db);
        // ?after_id=N: only the rows newer than N, oldest first (the business app's new-order popup
        // asks this every few seconds, so it stays small). latest_id is the newest row's id either way.
        $after = isset($_GET['after_id']) && is_numeric($_GET['after_id']) ? max(0, (int)$_GET['after_id']) : null;
        if ($after !== null) {
            $stmt = $db->prepare(
                "SELECT n.*, c.name AS court_name FROM user_notifications n
                 LEFT JOIN courts c ON c.id = n.court_id
                 WHERE n.user_id = ? AND n.id > ? ORDER BY n.id ASC LIMIT 20"
            );
            $stmt->execute([$user_id, $after]);
        } else {
            $stmt = $db->prepare(
                "SELECT n.*, c.name AS court_name FROM user_notifications n
                 LEFT JOIN courts c ON c.id = n.court_id
                 WHERE n.user_id = ? ORDER BY n.created_at DESC LIMIT 50"
            );
            $stmt->execute([$user_id]);
        }
        // booking_id / group_id from data_json let the app open what the row is about.
        $rows = array_map([Notify::class, 'withData'], $stmt->fetchAll(PDO::FETCH_ASSOC));
        // unread count
        $cStmt = $db->prepare("SELECT COUNT(*) FROM user_notifications WHERE user_id = ? AND read_at IS NULL AND is_read = 0");
        $cStmt->execute([$user_id]);
        $unread = (int)$cStmt->fetchColumn();
        $lStmt = $db->prepare("SELECT COALESCE(MAX(id), 0) FROM user_notifications WHERE user_id = ?");
        $lStmt->execute([$user_id]);
        echo json_encode(['notifications' => $rows, 'unread_count' => $unread, 'latest_id' => (int)$lStmt->fetchColumn()]);
    }

    // PUT /notifications/:id/read
    public function markRead($id) {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $db = Database::getConnection();
        $this->ensureTable($db);
        // Only mark your own notifications as read
        $db->prepare("UPDATE user_notifications SET read_at = NOW(), is_read = 1 WHERE id = ? AND user_id = ?")->execute([$id, $user_id]);
        echo json_encode(['success' => true]);
    }

    // PUT /notifications/read-all
    public function markAllRead() {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $db = Database::getConnection();
        $this->ensureTable($db);
        $db->prepare("UPDATE user_notifications SET read_at = NOW(), is_read = 1 WHERE user_id = ? AND is_read = 0")->execute([$user_id]);
        echo json_encode(['success' => true]);
    }
}
