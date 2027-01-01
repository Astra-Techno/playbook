<?php

require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../AdminAccess.php';
require_once __DIR__ . '/../AdminDashboard.php';
require_once __DIR__ . '/../AdminLog.php';
require_once __DIR__ . '/../AdminMoney.php';
require_once __DIR__ . '/../AdminUsers.php';
require_once __DIR__ . '/../AdminTools.php';

/**
 * The admin dashboard's own reads (docs/admin/DASHBOARD.md):
 *   GET /admin/me                    what the signed-in user may do here
 *   GET /admin/overview              numbers, the last 30 days, sections, queues     view
 *   GET /admin/businesses            ?q=&section=&kind=&status=&sort=&page=&per_page= view
 *   GET /admin/businesses/{id}/log   changes admins made to one business            view
 *   GET /admin/bookings              ?q=&when=&kind=&court_id=&page= every booking  view
 *   GET /admin/bookings/{id}         one booking, its payments and refunds          view
 *   GET /admin/payments              ?q=&status=&page=                              view
 *   GET /admin/payments/{id}         one payment, its refunds, what is left         view
 *   GET /admin/refunds               ?status=review|moving|done|failed|all&q=&page= view
 *   GET /admin/money                 the last 30 days in and out, what waits        view
 *   GET /admin/log                   ?admin_id=&action=&court_id=&user_id=&before_id= view
 *   GET /admin/people                ?q=&filter=all|owners|team|blocked&page=        view
 *   GET /admin/people/{id}           one user: businesses, bookings, reports, log   view
 *   GET /admin/reports               ?status=open|closed|all                        view
 *   GET /admin/team                  full admins and admin staff                    view
 *   GET /admin/team/find?phone=      an account to give admin access to             staff
 *   GET /admin/claims                ?status=pending|rejected|approved|all          view
 *   GET /admin/payouts               ?q= owners KoCourt owes, open requests first     view
 *   GET /admin/demand                ?status=unregistered|contacted|all              view
 *   POST: see change() below
 * Changes go through the existing calls (POST /courts/{id}/review, /admin/licences/...).
 */
class AdminController
{
    public static function matches(array $seg): bool
    {
        return ($seg[0] ?? '') === 'admin' && in_array($seg[1] ?? '', ['me', 'overview', 'businesses', 'log', 'bookings', 'payments', 'refunds', 'money', 'people', 'reports', 'team', 'claims', 'payouts', 'demand'], true);
    }

    public function handle(array $seg): void
    {
        header('Content-Type: application/json');
        $db = Database::getConnection();
        $page = $seg[1];
        if ($_SERVER['REQUEST_METHOD'] === 'POST') $this->change($db, $seg);
        if ($_SERVER['REQUEST_METHOD'] !== 'GET') $this->fail(405, 'Method not allowed.');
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
        $id = isset($seg[2]) && ctype_digit((string)$seg[2]) ? (int)$seg[2] : null;
        if ($page === 'bookings' && !isset($seg[2])) $this->json(AdminMoney::bookings($db, $_GET, date('Y-m-d H:i:s')));
        if ($page === 'bookings' && $id !== null && !isset($seg[3])) {
            $b = AdminMoney::booking($db, $id);
            if (!$b) $this->fail(404, 'Booking not found.');
            $this->json(['booking' => $b]);
        }
        if ($page === 'payments' && !isset($seg[2])) $this->json(AdminMoney::payments($db, $_GET));
        if ($page === 'payments' && $id !== null && !isset($seg[3])) {
            $p = AdminMoney::payment($db, $id);
            if (!$p) $this->fail(404, 'Payment not found.');
            $this->json(['payment' => $p]);
        }
        if ($page === 'refunds' && !isset($seg[2])) $this->json(AdminMoney::refunds($db, $_GET));
        if ($page === 'money' && !isset($seg[2])) $this->json(AdminMoney::summary($db, date('Y-m-d')));
        if ($page === 'log' && !isset($seg[2])) {
            $this->json(AdminLog::search($db, $_GET, (int)($_GET['limit'] ?? 50)));
        }
        if ($page === 'people' && !isset($seg[2])) $this->json(AdminUsers::list($db, $_GET));
        if ($page === 'people' && $id !== null && !isset($seg[3])) {
            $u = AdminUsers::one($db, $id);
            if (!$u) $this->fail(404, 'User not found.');
            $this->json(['user' => $u]);
        }
        if ($page === 'reports' && !isset($seg[2])) $this->json(AdminUsers::reports($db, $_GET));
        if ($page === 'team' && !isset($seg[2])) $this->json(AdminUsers::team($db));
        if ($page === 'team' && ($seg[2] ?? '') === 'find' && !isset($seg[3])) {
            AdminAccess::require('staff');
            try { $this->json(['user' => AdminUsers::byPhone($db, (string)($_GET['phone'] ?? ''))]); }
            catch (InvalidArgumentException $e) { $this->fail(422, $e->getMessage()); }
        }
        if ($page === 'claims' && !isset($seg[2])) $this->json(AdminTools::claims($db, $_GET));
        if ($page === 'payouts' && !isset($seg[2])) $this->json(AdminTools::payouts($db, $_GET));
        if ($page === 'demand' && !isset($seg[2])) $this->json(AdminTools::demand($db, $_GET));
        $this->fail(404, 'Not found.');
    }

    /**
     * POST /admin/payments/{id}/refund {amount, reason}   refund part or all of a payment     refunds
     * POST /admin/refunds/{id}/send                      send a waiting refund to Cashfree    refunds
     * POST /admin/refunds/{id}/check                     ask Cashfree where a refund stands   refunds
     * POST /admin/people/{id}/block {reason}             sign out, no new sign-in             users
     * POST /admin/people/{id}/unblock {reason}                                                  users
     * POST /admin/reports/{id}/close {outcome: dismiss|block, note}                            users
     * POST /admin/people/{id}/access {role, permissions[]} give, change or take admin access  staff
     * POST /admin/claims/{courtId}/approve | reject {reason}  an ownership claim             businesses
     * POST /admin/businesses/{id}/verified | featured {on}   the verified tick, featured list businesses
     * POST /admin/payouts/{ownerId}/record {amount, note}  a transfer made to an owner        refunds
     * POST /admin/demand/{placeId}/contacted {note?}     a place people asked for              view
     */
    private function change(PDO $db, array $seg): void
    {
        $id = isset($seg[2]) && ctype_digit((string)$seg[2]) ? (int)$seg[2] : null;
        $action = $seg[3] ?? '';
        $need = match (true) {
            $seg[1] === 'payments' && $action === 'refund', $seg[1] === 'refunds' && in_array($action, ['send', 'check'], true) => 'refunds',
            $seg[1] === 'people' && in_array($action, ['block', 'unblock'], true), $seg[1] === 'reports' && $action === 'close' => 'users',
            $seg[1] === 'people' && $action === 'access' => 'staff',
            $seg[1] === 'claims' && in_array($action, ['approve', 'reject'], true),
            $seg[1] === 'businesses' && in_array($action, ['verified', 'featured'], true) => 'businesses',
            $seg[1] === 'payouts' && $action === 'record' => 'refunds',
            $seg[1] === 'demand' && $action === 'contacted' => 'view',
            default => null,
        };
        if ($id === null || $need === null || isset($seg[4])) $this->fail(404, 'Not found.');
        $admin = AdminAccess::require($need);
        $body = json_decode((string)file_get_contents('php://input'), true);
        $body = is_array($body) ? $body : [];
        try {
            if ($seg[1] === 'people') {
                $user = match ($action) {
                    'block' => AdminUsers::block($db, $admin, $id, $body['reason'] ?? ''),
                    'unblock' => AdminUsers::unblock($db, $admin, $id, $body['reason'] ?? ''),
                    default => AdminUsers::setAccess($db, $admin, $id, (string)($body['role'] ?? ''), is_array($body['permissions'] ?? null) ? $body['permissions'] : []),
                };
                $this->json(['user' => $user]);
            }
            if ($seg[1] === 'claims') $this->json(['claim' => AdminTools::decideClaim($db, $admin, $id, $action, $body['reason'] ?? '')]);
            if ($seg[1] === 'businesses') $this->json(['business' => AdminTools::mark($db, $admin, $id, $action, !empty($body['on']))]);
            if ($seg[1] === 'payouts') $this->json(['payout' => AdminTools::recordPayout($db, $admin, $id, $body)]);
            if ($seg[1] === 'demand') $this->json(['place' => AdminTools::contacted($db, $admin, $id, $body['note'] ?? '')]);
            if ($seg[1] === 'reports') $this->json(['report' => AdminUsers::handle($db, $admin, $id, (string)($body['outcome'] ?? ''), $body['note'] ?? '')]);
            $refund = $seg[1] === 'payments'
                ? AdminMoney::refund($db, $admin, $id, $body)
                : AdminMoney::act($db, $admin, $id, $action);
            $this->json(['refund' => $refund]);
        } catch (InvalidArgumentException $e) {
            $this->fail(422, $e->getMessage());
        } catch (DomainException $e) {
            $this->fail($e->getCode() === 404 ? 404 : 422, $e->getMessage());
        } catch (RuntimeException $e) {
            $this->fail(422, $e->getMessage());
        }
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
