<?php

require_once __DIR__ . '/../Notify.php';

require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../../config/cashfree.php';
require_once __DIR__ . '/../PeakAccess.php';
require_once __DIR__ . '/../Models/Subscription.php';
require_once __DIR__ . '/../CommerceCheckout.php';
require_once __DIR__ . '/../RefundService.php';
require_once __DIR__ . '/../SlotLock.php';
require_once __DIR__ . '/../PaymentHold.php';
require_once __DIR__ . '/../TournamentPayment.php';
require_once __DIR__ . '/../PaymentAlert.php';

class PaymentController {

    public function __construct() {
        // Database::migrate owns schema changes. A controller must never drop
        // or alter financial records while serving a customer request.
    }

    /** GET /payments/history — list user's payment records */
    public function history(): void {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $db = Database::getConnection();

        $stmt = $db->prepare(
            "SELECT payments.id, payments.cf_order_id, payments.amount, payments.type, payments.status, payments.reference_id, payments.created_at,
                    (SELECT COALESCE(SUM(r.amount_paise),0)/100 FROM refund_requests r WHERE r.payment_id=payments.id AND r.status='success') AS refunded_amount,
                    (SELECT COALESCE(SUM(r.amount_paise),0)/100 FROM refund_requests r WHERE r.payment_id=payments.id) AS refund_requested_amount,
                    (SELECT r.status FROM refund_requests r WHERE r.payment_id=payments.id ORDER BY r.id DESC LIMIT 1) AS refund_status,
                    c.name AS court_name, b.start_time AS booking_start, b.end_time AS booking_end
             FROM payments
             LEFT JOIN bookings b ON payments.type = 'booking' AND b.id = payments.reference_id
             LEFT JOIN user_subscriptions us ON payments.type = 'subscription' AND us.id = payments.reference_id
             LEFT JOIN courts c ON c.id = COALESCE(b.court_id, us.court_id)
             WHERE payments.user_id = ?
             ORDER BY payments.created_at DESC
             LIMIT 50"
        );
        $stmt->execute([$user_id]);
        $records = $stmt->fetchAll(PDO::FETCH_ASSOC);

        echo json_encode(['records' => $records]);
    }

    /** GET /payments/config — frontend uses this to detect demo mode before showing payment UI */
    public function config(): void {
        echo json_encode([
            'demo'        => $this->isDemoMode(),
            'environment' => CASHFREE_ENV,
            'commerce' => CommerceSettings::load(Database::getConnection(), !empty($_GET['court_id']) ? (int)$_GET['court_id'] : null),
        ]);
    }

    public function quote(): void {
        try {
            $data = json_decode(file_get_contents('php://input'), true, 512, JSON_THROW_ON_ERROR);
            $quote = CommerceCheckout::quote(Database::getConnection(), $data['type'] ?? '', $data['payload'] ?? [], isset(Auth::user()['id']) ? (int)Auth::user()['id'] : null);
            unset($quote['payload']);
            echo json_encode($quote);
        } catch (InvalidArgumentException | JsonException $e) {
            http_response_code(422); echo json_encode(['message' => $e->getMessage()]);
        }
    }

    // ── Private Helpers ────────────────────────────────────────────────────────

    /** Shared cURL helper for Cashfree API calls */
    private function cfRequest(string $method, string $endpoint, array $body = []): array {
        $url = CASHFREE_BASE_URL . $endpoint;
        $ch  = curl_init($url);

        $headers = [
            'x-client-id: '     . CASHFREE_APP_ID,
            'x-client-secret: ' . CASHFREE_SECRET_KEY,
            'x-api-version: '   . CASHFREE_API_VERSION,
            'Content-Type: application/json',
            'Accept: application/json',
        ];

        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_HTTPHEADER     => $headers,
            CURLOPT_SSL_VERIFYPEER => true,
            // Fail fast on a stuck connection, and use IPv4: on some hosts an IPv6 attempt stalls
            // for seconds before falling back, which the customer sees as a slow Pay button.
            CURLOPT_CONNECTTIMEOUT => 5,
            CURLOPT_IPRESOLVE      => CURL_IPRESOLVE_V4,
            CURLOPT_TIMEOUT        => 15,
        ]);

        if ($method === 'POST') {
            curl_setopt($ch, CURLOPT_POST, true);
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body));
        }

        $response = curl_exec($ch);
        $httpCode = curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);

        return ['code' => $httpCode, 'data' => json_decode($response, true)];
    }

    /**
     * Build split info for Easy Split — returns null if owner has no active vendor.
     */
    private function buildSplit(PDO $db, int $courtId, float $amount): ?array {
        $policy = CommerceSettings::load($db, $courtId);
        if (!$policy['settlement.split_enabled']) return null;
        // Find court owner
        $stmt = $db->prepare("SELECT owner_id FROM courts WHERE id = ?");
        $stmt->execute([$courtId]);
        $ownerId = (int)$stmt->fetchColumn();
        if (!$ownerId) return null;

        // Check if owner has an active vendor profile
        $vStmt = $db->prepare("SELECT cf_vendor_id, commission_pct FROM vendor_profiles WHERE user_id = ? AND cf_vendor_status = 'active'");
        $vStmt->execute([$ownerId]);
        $vendor = $vStmt->fetch(PDO::FETCH_ASSOC);
        if (!$vendor || !$vendor['cf_vendor_id']) return null;

        // Commission: per-vendor override or platform default
        $commPct = $vendor['commission_pct'];
        if ($commPct === null) {
            $commPct = $policy['settlement.commission_percent'];
        }

        $vendorAmount = round($amount * (1 - $commPct / 100), 2);
        if ($vendorAmount <= 0) return null;

        return [
            'vendor_id' => $vendor['cf_vendor_id'],
            'amount'    => $vendorAmount,
        ];
    }

    /** Returns true when real Cashfree credentials are not yet configured */
    private function isDemoMode(): bool {
        return !CASHFREE_APP_ID
            || CASHFREE_APP_ID === 'your_cashfree_app_id'
            || !CASHFREE_SECRET_KEY
            || CASHFREE_SECRET_KEY === 'your_cashfree_secret_key';
    }

    // ── POST /api/payments/create-order ───────────────────────────────────────
    // Body: { amount, type: 'booking'|'subscription', payload: {...} }
    public function createOrder(): void {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $data     = json_decode(file_get_contents('php://input'));
        if (($data->type ?? '') === 'tournament') {
            $this->createTournamentOrder($authUser, $data);
            return;
        }
        $amount   = round(floatval($data->amount ?? 0), 2);
        // A hall booked by the session ('day') is a booking order that pays the advance;
        // 'balance' pays the rest of one later.
        $quoteType = in_array($data->type ?? '', ['booking', 'subscription', 'day', 'balance'], true)
                    ? $data->type : 'booking';
        $type     = $quoteType === 'day' ? 'booking' : $quoteType;

        if ($amount <= 0) {
            http_response_code(400);
            echo json_encode(['message' => 'Invalid amount']);
            return;
        }

        $db = Database::getConnection();
        try {
            $quote = CommerceCheckout::quote($db, $quoteType, json_decode(json_encode($data->payload ?? new stdClass()), true), $user_id);
            if (!hash_equals($quote['quote_hash'], (string)($data->quote_hash ?? ''))) {
                http_response_code(409); echo json_encode(['message' => 'Review the latest price and cancellation terms before paying. Update your app if needed.']); return;
            }
        } catch (InvalidArgumentException $e) {
            http_response_code(422); echo json_encode(['message' => $e->getMessage()]); return;
        }
        $amount = $quote['amount'];
        $data->payload = $quote['payload'];

        // One checkout, one order: a double tap or a retry with the same key gets the first order back.
        $idemKey = null;
        if (isset($data->idempotency_key) && $data->idempotency_key !== '') {
            $idemKey = (string)$data->idempotency_key;
            if (!preg_match('/^[A-Za-z0-9_-]{8,64}$/', $idemKey)) {
                http_response_code(422); echo json_encode(['message' => 'idempotency_key must be 8 to 64 letters, numbers, _ or -.']); return;
            }
            $idemLock = 'kocourt-pay-' . $user_id . '-' . $idemKey;
            $db->prepare('SELECT GET_LOCK(?, 10)')->execute([$idemLock]);
            try {
                $this->createOrderOnce($db, $user_id, $idemKey, $amount, $type, $quoteType, $data, $quote);
            } finally {
                $db->prepare('SELECT RELEASE_LOCK(?)')->execute([$idemLock]);
            }
            return;
        }
        $this->createOrderOnce($db, $user_id, null, $amount, $type, $quoteType, $data, $quote);
    }

    /** The order already made for this person's key, as create-order answered it, or null. */
    private function existingOrder(PDO $db, int $userId, string $key): ?array
    {
        $stmt = $db->prepare('SELECT cf_order_id, amount, status, payment_session_id FROM payments WHERE user_id = ? AND idempotency_key = ?');
        $stmt->execute([$userId, $key]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$row) return null;
        if ($row['status'] === 'demo' || str_starts_with((string)$row['cf_order_id'], 'demo_')) {
            return ['order_id' => $row['cf_order_id'], 'demo' => true, 'amount' => (float)$row['amount'], 'replayed' => true];
        }
        return ['order_id' => $row['cf_order_id'], 'payment_session_id' => $row['payment_session_id'], 'env' => CASHFREE_ENV, 'amount' => (float)$row['amount'], 'replayed' => true];
    }

    private function createOrderOnce(PDO $db, int $user_id, ?string $idemKey, float $amount, string $type, string $quoteType, $data, array $quote): void
    {
        if ($idemKey !== null && ($existing = $this->existingOrder($db, $user_id, $idemKey))) {
            if (abs($existing['amount'] - $amount) > 0.001) {
                http_response_code(409); echo json_encode(['message' => 'This payment was already started for a different amount. Review the price again.']); return;
            }
            http_response_code(200); echo json_encode($existing); return;
        }
        $quote['snapshot']['gateway'] = ['mode'=>$this->isDemoMode() ? 'demo' : 'cashfree','environment'=>CASHFREE_ENV,'splits'=>[]];
        $snapshot = json_encode($quote['snapshot'], JSON_THROW_ON_ERROR);
        $orderId = ($this->isDemoMode() ? 'demo_' : 'pb_') . $user_id . '_' . bin2hex(random_bytes(10));
        $holdKey = null;
        $holdNow = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
        $quotedPayload = is_array($data->payload) ? $data->payload : json_decode(json_encode($data->payload), true);
        if ($type === 'booking') {
            $holdSlots = PaymentHold::slots(is_array($quotedPayload) ? $quotedPayload : []);
            $holdCourtId = (int)($quotedPayload['court_id'] ?? 0);
            if ($holdSlots && $holdCourtId) {
                // Members-only peak hours are refused before payment, not refunded after it.
                $peakCourt = $db->prepare('SELECT * FROM courts WHERE id = ?');
                $peakCourt->execute([$holdCourtId]);
                $peakCourtRow = $peakCourt->fetch(PDO::FETCH_ASSOC) ?: [];
                $peakSubRow = null;
                if ($holdSlots[0]['sub_court_id'] !== null) {
                    $peakSub = $db->prepare('SELECT * FROM sub_courts WHERE id = ? AND court_id = ?');
                    $peakSub->execute([$holdSlots[0]['sub_court_id'], $holdCourtId]);
                    $peakSubRow = $peakSub->fetch(PDO::FETCH_ASSOC) ?: null;
                }
                foreach ($holdSlots as $slot) {
                    if (Subscription::peakBlocked($peakCourtRow, $peakSubRow, $slot['start'], $user_id) !== null) {
                        http_response_code(403);
                        $when = date('D j M, g A', strtotime($slot['start']));
                        echo json_encode(['message' => "$when is in peak hours, which are for members of this venue. Nothing was charged.", 'requires_subscription' => true]);
                        return;
                    }
                }
                if (!SlotLock::hold($db, $holdCourtId)) {
                    http_response_code(409);
                    echo json_encode(['message' => 'This time is being booked. Try again.']);
                    return;
                }
                try {
                    require_once __DIR__ . '/../Models/Booking.php';
                    // Paying a quote: the quote's own hold must not block its payer. It is set aside for
                    // the check, then moved onto this payment's hold, which keeps the quote's end time.
                    $enquiryHold = null;
                    if (!empty($quotedPayload['enquiry_id'])) {
                        require_once __DIR__ . '/../Enquiry.php';
                        $enquiryRow = Enquiry::find($db, (int)$quotedPayload['enquiry_id']);
                        $enquiryHold = $enquiryRow['hold_key'] ?? null;
                        Enquiry::release($db, $enquiryHold, $holdNow);
                    }
                    // Trying again after cancelling the payment page: their own unpaid hold must not block them.
                    PaymentHold::releaseOwnUnpaid($db, $user_id, $holdCourtId, $holdSlots, $holdNow);
                    $slotCheck = new Booking();
                    foreach ($holdSlots as $slot) {
                        if (!$slotCheck->isSlotAvailable($holdCourtId, $slot['start'], $slot['end'], $slot['sub_court_id'])) {
                            if ($enquiryHold) $db->prepare('UPDATE booking_holds SET released_at = NULL WHERE hold_key = ? AND released_at = ?')->execute([$enquiryHold, $holdNow]);
                            http_response_code(409);
                            $when = date('D j M, g A', strtotime($slot['start']));
                            echo json_encode(['message' => "Time slot not available: $when. Nothing was charged.", 'taken' => $slot['start']]);
                            return;
                        }
                    }
                    $holdKey = bin2hex(random_bytes(16));
                    PaymentHold::place($db, $holdKey, $user_id, $holdCourtId, $holdSlots, $holdNow);
                    if (!empty($quotedPayload['enquiry_id'])) {
                        $db->prepare('UPDATE booking_holds SET expires_at = GREATEST(expires_at, ?) WHERE hold_key = ?')->execute([(string)($enquiryRow['quote_expires_at'] ?? $holdNow), $holdKey]);
                        $db->prepare('UPDATE hall_enquiries SET hold_key = ? WHERE id = ?')->execute([$holdKey, (int)$quotedPayload['enquiry_id']]);
                    }
                } finally {
                    SlotLock::release($db, $holdCourtId);
                }
            }
        }

        // ── Demo mode: skip Cashfree entirely ────────────────────────────────
        if ($this->isDemoMode()) {
            $stmt = $db->prepare(
                "INSERT INTO payments (user_id, cf_order_id, amount, type, payload, commerce_snapshot, status, idempotency_key)
                 VALUES (?, ?, ?, ?, ?, ?, 'demo', ?)"
            );
            $stmt->execute([$user_id, $orderId, $amount, $type, json_encode($data->payload), $snapshot, $idemKey]);
            if ($holdKey) PaymentHold::attach($db, $holdKey, (int)$db->lastInsertId());
            http_response_code(200);
            echo json_encode(['order_id' => $orderId, 'demo' => true, 'amount' => $amount]);
            return;
        }

        // Fetch user info for customer_details (Cashfree requires phone)
        $uStmt   = $db->prepare("SELECT name, phone FROM users WHERE id = ?");
        $uStmt->execute([$user_id]);
        $user = $uStmt->fetch(PDO::FETCH_ASSOC) ?: [];

        $phone = preg_replace('/\D/', '', $user['phone'] ?? '9999999999');
        if (strlen($phone) < 10) $phone = '9999999999';

        // Build order body
        $orderBody = [
            'order_id'         => $orderId,
            'order_amount'     => $amount,
            'order_currency'   => 'INR',
            'customer_details' => [
                'customer_id'    => 'user_' . $user_id,
                'customer_name'  => $user['name']  ?? 'Customer',
                'customer_phone' => $phone,
            ],
            'order_meta' => ['notify_url' => ''],
        ];

        // Easy Split: if booking for a venue with an active vendor, split payment
        $courtId = (int)($quote['payload']['court_id'] ?? 0);
        if ($courtId && $type === 'booking') {
            $split = $this->buildSplit($db, $courtId, $quote['snapshot']['price']['venue']['total'] / 100);
            if ($split) {
                $orderBody['order_splits'] = [$split];
            }
        } elseif ($courtId && in_array($type, ['subscription', 'balance'], true)) {
            $split = $this->buildSplit($db, $courtId, $quote['snapshot']['price']['venue']['total'] / 100);
            if ($split) {
                $orderBody['order_splits'] = [$split];
            }
        }

        $quote['snapshot']['gateway']['splits'] = $orderBody['order_splits'] ?? [];
        $snapshot = json_encode($quote['snapshot'], JSON_THROW_ON_ERROR);

        // Create order on Cashfree
        $result = $this->cfRequest('POST', '/orders', $orderBody);

        if ($result['code'] !== 200 || empty($result['data']['payment_session_id'])) {
            if ($holdKey) PaymentHold::releaseKey($db, $holdKey, $holdNow);
            http_response_code(502);
            echo json_encode([
                'message' => 'Failed to create Cashfree order',
                'detail'  => $result['data']['message'] ?? 'Unknown error',
            ]);
            return;
        }

        $cfData           = $result['data'];
        $paymentSessionId = $cfData['payment_session_id'];

        $stmt = $db->prepare(
            "INSERT INTO payments (user_id, cf_order_id, amount, type, payload, commerce_snapshot, status, idempotency_key, payment_session_id)
             VALUES (?, ?, ?, ?, ?, ?, 'created', ?, ?)"
        );
        $stmt->execute([$user_id, $orderId, $amount, $type, json_encode($data->payload), $snapshot, $idemKey, $paymentSessionId]);
        if ($holdKey) PaymentHold::attach($db, $holdKey, (int)$db->lastInsertId());

        http_response_code(200);
        echo json_encode([
            'order_id'           => $orderId,
            'payment_session_id' => $paymentSessionId,
            'env'                => CASHFREE_ENV,
            'amount'             => $amount,
        ]);
    }

    // ── POST /api/payments/verify ──────────────────────────────────────────────
    // Body: { order_id }  — sent by frontend after Cashfree checkout completes
    public function verify(): void {
        $authUser = Auth::require();
        $data     = json_decode(file_get_contents('php://input'));
        $orderId  = trim($data->order_id ?? '');

        if (!$orderId) {
            http_response_code(400);
            echo json_encode(['message' => 'order_id is required']);
            return;
        }

        $result = $this->settle($orderId, $authUser);
        http_response_code($result['http']);
        echo json_encode($result['json']);
    }

    /** True when real Cashfree credentials are set (the reconciliation script only runs then). */
    public function gatewayConfigured(): bool {
        return !$this->isDemoMode();
    }

    /**
     * Confirm a paid order exactly once: book the slots, activate the membership or
     * confirm the tournament entry, or record a refund for what could not be delivered.
     * Called by POST /payments/verify ($actor = the signed-in user) and by
     * scripts/payment_reconcile.php ($actor = null) for orders whose app never came back.
     * The payment row is locked FOR UPDATE, so two callers never fulfil one order twice.
     *
     * @return array{http:int, json:array<string,mixed>}
     */
    public function settle(string $orderId, ?array $actor): array {
        $db = Database::getConnection();
        $actorId = $actor ? (int)$actor['id'] : 0;

        // ── Demo mode: skip Cashfree verification ─────────────────────────────
        $isDemo = str_starts_with($orderId, 'demo_');
        $cfOrder = null;

        if (!$isDemo) {
            // ── 1. Verify with Cashfree ────────────────────────────────────────
            $result = $this->cfRequest('GET', '/orders/' . rawurlencode($orderId));

            if ($result['code'] !== 200) {
                return ['http' => 502, 'json' => ['message' => 'Could not verify payment with Cashfree', 'order_id' => $orderId]];
            }

            $cfOrder     = $result['data'];
            $orderStatus = $cfOrder['order_status'] ?? 'UNKNOWN';

            if ($orderStatus !== 'PAID') {
                return ['http' => 402, 'json' => ['message' => 'Payment not completed. Status: ' . $orderStatus]];
            }
        }

        $cfPaymentId = null;
        if (!$isDemo) {
            $attempts = $this->cfRequest('GET', '/orders/' . rawurlencode($orderId) . '/payments');
            foreach (($attempts['data'] ?? []) as $attempt) {
                if (($attempt['payment_status'] ?? '') === 'SUCCESS') { $cfPaymentId = $attempt['cf_payment_id']; break; }
            }
            if (!$cfPaymentId) return ['http' => 502, 'json' => ['message' => 'Successful payment could not be verified. Try verification again.', 'order_id' => $orderId]];
        }
        $refundQueue = [];
        $verifiedForRecovery = false;
        $payment = null;
        // The venue lock is released only after the booking rows are committed (or
        // rolled back), so a competing request never checks availability in between.
        $lockedCourt = null;
        $response = null;

        // ── 2. Load our payment record ────────────────────────────────────────
        $db->beginTransaction();
        try {
        $stmt = $db->prepare(
            "SELECT * FROM payments WHERE cf_order_id = ? AND status IN ('created','demo') FOR UPDATE"
        );
        $stmt->execute([$orderId]);
        $payment = $stmt->fetch(PDO::FETCH_ASSOC);

        if (!$payment) {
            // A retry after a timed-out verify gets the first call's result instead of an error.
            $replay = $this->replayFulfilled($db, $orderId, $actor);
            return $replay ?? ['http' => 404, 'json' => ['message' => 'Payment record not found or already processed']];
        }

        // Verify the caller owns this payment (the server's own reconciliation has no caller)
        if ($actor !== null && (int)$payment['user_id'] !== (int)$actor['id'] && ($actor['role'] ?? '') !== 'admin') {
            return ['http' => 403, 'json' => ['message' => 'Forbidden']];
        }

        if (!$isDemo && (($cfOrder['order_currency'] ?? '') !== 'INR' || (int)round(($cfOrder['order_amount'] ?? -1)*100) !== (int)round($payment['amount']*100))) {
            $response = ['http' => 409, 'json' => ['message'=>'Payment amount mismatch. Contact support.']];
            $db->commit();
            PaymentAlert::raise($db, $orderId, 'amount_mismatch', 'Cashfree amount or currency does not match the order. Nothing was booked or refunded.', null, false);
            return $response;
        }

        $payload = json_decode($payment['payload'], true);

        // Take the venue lock before marking the order paid. If the venue is busy,
        // nothing is saved and the order stays open for the app's retry or the reconciler.
        if ($payment['type'] === 'booking') {
            $courtId = (int)$payload['court_id'];
            if (!SlotLock::hold($db, $courtId)) {
                $db->rollBack();
                return ['http' => 503, 'json' => ['message' => 'Payment received. The venue is busy right now; we are still confirming your booking. Do not pay again.', 'order_id' => $orderId, 'retry' => true]];
            }
            $lockedCourt = $courtId;
        }

        $verifiedForRecovery = true;
        // Mark as paid
        $db->prepare(
            "UPDATE payments SET cf_payment_id = ?, status = 'paid' WHERE id = ?"
        )->execute([$cfPaymentId, $payment['id']]);
        // KoCourt points: used, earned, and a friend's invite reward. A refund later takes back its share.
        require_once __DIR__ . '/../Points.php';
        try { Points::settled($db, $payment); } catch (PDOException $e) { error_log('points on payment ' . $payment['id'] . ': ' . $e->getMessage()); }

        // ── 3a. Create Booking ────────────────────────────────────────────────
        if ($payment['type'] === 'booking') {
            require_once __DIR__ . '/../Models/Booking.php';
            require_once __DIR__ . '/../Models/Subscription.php';
            $booking = new Booking();

            // Server-side peak-hours guard
            $cStmt = $db->prepare("SELECT * FROM courts WHERE id = ?");
            $cStmt->execute([(int)$payload['court_id']]);
            $court = $cStmt->fetch(PDO::FETCH_ASSOC);

            $subCourtId = isset($payload['sub_court_id']) && $payload['sub_court_id'] !== '' && $payload['sub_court_id'] !== null
                ? (int)$payload['sub_court_id'] : null;
            $subCourtRow = null;
            if ($subCourtId) {
                $scStmt = $db->prepare('SELECT * FROM sub_courts WHERE id = ? AND court_id = ?');
                $scStmt->execute([$subCourtId, (int)$payload['court_id']]);
                $subCourtRow = $scStmt->fetch(PDO::FETCH_ASSOC) ?: null;
            }

            // Support both single booking (legacy) and multiple slots
            $slots = isset($payload['slots']) && is_array($payload['slots'])
                ? $payload['slots']
                : [['start_time' => $payload['start_time'], 'end_time' => $payload['end_time']]];

            $slotPrice    = count($slots) > 0 ? round(floatval($payload['total_price']) / count($slots), 2) : floatval($payload['total_price']);
            $bookingIds   = [];
            $takenSlots   = [];
            $missedVenue = 0; $missedFee = 0;

            $commerce = json_decode($payment['commerce_snapshot'] ?? 'null', true);
            $fulfilled = [];
            $courtId = (int)$payload['court_id'];
            // The venue may have declined the enquiry, or the customer withdrawn it, while the payment
            // page was open. Its row is locked until this order commits, so neither can cross it.
            $enquiryClosed = null;
            if (($payload['type'] ?? '') === 'day' && !empty($payload['enquiry_id'])) {
                require_once __DIR__ . '/../Enquiry.php';
                $enquiryStatus = Enquiry::find($db, (int)$payload['enquiry_id'], true)['status'] ?? 'closed';
                if (!Enquiry::honoursPayment($enquiryStatus)) $enquiryClosed = $enquiryStatus;
            }
            foreach ($slots as $slotIndex => $slot) {
                if ($enquiryClosed !== null) {
                    $takenSlots[] = $slot['start_time'];
                    continue;
                }
                // Race-condition guard per slot
                if (!$booking->isSlotAvailable($payload['court_id'], $slot['start_time'], $slot['end_time'], $subCourtId, null, (int)$payment['id'])) {
                    $takenSlots[] = $slot['start_time'];
                    continue;
                }

                // Peak guard per slot (court + optional space override)
                if ($court && Subscription::peakBlocked($court, $subCourtRow, $slot['start_time'], (int)$payment['user_id']) !== null) {
                    $takenSlots[] = $slot['start_time'] . ' (members only)';
                    continue;
                }

                $b = new Booking();
                $b->payment_id = (int)$payment['id'];
                $b->user_id      = (int)$payment['user_id']; // trusted — set from token in createOrder
                $b->court_id     = (int)$payload['court_id'];
                $b->sub_court_id = $subCourtId;
                $b->start_time   = $slot['start_time'];
                $b->end_time     = $slot['end_time'];
                $b->type         = $payload['type'] ?? 'hourly';
                $b->total_price  = $commerce ? $slot['total_price'] : $slotPrice;
                $b->commerce_snapshot = $commerce['slots'][$slotIndex] ?? null;

                if ($b->create()) {
                    $bookingIds[] = (int)$db->lastInsertId();
                    $fulfilled[] = $slotIndex;
                }
            }
            // Add-ons ride on the first slot; if it failed they are refunded with it.
            if (!empty($commerce['addons']) && ($fulfilled[0] ?? null) === 0) {
                require_once __DIR__ . '/../BookingAddons.php';
                $kit = $commerce['addons'];
                if (!BookingAddons::reserve($db, $courtId, $bookingIds[0], $kit['lines'], $kit['start'], $kit['end'])) {
                    $kitVenue = (int)$kit['refund']['venue'];
                    $kitFee = (int)$kit['refund']['fee'];
                    $missedVenue += $kitVenue;
                    $missedFee += $kitFee;
                    // The booking's stored terms drop the refunded kit in the same transaction,
                    // so a later cancellation does not refund it a second time.
                    $firstTerms = $commerce['slots'][0] ?? null;
                    $adjusted = $firstTerms ? json_encode(CommerceCheckout::withoutRefundedPart($firstTerms, $kitVenue, $kitFee, 'addons_sold_out'), JSON_THROW_ON_ERROR) : null;
                    $db->prepare('UPDATE bookings SET total_price = GREATEST(0, total_price - ?), commerce_snapshot = COALESCE(?, commerce_snapshot) WHERE id = ?')
                        ->execute([$kitVenue / 100, $adjusted, $bookingIds[0]]);
                    $takenSlots[] = 'add-ons (sold out, refunded)';
                }
            }
            if (($payload['type'] ?? '') === 'day' && $bookingIds) {
                require_once __DIR__ . '/../DayBookingMoney.php';
                $this->recordHallBooking($db, (int)$payment['id'], $payload, $commerce ?? [], $fulfilled, $bookingIds);
            }
            PaymentHold::releasePayment($db, (int)$payment['id'], (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s'));

            $unfulfilledRefund = null;
            foreach ($slots as $slotIndex => $slot) {
                if (!in_array($slotIndex, $fulfilled, true) && isset($commerce['slots'][$slotIndex])) {
                    $missedVenue += $commerce['slots'][$slotIndex]['price']['venue']['total'];
                    $missedFee += $commerce['slots'][$slotIndex]['price']['fee']['total'];
                }
            }
            if ($missedVenue + $missedFee > 0) {
                $unfulfilledRefund = (new RefundService($db))->enqueue((int)$payment['id'], null, 'fulfilment:' . $payment['id'], 'unfulfilled_slots', $missedVenue, $missedFee, $actorId);
                $refundQueue[] = (int)$unfulfilledRefund['id'];
            }
            if (empty($bookingIds)) {
                $db->prepare("UPDATE payments SET status = 'refund_pending' WHERE id = ?")->execute([$payment['id']]);
                $message = $enquiryClosed === null ? 'Selected slots could not be booked. Refund has been recorded.'
                    : ($enquiryClosed === Enquiry::DECLINED ? 'The place declined this booking while you were paying. Nothing was booked, and a full refund has been recorded.'
                        : 'This enquiry was already closed. Nothing was booked, and a full refund has been recorded.');
                return ['http' => 409, 'json' => ['message' => $message, 'refund'=>$unfulfilledRefund ? RefundService::publicStatus($unfulfilledRefund) : ['status'=>'manual_review']]];
            }

            // Link first booking to payment record
            $db->prepare("UPDATE payments SET reference_id = ? WHERE id = ?")->execute([$bookingIds[0], $payment['id']]);
            $firstSlot = $slots[$fulfilled[0] ?? 0] ?? $slots[0];
            $this->afterCommit[] = fn() => $this->tellBooked($db, $court ?: [], (int)$payment['user_id'], $bookingIds, (string)$firstSlot['start_time'], ($payload['type'] ?? '') === 'day');
            return ['http' => 200, 'json' => [
                'message'     => count($bookingIds) . ' slot(s) booked!',
                'booking_ids' => $bookingIds,
                // The order, so the web can open a hall booking's ticket (/places/orders/{id}).
                'payment_id'  => (int)$payment['id'],
                'skipped'     => $takenSlots,
                'refund' => $unfulfilledRefund ? RefundService::publicStatus($unfulfilledRefund) : null,
            ]];

        // ── 3b. Activate Subscription ─────────────────────────────────────────
        } elseif ($payment['type'] === 'subscription') {
            require_once __DIR__ . '/../Models/Subscription.php';
            $sub = new Subscription();
            // Buying the same plan again while it runs extends it instead of overlapping it.
            $start = Subscription::startAfter($sub->latestEnd((int)$payment['user_id'], (int)$payload['court_id'], (int)$payload['plan_id']), date('Y-m-d'));

            if ($sub->create(
                (int)$payment['user_id'], // trusted — set from token in createOrder
                (int)$payload['plan_id'],
                (int)$payload['court_id'],
                $payload['slot_type'],
                (int)$payload['duration_days'],
                $start
            )) {
                $subId = $db->lastInsertId();
                $db->prepare(
                    "UPDATE payments SET reference_id = ? WHERE id = ?"
                )->execute([$subId, $payment['id']]);
                $this->afterCommit[] = fn() => $this->tellMember($db, (int)$payload['court_id'], (int)$payment['user_id'], (int)$subId);
                return ['http' => 200, 'json' => ['message' => 'Subscription activated!']];
            }
            $snapshot = json_decode($payment['commerce_snapshot'] ?? 'null', true);
            $refund = (new RefundService($db))->enqueue((int)$payment['id'], null, 'fulfilment:' . $payment['id'], 'activation_failed', (int)$snapshot['price']['venue']['total'], (int)$snapshot['price']['fee']['total'], $actorId);
            $refundQueue[] = (int)$refund['id'];
            $db->prepare("UPDATE payments SET status='refund_pending' WHERE id=?")->execute([$payment['id']]);
            return ['http' => 503, 'json' => ['message'=>'Subscription activation failed. Refund has been recorded.', 'refund'=>RefundService::publicStatus($refund)]];
        } elseif ($payment['type'] === 'tournament') {
            return $this->confirmTournamentEntry($db, $payment, $actorId, $refundQueue);
        } elseif ($payment['type'] === 'balance') {
            return $this->settleBalance($db, $payment, $payload, $actorId, $refundQueue);
        }
        return ['http' => 422, 'json' => ['message' => 'Unknown payment type']];
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            $refundQueue = [];
            $this->afterCommit = [];
            $paymentId = (int)($payment['id'] ?? 0);
            $outcome = 'fulfilment failed before the payment was marked paid; the order is still open and will be retried';
            $recoveryError = null;
            // All fulfilment writes were rolled back. Reserve a full refund only if
            // another verifier has not fulfilled this payment in the meantime.
            if ($verifiedForRecovery && $paymentId > 0) {
                $outcome = 'fulfilment failed and another check had already settled the order';
                try {
                    $db->beginTransaction();
                    $recover = $db->prepare("SELECT * FROM payments WHERE id=? AND status IN ('created','demo') FOR UPDATE");
                    $recover->execute([$paymentId]);
                    if ($original = $recover->fetch(PDO::FETCH_ASSOC)) {
                        $terms = json_decode($original['commerce_snapshot'] ?? 'null', true);
                        $outcome = 'fulfilment failed and the order has no stored price to refund from';
                        if (isset($terms['price'])) {
                            $db->prepare("UPDATE payments SET status='refund_pending', cf_payment_id=? WHERE id=?")->execute([$cfPaymentId,$paymentId]);
                            $refund = (new RefundService($db))->enqueue($paymentId,null,'fulfilment:'.$paymentId,'fulfilment_failed',(int)$terms['price']['venue']['total'],(int)$terms['price']['fee']['total'],$actorId);
                            $refundQueue[] = (int)$refund['id'];
                            $outcome = 'fulfilment failed; a full refund was recorded (' . $refund['refund_id'] . ', ' . $refund['status'] . ')';
                        }
                    }
                    $db->commit();
                } catch (Throwable $recoveryError) {
                    if ($db->inTransaction()) $db->rollBack();
                    $refundQueue = [];
                    $outcome = 'fulfilment failed and the refund could not be recorded; the customer may have paid without a booking';
                }
            }
            if ($lockedCourt !== null) { SlotLock::release($db, $lockedCourt); $lockedCourt = null; }
            PaymentAlert::raise($db, $orderId, 'fulfilment_failed', $outcome, $e);
            if ($recoveryError) PaymentAlert::raise($db, $orderId, 'refund_reservation_failed', 'refund reservation failed', $recoveryError);
            $response = ['http' => 503, 'json' => ['message'=>'Payment fulfilment failed. Check your payment/refund status or contact support.', 'order_id' => $orderId]];
        } finally {
            if ($db->inTransaction()) $db->commit();
            if ($lockedCourt !== null) SlotLock::release($db, $lockedCourt);
            // Pushes only for what was saved; a rolled-back order cleared the list.
            foreach ($this->afterCommit as $tell) {
                try { $tell(); } catch (Throwable $e) { error_log('payment notice: ' . $e->getMessage()); }
            }
            $this->afterCommit = [];
            foreach ($refundQueue as $refundId) {
                try { (new RefundService($db))->process($refundId); } catch (Throwable $e) { /* scripts/payment_reconcile.php retries the outbox. */ }
            }
        }
        return $response;
    }

    /** @var list<callable> notices to send once the order is saved */
    private array $afterCommit = [];

    /** The business hears of a paid booking; the customer gets their confirmation. */
    private function tellBooked(PDO $db, array $court, int $userId, array $bookingIds, string $start, bool $hall): void
    {
        if (!$court || !$bookingIds) return;
        $courtId = (int)$court['id'];
        $name = $this->userName($db, $userId);
        $when = date('D, d M', strtotime($start)) . ($hall ? '' : ' at ' . date('g:i A', strtotime($start)));
        $more = count($bookingIds) > 1 ? ' (' . count($bookingIds) . ' slots)' : '';
        $data = ['booking_id' => (string)$bookingIds[0]];
        if (!empty($court['owner_id'])) {
            Notify::send($db, (int)$court['owner_id'], 'booking', 'New booking', "$name booked {$court['name']} for $when$more. Paid online.", $courtId, $data + ['app' => 'business']);
        }
        Push::sendToUser($userId, 'Booking confirmed', "{$court['name']}, $when$more. Show your ticket at the desk.", ['type' => 'booking', 'app' => 'customer', 'court_id' => (string)$courtId] + $data);
    }

    private function tellMember(PDO $db, int $courtId, int $userId, int $subId): void
    {
        $stmt = $db->prepare('SELECT name, owner_id FROM courts WHERE id = ?');
        $stmt->execute([$courtId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$court || empty($court['owner_id'])) return;
        Notify::send($db, (int)$court['owner_id'], 'membership', 'New member', $this->userName($db, $userId) . " bought a membership at {$court['name']}.", $courtId, ['subscription_id' => (string)$subId, 'app' => 'business']);
    }

    private function tellEntry(PDO $db, int $registrationId, bool $needsApproval): void
    {
        $stmt = $db->prepare('SELECT r.captain_user_id, r.team_name, t.id AS tournament_id, t.title, t.court_id
                              FROM tournament_registrations r JOIN tournament_categories c ON c.id = r.category_id
                              JOIN tournaments t ON t.id = c.tournament_id WHERE r.id = ?');
        $stmt->execute([$registrationId]);
        $e = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$e) return;
        $who = trim((string)($e['team_name'] ?? '')) !== '' ? $e['team_name'] : $this->userName($db, (int)$e['captain_user_id']);
        $orgs = $db->prepare('SELECT user_id FROM tournament_organizers WHERE tournament_id = ?');
        $orgs->execute([(int)$e['tournament_id']]);
        foreach ($orgs->fetchAll(PDO::FETCH_COLUMN) as $orgId) {
            Notify::send($db, (int)$orgId, 'tournament', $needsApproval ? 'Entry waiting for you' : 'New entry',
                "$who paid for {$e['title']}." . ($needsApproval ? ' Approve or decline it.' : ''),
                $e['court_id'] !== null ? (int)$e['court_id'] : null, ['tournament_id' => (string)$e['tournament_id'], 'app' => 'business']);
        }
    }

    private function userName(PDO $db, int $userId): string
    {
        $stmt = $db->prepare('SELECT name FROM users WHERE id = ?');
        $stmt->execute([$userId]);
        $name = trim((string)$stmt->fetchColumn());
        return $name !== '' ? $name : 'A customer';
    }

    /**
     * A hall order's bookings: the event details, and the advance (paid) and balance (due)
     * for the sessions that were booked. Sessions taken meanwhile are refunded by settle().
     */
    private function recordHallBooking(PDO $db, int $paymentId, array $payload, array $commerce, array $fulfilled, array $bookingIds): void
    {
        $in = implode(',', array_fill(0, count($bookingIds), '?'));
        $db->prepare("UPDATE bookings SET event_type = ?, guests = ?, booking_group = ? WHERE id IN ($in)")
            ->execute(array_merge([(string)($payload['event_type'] ?? ''), $payload['guests'] ?? null, DayBookingMoney::group($paymentId)], $bookingIds));
        $paid = 0;
        $full = 0;
        foreach ($fulfilled as $i) {
            $paid += (int)($commerce['slots'][$i]['price']['venue']['total'] ?? 0);
            $full += (int)($commerce['slots'][$i]['day']['full_venue'] ?? 0);
        }
        $group = DayBookingMoney::group($paymentId);
        if (!empty($payload['enquiry_id'])) {
            require_once __DIR__ . '/../Enquiry.php';
            Enquiry::booked($db, (int)$payload['enquiry_id'], $group, $bookingIds);
        }
        $now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
        $add = $db->prepare('INSERT INTO booking_installments (booking_group, kind, amount_paise, due_at, status, payment_id, collection_method, paid_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)');
        $add->execute([$group, 'advance', $paid, null, 'paid', $paymentId, 'online', $now]);
        if ($full > $paid) {
            $add->execute([$group, 'balance', $full - $paid, $commerce['day']['balance_due_at'] ?? null, 'due', null, null, null]);
        }
    }

    /**
     * A paid balance marks the installment paid. If it was settled another way meanwhile
     * (recorded at the venue, or the booking was cancelled), the payment is refunded in full.
     */
    private function settleBalance(PDO $db, array $payment, array $payload, int $actorId, array &$refundQueue): array
    {
        $stmt = $db->prepare("SELECT * FROM booking_installments WHERE id = ? AND kind = 'balance' FOR UPDATE");
        $stmt->execute([(int)($payload['installment_id'] ?? 0)]);
        $installment = $stmt->fetch(PDO::FETCH_ASSOC);
        $live = 0;
        if ($installment) {
            require_once __DIR__ . '/../DayBookingMoney.php';
            $count = $db->prepare("SELECT COUNT(*) FROM bookings WHERE payment_id = ? AND status = 'confirmed'");
            $count->execute([(int)DayBookingMoney::paymentOf((string)$installment['booking_group'])]);
            $live = (int)$count->fetchColumn();
        }
        if ($installment && $installment['status'] === 'due' && $live > 0) {
            $now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
            $db->prepare("UPDATE booking_installments SET status = 'paid', payment_id = ?, collection_method = 'online', paid_at = ? WHERE id = ?")
                ->execute([(int)$payment['id'], $now, (int)$installment['id']]);
            $db->prepare('UPDATE payments SET reference_id = ? WHERE id = ?')->execute([(int)$installment['id'], (int)$payment['id']]);
            return ['http' => 200, 'json' => ['message' => 'Balance paid.', 'installment_id' => (int)$installment['id']]];
        }
        $terms = json_decode($payment['commerce_snapshot'] ?? 'null', true);
        $refund = (new RefundService($db))->enqueue((int)$payment['id'], null, 'fulfilment:' . $payment['id'], 'balance_not_due', (int)($terms['price']['venue']['total'] ?? round((float)$payment['amount'] * 100)), 0, $actorId);
        $refundQueue[] = (int)$refund['id'];
        $db->prepare("UPDATE payments SET status = 'refund_pending' WHERE id = ?")->execute([(int)$payment['id']]);
        return ['http' => 409, 'json' => ['message' => 'This balance was already settled, so the payment will be refunded.', 'refund' => RefundService::publicStatus($refund)]];
    }

    /** @return array{http:int, json:array<string,mixed>}|null */
    private function replayFulfilled(PDO $db, string $orderId, ?array $actor): ?array
    {
        require_once __DIR__ . '/../PaymentReplay.php';
        $stmt = $db->prepare('SELECT id, user_id, type, status, payload, reference_id FROM payments WHERE cf_order_id = ?');
        $stmt->execute([$orderId]);
        $done = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$done || ($actor !== null && (int)$done['user_id'] !== (int)$actor['id'] && ($actor['role'] ?? '') !== 'admin')) return null;
        $rows = $db->prepare('SELECT id, start_time FROM bookings WHERE payment_id = ? ORDER BY id');
        $rows->execute([(int)$done['id']]);
        $booked = $rows->fetchAll(PDO::FETCH_ASSOC);
        $ids = array_map(fn ($row) => (int)$row['id'], $booked);
        $refundRow = $db->prepare('SELECT * FROM refund_requests WHERE request_key = ?');
        $refundRow->execute(['fulfilment:' . $done['id']]);
        $refund = $refundRow->fetch(PDO::FETCH_ASSOC);
        $context = ['refund' => $refund ? RefundService::publicStatus($refund) : null];
        $payload = json_decode((string)($done['payload'] ?? ''), true) ?: [];
        if ($done['type'] === 'booking') {
            $paid = isset($payload['slots']) && is_array($payload['slots'])
                ? array_map(fn ($slot) => (string)($slot['start_time'] ?? ''), $payload['slots'])
                : [(string)($payload['start_time'] ?? '')];
            $reserved = false;
            if ($ids && !empty($payload['addons'])) {
                $kit = $db->prepare('SELECT COUNT(*) FROM equipment_rentals WHERE booking_id = ?');
                $kit->execute([$ids[0]]);
                $reserved = (int)$kit->fetchColumn() > 0;
            }
            $context['skipped'] = PaymentReplay::skipped($paid, array_column($booked, 'start_time'), !empty($payload['addons']), $reserved);
        } elseif ($done['type'] === 'tournament') {
            $entry = $db->prepare('SELECT id, state FROM tournament_registrations WHERE id = ? AND payment_id = ?');
            $entry->execute([(int)($payload['registration_id'] ?? $done['reference_id'] ?? 0), (int)$done['id']]);
            $context['registration'] = $entry->fetch(PDO::FETCH_ASSOC) ?: null;
        }
        return PaymentReplay::reply($done, $ids, $context);
    }

    private function createTournamentOrder(array $authUser, $data): void
    {
        if (!$this->isDemoMode()) {
            http_response_code(422);
            echo json_encode(['message' => 'Online entry payment is not open yet.']);
            return;
        }
        $userId = (int)$authUser['id'];
        $registrationId = (int)($data->registration_id ?? 0);
        if ($registrationId <= 0) {
            http_response_code(422);
            echo json_encode(['message' => 'registration_id is required']);
            return;
        }
        $db = Database::getConnection();
        $stmt = $db->prepare('
            SELECT r.id, r.captain_user_id, r.state, r.fee_amount, r.category_id, c.tournament_id
            FROM tournament_registrations r
            JOIN tournament_categories c ON c.id = r.category_id
            WHERE r.id = ?
        ');
        $stmt->execute([$registrationId]);
        $entry = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$entry) {
            http_response_code(404);
            echo json_encode(['message' => 'Entry not found']);
            return;
        }
        if ((int)$entry['captain_user_id'] !== $userId) {
            http_response_code(403);
            echo json_encode(['message' => 'Only the player who entered can pay']);
            return;
        }
        if ($entry['state'] !== 'pending') {
            http_response_code(422);
            echo json_encode(['message' => 'This entry is not waiting for payment.']);
            return;
        }
        $fee = (float)$entry['fee_amount'];
        if (TournamentPayment::paise($fee) <= 0) {
            http_response_code(422);
            echo json_encode(['message' => 'This entry has no fee.']);
            return;
        }
        $prior = $db->prepare("
            SELECT cf_order_id, amount FROM payments
            WHERE user_id = ? AND type = 'tournament' AND status = 'demo' AND reference_id = ?
            ORDER BY id DESC LIMIT 1
        ");
        $prior->execute([$userId, $registrationId]);
        $existing = $prior->fetch(PDO::FETCH_ASSOC);
        if ($existing) {
            echo json_encode(['order_id' => $existing['cf_order_id'], 'demo' => true, 'amount' => (float)$existing['amount']]);
            return;
        }
        $orderId = 'demo_' . $userId . '_' . bin2hex(random_bytes(10));
        $payload = json_encode([
            'registration_id' => $registrationId,
            'category_id' => (int)$entry['category_id'],
            'tournament_id' => (int)$entry['tournament_id'],
        ]);
        $paise = TournamentPayment::paise($fee);
        $snapshot = json_encode([
            'version' => 1,
            'price' => [
                'venue' => ['base' => $paise, 'tax' => 0, 'total' => $paise],
                'fee' => ['base' => 0, 'tax' => 0, 'total' => 0],
                'total' => $paise,
            ],
        ]);
        $ins = $db->prepare("
            INSERT INTO payments (user_id, cf_order_id, amount, type, payload, commerce_snapshot, status, reference_id)
            VALUES (?, ?, ?, 'tournament', ?, ?, 'demo', ?)
        ");
        $ins->execute([$userId, $orderId, $fee, $payload, $snapshot, $registrationId]);
        echo json_encode(['order_id' => $orderId, 'demo' => true, 'amount' => $fee]);
    }

    /** @return array{http:int, json:array<string,mixed>} */
    private function confirmTournamentEntry(PDO $db, array $payment, int $actorId, array &$refundQueue): array
    {
        require_once __DIR__ . '/../TournamentRegistration.php';
        $payload = json_decode($payment['payload'] ?? 'null', true);
        $registrationId = (int)($payload['registration_id'] ?? $payment['reference_id'] ?? 0);
        $now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
        $entryStmt = $db->prepare("
            SELECT r.id, r.category_id, r.captain_user_id, r.state, r.fee_amount, r.idempotency_key,
                   c.capacity, c.approval, h.state AS hold_state, h.expires_at
            FROM tournament_registrations r
            JOIN tournament_categories c ON c.id = r.category_id
            LEFT JOIN tournament_capacity_holds h
              ON h.category_id = r.category_id AND h.request_key = r.idempotency_key
            WHERE r.id = ?
            FOR UPDATE
        ");
        $entryStmt->execute([$registrationId]);
        $entry = $entryStmt->fetch(PDO::FETCH_ASSOC);
        $feePaise = $entry
            ? TournamentPayment::paise((float)$entry['fee_amount'])
            : TournamentPayment::paise((float)$payment['amount']);
        if (!$entry) {
            return $this->refundTournamentPayment($db, $payment, $actorId, $refundQueue, $feePaise, 'Entry not found');
        }
        $lock = $db->prepare('SELECT id FROM tournament_categories WHERE id = ? FOR UPDATE');
        $lock->execute([(int)$entry['category_id']]);
        $others = $this->otherEntrySeats($db, (int)$entry['category_id'], (int)$entry['id'], $now);
        $decision = TournamentPayment::decide(
            (string)$entry['state'],
            (int)$entry['captain_user_id'],
            (int)$payment['user_id'],
            (float)$entry['fee_amount'],
            (float)$payment['amount'],
            $entry['hold_state'] !== null ? (string)$entry['hold_state'] : null,
            $entry['expires_at'] !== null ? (string)$entry['expires_at'] : null,
            $now,
            (int)$entry['capacity'],
            $others,
            (int)($entry['approval'] ?? 0) === 1
        );
        if (!$decision['ok']) {
            return $this->refundTournamentPayment($db, $payment, $actorId, $refundQueue, $feePaise, (string)$decision['message']);
        }
        if ($entry['state'] !== 'confirmed') {
            $upd = $db->prepare("UPDATE tournament_registrations SET state = ?, payment_id = ? WHERE id = ? AND state = 'pending'");
            $upd->execute([$decision['state'], (int)$payment['id'], (int)$entry['id']]);
            if (!$upd->rowCount()) {
                return $this->refundTournamentPayment($db, $payment, $actorId, $refundQueue, $feePaise, 'This entry cannot be confirmed.');
            }
            if (($decision['hold'] ?? '') === 'consumed') {
                $db->prepare("UPDATE tournament_capacity_holds SET state = 'consumed' WHERE category_id = ? AND request_key = ? AND state = 'active'")
                    ->execute([(int)$entry['category_id'], $entry['idempotency_key']]);
            }
        }
        $message = ($decision['state'] ?? '') === 'pending_approval'
            ? 'Payment received. The organizer still needs to approve the entry.'
            : 'Entry confirmed.';
        $this->afterCommit[] = fn() => $this->tellEntry($db, (int)$entry['id'], ($decision['state'] ?? '') === 'pending_approval');
        return ['http' => 200, 'json' => ['message' => $message, 'registration_id' => (int)$entry['id'], 'state' => $decision['state']]];
    }

    private function otherEntrySeats(PDO $db, int $categoryId, int $registrationId, string $now): int
    {
        $stmt = $db->prepare("
            SELECT r.id, r.state, h.state AS hold_state, h.expires_at
            FROM tournament_registrations r
            LEFT JOIN tournament_capacity_holds h
              ON h.category_id = r.category_id AND h.request_key = r.idempotency_key
            WHERE r.category_id = ?
        ");
        $stmt->execute([$categoryId]);
        $taken = 0;
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $row) {
            if ((int)$row['id'] === $registrationId) {
                continue;
            }
            if (TournamentRegistration::countsAsSeat($row['state'], $row['hold_state'], $row['expires_at'], $now)) {
                $taken++;
            }
        }
        return $taken;
    }

    /** @return array{http:int, json:array<string,mixed>} */
    private function refundTournamentPayment(PDO $db, array $payment, int $actorId, array &$refundQueue, int $feePaise, string $message): array
    {
        $refund = (new RefundService($db))->enqueue((int)$payment['id'], null, 'fulfilment:' . $payment['id'], 'entry_unfulfilled', $feePaise, 0, $actorId);
        $refundQueue[] = (int)$refund['id'];
        $db->prepare("UPDATE payments SET status = 'refund_pending' WHERE id = ?")->execute([$payment['id']]);
        return ['http' => 409, 'json' => ['message' => $message, 'refund' => RefundService::publicStatus($refund)]];
    }
}
