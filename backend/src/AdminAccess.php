<?php

require_once __DIR__ . '/Auth.php';

/**
 * Who may do what in the admin dashboard. A full admin (role 'admin') may do everything.
 * Admin staff (role 'admin_staff') may do only what users.admin_permissions lists. Adding
 * staff and changing roles stay with full admins (see docs/admin/DASHBOARD.md).
 */
final class AdminAccess
{
    public const STAFF_ROLE = 'admin_staff';

    /** What staff can be allowed, with the words the dashboard shows. 'view' is implied by any other. */
    public const PERMISSIONS = [
        'view' => 'See the dashboard, businesses, bookings and users',
        'businesses' => 'Hide, show and edit businesses; check licences',
        'bookings' => 'Cancel, move and change bookings',
        'refunds' => 'Send refunds through Cashfree',
        'users' => 'Block users and handle reports',
    ];

    /** @return list<string> what this user may do in the dashboard (empty: not an admin) */
    public static function permissions(array $user): array
    {
        $role = (string)($user['role'] ?? '');
        if ($role === 'admin') return array_merge(array_keys(self::PERMISSIONS), ['staff']);
        if ($role !== self::STAFF_ROLE) return [];
        $listed = array_values(array_intersect(array_keys(self::PERMISSIONS), self::parse($user['admin_permissions'] ?? null)));
        if ($listed && !in_array('view', $listed, true)) array_unshift($listed, 'view');
        return $listed;
    }

    public static function can(array $user, string $permission): bool
    {
        return in_array($permission, self::permissions($user), true);
    }

    /** @var array<int, ?string> stored lists already read in this request */
    private static array $stored = [];

    /**
     * Like can(), for a user from Auth::user(), which does not carry the stored list: an admin
     * staff member's list is read once per request. Owner pages and the older admin calls use
     * this, so staff given 'businesses' or 'bookings' can do those things there too.
     */
    public static function allowed(array $user, string $permission): bool
    {
        if (($user['role'] ?? '') === self::STAFF_ROLE && !array_key_exists('admin_permissions', $user)) {
            $id = (int)($user['id'] ?? 0);
            if (!array_key_exists($id, self::$stored)) {
                require_once __DIR__ . '/../config/database.php';
                $s = Database::getConnection()->prepare('SELECT admin_permissions FROM users WHERE id = ?');
                $s->execute([$id]);
                self::$stored[$id] = $s->fetchColumn() ?: null;
            }
            $user['admin_permissions'] = self::$stored[$id];
        }
        return self::can($user, $permission);
    }

    /** Forget lists read in this request (after a change, and between tests). */
    public static function forget(): void
    {
        self::$stored = [];
    }

    /** The signed-in user, or a 403 when they may not do $permission. */
    public static function require(string $permission): array
    {
        $user = Auth::require();
        if (($user['role'] ?? '') === self::STAFF_ROLE && !array_key_exists('admin_permissions', $user)) {
            require_once __DIR__ . '/../config/database.php';
            $s = Database::getConnection()->prepare('SELECT admin_permissions FROM users WHERE id = ?');
            $s->execute([(int)$user['id']]);
            $user['admin_permissions'] = $s->fetchColumn() ?: null;
        }
        if (!self::can($user, $permission)) {
            http_response_code(403);
            echo json_encode(['error' => 'You do not have access to this part of the admin dashboard.']);
            exit();
        }
        return $user;
    }

    /** A stored list cleaned: known permissions only, in a fixed order. */
    public static function clean(array $permissions): string
    {
        $keep = array_values(array_intersect(array_keys(self::PERMISSIONS), array_map('strval', $permissions)));
        return implode(',', $keep);
    }

    /** @return list<string> */
    private static function parse(?string $stored): array
    {
        return array_values(array_filter(array_map('trim', explode(',', (string)$stored))));
    }
}
