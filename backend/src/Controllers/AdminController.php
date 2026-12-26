<?php

require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../AdminAccess.php';
require_once __DIR__ . '/../AdminDashboard.php';
require_once __DIR__ . '/../AdminLog.php';

/**
 * The admin dashboard's own reads (docs/admin/DASHBOARD.md):
 *   GET /admin/me                    what the signed-in user may do here
 *   GET /admin/overview              numbers, the last 30 days, sections, queues     view
 *   GET /admin/businesses            ?q=&section=&kind=&status=&sort=&page=&per_page= view
 *   GET /admin/businesses/{id}/log   changes admins made to one business            view
 *   GET /admin/log                   the latest changes admins made                 view
 * Changes go through the existing calls (POST /courts/{id}/review, /admin/licences/...).
 */
class AdminController
{
    public static function matches(array $seg): bool
    {
        return ($seg[0] ?? '') === 'admin' && in_array($seg[1] ?? '', ['me', 'overview', 'businesses', 'log'], true);
    }

    public function handle(array $seg): void
    {
        header('Content-Type: application/json');
        if ($_SERVER['REQUEST_METHOD'] !== 'GET') $this->fail(405, 'Method not allowed.');
        $db = Database::getConnection();
        $page = $seg[1];
        if ($page === 'me') {
            $user = Auth::require();
            if (($user['role'] ?? '') === AdminAccess::STAFF_ROLE) {
                $s = $db->prepare('SELECT admin_permissions FROM users WHERE id = ?');
                $s->execute([(int)$user['id']]);
                $user['admin_permissions'] = $s->fetchColumn() ?: null;
            }
            $this->json(['role' => $user['role'], 'name' => $user['name'], 'permissions' => AdminAccess::permissions($user),
                'permission_labels' => AdminAccess::PERMISSIONS]);
        }
        AdminAccess::require('view');
        if ($page === 'overview' && !isset($seg[2])) {
            $this->json(AdminDashboard::overview($db, date('Y-m-d')));
        }
        if ($page === 'businesses' && !isset($seg[2])) {
            $this->json(AdminDashboard::businesses($db, $_GET));
        }
        if ($page === 'businesses' && isset($seg[2], $seg[3]) && ctype_digit((string)$seg[2]) && $seg[3] === 'log' && !isset($seg[4])) {
            $this->json(['log' => AdminLog::recent($db, (int)$seg[2])]);
        }
        if ($page === 'log' && !isset($seg[2])) {
            $this->json(['log' => AdminLog::recent($db, null, (int)($_GET['limit'] ?? 50))]);
        }
        $this->fail(404, 'Not found.');
    }

    private function json(array $data): void
    {
        echo json_encode($data, JSON_UNESCAPED_UNICODE);
        exit();
    }

    private function fail(int $code, string $message): void
    {
        http_response_code($code);
        $this->json(['error' => $message]);
    }
}
