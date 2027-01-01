<?php

/**
 * Every change an admin makes from the dashboard: who, which business or user, what, when.
 * Owners and customers still hear about a change through their usual notifications; this log
 * is for KoCourt.
 */
final class AdminLog
{
    /** Words the dashboard shows for each action. */
    public const ACTIONS = [
        'venue_approve' => 'Approved the business',
        'venue_request_changes' => 'Asked for changes',
        'venue_suspend' => 'Hid the business',
        'venue_restore' => 'Showed the business again',
        'licence_approve' => 'Approved the licence',
        'licence_reject' => 'Rejected the licence',
        'licence_revoke' => 'Took back the licence',
        'business_change' => 'Changed the business',
        'refund_sent' => 'Sent a refund through Cashfree',
        'refund_approve' => 'Sent a waiting refund to Cashfree',
        'user_block' => 'Blocked the account',
        'user_unblock' => 'Unblocked the account',
        'report_dismiss' => 'Closed a report: no action',
        'report_block' => 'Closed a report: blocked the account',
        'staff_add' => 'Gave admin access',
        'staff_change' => 'Changed admin access',
        'staff_remove' => 'Took away admin access',
        'claim_approve' => 'Approved an ownership claim',
        'claim_reject' => 'Rejected an ownership claim',
        'payout_record' => 'Recorded a payout to the owner',
        'demand_contacted' => 'Contacted a place people asked for',
        'business_verified' => 'Changed the verified tick',
        'business_featured' => 'Changed the featured list',
    ];

    public static function write(PDO $db, array $admin, string $action, ?int $courtId = null, ?int $userId = null, array $detail = []): void
    {
        $text = $detail ? json_encode($detail, JSON_UNESCAPED_UNICODE) : null;
        if ($text !== null && strlen($text) > 1000) $text = json_encode(['note' => mb_substr(implode(' ', array_map('strval', array_filter($detail, 'is_scalar'))), 0, 300)], JSON_UNESCAPED_UNICODE);
        $db->prepare('INSERT INTO admin_log (admin_id, action, court_id, user_id, detail, created_at) VALUES (?, ?, ?, ?, ?, ?)')
            ->execute([(int)$admin['id'], $action, $courtId, $userId, $text, date('Y-m-d H:i:s')]);
    }

    /**
     * The log page: newest first, filtered by admin_id, action, court_id or user_id, a page of
     * $limit at a time below before_id. Returns {log, next_before} (null when there is no more).
     */
    public static function search(PDO $db, array $q, int $limit = 50): array
    {
        $limit = max(1, min(100, $limit));
        $where = [];
        $args = [];
        foreach (['admin_id' => 'l.admin_id', 'court_id' => 'l.court_id', 'user_id' => 'l.user_id'] as $key => $col) {
            if (isset($q[$key]) && ctype_digit((string)$q[$key])) { $where[] = "$col = ?"; $args[] = (int)$q[$key]; }
        }
        if (!empty($q['action']) && is_string($q['action']) && isset(self::ACTIONS[$q['action']])) { $where[] = 'l.action = ?'; $args[] = $q['action']; }
        if (isset($q['before_id']) && ctype_digit((string)$q['before_id'])) { $where[] = 'l.id < ?'; $args[] = (int)$q['before_id']; }
        $sql = 'SELECT l.id, l.admin_id, u.name AS admin_name, l.action, l.court_id, c.name AS court_name, l.user_id, t.name AS user_name, l.detail, l.created_at
            FROM admin_log l LEFT JOIN users u ON u.id = l.admin_id LEFT JOIN courts c ON c.id = l.court_id LEFT JOIN users t ON t.id = l.user_id'
            . ($where ? ' WHERE ' . implode(' AND ', $where) : '') . ' ORDER BY l.id DESC LIMIT ' . ($limit + 1);
        $s = $db->prepare($sql);
        $s->execute($args);
        $rows = array_map([self::class, 'row'], $s->fetchAll(PDO::FETCH_ASSOC));
        $more = count($rows) > $limit;
        $rows = array_slice($rows, 0, $limit);
        $actions = [];
        foreach (self::ACTIONS as $k => $words) $actions[] = ['key' => $k, 'words' => $words];
        return ['log' => $rows, 'next_before' => $more ? end($rows)['id'] : null, 'actions' => $actions];
    }

    private static function row(array $r): array
    {
        $r['id'] = (int)$r['id'];
        $r['admin_id'] = (int)$r['admin_id'];
        $r['court_id'] = $r['court_id'] === null ? null : (int)$r['court_id'];
        $r['user_id'] = $r['user_id'] === null ? null : (int)$r['user_id'];
        $r['detail'] = $r['detail'] === null ? null : json_decode($r['detail'], true);
        // A change made through the owner's pages says what it was.
        $r['words'] = is_array($r['detail']) && is_string($r['detail']['what'] ?? null) ? $r['detail']['what'] : (self::ACTIONS[$r['action']] ?? $r['action']);
        return $r;
    }

    /** Newest first, for one business, or for everything when $courtId is null. */
    public static function recent(PDO $db, ?int $courtId = null, int $limit = 50): array
    {
        $limit = max(1, min(200, $limit));
        $where = $courtId === null ? '' : 'WHERE l.court_id = ?';
        $s = $db->prepare("SELECT l.id, l.admin_id, u.name AS admin_name, l.action, l.court_id, c.name AS court_name, l.user_id, l.detail, l.created_at
            FROM admin_log l LEFT JOIN users u ON u.id = l.admin_id LEFT JOIN courts c ON c.id = l.court_id $where ORDER BY l.id DESC LIMIT $limit");
        $s->execute($courtId === null ? [] : [$courtId]);
        return array_map(function ($r) {
            $r['id'] = (int)$r['id'];
            $r['admin_id'] = (int)$r['admin_id'];
            $r['court_id'] = $r['court_id'] === null ? null : (int)$r['court_id'];
            $r['user_id'] = $r['user_id'] === null ? null : (int)$r['user_id'];
            $r['detail'] = $r['detail'] === null ? null : json_decode($r['detail'], true);
            // A change made through the owner's pages says what it was.
            $r['words'] = is_array($r['detail']) && is_string($r['detail']['what'] ?? null) ? $r['detail']['what'] : (self::ACTIONS[$r['action']] ?? $r['action']);
            return $r;
        }, $s->fetchAll(PDO::FETCH_ASSOC));
    }
}
