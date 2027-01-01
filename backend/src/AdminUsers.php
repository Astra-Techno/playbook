<?php

require_once __DIR__ . '/AdminAccess.php';
require_once __DIR__ . '/AdminLog.php';
require_once __DIR__ . '/UserBlocks.php';

/**
 * Users, chat reports and the admin team in the admin dashboard (docs/admin/DASHBOARD.md, PR 10).
 * Blocking signs the account out everywhere and stops it signing in (Auth, AuthController).
 * Admin access is given and taken by full admins only, never by someone to themselves, and
 * the last full admin cannot be removed.
 */
final class AdminUsers
{
    public const FILTERS = ['all', 'owners', 'team', 'blocked'];
    public const ROLES = ['admin' => 'Full admin', AdminAccess::STAFF_ROLE => 'Admin staff', 'user' => 'Customer'];

    /** Users: q (id, name or phone), filter (all|owners|team|blocked), page, per_page. */
    public static function list(PDO $db, array $q): array
    {
        $args = [];
        $where = 'WHERE u.placeholder_court_id IS NULL';
        $filter = in_array($q['filter'] ?? '', self::FILTERS, true) ? $q['filter'] : 'all';
        if ($filter === 'owners') $where .= ' AND EXISTS (SELECT 1 FROM courts c WHERE c.owner_id = u.id)';
        if ($filter === 'team') $where .= " AND u.role IN ('admin', 'admin_staff')";
        if ($filter === 'blocked') $where .= ' AND u.suspended_at IS NOT NULL';
        $text = trim(mb_substr((string)($q['q'] ?? ''), 0, 80));
        if ($text !== '') {
            if (ctype_digit($text) && strlen($text) <= 7) { $where .= ' AND u.id = ?'; $args[] = (int)$text; }
            else {
                $like = '%' . addcslashes($text, '%_\\') . '%';
                $where .= ' AND (u.name LIKE ? OR u.phone LIKE ?)';
                array_push($args, $like, $like);
            }
        }
        $per = max(1, min(100, (int)($q['per_page'] ?? 25)));
        $s = $db->prepare("SELECT COUNT(*) FROM users u $where");
        $s->execute($args);
        $total = (int)$s->fetchColumn();
        $pages = max(1, (int)ceil($total / $per));
        $page = min(max(1, (int)($q['page'] ?? 1)), $pages);
        $offset = ($page - 1) * $per;
        $s = $db->prepare("SELECT u.id, u.name, u.phone, u.role, u.avatar_url, u.created_at, u.suspended_at,
                (SELECT COUNT(*) FROM bookings b WHERE b.user_id = u.id) AS bookings,
                (SELECT COUNT(*) FROM courts c WHERE c.owner_id = u.id) AS businesses,
                (SELECT COUNT(*) FROM user_reports r WHERE r.reported_id = u.id AND r.status = 'open') AS open_reports
            FROM users u $where ORDER BY u.id DESC LIMIT $per OFFSET $offset");
        $s->execute($args);
        $rows = array_map(fn($r) => self::row($r), $s->fetchAll(PDO::FETCH_ASSOC));
        return ['users' => $rows, 'total' => $total, 'page' => $page, 'pages' => $pages, 'per_page' => $per, 'filter' => $filter];
    }

    private static function row(array $r): array
    {
        foreach (['id', 'bookings', 'businesses', 'open_reports'] as $k) if (isset($r[$k])) $r[$k] = (int)$r[$k];
        $r['role_words'] = self::ROLES[$r['role']] ?? 'Customer';
        $r['blocked'] = !empty($r['suspended_at']);
        return $r;
    }

    /** One user: businesses, latest bookings, reports about and by them, admin access, and the log. */
    public static function one(PDO $db, int $id): ?array
    {
        $s = $db->prepare('SELECT id, name, phone, email, role, avatar_url, created_at, suspended_at, suspended_reason, admin_permissions FROM users WHERE id = ? AND placeholder_court_id IS NULL');
        $s->execute([$id]);
        $u = $s->fetch(PDO::FETCH_ASSOC);
        if (!$u) return null;
        $s = $db->prepare('SELECT id, name, category, location FROM courts WHERE owner_id = ? ORDER BY id DESC LIMIT 50');
        $s->execute([$id]);
        $businesses = array_map(fn($c) => ['id' => (int)$c['id'], 'name' => $c['name'], 'category' => $c['category'], 'location' => $c['location']], $s->fetchAll(PDO::FETCH_ASSOC));
        $s = $db->prepare('SELECT b.id, b.type, b.status, b.start_time, b.end_time, b.total_price, c.name AS court_name FROM bookings b JOIN courts c ON c.id = b.court_id WHERE b.user_id = ? ORDER BY b.start_time DESC LIMIT 10');
        $s->execute([$id]);
        $bookings = array_map(fn($b) => ['id' => (int)$b['id'], 'type' => $b['type'], 'status' => $b['status'], 'start_time' => $b['start_time'], 'end_time' => $b['end_time'], 'total_price' => round((float)$b['total_price'], 2), 'court_name' => $b['court_name']], $s->fetchAll(PDO::FETCH_ASSOC));
        $s = $db->prepare('SELECT COUNT(*) FROM bookings WHERE user_id = ?');
        $s->execute([$id]);
        $bookingCount = (int)$s->fetchColumn();
        UserBlocks::ensureTables($db);
        $about = self::reportRows($db, 'r.reported_id = ?', [$id], 20);
        $by = self::reportRows($db, 'r.reporter_id = ?', [$id], 20);
        $u['id'] = (int)$u['id'];
        $u['role_words'] = self::ROLES[$u['role']] ?? 'Customer';
        $u['blocked'] = !empty($u['suspended_at']);
        $u['permissions'] = AdminAccess::permissions($u);
        unset($u['admin_permissions']);
        return $u + [
            'businesses' => $businesses, 'bookings' => $bookings, 'booking_count' => $bookingCount,
            'reports_about' => $about, 'reports_by' => $by,
            'log' => AdminLog::search($db, ['user_id' => (string)$id], 20)['log'],
        ];
    }

    private static function reportRows(PDO $db, string $where, array $args, int $limit): array
    {
        $s = $db->prepare("SELECT r.id, r.reporter_id, a.name AS reporter_name, a.phone AS reporter_phone, r.reported_id, b.name AS reported_name, b.phone AS reported_phone,
                b.suspended_at AS reported_blocked, r.group_id, r.reason, r.details, r.status, r.created_at, r.handled_at, r.handled_note, h.name AS handled_by_name
            FROM user_reports r JOIN users a ON a.id = r.reporter_id JOIN users b ON b.id = r.reported_id LEFT JOIN users h ON h.id = r.handled_by
            WHERE $where ORDER BY r.status = 'open' DESC, r.id DESC LIMIT $limit");
        $s->execute($args);
        return array_map(function ($r) {
            foreach (['id', 'reporter_id', 'reported_id'] as $k) $r[$k] = (int)$r[$k];
            $r['group_id'] = $r['group_id'] === null ? null : (int)$r['group_id'];
            $r['reported_blocked'] = !empty($r['reported_blocked']);
            return $r;
        }, $s->fetchAll(PDO::FETCH_ASSOC));
    }

    /** Chat reports: status open|closed|all, page of 50. */
    public static function reports(PDO $db, array $q): array
    {
        UserBlocks::ensureTables($db);
        $status = in_array($q['status'] ?? '', ['open', 'closed', 'all'], true) ? $q['status'] : 'open';
        $where = $status === 'open' ? "r.status = 'open'" : ($status === 'closed' ? "r.status <> 'open'" : '1=1');
        $counts = [];
        foreach ($db->query("SELECT status = 'open' AS o, COUNT(*) n FROM user_reports GROUP BY status = 'open'")->fetchAll(PDO::FETCH_ASSOC) as $c) $counts[$c['o'] ? 'open' : 'closed'] = (int)$c['n'];
        return ['reports' => self::reportRows($db, $where, [], 100), 'status' => $status, 'counts' => ['open' => $counts['open'] ?? 0, 'closed' => $counts['closed'] ?? 0]];
    }

    private static function target(PDO $db, int $id): array
    {
        $s = $db->prepare('SELECT id, name, phone, role, suspended_at, admin_permissions FROM users WHERE id = ? AND placeholder_court_id IS NULL');
        $s->execute([$id]);
        $u = $s->fetch(PDO::FETCH_ASSOC);
        if (!$u) throw new DomainException('User not found', 404);
        return $u;
    }

    private static function reason(mixed $text, string $what): string
    {
        $t = trim((string)$text);
        if (mb_strlen($t) < 5) throw new InvalidArgumentException("Say why you are $what (at least 5 letters)");
        if (mb_strlen($t) > 300) throw new InvalidArgumentException('Keep it under 300 letters');
        return $t;
    }

    /** Block an account: signed out everywhere, no new sign-in. Admins lose access first. */
    public static function block(PDO $db, array $admin, int $id, mixed $reason, bool $log = true): array
    {
        $why = self::reason($reason, 'blocking it');
        $u = self::target($db, $id);
        if ((int)$u['id'] === (int)$admin['id']) throw new InvalidArgumentException('You cannot block your own account');
        if (in_array($u['role'], ['admin', AdminAccess::STAFF_ROLE], true)) throw new InvalidArgumentException('Take away their admin access first');
        if (!empty($u['suspended_at'])) throw new InvalidArgumentException('This account is blocked already');
        $db->beginTransaction();
        try {
            $db->prepare('UPDATE users SET suspended_at = ?, suspended_reason = ?, auth_token = NULL WHERE id = ?')->execute([date('Y-m-d H:i:s'), $why, $id]);
            try { $db->prepare('DELETE FROM user_sessions WHERE user_id = ?')->execute([$id]); } catch (PDOException $e) { /* before v42 */ }
            if ($log) AdminLog::write($db, $admin, 'user_block', null, $id, ['reason' => $why]);
            $db->commit();
        } catch (Throwable $e) { if ($db->inTransaction()) $db->rollBack(); throw $e; }
        return self::one($db, $id);
    }

    public static function unblock(PDO $db, array $admin, int $id, mixed $reason): array
    {
        $why = self::reason($reason, 'unblocking it');
        $u = self::target($db, $id);
        if (empty($u['suspended_at'])) throw new InvalidArgumentException('This account is not blocked');
        $db->prepare('UPDATE users SET suspended_at = NULL, suspended_reason = NULL WHERE id = ?')->execute([$id]);
        AdminLog::write($db, $admin, 'user_unblock', null, $id, ['reason' => $why]);
        return self::one($db, $id);
    }

    /** Close a report: 'dismiss' (no action) or 'block' (block the reported account too). */
    public static function handle(PDO $db, array $admin, int $reportId, string $outcome, mixed $note): array
    {
        if (!in_array($outcome, ['dismiss', 'block'], true)) throw new InvalidArgumentException('Choose to close it or block the account');
        $text = self::reason($note, $outcome === 'block' ? 'blocking it' : 'closing it');
        UserBlocks::ensureTables($db);
        $s = $db->prepare('SELECT * FROM user_reports WHERE id = ?');
        $s->execute([$reportId]);
        $r = $s->fetch(PDO::FETCH_ASSOC);
        if (!$r) throw new DomainException('Report not found', 404);
        if ($r['status'] !== 'open') throw new InvalidArgumentException('This report is closed already');
        $reported = self::target($db, (int)$r['reported_id']);
        if ($outcome === 'block' && empty($reported['suspended_at'])) self::block($db, $admin, (int)$r['reported_id'], $text, false);
        $db->prepare("UPDATE user_reports SET status = ?, handled_by = ?, handled_at = ?, handled_note = ? WHERE id = ? AND status = 'open'")
            ->execute([$outcome === 'block' ? 'actioned' : 'dismissed', (int)$admin['id'], date('Y-m-d H:i:s'), $text, $reportId]);
        AdminLog::write($db, $admin, $outcome === 'block' ? 'report_block' : 'report_dismiss', null, (int)$r['reported_id'], ['report' => $reportId, 'note' => $text]);
        return self::reportRows($db, 'r.id = ?', [$reportId], 1)[0];
    }

    /** The admin team: full admins and admin staff, with what each may do. */
    public static function team(PDO $db): array
    {
        $rows = $db->query("SELECT id, name, phone, role, admin_permissions, created_at FROM users WHERE role IN ('admin', 'admin_staff') ORDER BY role = 'admin' DESC, name")->fetchAll(PDO::FETCH_ASSOC);
        $team = array_map(function ($u) {
            $p = AdminAccess::permissions($u);
            return ['id' => (int)$u['id'], 'name' => $u['name'], 'phone' => $u['phone'], 'role' => $u['role'], 'role_words' => self::ROLES[$u['role']] ?? '', 'permissions' => $p, 'created_at' => $u['created_at']];
        }, $rows);
        $labels = [];
        foreach (AdminAccess::PERMISSIONS as $k => $words) $labels[] = ['key' => $k, 'words' => $words];
        return ['team' => $team, 'permissions' => $labels];
    }

    /** Find an account by phone (last 10 digits) to give it admin access. */
    public static function byPhone(PDO $db, string $phone): ?array
    {
        $digits = preg_replace('/\D/', '', $phone);
        if (strlen($digits) < 10) throw new InvalidArgumentException('Give a 10-digit phone number');
        $s = $db->prepare('SELECT id FROM users WHERE placeholder_court_id IS NULL AND RIGHT(REPLACE(REPLACE(phone, " ", ""), "+", ""), 10) = ? ORDER BY id LIMIT 1');
        $s->execute([substr($digits, -10)]);
        $id = $s->fetchColumn();
        return $id === false ? null : self::one($db, (int)$id);
    }

    /**
     * Give, change or take away admin access: role admin (everything), admin_staff with a list
     * of permissions (view is implied), or user (no access). Full admins only.
     */
    public static function setAccess(PDO $db, array $admin, int $id, string $role, array $permissions): array
    {
        if (!in_array($role, ['admin', AdminAccess::STAFF_ROLE, 'user'], true)) throw new InvalidArgumentException('Choose full admin, admin staff or no access');
        $u = self::target($db, $id);
        if ((int)$u['id'] === (int)$admin['id']) throw new InvalidArgumentException('You cannot change your own access');
        if (!empty($u['suspended_at']) && $role !== 'user') throw new InvalidArgumentException('Unblock the account first');
        $list = $role === AdminAccess::STAFF_ROLE ? AdminAccess::clean(array_merge(['view'], array_map('strval', $permissions))) : null;
        if ($u['role'] === 'admin' && $role !== 'admin') {
            $n = (int)$db->query("SELECT COUNT(*) FROM users WHERE role = 'admin'")->fetchColumn();
            if ($n <= 1) throw new InvalidArgumentException('KoCourt needs at least one full admin');
        }
        if ($u['role'] === $role && ($role !== AdminAccess::STAFF_ROLE || (string)$u['admin_permissions'] === (string)$list)) return self::one($db, $id);
        $db->prepare('UPDATE users SET role = ?, admin_permissions = ? WHERE id = ?')->execute([$role, $list, $id]);
        AdminAccess::forget();
        $action = $role === 'user' ? 'staff_remove' : (in_array($u['role'], ['admin', AdminAccess::STAFF_ROLE], true) ? 'staff_change' : 'staff_add');
        AdminLog::write($db, $admin, $action, null, $id, ['role' => $role, 'permissions' => $list, 'was' => $u['role']]);
        return self::one($db, $id);
    }
}
