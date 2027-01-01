<?php

require_once __DIR__ . '/BusinessCategory.php';
require_once __DIR__ . '/LicenceCheck.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';

/**
 * What the admin dashboard reads (docs/admin/DASHBOARD.md): the Overview numbers and the
 * Businesses list. Changes go through the existing calls (venue review, licence review), which
 * write to AdminLog.
 */
final class AdminDashboard
{
    /** Where a business stands, in the order the dashboard lists them. */
    public const STATUSES = [
        'live' => 'Live',
        'paused' => 'Not taking bookings',
        'licence' => 'Waiting for licence',
        'pending_review' => 'Waiting for review',
        'changes_requested' => 'Changes asked',
        'approved' => 'Approved, not started',
        'draft' => 'Draft',
        'claim' => 'Claim not approved',
        'suspended' => 'Hidden by Reservd',
    ];

    /** Overview numbers for the day $today (Y-m-d): this month against the same days last month. */
    public static function overview(PDO $db, string $today): array
    {
        $monthStart = substr($today, 0, 8) . '01';
        $day = (int)substr($today, 8, 2);
        $prevStart = date('Y-m-01', strtotime("$monthStart -1 month"));
        $prevEnd = date('Y-m-d', min(strtotime("$prevStart +" . ($day - 1) . ' days'), strtotime("$monthStart -1 day")));
        $tomorrow = date('Y-m-d', strtotime("$today +1 day"));
        $prevEndNext = date('Y-m-d', strtotime("$prevEnd +1 day"));

        $count = function (string $sql, array $args) use ($db): float {
            $s = $db->prepare($sql);
            $s->execute($args);
            return (float)$s->fetchColumn();
        };
        $bookings = "SELECT COUNT(*) FROM bookings WHERE status <> 'cancelled' AND created_at >= ? AND created_at < ?";
        $money = "SELECT COALESCE(SUM(amount), 0) FROM payments WHERE status = 'paid' AND created_at >= ? AND created_at < ?";
        $users = "SELECT COUNT(*) FROM users WHERE created_at >= ? AND created_at < ?";
        $places = "SELECT COUNT(*) FROM courts WHERE created_at >= ? AND created_at < ?";
        $pair = fn(string $sql) => [
            'today' => $count($sql, [$today, $tomorrow]),
            'month' => $count($sql, [$monthStart, $tomorrow]),
            'last_month' => $count($sql, [$prevStart, $prevEndNext]),
        ];

        $kpis = [
            'bookings' => $pair($bookings),
            'money' => $pair($money),
            'new_users' => $pair($users),
            'new_businesses' => $pair($places),
            'users_total' => $count('SELECT COUNT(*) FROM users', []),
            'businesses_total' => $count('SELECT COUNT(*) FROM courts', []),
            'businesses_live' => $count('SELECT COUNT(*) FROM courts c WHERE ' . VenuePublicationPolicy::visibleSql('c'), []),
        ];
        foreach (['bookings', 'new_users', 'new_businesses'] as $k) $kpis[$k] = array_map('intval', $kpis[$k]);
        foreach (['users_total', 'businesses_total', 'businesses_live'] as $k) $kpis[$k] = (int)$kpis[$k];
        $kpis['money'] = array_map(fn($v) => round($v, 2), $kpis['money']);

        return [
            'today' => $today,
            'month_start' => $monthStart,
            'compare' => ['from' => $prevStart, 'to' => $prevEnd],
            'kpis' => $kpis,
            'daily' => self::daily($db, $today, 30),
            'sections' => self::sections($db, $monthStart, $tomorrow),
            'attention' => self::attention($db),
        ];
    }

    /** Bookings and money paid per day, the last $days days up to $today, with empty days as zero. */
    public static function daily(PDO $db, string $today, int $days): array
    {
        $from = date('Y-m-d', strtotime("$today -" . ($days - 1) . ' days'));
        $to = date('Y-m-d', strtotime("$today +1 day"));
        $out = [];
        for ($t = strtotime($from); $t <= strtotime($today); $t = strtotime('+1 day', $t)) {
            $out[date('Y-m-d', $t)] = ['date' => date('Y-m-d', $t), 'bookings' => 0, 'money' => 0.0];
        }
        $s = $db->prepare("SELECT DATE(created_at) d, COUNT(*) n FROM bookings WHERE status <> 'cancelled' AND created_at >= ? AND created_at < ? GROUP BY d");
        $s->execute([$from, $to]);
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) if (isset($out[$r['d']])) $out[$r['d']]['bookings'] = (int)$r['n'];
        $s = $db->prepare("SELECT DATE(created_at) d, SUM(amount) m FROM payments WHERE status = 'paid' AND created_at >= ? AND created_at < ? GROUP BY d");
        $s->execute([$from, $to]);
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) if (isset($out[$r['d']])) $out[$r['d']]['money'] = round((float)$r['m'], 2);
        return array_values($out);
    }

    /** Per section: businesses (all and live) and this month's bookings with their value, in menu order. */
    public static function sections(PDO $db, string $from, string $to): array
    {
        $rows = [];
        foreach (BusinessCategory::SECTORS as $key => $label) {
            $rows[$key] = ['key' => $key, 'label' => $label, 'businesses' => 0, 'live' => 0, 'bookings' => 0, 'value' => 0.0];
        }
        $sectorOf = fn(?string $category) => BusinessCategory::ALL[(string)$category]['sector'] ?? 'sports';
        $visible = VenuePublicationPolicy::visibleSql('c');
        foreach ($db->query("SELECT COALESCE(c.category, 'sports') category, COUNT(*) n, SUM($visible) live FROM courts c GROUP BY category")->fetchAll(PDO::FETCH_ASSOC) as $r) {
            $k = $sectorOf($r['category']);
            if (!isset($rows[$k])) continue;
            $rows[$k]['businesses'] += (int)$r['n'];
            $rows[$k]['live'] += (int)$r['live'];
        }
        $s = $db->prepare("SELECT COALESCE(c.category, 'sports') category, COUNT(*) n, COALESCE(SUM(b.total_price), 0) v
            FROM bookings b JOIN courts c ON c.id = b.court_id
            WHERE b.status <> 'cancelled' AND b.created_at >= ? AND b.created_at < ? GROUP BY category");
        $s->execute([$from, $to]);
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) {
            $k = $sectorOf($r['category']);
            if (!isset($rows[$k])) continue;
            $rows[$k]['bookings'] += (int)$r['n'];
            $rows[$k]['value'] += (float)$r['v'];
        }
        return array_values(array_map(fn($r) => ['value' => round($r['value'], 2)] + $r, $rows));
    }

    /** Queues waiting for Reservd, each with how many and the dashboard page that handles it. */
    public static function attention(PDO $db): array
    {
        $n = fn(string $sql) => (int)$db->query($sql)->fetchColumn();
        $safe = function (string $sql) use ($n): int {
            try { return $n($sql); } catch (PDOException $e) { return 0; } // a table an older install lacks
        };
        return [
            ['key' => 'licences', 'label' => 'Licences to check', 'count' => $safe("SELECT COUNT(*) FROM place_licences WHERE status = 'pending'"), 'page' => 'licences'],
            ['key' => 'changes', 'label' => 'Business changes to approve', 'count' => $safe("SELECT COUNT(*) FROM court_change_requests WHERE status = 'pending'"), 'page' => 'changes'],
            ['key' => 'reviews', 'label' => 'Businesses waiting for review', 'count' => $n("SELECT COUNT(*) FROM courts WHERE publication_state = 'pending_review'"), 'page' => 'businesses?status=pending_review'],
            ['key' => 'claims', 'label' => 'Claims to check', 'count' => $n("SELECT COUNT(*) FROM courts WHERE claim_status = 'pending'"), 'page' => 'claims'],
            ['key' => 'refunds', 'label' => 'Refunds needing a person', 'count' => $safe("SELECT COUNT(*) FROM refund_requests WHERE status IN ('failed', 'manual_review')")
                + $safe("SELECT COUNT(*) FROM booking_refunds WHERE status = 'manual_review' AND refund_request_id IS NULL"), 'page' => 'money'],
            ['key' => 'reports', 'label' => 'Chat reports to read', 'count' => $safe("SELECT COUNT(*) FROM user_reports WHERE status = 'open'"), 'page' => 'reports'],
            ['key' => 'payouts', 'label' => 'Payout requests', 'count' => $safe("SELECT COUNT(*) FROM payout_requests WHERE status = 'requested'"), 'page' => 'payouts'],
        ];
    }

    /** Where a business stands; one of STATUSES. */
    public static function status(array $c, ?string $today = null): string
    {
        if (!empty($c['suspended_at'])) return 'suspended';
        $claim = $c['claim_status'] ?? null;
        if ($claim !== null && $claim !== '' && $claim !== 'approved') return 'claim';
        $state = VenuePublicationPolicy::state($c);
        if ($state !== VenuePublicationPolicy::LIVE) return $state === VenuePublicationPolicy::SUSPENDED ? 'suspended' : $state;
        if (!LicenceCheck::cleared($c, $today)) return 'licence';
        if (array_key_exists('accepting_bookings', $c) && (int)$c['accepting_bookings'] === 0) return 'paused';
        return 'live';
    }

    /**
     * Every business, filtered and paged. $q: q (name, place, owner name or phone), section, kind,
     * status, sort (newest|name|bookings), page, per_page. Counts per status and section come back
     * for the filter chips, counted before the status and section filters.
     */
    public static function businesses(PDO $db, array $q, ?string $today = null): array
    {
        $where = [];
        $args = [];
        $text = trim((string)($q['q'] ?? ''));
        if ($text !== '') {
            $like = '%' . str_replace(['\\', '%', '_'], ['\\\\', '\\%', '\\_'], $text) . '%';
            $byId = ctype_digit($text) ? ' OR c.id = ?' : '';
            $where[] = "(c.name LIKE ? OR c.location LIKE ? OR u.name LIKE ? OR u.phone LIKE ? OR c.contact_phone LIKE ?$byId)";
            array_push($args, $like, $like, $like, $like, $like);
            if ($byId) $args[] = (int)$text;
        }
        $kind = (string)($q['kind'] ?? '');
        if ($kind !== '') {
            if (!BusinessCategory::exists($kind)) return self::page([], $q, [], []);
            $where[] = $kind === 'sports' ? "(c.category = 'sports' OR c.category IS NULL)" : 'c.category = ?';
            if ($kind !== 'sports') $args[] = $kind;
        }
        $sql = "SELECT c.id, c.name, c.category, c.location, c.lat, c.lng, c.created_at, c.contact_phone, c.image_url, c.is_verified, c.is_featured,
                c.publication_state, c.claim_status, c.suspended_at, c.review_note, c.licence_until, c.accepting_bookings,
                c.owner_id, u.name AS owner_name, u.phone AS owner_phone,
                (SELECT COUNT(*) FROM bookings b WHERE b.court_id = c.id AND b.status <> 'cancelled' AND b.created_at >= ?) AS bookings_30d,
                (SELECT MAX(b.created_at) FROM bookings b WHERE b.court_id = c.id) AS last_booking_at
            FROM courts c LEFT JOIN users u ON u.id = c.owner_id"
            . ($where ? ' WHERE ' . implode(' AND ', $where) : '');
        $since = date('Y-m-d', strtotime(($today ?? date('Y-m-d')) . ' -29 days'));
        $s = $db->prepare($sql);
        $s->execute(array_merge([$since], $args));
        $rows = array_map(fn($r) => self::row($r, $today), $s->fetchAll(PDO::FETCH_ASSOC));

        $section = (string)($q['section'] ?? '');
        $status = (string)($q['status'] ?? '');
        $statusCounts = array_fill_keys(array_keys(self::STATUSES), 0);
        $sectionCounts = array_fill_keys(array_keys(BusinessCategory::SECTORS), 0);
        foreach ($rows as $r) {
            if ($section === '' || $r['section'] === $section) $statusCounts[$r['status']]++;
            if ($status === '' || $r['status'] === $status) $sectionCounts[$r['section']] = ($sectionCounts[$r['section']] ?? 0) + 1;
        }
        $rows = array_values(array_filter($rows, fn($r) => ($section === '' || $r['section'] === $section) && ($status === '' || $r['status'] === $status)));
        $sort = (string)($q['sort'] ?? 'newest');
        usort($rows, match ($sort) {
            'name' => fn($a, $b) => strcasecmp($a['name'], $b['name']) ?: $a['id'] <=> $b['id'],
            'bookings' => fn($a, $b) => $b['bookings_30d'] <=> $a['bookings_30d'] ?: $b['id'] <=> $a['id'],
            default => fn($a, $b) => $b['id'] <=> $a['id'],
        });
        // A search for a number puts the business with that ID first, ahead of phones that contain it.
        if ($text !== '' && ctype_digit($text)) {
            usort($rows, fn($a, $b) => ($b['id'] === (int)$text) <=> ($a['id'] === (int)$text));
        }
        return self::page($rows, $q, $statusCounts, $sectionCounts);
    }

    private static function row(array $r, ?string $today): array
    {
        $category = BusinessCategory::exists($r['category'] ?? null) ? $r['category'] : 'sports';
        $status = self::status($r, $today);
        return [
            'id' => (int)$r['id'],
            'name' => (string)$r['name'],
            'kind' => $category,
            'kind_label' => BusinessCategory::label($category),
            'section' => BusinessCategory::ALL[$category]['sector'],
            'section_label' => BusinessCategory::SECTORS[BusinessCategory::ALL[$category]['sector']],
            'model' => BusinessCategory::model($category),
            'location' => $r['location'],
            'lat' => $r['lat'] === null ? null : (float)$r['lat'],
            'lng' => $r['lng'] === null ? null : (float)$r['lng'],
            'image_url' => $r['image_url'],
            'contact_phone' => $r['contact_phone'],
            'owner_id' => (int)$r['owner_id'],
            'owner_name' => $r['owner_name'],
            'owner_phone' => $r['owner_phone'],
            'status' => $status,
            'status_label' => self::STATUSES[$status],
            'visible' => $status === 'live' || $status === 'paused',
            'suspended' => !empty($r['suspended_at']),
            'review_note' => $r['review_note'],
            'licence_needed' => LicenceCheck::needed($category),
            'licence_until' => $r['licence_until'],
            'verified' => (int)($r['is_verified'] ?? 0) === 1,
            'featured' => (int)($r['is_featured'] ?? 0) === 1,
            'bookings_30d' => (int)$r['bookings_30d'],
            'last_booking_at' => $r['last_booking_at'],
            'created_at' => $r['created_at'],
        ];
    }

    private static function page(array $rows, array $q, array $statusCounts, array $sectionCounts): array
    {
        $per = max(1, min(100, (int)($q['per_page'] ?? 25)));
        $total = count($rows);
        $pages = max(1, (int)ceil($total / $per));
        $page = max(1, min($pages, (int)($q['page'] ?? 1)));
        $statuses = [];
        foreach (self::STATUSES as $k => $label) $statuses[] = ['key' => $k, 'label' => $label, 'count' => (int)($statusCounts[$k] ?? 0)];
        $sections = [];
        foreach (BusinessCategory::SECTORS as $k => $label) $sections[] = ['key' => $k, 'label' => $label, 'count' => (int)($sectionCounts[$k] ?? 0)];
        return [
            'businesses' => array_slice($rows, ($page - 1) * $per, $per),
            'total' => $total,
            'page' => $page,
            'pages' => $pages,
            'per_page' => $per,
            'statuses' => $statuses,
            'sections' => $sections,
        ];
    }
}
