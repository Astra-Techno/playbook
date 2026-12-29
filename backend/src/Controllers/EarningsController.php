<?php

require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../SettlementMath.php';
require_once __DIR__ . '/../BookingExportQuery.php';
require_once __DIR__ . '/../PayoutRequest.php';

class EarningsController {
    /**
     * From a balance payment (its reference is the installment) to one booking of its group,
     * so the payment is counted once however many sessions the booking has.
     */
    private const BALANCE_JOIN = "JOIN booking_installments i ON p.reference_id = i.id
                JOIN bookings b ON b.id = (SELECT MIN(g.id) FROM bookings g WHERE g.booking_group = i.booking_group)";

    // GET /earnings[?owner_id=X]
    public function index(): void {
        $authUser = Auth::require();
        // The signed-in owner by default; an admin may name another owner.
        $owner_id = (int)($_GET['owner_id'] ?? 0) ?: (int)$authUser['id'];
        if ((int)$authUser['id'] !== $owner_id && ($authUser['role'] ?? '') !== 'admin') {
            http_response_code(403);
            echo json_encode(['message' => 'Forbidden']);
            return;
        }

        $db = Database::getConnection();

        // ── Aggregate helpers ──────────────────────────────────────────────────
        $weekStart  = date('Y-m-d', strtotime('monday this week'));
        $monthStart = date('Y-m-01');
        $today      = date('Y-m-d');

        $totalEarned  = $this->sumEarnings($db, $owner_id, null, null);
        $thisWeek     = $this->sumEarnings($db, $owner_id, $weekStart, null);
        $thisMonth    = $this->sumEarnings($db, $owner_id, $monthStart, null);
        $todayEarned  = $this->sumEarnings($db, $owner_id, $today, null);
        // Cash and UPI taken at the desk: already with the owner, so never part of payouts.
        $desk = [
            'today'      => $this->sumDesk($db, $owner_id, $today),
            'this_week'  => $this->sumDesk($db, $owner_id, $weekStart),
            'this_month' => $this->sumDesk($db, $owner_id, $monthStart),
        ];

        // Total paid out
        $stmt = $db->prepare("SELECT COALESCE(SUM(amount),0) FROM payouts WHERE owner_id = ?");
        $stmt->execute([$owner_id]);
        $totalPaidOut = (float)$stmt->fetchColumn();

        $notYetPaidOut = SettlementMath::notYetPaidOut($totalEarned, $totalPaidOut);

        // ── Recent transactions (last 30) ──────────────────────────────────────
        $transactions = $this->getTransactions($db, $owner_id, 30);

        // ── Payout history ────────────────────────────────────────────────────
        $pStmt = $db->prepare(
            "SELECT id, amount, note, paid_at FROM payouts WHERE owner_id = ? ORDER BY paid_at DESC"
        );
        $pStmt->execute([$owner_id]);
        $payouts = $pStmt->fetchAll(PDO::FETCH_ASSOC);

        http_response_code(200);
        echo json_encode([
            'summary' => [
                'total_earned'     => $totalEarned,
                'today'            => $todayEarned,
                'this_week'        => $thisWeek,
                'this_month'       => $thisMonth,
                'total_paid_out'   => $totalPaidOut,
                'not_yet_paid_out' => $notYetPaidOut,
                'pending_payout'   => $notYetPaidOut,
                'desk'             => $desk,
            ],
            'transactions' => $transactions,
            'payouts'      => $payouts,
            'payout_requests' => $this->ownerPayoutRequests($db, $owner_id),
        ]);
    }

    // POST /payout-requests { amount, note? }
    // The signed-in owner asks for a transfer. This does not insert a payout.
    public function requestPayout(): void {
        $authUser = Auth::require();
        $data = json_decode(file_get_contents('php://input'));
        $ownerId = (int)$authUser['id'];
        $amount = is_object($data) ? (float)($data->amount ?? 0) : 0;
        $note = is_object($data) ? trim((string)($data->note ?? '')) : '';
        $db = Database::getConnection();
        $this->ensurePayoutRequests($db);
        $open = $db->prepare("SELECT id FROM payout_requests WHERE owner_id = ? AND status = 'requested' LIMIT 1");
        $open->execute([$ownerId]);
        $paid = $db->prepare('SELECT COALESCE(SUM(amount),0) FROM payouts WHERE owner_id = ?');
        $paid->execute([$ownerId]);
        $available = SettlementMath::notYetPaidOut($this->sumEarnings($db, $ownerId, null, null), (float)$paid->fetchColumn());
        $plan = PayoutRequest::plan($available, $amount, (bool)$open->fetchColumn(), $note);
        if (!$plan['ok']) {
            http_response_code(422);
            echo json_encode(['message' => $plan['message']]);
            return;
        }
        $db->prepare('INSERT INTO payout_requests (owner_id, amount, note, status) VALUES (?, ?, ?, ?)')
           ->execute([$ownerId, $plan['amount'], $plan['note'] !== '' ? $plan['note'] : null, 'requested']);
        http_response_code(201);
        echo json_encode([
            'message' => 'Payout requested',
            'id' => (int)$db->lastInsertId(),
            'amount' => $plan['amount'],
        ]);
    }

    // GET /payout-requests — an owner sees their own. An admin sees open requests.
    public function listPayoutRequests(): void {
        $authUser = Auth::require();
        $db = Database::getConnection();
        $this->ensurePayoutRequests($db);
        if (($authUser['role'] ?? '') === 'admin') {
            $stmt = $db->query(
                "SELECT r.id, r.owner_id, r.amount, r.note, r.status, r.created_at, u.name AS owner_name, u.phone AS owner_phone
                 FROM payout_requests r
                 LEFT JOIN users u ON u.id = r.owner_id
                 WHERE r.status = 'requested'
                 ORDER BY r.id DESC"
            );
            echo json_encode(['requests' => $stmt->fetchAll(PDO::FETCH_ASSOC)]);
            return;
        }
        echo json_encode(['requests' => $this->ownerPayoutRequests($db, (int)$authUser['id'])]);
    }

    // POST /payouts  { owner_id, amount, note }  — admin records a manual payout
    public function createPayout(): void {
        $authUser = Auth::requireAdmin();
        $data     = json_decode(file_get_contents('php://input'));
        $owner_id = (int)($data->owner_id ?? 0);
        $amount   = round(floatval($data->amount ?? 0), 2);
        $note     = trim($data->note ?? '');

        if (!$owner_id || $amount <= 0) {
            http_response_code(400);
            echo json_encode(['message' => 'owner_id and amount are required']);
            return;
        }

        $db   = Database::getConnection();
        $stmt = $db->prepare(
            "INSERT INTO payouts (owner_id, amount, note, recorded_by) VALUES (?, ?, ?, ?)"
        );
        $stmt->execute([$owner_id, $amount, $note ?: null, (int)$authUser['id']]);
        $id = $db->lastInsertId();
        PayoutRequest::settleOpen($db, $owner_id);

        http_response_code(201);
        echo json_encode(['message' => 'Payout recorded', 'id' => $id]);
    }

    // GET /earnings/ledger[?owner_id=X][&type=booking|subscription|payout][&from=YYYY-MM-DD][&to=YYYY-MM-DD]
    public function ledger(): void {
        $authUser = Auth::require();
        // The signed-in owner by default; an admin may name another owner.
        $owner_id = (int)($_GET['owner_id'] ?? 0) ?: (int)$authUser['id'];
        if ((int)$authUser['id'] !== $owner_id && ($authUser['role'] ?? '') !== 'admin') {
            http_response_code(403);
            echo json_encode(['message' => 'Forbidden']);
            return;
        }

        $type = $_GET['type'] ?? 'all';   // all | booking | subscription | payout
        $from = $_GET['from'] ?? null;
        $to   = $_GET['to']   ?? null;

        $db = Database::getConnection();

        // ── Credits: bookings ─────────────────────────────────────────────────
        $credits = [];

        if ($type === 'all' || $type === 'booking') {
            $extra = "AND p.status IN ('paid','demo')";
            $params = [$owner_id];
            if ($from) { $extra .= " AND p.created_at >= ?"; $params[] = $from; }
            if ($to)   { $extra .= " AND p.created_at <= ?"; $params[] = $to . ' 23:59:59'; }

            $sql = "
                SELECT p.id, 'booking' AS kind, p.amount, p.created_at AS dated,
                       c.name AS label, u.name AS party
                FROM payments p
                JOIN bookings b ON p.reference_id = b.id
                JOIN courts c ON b.court_id = c.id
                JOIN users u ON b.user_id = u.id
                WHERE c.owner_id = ? AND p.type = 'booking' $extra
                UNION ALL
                SELECT p.id, 'booking' AS kind, p.amount, p.created_at AS dated,
                       c.name AS label, u.name AS party
                FROM payments p
                " . self::BALANCE_JOIN . "
                JOIN courts c ON b.court_id = c.id
                JOIN users u ON p.user_id = u.id
                WHERE c.owner_id = ? AND p.type = 'balance' $extra
            ";
            $stmt = $db->prepare($sql);
            $stmt->execute(array_merge($params, $params));
            $credits = array_merge($credits, $stmt->fetchAll(PDO::FETCH_ASSOC));
        }

        if ($type === 'all' || $type === 'subscription') {
            $extra = "AND p.status IN ('paid','demo') AND p.type = 'subscription'";
            $params = [$owner_id];
            if ($from) { $extra .= " AND p.created_at >= ?"; $params[] = $from; }
            if ($to)   { $extra .= " AND p.created_at <= ?"; $params[] = $to . ' 23:59:59'; }

            $sql = "
                SELECT p.id, 'subscription' AS kind, p.amount, p.created_at AS dated,
                       c.name AS label, u.name AS party
                FROM payments p
                JOIN user_subscriptions s ON p.reference_id = s.id
                JOIN courts c ON s.court_id = c.id
                JOIN users u ON s.user_id = u.id
                WHERE c.owner_id = ? $extra
            ";
            $stmt = $db->prepare($sql);
            $stmt->execute($params);
            $credits = array_merge($credits, $stmt->fetchAll(PDO::FETCH_ASSOC));
        }

        // ── Debits: payouts ────────────────────────────────────────────────────
        $debits = [];
        if ($type === 'all' || $type === 'payout') {
            $extra = '';
            $params = [$owner_id];
            if ($from) { $extra .= " AND paid_at >= ?"; $params[] = $from; }
            if ($to)   { $extra .= " AND paid_at <= ?"; $params[] = $to . ' 23:59:59'; }

            $stmt = $db->prepare(
                "SELECT id, 'payout' AS kind, amount, paid_at AS dated,
                        COALESCE(note,'Payout') AS label, 'Platform' AS party
                 FROM payouts WHERE owner_id = ? $extra"
            );
            $stmt->execute($params);
            $debits = $stmt->fetchAll(PDO::FETCH_ASSOC);
        }

        // ── Merge, sort by date desc, add running balance ──────────────────────
        // Confirmed refunds are separate debits; pending requests are not money movement.
        if (in_array($type, ['all','booking','subscription'], true)) {
            // A hall's balance is part of its booking, so it is listed with bookings.
            $filter = $type === 'all' ? '' : ($type === 'booking' ? " AND p.type IN ('booking','balance')" : " AND p.type='subscription'");
            $params=[$owner_id];
            if ($from) { $filter.=' AND r.updated_at>=?'; $params[]=$from; }
            if ($to) { $filter.=' AND r.updated_at<=?'; $params[]=$to.' 23:59:59'; }
            $stmt=$db->prepare("SELECT r.id,'refund' AS kind,r.amount_paise/100 AS amount,r.updated_at AS dated,c.name AS label,'Customer refund' AS party
                FROM refund_requests r JOIN payments p ON p.id=r.payment_id
                LEFT JOIN booking_installments i ON p.type='balance' AND p.reference_id=i.id
                LEFT JOIN bookings b ON b.id = CASE WHEN p.type='booking' THEN p.reference_id
                    WHEN p.type='balance' THEN (SELECT MIN(g.id) FROM bookings g WHERE g.booking_group=i.booking_group) END
                LEFT JOIN user_subscriptions us ON p.type='subscription' AND p.reference_id=us.id
                JOIN courts c ON c.id=COALESCE(b.court_id,us.court_id)
                WHERE c.owner_id=? AND r.status='success' $filter");
            $stmt->execute($params); $debits=array_merge($debits,$stmt->fetchAll(PDO::FETCH_ASSOC));
        }

        $all = [];
        foreach ($credits as $r) {
            $all[] = ['id' => $r['id'], 'kind' => $r['kind'], 'amount' => (float)$r['amount'],
                      'dated' => $r['dated'], 'label' => $r['label'], 'party' => $r['party'], 'direction' => 'credit'];
        }
        foreach ($debits as $r) {
            $all[] = ['id' => $r['id'], 'kind' => $r['kind'], 'amount' => (float)$r['amount'],
                      'dated' => $r['dated'], 'label' => $r['label'], 'party' => $r['party'], 'direction' => 'debit'];
        }

        usort($all, fn($a, $b) => strcmp($b['dated'], $a['dated']));

        // Running balance (from oldest to newest, then reverse for display)
        $sorted_asc = array_reverse($all);
        $balance = 0;
        foreach ($sorted_asc as &$row) {
            $balance += $row['direction'] === 'credit' ? $row['amount'] : -$row['amount'];
            $row['balance'] = round($balance, 2);
        }
        unset($row);
        $final = array_reverse($sorted_asc);

        // Totals
        $totalCredits = array_sum(array_column(array_filter($all, fn($r) => $r['direction'] === 'credit'), 'amount'));
        $totalDebits  = array_sum(array_column(array_filter($all, fn($r) => $r['direction'] === 'debit'),  'amount'));

        http_response_code(200);
        echo json_encode([
            'totals' => [
                'credits' => round($totalCredits, 2),
                'debits'  => round($totalDebits, 2),
                'balance' => round($totalCredits - $totalDebits, 2),
            ],
            'entries' => $final,
        ]);
    }

    // GET /earnings/venue?court_id=X
    // Returns booking-based earnings summary + transaction list for a single venue
    public function venue(): void {
        $authUser = Auth::require();
        $court_id = (int)($_GET['court_id'] ?? 0);
        $owner_id = (int)$authUser['id'];
        if (!$court_id) {
            http_response_code(400);
            echo json_encode(['message' => 'court_id required']);
            return;
        }

        $db = Database::getConnection();

        // Verify ownership (admin can view any)
        if (($authUser['role'] ?? '') === 'admin') {
            $chk = $db->prepare("SELECT owner_id FROM courts WHERE id = ?");
            $chk->execute([$court_id]);
            $row = $chk->fetch(PDO::FETCH_ASSOC);
            if (!$row) { http_response_code(404); echo json_encode(['message' => 'Court not found']); return; }
            $owner_id = (int)$row['owner_id'];
        } else {
            $chk = $db->prepare("SELECT id FROM courts WHERE id = ? AND owner_id = ?");
            $chk->execute([$court_id, $owner_id]);
            if (!$chk->fetch()) { http_response_code(403); echo json_encode(['message' => 'Forbidden']); return; }
        }

        $monthStart = date('Y-m-01');
        $weekStart  = date('Y-m-d', strtotime('monday this week'));
        $today      = date('Y-m-d');

        $sum = function($from, $to = null) use ($db, $court_id) {
            $sql = "SELECT COALESCE(SUM(total_price), 0) FROM bookings
                    WHERE court_id = ? AND status = 'confirmed'
                    AND DATE(start_time) >= ?";
            $params = [$court_id, $from];
            if ($to) { $sql .= " AND DATE(start_time) <= ?"; $params[] = $to; }
            $s = $db->prepare($sql); $s->execute($params);
            return (float)$s->fetchColumn();
        };

        // Monthly breakdown (last 6 months)
        $monthly = [];
        for ($i = 5; $i >= 0; $i--) {
            $ms  = date('Y-m-01', strtotime("-{$i} months"));
            $me  = date('Y-m-t', strtotime($ms));
            $lbl = date('M Y', strtotime($ms));
            $s   = $db->prepare("SELECT COALESCE(SUM(total_price),0) FROM bookings WHERE court_id=? AND status='confirmed' AND DATE(start_time) BETWEEN ? AND ?");
            $s->execute([$court_id, $ms, $me]);
            $monthly[] = ['month' => $lbl, 'amount' => (float)$s->fetchColumn()];
        }

        // Recent bookings (last 50)
        $stmt = $db->prepare("
            SELECT b.id, b.start_time, b.end_time, b.total_price, b.status,
                   b.guest_name, b.sub_court_id,
                   u.name AS user_name,
                   sc.name AS space_name
            FROM bookings b
            LEFT JOIN users u ON b.user_id = u.id
            LEFT JOIN sub_courts sc ON b.sub_court_id = sc.id
            WHERE b.court_id = ? AND b.status = 'confirmed'
            ORDER BY b.start_time DESC LIMIT 50
        ");
        $stmt->execute([$court_id]);
        $transactions = $stmt->fetchAll(PDO::FETCH_ASSOC);

        http_response_code(200);
        echo json_encode([
            'summary' => [
                'total'      => $sum('2000-01-01'),
                'this_month' => $sum($monthStart),
                'this_week'  => $sum($weekStart),
                'today'      => $sum($today),
            ],
            'monthly'      => $monthly,
            'transactions' => $transactions,
        ]);
    }

    // GET /earnings/export?court_id=X[&from=YYYY-MM-DD][&to=YYYY-MM-DD]
    // Returns a CSV download of all confirmed bookings for a venue
    public function export(): void {
        $authUser = Auth::require();
        $court_id = (int)($_GET['court_id'] ?? 0);
        $from     = BookingExportQuery::day($_GET['from'] ?? null);
        $to       = BookingExportQuery::day($_GET['to'] ?? null);

        if (!$court_id) {
            http_response_code(400);
            echo json_encode(['message' => 'court_id required']);
            return;
        }
        if ($from === false || $to === false || ($from && $to && $from > $to)) {
            http_response_code(400);
            echo json_encode(['message' => 'from and to must be YYYY-MM-DD, with from on or before to']);
            return;
        }

        $db = Database::getConnection();

        // Verify ownership (admin can export any)
        if (($authUser['role'] ?? '') !== 'admin') {
            $chk = $db->prepare("SELECT id FROM courts WHERE id = ? AND owner_id = ?");
            $chk->execute([$court_id, (int)$authUser['id']]);
            if (!$chk->fetch()) { http_response_code(403); echo json_encode(['message' => 'Forbidden']); return; }
        }

        $sql = "
            SELECT DATE(b.start_time) AS date,
                   COALESCE(sc.name, 'Main') AS space,
                   COALESCE(b.guest_name, u.name, 'Walk-in') AS player,
                   TIME(b.start_time) AS start_time,
                   TIME(b.end_time)   AS end_time,
                   ROUND(TIMESTAMPDIFF(MINUTE, b.start_time, b.end_time) / 60, 2) AS hours,
                   b.total_price AS amount
            FROM bookings b
            LEFT JOIN users u     ON b.user_id = u.id
            LEFT JOIN sub_courts sc ON b.sub_court_id = sc.id
            WHERE b.court_id = ? AND b.status = 'confirmed'
        ";
        $params = [$court_id];
        if ($from) { $sql .= " AND DATE(b.start_time) >= ?"; $params[] = $from; }
        if ($to)   { $sql .= " AND DATE(b.start_time) <= ?"; $params[] = $to; }
        $sql .= " ORDER BY b.start_time DESC";

        $stmt = $db->prepare($sql);
        $stmt->execute($params);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);

        // Output CSV
        $filename = 'earnings_' . date('Y-m-d') . '.csv';
        header('Content-Type: text/csv; charset=UTF-8');
        header('Content-Disposition: attachment; filename="' . $filename . '"');

        $out = fopen('php://output', 'w');
        fputcsv($out, ['Date', 'Space', 'Player', 'Start', 'End', 'Hours', 'Amount (Rs)']);
        foreach ($rows as $row) {
            fputcsv($out, [
                $row['date'], $row['space'], $row['player'],
                $row['start_time'], $row['end_time'], $row['hours'], $row['amount']
            ]);
        }
        fclose($out);
        exit();
    }

    // ── Private helpers ────────────────────────────────────────────────────────

    /** Bookings, appointments, visits, class fees and memberships paid at the desk (cash or UPI) since $from, by when they were collected. */
    private function sumDesk(PDO $db, int $ownerId, string $from): float {
        $stmt = $db->prepare("
            SELECT COALESCE(SUM(b.total_price), 0)
            FROM bookings b JOIN courts c ON c.id = b.court_id
            WHERE c.owner_id = ? AND b.status = 'confirmed' AND b.type <> 'day'
              AND (b.collection_method IN ('cash', 'external_upi')
                   -- A salon or home service is paid when the work is done; marking it done is the record.
                   OR (b.type IN ('appointment', 'visit') AND b.attendance = 'done' AND b.collected_at IS NOT NULL))
              AND COALESCE(b.collected_at, b.start_time) >= ?
        ");
        $stmt->execute([$ownerId, $from]);
        $bookings = (float)$stmt->fetchColumn();
        try {
            // Monthly class fees, on the day each was marked paid and at the fee of that day.
            $fees = $db->prepare("
                SELECT COALESCE(SUM(f.amount_paise), 0) / 100
                FROM class_fee_payments f JOIN courts c ON c.id = f.court_id
                WHERE c.owner_id = ? AND f.paid_at >= ?
            ");
            $fees->execute([$ownerId, $from]);
            $bookings += (float)$fees->fetchColumn();
        } catch (PDOException $e) {
            // Table arrives with schema v63.
        }
        try {
            // A place booked by the session takes an advance and a balance: each counts for what
            // was received, on the day it was received, never the whole price of the booking.
            $parts = $db->prepare("
                SELECT COALESCE(SUM(i.amount_paise), 0) / 100.0
                FROM booking_installments i
                WHERE i.status = 'paid' AND i.collection_method IN ('cash', 'external_upi') AND i.paid_at >= ?
                  AND EXISTS (SELECT 1 FROM bookings b JOIN courts c ON c.id = b.court_id
                              WHERE b.booking_group = i.booking_group AND b.status = 'confirmed' AND c.owner_id = ?)
            ");
            $parts->execute([$from, $ownerId]);
            $bookings += (float)$parts->fetchColumn();
        } catch (PDOException $e) {
            // Table arrives with schema v47.
        }
        try {
            $memberships = $db->prepare("
                SELECT COALESCE(SUM(us.desk_amount), 0)
                FROM user_subscriptions us JOIN courts c ON c.id = us.court_id
                WHERE c.owner_id = ? AND us.desk_amount IS NOT NULL AND us.desk_collected_at >= ?
            ");
            $memberships->execute([$ownerId, $from]);
            $bookings += (float)$memberships->fetchColumn();
        } catch (PDOException $e) {
            // Columns arrive with schema v41.
        }
        try {
            // Dues brought over from the ledger and collected at the desk since $from.
            $dues = $db->prepare("
                SELECT COALESCE(SUM(-ob.amount_paise), 0) / 100
                FROM opening_balances ob JOIN courts c ON c.id = ob.court_id
                WHERE c.owner_id = ? AND ob.kind = 'collection' AND ob.collected_at >= ?
            ");
            $dues->execute([$ownerId, $from]);
            $bookings += (float)$dues->fetchColumn();
        } catch (PDOException $e) {
            // Table arrives with schema v45.
        }
        try {
            $classes = $db->prepare("
                SELECT COALESCE(SUM(e.fee_amount), 0)
                FROM coaching_enrollments e
                JOIN coaching_sessions s ON s.id = e.session_id
                JOIN courts c ON c.id = s.court_id
                WHERE c.owner_id = ? AND e.paid_at IS NOT NULL AND e.paid_at >= ?
            ");
            $classes->execute([$ownerId, $from]);
            return $bookings + (float)$classes->fetchColumn();
        } catch (PDOException $e) {
            return $bookings; // coaching tables not created yet
        }
    }

    public function sumEarnings($db, int $owner_id, ?string $from, ?string $to): float {
        $p1 = [$owner_id];
        $extra = '';
        if ($from) { $extra .= " AND p.created_at >= ?"; $p1[] = $from; }
        if ($to)   { $extra .= " AND p.created_at <= ?"; $p1[] = $to; }
        $balances = self::BALANCE_JOIN;

        $sql = "
            SELECT COALESCE(SUM(amt),0) FROM (
                SELECT p.amount - COALESCE((SELECT SUM(r.amount_paise)/100 FROM refund_requests r WHERE r.payment_id=p.id AND r.status='success'),0) AS amt
                FROM payments p
                JOIN bookings b ON p.reference_id = b.id
                JOIN courts c ON b.court_id = c.id
                WHERE c.owner_id = ? AND p.status IN ('paid','demo') AND p.type = 'booking' $extra
                UNION ALL
                SELECT p.amount - COALESCE((SELECT SUM(r.amount_paise)/100 FROM refund_requests r WHERE r.payment_id=p.id AND r.status='success'),0) AS amt
                FROM payments p
                JOIN user_subscriptions s ON p.reference_id = s.id
                JOIN courts c ON s.court_id = c.id
                WHERE c.owner_id = ? AND p.status IN ('paid','demo') AND p.type = 'subscription' $extra
                UNION ALL
                SELECT p.amount - COALESCE((SELECT SUM(r.amount_paise)/100 FROM refund_requests r WHERE r.payment_id=p.id AND r.status='success'),0) AS amt
                FROM payments p
                $balances
                JOIN courts c ON b.court_id = c.id
                WHERE c.owner_id = ? AND p.status IN ('paid','demo') AND p.type = 'balance' $extra
            ) t
        ";
        $stmt = $db->prepare($sql);
        $stmt->execute(array_merge($p1, $p1, $p1));
        return (float)$stmt->fetchColumn();
    }

    private function getTransactions($db, int $owner_id, int $limit): array {
        $balances = self::BALANCE_JOIN;
        $sql = "
            SELECT p.id, p.amount - COALESCE((SELECT SUM(r.amount_paise)/100 FROM refund_requests r WHERE r.payment_id=p.id AND r.status='success'),0) AS amount,
                   'booking' AS type,
                   p.created_at,
                   c.name AS court_name, u.name AS customer_name,
                   b.start_time AS slot_time
            FROM payments p
            JOIN bookings b ON p.reference_id = b.id
            JOIN courts c ON b.court_id = c.id
            JOIN users u ON b.user_id = u.id
            WHERE c.owner_id = ? AND p.status IN ('paid','demo') AND p.type = 'booking'

            UNION ALL

            SELECT p.id, p.amount - COALESCE((SELECT SUM(r.amount_paise)/100 FROM refund_requests r WHERE r.payment_id=p.id AND r.status='success'),0) AS amount,
                   'subscription' AS type,
                   p.created_at,
                   c.name AS court_name, u.name AS customer_name,
                   s.start_date AS slot_time
            FROM payments p
            JOIN user_subscriptions s ON p.reference_id = s.id
            JOIN courts c ON s.court_id = c.id
            JOIN users u ON s.user_id = u.id
            WHERE c.owner_id = ? AND p.status IN ('paid','demo') AND p.type = 'subscription'

            UNION ALL

            SELECT p.id, p.amount - COALESCE((SELECT SUM(r.amount_paise)/100 FROM refund_requests r WHERE r.payment_id=p.id AND r.status='success'),0) AS amount,
                   'booking' AS type,
                   p.created_at,
                   c.name AS court_name, u.name AS customer_name,
                   b.start_time AS slot_time
            FROM payments p
            $balances
            JOIN courts c ON b.court_id = c.id
            JOIN users u ON p.user_id = u.id
            WHERE c.owner_id = ? AND p.status IN ('paid','demo') AND p.type = 'balance'

            ORDER BY created_at DESC
            LIMIT ?
        ";
        $stmt = $db->prepare($sql);
        $stmt->execute([$owner_id, $owner_id, $owner_id, $limit]);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }

    private function ensurePayoutRequests(PDO $db): void {
        $db->exec("CREATE TABLE IF NOT EXISTS payout_requests (
            id INT AUTO_INCREMENT PRIMARY KEY,
            owner_id INT NOT NULL,
            amount DECIMAL(10,2) NOT NULL,
            note VARCHAR(200) DEFAULT NULL,
            status VARCHAR(20) NOT NULL DEFAULT 'requested',
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_payout_request_owner (owner_id, status)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
    }

    private function ownerPayoutRequests(PDO $db, int $ownerId): array {
        $this->ensurePayoutRequests($db);
        $stmt = $db->prepare(
            "SELECT id, owner_id, amount, note, status, created_at
             FROM payout_requests WHERE owner_id = ? ORDER BY id DESC LIMIT 10"
        );
        $stmt->execute([$ownerId]);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }
}
