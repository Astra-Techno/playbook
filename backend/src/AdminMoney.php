<?php

require_once __DIR__ . '/RefundService.php';
require_once __DIR__ . '/AdminLog.php';

/**
 * Bookings and money in the admin dashboard (docs/admin/DASHBOARD.md, PR 9): every booking with
 * its payment and refunds, the payments, the refund queue, and a refund an admin sends through
 * Cashfree. Refunds always go through RefundService, so the same checks with Cashfree apply.
 */
final class AdminMoney
{
    /** A refund's state, in words. */
    public const REFUND_STATES = [
        'queued' => 'Sending soon', 'manual_review' => 'Needs an admin', 'submitting' => 'Sending to Cashfree',
        'retry_wait' => 'Will try again', 'pending' => 'With the bank', 'success' => 'Refunded',
        'simulated' => 'Refunded (test payment)', 'failed' => 'Failed',
    ];

    /** Why a refund stopped, in words an admin can act on. */
    public const REFUND_REASONS = [
        'approval_required' => 'Above the automatic limit: an admin sends it',
        'missing_original_gateway' => 'No Cashfree record of the payment: refund it in the Cashfree dashboard',
        'gateway_configuration' => 'Cashfree is not set up on this server, or the payment came from another Cashfree environment',
        'missing_verified_payment' => 'The payment was never verified with Cashfree',
        'unsupported_original_split' => 'The payment was split between several accounts: refund it in the Cashfree dashboard',
        'lookup_unavailable' => 'Cashfree did not answer; it will be checked again',
        'order_lookup_unavailable' => 'Cashfree did not answer; it will be checked again',
        'refund_list_unavailable' => 'Cashfree did not answer; it will be checked again',
        'submission_uncertain' => 'Not sure Cashfree got it; it will be checked before trying again',
        'worker_error' => 'Something went wrong here; it will be tried again',
        'provider_rejected' => 'Cashfree refused the refund',
        'provider_terminal' => 'Cashfree says the refund failed',
        'provider_not_found' => 'Cashfree no longer finds the refund',
        'provider_review' => 'Cashfree has held the refund for a long time',
        'provider_mismatch' => 'Cashfree\'s record does not match ours',
        'order_mismatch' => 'Cashfree\'s order does not match the payment',
        'external_refund_detected' => 'Someone refunded this payment in the Cashfree dashboard',
        'retry_limit' => 'Tried too many times',
    ];

    public const BOOKING_FILTERS = ['upcoming', 'past', 'cancelled', 'all'];
    public const REFUND_FILTERS = [
        'review' => ['manual_review'],
        'moving' => ['queued', 'submitting', 'retry_wait', 'pending'],
        'done' => ['success', 'simulated'],
        'failed' => ['failed'],
    ];

    private static function pageOf(array $q): array
    {
        $per = max(1, min(100, (int)($q['per_page'] ?? 25)));
        $page = max(1, (int)($q['page'] ?? 1));
        return [$per, $page];
    }

    private static function paged(PDO $db, string $select, string $from, array $args, string $order, array $q, string $key): array
    {
        [$per, $page] = self::pageOf($q);
        $s = $db->prepare("SELECT COUNT(*) $from");
        $s->execute($args);
        $total = (int)$s->fetchColumn();
        $pages = max(1, (int)ceil($total / $per));
        $page = min($page, $pages);
        $offset = ($page - 1) * $per;
        $s = $db->prepare("SELECT $select $from ORDER BY $order LIMIT $per OFFSET $offset");
        $s->execute($args);
        return [$key => $s->fetchAll(PDO::FETCH_ASSOC), 'total' => $total, 'page' => $page, 'pages' => $pages, 'per_page' => $per];
    }

    /** A search box: a number finds that id, anything else a name, phone or business. */
    private static function search(string $q, array $columns, ?string $idColumn, array &$args): string
    {
        $q = trim(mb_substr($q, 0, 80));
        if ($q === '') return '';
        // A short number is an id; a phone number has ten digits.
        if ($idColumn && ctype_digit($q) && strlen($q) <= 7) { $args[] = (int)$q; return " AND $idColumn = ?"; }
        $like = '%' . addcslashes($q, '%_\\') . '%';
        $parts = [];
        foreach ($columns as $c) { $parts[] = "$c LIKE ?"; $args[] = $like; }
        return ' AND (' . implode(' OR ', $parts) . ')';
    }

    /**
     * Bookings of every business: q (booking id, customer, phone, business), when
     * (upcoming|past|cancelled|all), kind, court_id, page, per_page. Upcoming is soonest first.
     */
    public static function bookings(PDO $db, array $q, string $now): array
    {
        $args = [];
        $where = 'WHERE 1=1';
        $when = in_array($q['when'] ?? '', self::BOOKING_FILTERS, true) ? $q['when'] : 'upcoming';
        if ($when === 'upcoming') { $where .= " AND b.status <> 'cancelled' AND b.end_time >= ?"; $args[] = $now; }
        if ($when === 'past') { $where .= " AND b.status <> 'cancelled' AND b.end_time < ?"; $args[] = $now; }
        if ($when === 'cancelled') $where .= " AND b.status = 'cancelled'";
        if (!empty($q['kind']) && is_string($q['kind'])) { $where .= ' AND c.category = ?'; $args[] = $q['kind']; }
        if (!empty($q['court_id']) && ctype_digit((string)$q['court_id'])) { $where .= ' AND b.court_id = ?'; $args[] = (int)$q['court_id']; }
        $where .= self::search((string)($q['q'] ?? ''), ['u.name', 'u.phone', 'b.guest_name', 'b.guest_phone', 'c.name'], 'b.id', $args);
        $from = "FROM bookings b JOIN courts c ON c.id = b.court_id LEFT JOIN users u ON u.id = b.user_id LEFT JOIN payments p ON p.id = b.payment_id $where";
        $select = "b.id, b.type, b.status, b.payment_status, b.start_time, b.end_time, b.total_price, b.created_at, b.booking_group, b.payment_id,
            b.collection_method, b.court_id, c.name AS court_name, c.category, COALESCE(NULLIF(b.guest_name, ''), u.name) AS customer_name,
            COALESCE(NULLIF(b.guest_phone, ''), u.phone) AS customer_phone, p.status AS payment_state, p.amount AS paid_amount";
        $out = self::paged($db, $select, $from, $args, $when === 'upcoming' ? 'b.start_time ASC, b.id' : 'b.start_time DESC, b.id DESC', $q, 'bookings');
        $out['bookings'] = array_map(fn($r) => self::bookingRow($r), $out['bookings']);
        $out['when'] = $when;
        return $out;
    }

    private static function bookingRow(array $r): array
    {
        foreach (['id', 'court_id', 'payment_id'] as $k) $r[$k] = $r[$k] === null ? null : (int)$r[$k];
        $r['total_price'] = round((float)$r['total_price'], 2);
        $r['paid_amount'] = $r['paid_amount'] === null ? null : round((float)$r['paid_amount'], 2);
        $r['paid_online'] = $r['payment_id'] !== null && in_array($r['payment_state'], ['paid', 'refund_pending'], true);
        return $r;
    }

    /** One booking with the other sessions of its order, its payment, the refunds and what is left to refund. */
    public static function booking(PDO $db, int $id): ?array
    {
        $s = $db->prepare("SELECT b.*, c.name AS court_name, c.category, c.owner_id, o.name AS owner_name, o.phone AS owner_phone,
                u.name AS user_name, u.phone AS user_phone
            FROM bookings b JOIN courts c ON c.id = b.court_id LEFT JOIN users u ON u.id = b.user_id LEFT JOIN users o ON o.id = c.owner_id WHERE b.id = ?");
        $s->execute([$id]);
        $b = $s->fetch(PDO::FETCH_ASSOC);
        if (!$b) return null;
        $sessions = [];
        if (!empty($b['booking_group'])) {
            $g = $db->prepare('SELECT id, start_time, end_time, status, total_price FROM bookings WHERE booking_group = ? ORDER BY start_time, id');
            $g->execute([$b['booking_group']]);
            $sessions = array_map(fn($r) => ['id' => (int)$r['id'], 'start_time' => $r['start_time'], 'end_time' => $r['end_time'], 'status' => $r['status'], 'total_price' => round((float)$r['total_price'], 2)], $g->fetchAll(PDO::FETCH_ASSOC));
        }
        $payments = [];
        $ids = array_filter([(int)($b['payment_id'] ?? 0)]);
        if (!empty($b['booking_group'])) {
            try {
                $i = $db->prepare('SELECT DISTINCT payment_id FROM booking_installments WHERE booking_group = ? AND payment_id IS NOT NULL');
                $i->execute([$b['booking_group']]);
                foreach ($i->fetchAll(PDO::FETCH_COLUMN) as $pid) $ids[] = (int)$pid;
            } catch (PDOException $e) { /* no installments table yet */ }
        }
        foreach (array_values(array_unique($ids)) as $pid) {
            $p = self::payment($db, $pid);
            if ($p) $payments[] = $p;
        }
        $legacy = [];
        try {
            $l = $db->prepare('SELECT id, amount_paise, status, created_at FROM booking_refunds WHERE booking_id = ? AND refund_request_id IS NULL ORDER BY id');
            $l->execute([$id]);
            $legacy = array_map(fn($r) => ['id' => (int)$r['id'], 'amount' => (int)$r['amount_paise'] / 100, 'status' => $r['status'], 'created_at' => $r['created_at']], $l->fetchAll(PDO::FETCH_ASSOC));
        } catch (PDOException $e) { /* older copy */ }
        $snapshot = json_decode($b['commerce_snapshot'] ?? 'null', true);
        return [
            'id' => (int)$b['id'], 'type' => $b['type'], 'status' => $b['status'], 'payment_status' => $b['payment_status'],
            'start_time' => $b['start_time'], 'end_time' => $b['end_time'], 'created_at' => $b['created_at'],
            'total_price' => round((float)$b['total_price'], 2), 'collection_method' => $b['collection_method'],
            'court' => ['id' => (int)$b['court_id'], 'name' => $b['court_name'], 'category' => $b['category'], 'owner_name' => $b['owner_name'], 'owner_phone' => $b['owner_phone']],
            'customer' => ['id' => $b['user_id'] === null ? null : (int)$b['user_id'], 'name' => trim((string)$b['guest_name']) !== '' ? $b['guest_name'] : $b['user_name'],
                'phone' => trim((string)$b['guest_phone']) !== '' ? $b['guest_phone'] : $b['user_phone'], 'entered_by_business' => trim((string)$b['guest_name']) !== ''],
            'event_type' => $b['event_type'] ?? null, 'notes' => $b['notes'] ?? null,
            'sessions' => $sessions, 'payments' => $payments, 'legacy_refunds' => $legacy,
            'policy' => is_array($snapshot) ? ($snapshot['policy']['cancellation.enabled'] ?? null) : null,
            'can_cancel' => $b['status'] !== 'cancelled' && strtotime($b['start_time'] . ' Asia/Kolkata') > time(),
        ];
    }

    /** A payment with its refunds and what can still be refunded, by part (venue, KoCourt fee). */
    public static function payment(PDO $db, int $id): ?array
    {
        $s = $db->prepare('SELECT p.*, u.name AS user_name, u.phone AS user_phone FROM payments p LEFT JOIN users u ON u.id = p.user_id WHERE p.id = ?');
        $s->execute([$id]);
        $p = $s->fetch(PDO::FETCH_ASSOC);
        if (!$p) return null;
        $r = $db->prepare('SELECT * FROM refund_requests WHERE payment_id = ? ORDER BY id');
        $r->execute([$id]);
        $refunds = array_map([self::class, 'refundRow'], $r->fetchAll(PDO::FETCH_ASSOC));
        $snapshot = json_decode($p['commerce_snapshot'] ?? 'null', true);
        return [
            'id' => (int)$p['id'], 'type' => $p['type'], 'status' => $p['status'], 'amount' => round((float)$p['amount'], 2),
            'order_id' => $p['cf_order_id'], 'created_at' => $p['created_at'],
            'mode' => $snapshot['gateway']['mode'] ?? null, 'environment' => $snapshot['gateway']['environment'] ?? null,
            'customer' => ['id' => $p['user_id'] === null ? null : (int)$p['user_id'], 'name' => $p['user_name'], 'phone' => $p['user_phone']],
            'refunds' => $refunds,
            'refundable' => self::refundable($p, $refunds),
        ];
    }

    /** What is left to refund: the paid amount and each part, less every refund asked for. */
    public static function refundable(array $p, array $refunds): array
    {
        $snapshot = json_decode($p['commerce_snapshot'] ?? 'null', true);
        $price = $snapshot['price'] ?? null;
        $usedVenue = $usedFee = $used = 0;
        foreach ($refunds as $r) { $used += $r['amount_paise']; $usedVenue += $r['venue_paise']; $usedFee += $r['fee_paise']; }
        $paid = (int)round((float)$p['amount'] * 100);
        if (!in_array($p['status'], ['paid', 'refund_pending'], true) || !is_array($price)) {
            return ['total' => 0, 'venue' => 0, 'fee' => 0, 'why' => !is_array($price) && in_array($p['status'], ['paid', 'refund_pending'], true) ? 'no_breakdown' : 'not_paid'];
        }
        $venue = max(0, (int)($price['venue']['total'] ?? 0) - $usedVenue);
        $fee = max(0, (int)($price['fee']['total'] ?? 0) - $usedFee);
        $total = max(0, min($paid - $used, $venue + $fee));
        return ['total' => $total / 100, 'venue' => $venue / 100, 'fee' => $fee / 100, 'why' => $total > 0 ? null : 'all_refunded'];
    }

    private static function refundRow(array $r): array
    {
        return [
            'id' => (int)$r['id'], 'payment_id' => (int)$r['payment_id'], 'booking_id' => $r['booking_id'] === null ? null : (int)$r['booking_id'],
            'reason' => $r['reason'], 'amount' => (int)$r['amount_paise'] / 100, 'amount_paise' => (int)$r['amount_paise'],
            'venue_paise' => (int)$r['venue_paise'], 'fee_paise' => (int)$r['fee_paise'],
            'status' => $r['status'], 'status_words' => self::REFUND_STATES[$r['status']] ?? $r['status'],
            'error_code' => $r['error_code'], 'error_words' => $r['error_code'] === null ? null : (self::REFUND_REASONS[$r['error_code']] ?? str_replace('_', ' ', $r['error_code'])),
            'reference' => $r['refund_id'], 'bank_reference' => $r['bank_reference'], 'attempts' => (int)$r['attempts'],
            'created_at' => $r['created_at'], 'updated_at' => $r['updated_at'],
            'can_send' => in_array($r['status'], ['manual_review', 'retry_wait', 'queued'], true) && !empty($r['request_body']),
            'can_check' => !in_array($r['status'], ['success', 'simulated'], true) && (!empty($r['provider_status']) || (int)$r['attempts'] > 0),
        ];
    }

    /** The business a payment was for. */
    public static function courtOfPayment(PDO $db, int $paymentId): ?int
    {
        $s = $db->prepare('SELECT court_id FROM bookings WHERE payment_id = ? LIMIT 1');
        $s->execute([$paymentId]);
        $c = $s->fetchColumn();
        if ($c !== false) return (int)$c;
        try {
            $s = $db->prepare('SELECT b.court_id FROM booking_installments i JOIN bookings b ON b.booking_group = i.booking_group WHERE i.payment_id = ? LIMIT 1');
            $s->execute([$paymentId]);
            $c = $s->fetchColumn();
            return $c === false ? null : (int)$c;
        } catch (PDOException $e) { return null; }
    }

    /** Payments: q (payment id, customer, phone, order id), status (paid|refund_pending|failed|all), page. */
    public static function payments(PDO $db, array $q): array
    {
        $args = [];
        $where = 'WHERE 1=1';
        $status = in_array($q['status'] ?? '', ['paid', 'refund_pending', 'failed', 'all'], true) ? $q['status'] : 'all';
        if ($status !== 'all') { $where .= ' AND p.status = ?'; $args[] = $status; }
        $where .= self::search((string)($q['q'] ?? ''), ['u.name', 'u.phone', 'p.cf_order_id'], 'p.id', $args);
        $from = "FROM payments p LEFT JOIN users u ON u.id = p.user_id $where";
        $select = "p.id, p.type, p.status, p.amount, p.cf_order_id, p.created_at, u.name AS customer_name, u.phone AS customer_phone,
            (SELECT COALESCE(SUM(r.amount_paise), 0) FROM refund_requests r WHERE r.payment_id = p.id AND r.status <> 'failed') AS refunded_paise,
            (SELECT b.court_id FROM bookings b WHERE b.payment_id = p.id LIMIT 1) AS court_id";
        $out = self::paged($db, $select, $from, $args, 'p.id DESC', $q, 'payments');
        $names = [];
        foreach ($out['payments'] as &$p) {
            $p['id'] = (int)$p['id'];
            $p['amount'] = round((float)$p['amount'], 2);
            $p['refunded'] = (int)$p['refunded_paise'] / 100;
            unset($p['refunded_paise']);
            $p['court_id'] = $p['court_id'] === null ? self::courtOfPayment($db, $p['id']) : (int)$p['court_id'];
            if ($p['court_id'] !== null) $names[$p['court_id']] = null;
        }
        unset($p);
        if ($names) {
            $ids = array_keys($names);
            $s = $db->prepare('SELECT id, name FROM courts WHERE id IN (' . implode(',', array_fill(0, count($ids), '?')) . ')');
            $s->execute($ids);
            $names = array_column($s->fetchAll(PDO::FETCH_ASSOC), 'name', 'id');
        }
        foreach ($out['payments'] as &$p) $p['court_name'] = $p['court_id'] === null ? null : ($names[$p['court_id']] ?? null);
        unset($p);
        $out['status'] = $status;
        return $out;
    }

    /** The refund queue: status (review|moving|done|failed|all), page. Needs-an-admin first. */
    public static function refunds(PDO $db, array $q): array
    {
        $args = [];
        $where = 'WHERE 1=1';
        $status = isset(self::REFUND_FILTERS[$q['status'] ?? '']) || ($q['status'] ?? '') === 'all' ? $q['status'] : 'review';
        if ($status !== 'all') {
            $list = self::REFUND_FILTERS[$status];
            $where .= ' AND r.status IN (' . implode(',', array_fill(0, count($list), '?')) . ')';
            array_push($args, ...$list);
        }
        $where .= self::search((string)($q['q'] ?? ''), ['u.name', 'u.phone', 'r.refund_id'], 'r.id', $args);
        $from = "FROM refund_requests r JOIN payments p ON p.id = r.payment_id LEFT JOIN users u ON u.id = p.user_id $where";
        $out = self::paged($db, 'r.*, u.name AS customer_name, u.phone AS customer_phone', $from, $args, 'r.id DESC', $q, 'refunds');
        $out['refunds'] = array_map(function ($r) use ($db) {
            $row = self::refundRow($r);
            $row['customer'] = ['name' => $r['customer_name'], 'phone' => $r['customer_phone']];
            $court = $row['booking_id'] ? null : self::courtOfPayment($db, $row['payment_id']);
            if ($row['booking_id']) {
                $s = $db->prepare('SELECT court_id FROM bookings WHERE id = ?');
                $s->execute([$row['booking_id']]);
                $court = ($c = $s->fetchColumn()) === false ? null : (int)$c;
            }
            $row['court_id'] = $court;
            if ($court) {
                $s = $db->prepare('SELECT name FROM courts WHERE id = ?');
                $s->execute([$court]);
                $row['court_name'] = $s->fetchColumn() ?: null;
            } else $row['court_name'] = null;
            return $row;
        }, $out['refunds']);
        $counts = [];
        foreach (self::REFUND_FILTERS as $k => $list) {
            $s = $db->prepare('SELECT COUNT(*) FROM refund_requests WHERE status IN (' . implode(',', array_fill(0, count($list), '?')) . ')');
            $s->execute($list);
            $counts[$k] = (int)$s->fetchColumn();
        }
        $out['counts'] = $counts;
        $out['status'] = $status;
        return $out;
    }

    /** Money in and out over the last 30 days, and what waits for an admin. */
    public static function summary(PDO $db, string $today): array
    {
        $from = date('Y-m-d 00:00:00', strtotime("$today -29 days"));
        $s = $db->prepare("SELECT COALESCE(SUM(amount), 0), COUNT(*) FROM payments WHERE status IN ('paid', 'refund_pending') AND created_at >= ?");
        $s->execute([$from]);
        [$paid, $count] = $s->fetch(PDO::FETCH_NUM);
        $s = $db->prepare("SELECT COALESCE(SUM(amount_paise), 0) FROM refund_requests WHERE status IN ('success', 'simulated') AND created_at >= ?");
        $s->execute([$from]);
        $refunded = (int)$s->fetchColumn();
        $s = $db->query("SELECT COUNT(*), COALESCE(SUM(amount_paise), 0) FROM refund_requests WHERE status = 'manual_review'");
        [$review, $reviewAmount] = $s->fetch(PDO::FETCH_NUM);
        try { $legacy = (int)$db->query("SELECT COUNT(*) FROM booking_refunds WHERE status = 'manual_review' AND refund_request_id IS NULL")->fetchColumn(); }
        catch (PDOException $e) { $legacy = 0; }
        $s = $db->query("SELECT COUNT(*) FROM refund_requests WHERE status IN ('queued', 'submitting', 'retry_wait', 'pending')");
        return [
            'legacy_review' => $legacy,
            'paid' => round((float)$paid, 2), 'payments' => (int)$count, 'refunded' => $refunded / 100,
            'review' => (int)$review, 'review_amount' => (int)$reviewAmount / 100, 'moving' => (int)$s->fetchColumn(), 'since' => substr($from, 0, 10),
        ];
    }

    /**
     * An admin's refund of part or all of a payment, without cancelling the booking: the venue's part
     * first, then KoCourt's fee. It is sent to Cashfree straight away as approved by this admin.
     */
    public static function refund(PDO $db, array $admin, int $paymentId, array $body, ?RefundGateway $gateway = null): array
    {
        $reason = trim((string)($body['reason'] ?? ''));
        if (mb_strlen($reason) < 5) throw new InvalidArgumentException('Say why you are refunding it (at least 5 letters)');
        if (mb_strlen($reason) > 200) throw new InvalidArgumentException('Keep the reason under 200 letters');
        $amount = $body['amount'] ?? null;
        if (!is_numeric($amount)) throw new InvalidArgumentException('Give the amount to refund');
        $paise = (int)round((float)$amount * 100);
        if ($paise <= 0 || abs((float)$amount * 100 - $paise) > 0.001) throw new InvalidArgumentException('Give the amount in rupees and paise, above 0');
        $db->beginTransaction();
        try {
            $p = self::payment($db, $paymentId);
            if (!$p) throw new DomainException('Payment not found', 404);
            $left = $p['refundable'];
            if ($left['why'] === 'no_breakdown') throw new InvalidArgumentException('This payment has no price breakdown: refund it in the Cashfree dashboard');
            if ($left['why'] === 'not_paid') throw new InvalidArgumentException('This payment was not received, so there is nothing to refund');
            $leftPaise = (int)round($left['total'] * 100);
            if ($paise > $leftPaise) throw new InvalidArgumentException($leftPaise === 0 ? 'This payment has been refunded in full already' : 'At most ₹' . number_format($leftPaise / 100, 2) . ' is left to refund');
            $venue = min($paise, (int)round($left['venue'] * 100));
            $fee = $paise - $venue;
            $n = count(array_filter($p['refunds'], fn($r) => $r['reason'] === 'admin_refund')) + 1;
            $booking = $db->prepare('SELECT id FROM bookings WHERE payment_id = ? ORDER BY start_time LIMIT 1');
            $booking->execute([$paymentId]);
            $bookingId = ($b = $booking->fetchColumn()) === false ? null : (int)$b;
            $service = new RefundService($db, $gateway);
            $row = $service->enqueue($paymentId, $bookingId, "admin:$paymentId:$n", 'admin_refund', $venue, $fee, (int)$admin['id']);
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            if ($e instanceof LogicException && !$e instanceof InvalidArgumentException && !$e instanceof DomainException) throw new InvalidArgumentException('This refund does not fit the payment: ' . $e->getMessage());
            throw $e;
        }
        AdminLog::write($db, $admin, 'refund_sent', self::courtOfPayment($db, $paymentId), $p['customer']['id'], ['amount' => $paise / 100, 'payment' => $paymentId, 'reason' => $reason]);
        if (in_array($row['status'], ['queued', 'manual_review'], true)) {
            try { $row = $service->process((int)$row['id'], true, false, (int)$admin['id']); }
            catch (Throwable $e) { /* the refund is saved; the worker and the queue retry it */ }
        }
        return self::refundRow($row);
    }

    /** Send a refund that waits for an admin to Cashfree, or ask Cashfree where it stands. */
    public static function act(PDO $db, array $admin, int $refundId, string $action, ?RefundGateway $gateway = null): array
    {
        $s = $db->prepare('SELECT * FROM refund_requests WHERE id = ?');
        $s->execute([$refundId]);
        $r = $s->fetch(PDO::FETCH_ASSOC);
        if (!$r) throw new DomainException('Refund not found', 404);
        $row = (new RefundService($db, $gateway))->process($refundId, $action === 'send', $action === 'check', (int)$admin['id']);
        $court = $r['booking_id'] ? null : self::courtOfPayment($db, (int)$r['payment_id']);
        if ($r['booking_id']) {
            $c = $db->prepare('SELECT court_id FROM bookings WHERE id = ?');
            $c->execute([(int)$r['booking_id']]);
            $court = ($v = $c->fetchColumn()) === false ? null : (int)$v;
        }
        if ($action === 'send') AdminLog::write($db, $admin, 'refund_approve', $court, null, ['refund' => $refundId, 'amount' => (int)$r['amount_paise'] / 100, 'now' => $row['status']]);
        return self::refundRow($row);
    }
}
