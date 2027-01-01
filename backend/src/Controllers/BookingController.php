<?php

require_once __DIR__ . '/../AdminAccess.php';

require_once __DIR__ . '/../Models/Booking.php';
require_once __DIR__ . '/../SlotLock.php';
require_once __DIR__ . '/../Models/Subscription.php';
require_once __DIR__ . '/../PeakAccess.php';
require_once __DIR__ . '/../Push.php';
require_once __DIR__ . '/../CommerceCheckout.php';
require_once __DIR__ . '/../RefundService.php';
require_once __DIR__ . '/../CollectionMethod.php';
require_once __DIR__ . '/../Attendance.php';
require_once __DIR__ . '/../WalkInBilling.php';
require_once __DIR__ . '/../StaffAccess.php';

class BookingController {

    /**
     * @param array|null $subCourt sub_courts row or null
     * @return array|null ['http'=>int,'json'=>array] when blocked
     */
    private function peakSubscriptionViolation(array $court, ?array $subCourt, string $startTime, int $authId, bool $isWalkIn): ?array
    {
        if ($isWalkIn || !$court) {
            return null;
        }
        $peakType = Subscription::peakBlocked($court, $subCourt, $startTime, $authId);
        if ($peakType === null) {
            return null;
        }
        return [
            'http' => 403,
            'json' => [
                'message'                 => 'Peak hours are for members only. Please subscribe to book this slot.',
                'peak_type'               => $peakType,
                'requires_subscription'   => true,
            ],
        ];
    }

    // DELETE /api/bookings/:id
    public function cancel($id) {
        $authUser = Auth::user();
        $user_id  = (int)$authUser['id']; // always from token — never trust body
        $booking  = new Booking();

        // Allow cancel if: booking owner OR court owner OR staff manager OR admin
        $row = $booking->conn->prepare("
            SELECT b.*, c.owner_id FROM bookings b
            JOIN courts c ON c.id = b.court_id
            WHERE b.id = ?
        ");
        $row->execute([$id]);
        $b = $row->fetch(PDO::FETCH_ASSOC);

        if (!$b) { http_response_code(404); echo json_encode(["message" => "Booking not found"]); return; }

        $isBookingOwner = (int)$b['user_id'] === $user_id;
        $isCourtOwner   = (int)$b['owner_id'] === $user_id;
        $isAdmin        = AdminAccess::allowed($authUser, 'bookings');
        $isStaff = StaffAccess::canAtVenue($booking->conn, (int)$b['court_id'], $authUser, 'booking_changes');

        if (!$isBookingOwner && !$isCourtOwner && !$isStaff && !$isAdmin) {
            http_response_code(403); echo json_encode(["message" => "Not authorised to cancel this booking"]); return;
        }
        if ($b['status'] === 'cancelled') { http_response_code(400); echo json_encode(["message" => "Already cancelled"]); return; }
        if ((new DateTimeImmutable($b['start_time'], new DateTimeZone('Asia/Kolkata')))->getTimestamp() <= time()) { http_response_code(400); echo json_encode(["message" => "Cannot cancel past bookings"]); return; }

        // A visit (home service) has its own rules and messages.
        if (($b['type'] ?? '') === 'visit') {
            require_once __DIR__ . '/../Visit.php';
            try {
                $body = json_decode((string)file_get_contents('php://input'), true);
                Visit::cancel($booking->conn, (int)$id, $authUser, (string)(is_array($body) ? ($body['reason'] ?? '') : ''));
                echo json_encode(['message' => 'Visit cancelled.', 'cancelled' => 1]);
            } catch (InvalidArgumentException | DomainException $e) {
                http_response_code(in_array($e->getCode(), [404, 409], true) ? $e->getCode() : 400);
                echo json_encode(['message' => $e->getMessage()]);
            }
            return;
        }
        // An appointment (salon, garage…) has its own rules and messages.
        if (($b['type'] ?? '') === 'appointment') {
            require_once __DIR__ . '/../Appointment.php';
            try {
                $body = json_decode((string)file_get_contents('php://input'), true);
                Appointment::cancel($booking->conn, (int)$id, $authUser, (string)(is_array($body) ? ($body['reason'] ?? '') : ''));
                echo json_encode(['message' => 'Appointment cancelled.', 'cancelled' => 1]);
            } catch (InvalidArgumentException | DomainException $e) {
                http_response_code(in_array($e->getCode(), [404, 409], true) ? $e->getCode() : 400);
                echo json_encode(['message' => $e->getMessage()]);
            }
            return;
        }
        $venueCancelled = !$isBookingOwner && ($isCourtOwner || $isStaff || $isAdmin);
        // A booking the venue entered from its diary is removed as a whole; no money moved in the app.
        if (($b['type'] ?? '') === 'day' && str_starts_with((string)($b['booking_group'] ?? ''), 'd')) {
            if (!$isCourtOwner && !$isStaff && !$isAdmin) { http_response_code(403); echo json_encode(['message' => 'Not authorised to cancel this booking']); return; }
            require_once __DIR__ . '/../PlaceSetup.php';
            $n = PlaceSetup::cancelDiary($booking->conn, ['id' => (int)$b['court_id']], (string)$b['booking_group']);
            http_response_code(200);
            echo json_encode(['message' => $n === 1 ? 'Booking removed.' : "Booking removed ($n sessions).", 'cancelled' => $n]);
            return;
        }
        // A hall booking is cancelled as a whole: every session the order booked, one refund.
        if (($b['type'] ?? '') === 'day' && !empty($b['payment_id'])) {
            require_once __DIR__ . '/../DayBookingCancel.php';
            $result = DayBookingCancel::run($booking->conn, $b, $user_id, $venueCancelled);
            http_response_code($result['http']);
            echo json_encode($result['json']);
            if ($result['http'] === 200) $this->notifyCancelled($b, $authUser, $isBookingOwner, $isCourtOwner, $venueCancelled);
            return;
        }
        $snapshot = json_decode($b['commerce_snapshot'] ?? 'null', true);
        $policy = $snapshot['policy'] ?? CommerceSettings::load($booking->conn, (int)$b['court_id']);
        if ($snapshot && !$venueCancelled && !$policy['cancellation.enabled']) {
            http_response_code(422); echo json_encode(['message' => 'Customer cancellation is disabled for this booking']); return;
        }
        $start = new DateTimeImmutable($b['start_time'], new DateTimeZone('Asia/Kolkata'));
        $refund = $snapshot ? CommerceSettings::refund($snapshot, ($start->getTimestamp() - time()) / 3600, $venueCancelled) : null;
        // No online payment, no checkout snapshot, and never marked paid or collected: nothing to refund.
        $neverPaid = empty($b['payment_id']) && !$snapshot
            && ($b['payment_status'] ?? '') !== 'paid' && empty($b['collected_at']);
        if (CollectionMethod::nothingPaid($b['collection_method'] ?? null) || $neverPaid) {
            $refund = ['venue' => 0, 'fee' => 0, 'total' => 0, 'venue_percent' => 0];
        }
        $booking->conn->beginTransaction();
        try {
            $upd = $booking->conn->prepare("UPDATE bookings SET status='cancelled' WHERE id=? AND status <> 'cancelled'");
            $upd->execute([$id]);
            if ($upd->rowCount() !== 1) {
                $booking->conn->rollBack(); http_response_code(409); echo json_encode(['message' => 'Booking already cancelled']); return;
            }
            $refundId = null;
            $automatic = null;
            if ($refund === null || $refund['total'] > 0) {
                $booking->conn->prepare("INSERT INTO booking_refunds (booking_id, amount_paise, breakdown, requested_by) VALUES (?, ?, ?, ?)")
                    ->execute([$id, $refund['total'] ?? 0, json_encode($refund ?? ['note' => 'Legacy booking: review original payment and terms manually']), $user_id]);
                $refundId = (int)$booking->conn->lastInsertId();
                if ($refund && !empty($b['payment_id'])) {
                    $automatic = (new RefundService($booking->conn))->enqueueLeft((int)$b['payment_id'], (int)$id, 'cancel:' . $id, 'cancellation', (int)$refund['venue'], (int)$refund['fee'], $user_id);
                    if ($automatic) $booking->conn->prepare('UPDATE booking_refunds SET refund_request_id=? WHERE id=?')->execute([$automatic['id'], $refundId]);
                    else { // refunded in full already: nothing waits for review
                        $booking->conn->prepare('DELETE FROM booking_refunds WHERE id=?')->execute([$refundId]);
                        $refundId = null;
                    }
                }
            }
            $booking->conn->commit();
        } catch (Throwable $e) {
            if ($booking->conn->inTransaction()) $booking->conn->rollBack();
            throw $e;
        }
        // Network failures cannot undo a committed cancellation; cron retries the durable outbox.
        if ($automatic && $automatic['status'] === 'queued') {
            try { $automatic = (new RefundService($booking->conn))->process((int)$automatic['id']); }
            catch (Throwable $e) { /* The queued request remains recoverable. */ }
        }
        http_response_code(200);
        $result = $automatic ? RefundService::publicStatus($automatic) : ['id'=>$refundId, 'status'=>$refundId ? 'manual_review' : 'not_due', 'amount'=>$refund ? $refund['total']/100 : null];
        $result['expected_business_days'] = $policy['refund.expected_days'];
        echo json_encode(['message'=>'Booking cancelled.' . ($refundId ? ' Refund status: ' . str_replace('_',' ',$result['status']) . '.' : ''), 'refund'=>$result]);

        $this->notifyCancelled($b, $authUser, $isBookingOwner, $isCourtOwner, $venueCancelled);
        // Customers watching these hours hear they are free again.
        if (($b['type'] ?? '') === 'hourly') {
            try {
                require_once __DIR__ . '/../SlotWatch.php';
                require_once __DIR__ . '/../DayBooking.php';
                SlotWatch::released($booking->conn, (int)$b['court_id'], $b['sub_court_id'] !== null ? (int)$b['sub_court_id'] : null,
                    $b['start_time'], $b['end_time'], (int)$b['user_id'], DayBooking::now());
            } catch (Throwable $e) { error_log('slot watch: ' . $e->getMessage()); }
        }
    }

    /** Tell the venue when a player cancels, and the player when the venue does. */
    private function notifyCancelled(array $b, array $authUser, bool $isBookingOwner, bool $isCourtOwner, bool $venueCancelled): void {
        // Notify venue owner when a player cancels
        if ($isBookingOwner && !$isCourtOwner && trim((string)($b['guest_name'] ?? '')) === '') {
            $db = Database::getConnection();
            $cStmt = $db->prepare("SELECT name FROM courts WHERE id = ?");
            $cStmt->execute([$b['court_id']]);
            $courtRow = $cStmt->fetch(PDO::FETCH_ASSOC);
            $playerName = $authUser['name'] ?? 'A player';
            $courtName  = $courtRow['name'] ?? 'your venue';
            $dateStr    = date('D, d M', strtotime($b['start_time']));

            Push::sendToUser(
                (int)$b['owner_id'],
                'Booking Cancelled',
                "{$playerName} cancelled their booking at {$courtName} on {$dateStr}",
                ['type' => 'cancellation', 'court_id' => (string)$b['court_id']]
            );

            try {
                $db->prepare(
                    "INSERT INTO user_notifications (user_id, type, title, body, court_id) VALUES (?,?,?,?,?)"
                )->execute([
                    (int)$b['owner_id'],
                    'cancellation',
                    'Booking Cancelled',
                    "{$playerName} cancelled their booking at {$courtName} on {$dateStr}",
                    (int)$b['court_id']
                ]);
            } catch (\PDOException $e) {}
        }

        // Notify player when owner/staff cancels their booking
        // A walk-in's user_id is the desk account that recorded it, not the guest.
        if ($venueCancelled && (int)$b['user_id'] > 0 && trim((string)($b['guest_name'] ?? '')) === '') {
            $db = Database::getConnection();
            $cStmt = $db->prepare("SELECT name FROM courts WHERE id = ?");
            $cStmt->execute([$b['court_id']]);
            $courtRow = $cStmt->fetch(PDO::FETCH_ASSOC);
            $courtName = $courtRow['name'] ?? 'a venue';
            $dateStr   = date('D, d M', strtotime($b['start_time']));

            Push::sendToUser(
                (int)$b['user_id'],
                'Booking Cancelled',
                "Your booking at {$courtName} on {$dateStr} was cancelled by the venue",
                ['type' => 'cancellation', 'court_id' => (string)$b['court_id']]
            );

            try {
                $db->prepare(
                    "INSERT INTO user_notifications (user_id, type, title, body, court_id) VALUES (?,?,?,?,?)"
                )->execute([
                    (int)$b['user_id'],
                    'cancellation',
                    'Booking Cancelled',
                    "Your booking at {$courtName} on {$dateStr} was cancelled by the venue",
                    (int)$b['court_id']
                ]);
            } catch (\PDOException $e) {}
        }
    }

    // PUT /api/bookings/:id  { start_time, end_time }
    // Moves a confirmed booking. The price stored on the row stays as it is, so the
    // move keeps the booking's length, the opening hours, members-only peak hours
    // and any rented kit (which moves with it).
    public function reschedule($id) {
        require_once __DIR__ . '/../BookingMove.php';
        require_once __DIR__ . '/../BookingAddons.php';
        $authUser = Auth::user();
        $userId = (int)$authUser['id'];
        $data = json_decode(file_get_contents('php://input'));
        $start = trim((string)($data->start_time ?? ''));
        $end = trim((string)($data->end_time ?? ''));
        $stamp = '/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/';
        if (!preg_match($stamp, $start) || !preg_match($stamp, $end) || strtotime($end) <= strtotime($start)) {
            http_response_code(400);
            echo json_encode(['message' => 'Provide a start and a later end as YYYY-MM-DD HH:MM:SS.']);
            return;
        }

        $db = Database::getConnection();
        $row = $db->prepare("SELECT b.*, c.owner_id FROM bookings b JOIN courts c ON c.id = b.court_id WHERE b.id = ?");
        $row->execute([$id]);
        $booking = $row->fetch(PDO::FETCH_ASSOC);
        if (!$booking) { http_response_code(404); echo json_encode(['message' => 'Booking not found']); return; }
        if (($booking['type'] ?? '') === 'day') {
            http_response_code(422);
            echo json_encode(['message' => 'A booking by the session cannot be moved. Talk to the venue, or cancel it.']);
            return;
        }

        $isBookingOwner = (int)$booking['user_id'] === $userId;
        $isCourtOwner = (int)$booking['owner_id'] === $userId;
        $isAdmin = AdminAccess::allowed($authUser, 'bookings');
        $isStaff = StaffAccess::canAtVenue($db, (int)$booking['court_id'], $authUser, 'booking_changes');
        if (!$isBookingOwner && !$isCourtOwner && !$isStaff && !$isAdmin) {
            http_response_code(403);
            echo json_encode(['message' => 'Not authorised to move this booking']);
            return;
        }
        if ($booking['status'] !== 'confirmed') {
            http_response_code(400);
            echo json_encode(['message' => 'Only a confirmed booking can be moved.']);
            return;
        }
        $now = new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata'));
        $currentStart = new DateTimeImmutable($booking['start_time'], new DateTimeZone('Asia/Kolkata'));
        $nextStart = new DateTimeImmutable($start, new DateTimeZone('Asia/Kolkata'));
        if ($currentStart <= $now || $nextStart <= $now) {
            http_response_code(400);
            echo json_encode(['message' => 'Choose a future time. A booking that has started stays where it is.']);
            return;
        }
        // BUG-004: the stored price is for the booked length.
        $lengthProblem = BookingMove::lengthProblem((string)$booking['start_time'], (string)$booking['end_time'], $start, $end);
        if ($lengthProblem !== null) {
            http_response_code(422);
            echo json_encode(['message' => $lengthProblem]);
            return;
        }

        $courtId = (int)$booking['court_id'];
        $subCourtId = $booking['sub_court_id'] !== null && $booking['sub_court_id'] !== '' ? (int)$booking['sub_court_id'] : null;
        $courtStmt = $db->prepare('SELECT * FROM courts WHERE id = ?');
        $courtStmt->execute([$courtId]);
        $court = $courtStmt->fetch(PDO::FETCH_ASSOC) ?: [];
        // BUG-006: the same opening-hours rule as a new booking.
        try { CommerceCheckout::validateOpenHours($court, $start, $end); }
        catch (InvalidArgumentException $e) { http_response_code(422); echo json_encode(['message' => $e->getMessage()]); return; }
        // BUG-005: members-only peak hours, checked for the booking's player.
        $isWalkIn = trim((string)($booking['guest_name'] ?? '')) !== '';
        if (BookingMove::peakCheckApplies($isWalkIn, $isCourtOwner || $isStaff || $isAdmin)) {
            $subCourt = null;
            if ($subCourtId) {
                $scStmt = $db->prepare('SELECT * FROM sub_courts WHERE id = ? AND court_id = ?');
                $scStmt->execute([$subCourtId, $courtId]);
                $subCourt = $scStmt->fetch(PDO::FETCH_ASSOC) ?: null;
            }
            $peakErr = $this->peakSubscriptionViolation($court, $subCourt, $start, (int)$booking['user_id'], false);
            if ($peakErr) {
                http_response_code($peakErr['http']);
                $peakErr['json']['message'] = 'That time is in peak hours, which are for members of this venue. The booking stays at its current time.';
                echo json_encode($peakErr['json']);
                return;
            }
        }

        if (!SlotLock::hold($db, $courtId)) {
            http_response_code(409);
            echo json_encode(['message' => 'This time is being booked. Try again.']);
            return;
        }
        try {
            if ($booking['start_time'] === $start && $booking['end_time'] === $end) {
                http_response_code(200);
                echo json_encode([
                    'message' => 'Booking moved. The price already stored on it is unchanged.',
                    'start_time' => $start,
                    'end_time' => $end,
                    'total_price' => $booking['total_price'],
                ]);
                return;
            }
            $model = new Booking();
            if (!$model->isSlotAvailable($courtId, $start, $end, $subCourtId, (int)$id)) {
                http_response_code(409);
                echo json_encode(['message' => 'That time is not available.']);
                return;
            }
            // BUG-007: the booking and its rented kit move together, or neither moves.
            $db->beginTransaction();
            try {
                $upd = $db->prepare("UPDATE bookings SET start_time = ?, end_time = ? WHERE id = ? AND status = 'confirmed'");
                $upd->execute([$start, $end, $id]);
                if ($upd->rowCount() !== 1) {
                    $db->rollBack();
                    http_response_code(409);
                    echo json_encode(['message' => 'This booking could not be moved.']);
                    return;
                }
                if (!BookingAddons::moveWithBooking($db, $courtId, (int)$id, BookingMove::shiftSeconds((string)$booking['start_time'], $start))) {
                    $db->rollBack();
                    http_response_code(409);
                    echo json_encode(['message' => 'The equipment rented with this booking is not free at that time. The booking stays at its current time.']);
                    return;
                }
                $db->commit();
            } catch (Throwable $e) {
                if ($db->inTransaction()) $db->rollBack();
                throw $e;
            }
            http_response_code(200);
            echo json_encode([
                'message' => 'Booking moved. The price already stored on it is unchanged.',
                'start_time' => $start,
                'end_time' => $end,
                'total_price' => $booking['total_price'],
            ]);
        } finally {
            SlotLock::release($db, $courtId);
        }
    }

    // GET /api/bookings/:id  — single booking detail
    public function show($id) {
        $authUser = Auth::user();
        $authId   = (int)$authUser['id'];
        $db       = Database::getConnection();
        $stmt     = $db->prepare(
            "SELECT b.*, c.name AS court_name, c.type AS court_type, c.location AS court_location,
                    c.owner_id, sc.name AS space_name, u.name AS user_name
             FROM bookings b
             JOIN courts c ON b.court_id = c.id
             LEFT JOIN sub_courts sc ON b.sub_court_id = sc.id
             LEFT JOIN users u ON b.user_id = u.id
             WHERE b.id = ?"
        );
        $stmt->execute([$id]);
        $booking = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$booking) { http_response_code(404); echo json_encode(['message' => 'Booking not found']); return; }

        // The booker, a player added to the squad (same people as the pass), or anyone who may
        // read bookings at this venue (owner, admin, manager, viewer)
        require_once __DIR__ . '/../BookingCheckIn.php';
        $canView = BookingCheckIn::canShow((int)$booking['user_id'], $authId, $this->isSquadPlayer($db, (int)$booking['id'], $authId))
                || StaffAccess::canAtVenue($db, (int)$booking['court_id'], $authUser, 'bookings');
        if (!$canView) { http_response_code(403); echo json_encode(['message' => 'Forbidden']); return; }

        unset($booking['owner_id'], $booking['check_in_code']);
        // What this user may do here, so a viewer is not offered buttons the server refuses.
        $courtId = (int)$booking['court_id'];
        $booking['can'] = [
            'change' => StaffAccess::canAtVenue($db, $courtId, $authUser, 'booking_changes'),
            'attendance' => StaffAccess::canAtVenue($db, $courtId, $authUser, 'attendance'),
            'collect' => StaffAccess::canAtVenue($db, $courtId, $authUser, 'walk_in'),
        ];
        require_once __DIR__ . '/../BookingAddons.php';
        $booking['addons'] = BookingAddons::forBooking($db, (int)$booking['id']);
        require_once __DIR__ . '/../PlaceLook.php';
        $booking += PlaceLook::of($db, $courtId);
        // "Cancel now and ₹X comes back" on the ticket (docs/trust/TRUST.md).
        require_once __DIR__ . '/../Trust.php';
        $booking['cancel'] = (int)$booking['user_id'] === $authId ? Trust::forBooking($booking, time()) : null;
        http_response_code(200);
        echo json_encode(['booking' => $booking]);
    }

    // POST /bookings/:id/collect { method: cash|external_upi } — the desk records the payment
    public function collect(int $id): void
    {
        $authUser = Auth::require();
        $data = json_decode(file_get_contents('php://input'));
        $method = (string)($data->method ?? '');
        if (!in_array($method, ['cash', 'external_upi'], true)) {
            http_response_code(422); echo json_encode(['message' => 'method must be cash or external_upi']); return;
        }
        $db = Database::getConnection();
        $stmt = $db->prepare('SELECT id, court_id, collection_method, type FROM bookings WHERE id = ?');
        $stmt->execute([$id]);
        $booking = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$booking || !StaffAccess::canAtVenue($db, (int)$booking['court_id'], $authUser, 'walk_in')) {
            http_response_code(404); echo json_encode(['message' => 'Booking not found']); return;
        }
        // Its money is kept as an advance and a balance, so it is recorded there and counted once.
        if ($booking['type'] === 'day') {
            http_response_code(422); echo json_encode(['message' => 'Record this payment from the Balances list of the place.']); return;
        }
        $upd = $db->prepare("UPDATE bookings SET collection_method = ?, collected_at = NOW() WHERE id = ? AND collection_method = 'pay_at_venue' AND status <> 'cancelled'");
        $upd->execute([$method, $id]);
        if (!$upd->rowCount()) {
            http_response_code(409); echo json_encode(['message' => 'Only a live booking waiting for payment at the venue can be marked collected.']); return;
        }
        echo json_encode(['message' => $method === 'cash' ? 'Marked paid in cash.' : 'Marked paid by UPI.', 'collection_method' => $method]);
    }

    /** Owner, admin, or a manager at the venue may mark arrival. */
    private function canMarkArrival(PDO $db, array $booking, array $authUser): bool
    {
        return StaffAccess::canAtVenue($db, (int)$booking['court_id'], $authUser, 'attendance');
    }

    private function isSquadPlayer(PDO $db, int $bookingId, int $userId): bool
    {
        try {
            $squad = $db->prepare('SELECT 1 FROM booking_players WHERE booking_id = ? AND user_id = ?');
            $squad->execute([$bookingId, $userId]);
            return (bool)$squad->fetchColumn();
        } catch (PDOException $e) {
            return false; // booking_players is created on first use
        }
    }

    // GET /bookings/:id/check-in-code — the pass QR for the booker or a squad player
    public function checkInCode(int $id): void
    {
        require_once __DIR__ . '/../BookingCheckIn.php';
        $authUser = Auth::require();
        $uid = (int)$authUser['id'];
        $db = Database::getConnection();
        $stmt = $db->prepare('SELECT id, user_id, status, check_in_code FROM bookings WHERE id = ?');
        $stmt->execute([$id]);
        $booking = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$booking) { http_response_code(404); echo json_encode(['message' => 'Booking not found']); return; }

        if (!BookingCheckIn::canShow((int)$booking['user_id'], $uid, $this->isSquadPlayer($db, $id, $uid))) {
            http_response_code(403); echo json_encode(['message' => 'Not your booking']); return;
        }
        if ($booking['status'] !== 'confirmed') {
            http_response_code(409); echo json_encode(['message' => 'Only confirmed bookings have a check-in pass.']); return;
        }

        $code = BookingCheckIn::ensureCode($db, $id, $booking['check_in_code']);
        echo json_encode(['code' => $code, 'payload' => BookingCheckIn::payload($id, $code)]);
    }

    /** How many of the place's bookings today have arrived, for the scan screen's count. */
    private static function arrivalsToday(PDO $db, int $courtId, string $now): array
    {
        $day = substr($now, 0, 10);
        $stmt = $db->prepare("SELECT COUNT(*) AS total, SUM(attendance = 'checked_in') AS here FROM bookings
            WHERE court_id = ? AND status = 'confirmed' AND start_time >= ? AND start_time < ?");
        $stmt->execute([$courtId, "$day 00:00:00", date('Y-m-d', strtotime("$day +1 day")) . ' 00:00:00']);
        $r = $stmt->fetch(PDO::FETCH_ASSOC) ?: [];
        return ['here' => (int)($r['here'] ?? 0), 'total' => (int)($r['total'] ?? 0)];
    }

    // POST /bookings/check-in-scan { payload } — venue staff scan a player's pass
    public function scanCheckIn(): void
    {
        require_once __DIR__ . '/../BookingCheckIn.php';
        require_once __DIR__ . '/../Attendance.php';
        $authUser = Auth::require();
        $data = json_decode(file_get_contents('php://input'));
        $scan = BookingCheckIn::parse((string)($data->payload ?? ''));
        if (!$scan) {
            http_response_code(422); echo json_encode(['message' => 'This is not a KoCourt booking pass.']); return;
        }

        $db = Database::getConnection();
        $stmt = $db->prepare("
            SELECT b.id, b.status, b.start_time, b.end_time, b.attendance, b.court_id, b.check_in_code,
                   b.total_price, b.payment_status, b.collection_method,
                   c.owner_id, c.name AS court_name, sc.name AS space_name, u.name AS player_name, u.phone AS player_phone
            FROM bookings b
            JOIN courts c ON c.id = b.court_id
            LEFT JOIN sub_courts sc ON sc.id = b.sub_court_id
            LEFT JOIN users u ON u.id = b.user_id
            WHERE b.id = ?
        ");
        $stmt->execute([$scan['id']]);
        $booking = $stmt->fetch(PDO::FETCH_ASSOC);
        // Permission first, so a scan at the wrong venue reveals nothing about the booking.
        if (!$booking || !$this->canMarkArrival($db, $booking, $authUser)) {
            http_response_code(404); echo json_encode(['message' => 'This pass is not for a venue you manage.']); return;
        }
        if (!BookingCheckIn::matches($booking['check_in_code'], $scan['code'])) {
            http_response_code(422); echo json_encode(['message' => 'This pass code does not match the booking.']); return;
        }

        $paid = in_array((string)$booking['payment_status'], ['paid', 'demo'], true);
        $summary = [
            'id' => (int)$booking['id'],
            'player' => $booking['player_name'] ?: 'Player',
            'phone' => $booking['player_phone'],
            'venue' => $booking['court_name'],
            'space' => $booking['space_name'],
            'start_time' => $booking['start_time'],
            'end_time' => $booking['end_time'],
            'amount' => (float)$booking['total_price'],
            // Money the desk still takes: a booking paid at the place, not yet marked paid.
            'to_collect' => $paid ? 0.0 : (float)$booking['total_price'],
        ];
        $now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
        $decision = Attendance::decide(
            'check_in',
            $booking['attendance'] !== null && $booking['attendance'] !== '' ? (string)$booking['attendance'] : null,
            (string)$booking['status'],
            (string)$booking['start_time'],
            (string)$booking['end_time'],
            $now
        );
        if (!$decision['ok']) {
            http_response_code(422); echo json_encode(['message' => $decision['message'], 'booking' => $summary]); return;
        }
        $update = $db->prepare("UPDATE bookings SET attendance = 'checked_in' WHERE id = ? AND status = 'confirmed' AND attendance IS NULL");
        $update->execute([(int)$booking['id']]);
        if (!$update->rowCount()) {
            http_response_code(409); echo json_encode(['message' => 'This booking is already checked in.', 'booking' => $summary]); return;
        }
        require_once __DIR__ . '/../BookingAddons.php';
        BookingAddons::handOver($db, (int)$booking['id']);
        echo json_encode(['message' => 'Checked in.', 'attendance' => 'checked_in', 'booking' => $summary, 'today' => self::arrivalsToday($db, (int)$booking['court_id'], $now)]);
    }

    // POST /bookings/:id/attendance  { action: check_in|came|no_show }
    public function attendance(int $id): void
    {
        $authUser = Auth::require();
        $authId = (int)$authUser['id'];
        $data = json_decode(file_get_contents('php://input'));
        $action = trim((string)($data->action ?? ''));

        $db = Database::getConnection();
        $stmt = $db->prepare("
            SELECT b.id, b.status, b.start_time, b.end_time, b.attendance, b.court_id, c.owner_id
            FROM bookings b
            JOIN courts c ON c.id = b.court_id
            WHERE b.id = ?
        ");
        $stmt->execute([$id]);
        $booking = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$booking) {
            http_response_code(404);
            echo json_encode(['message' => 'Booking not found']);
            return;
        }

        if (!$this->canMarkArrival($db, $booking, $authUser)) {
            http_response_code(403);
            echo json_encode(['message' => 'Only the venue owner or manager can mark arrival']);
            return;
        }

        $now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
        $decision = Attendance::decide(
            $action,
            $booking['attendance'] !== null && $booking['attendance'] !== '' ? (string)$booking['attendance'] : null,
            (string)$booking['status'],
            (string)$booking['start_time'],
            (string)$booking['end_time'],
            $now
        );
        if (!$decision['ok']) {
            http_response_code(422);
            echo json_encode(['message' => $decision['message']]);
            return;
        }

        $update = $db->prepare("UPDATE bookings SET attendance = ? WHERE id = ? AND status = 'confirmed' AND attendance IS NULL");
        $update->execute([$decision['attendance'], $id]);
        if (!$update->rowCount()) {
            http_response_code(409);
            echo json_encode(['message' => 'This booking was already marked.']);
            return;
        }
        if ($decision['attendance'] === 'checked_in') {
            require_once __DIR__ . '/../BookingAddons.php';
            BookingAddons::handOver($db, $id);
        }

        http_response_code(200);
        echo json_encode(['message' => $decision['message'], 'attendance' => $decision['attendance']]);
    }

    // GET /api/bookings
    // Query params (user_id/owner_id/staff_id are ignored — always uses token):
    //   user_id   -> player's own bookings
    //   court_id + date -> slot availability (public)
    //   owner_id  -> owner's courts bookings
    //   staff_id  -> managed courts bookings
    public function index() {
        $authUser = Auth::user();
        $authId   = $authUser ? (int)$authUser['id'] : 0;
        $booking  = new Booking();

        if (isset($_GET['user_id']) || isset($_GET['owner_id']) || isset($_GET['staff_id'])) {
            if (!$authUser) {
                http_response_code(401);
                echo json_encode(['error' => 'Unauthenticated', 'message' => 'Please sign in again.']);
                return;
            }
        }

        if (isset($_GET['user_id'])) {
            // Always use token's user — ignoring query param prevents user spoofing
            $stmt = $booking->readByUser($authId);
        } elseif (isset($_GET['court_id']) && isset($_GET['date'])) {
            // Slot availability — no user filter needed. A private venue's day is shown only
            // to its owner, staff and admins.
            require_once __DIR__ . '/../VenuePublicationPolicy.php';
            $slotCourt = VenuePublicationPolicy::load($booking->conn, (int)$_GET['court_id']);
            if (!$slotCourt || (!VenuePublicationPolicy::visible($slotCourt) && !VenuePublicationPolicy::canPreview($booking->conn, (int)$_GET['court_id'], $authUser))) {
                echo json_encode(['records' => []]);
                return;
            }
            $sub_court_id = isset($_GET['sub_court_id']) ? (int)$_GET['sub_court_id'] : null;
            $stmt = $booking->readByCourtAndDate((int)$_GET['court_id'], $_GET['date'], $sub_court_id);
            $publicSlots = true;
        } elseif (isset($_GET['owner_id'])) {
            // Owner views their own courts' bookings — use token's user
            $sub_court_id = isset($_GET['sub_court_id']) ? (int)$_GET['sub_court_id'] : null;
            if ($sub_court_id !== null) {
                $query = "SELECT b.*, c.name as court_name, c.type AS court_type, c.owner_id, u.name as user_name
                          FROM bookings b
                          JOIN courts c ON b.court_id = c.id
                          LEFT JOIN users u ON b.user_id = u.id
                          WHERE c.owner_id = ? AND b.sub_court_id = ?
                          ORDER BY b.start_time DESC";
                $stmt = $booking->conn->prepare($query);
                $stmt->execute([$authId, $sub_court_id]);
            } else {
                $query = "SELECT b.*, c.name as court_name, c.type AS court_type, c.owner_id, u.name as user_name
                          FROM bookings b
                          JOIN courts c ON b.court_id = c.id
                          LEFT JOIN users u ON b.user_id = u.id
                          WHERE c.owner_id = ?
                          ORDER BY b.start_time DESC";
                $stmt = $booking->conn->prepare($query);
                $stmt->execute([$authId]);
            }
        } elseif (isset($_GET['staff_id'])) {
            // Staff: fetch bookings for all courts managed by token's user
            $db      = Database::getConnection();
            $cStmt   = $db->prepare("SELECT court_id FROM court_staff WHERE user_id = ?");
            $cStmt->execute([$authId]);
            $courtIds = $cStmt->fetchAll(PDO::FETCH_COLUMN);
            if (empty($courtIds)) {
                echo json_encode(["records" => []]); return;
            }
            $in    = implode(',', array_map('intval', $courtIds));
            $query = "SELECT b.*, c.name as court_name, c.type AS court_type, c.owner_id, u.name as user_name
                      FROM bookings b
                      JOIN courts c ON b.court_id = c.id
                      LEFT JOIN users u ON b.user_id = u.id
                      WHERE c.id IN ({$in})
                      ORDER BY b.start_time DESC";
            $stmt  = $db->prepare($query);
            $stmt->execute();
        } else {
            http_response_code(400);
            echo json_encode(["message" => "Provide user_id, or court_id+date, or owner_id, or staff_id."]);
            return;
        }

        $records = $stmt->fetchAll(PDO::FETCH_ASSOC);
        // QR door codes are served only by GET /bookings/:id/check-in-code.
        foreach ($records as &$record) unset($record['check_in_code']);
        unset($record);
        // The public availability grid needs times only — not who booked or what they paid.
        if (empty($publicSlots)) {
            // Each ticket shows its place's photo and kind.
            require_once __DIR__ . '/../PlaceLook.php';
            foreach ($records as &$record) $record += PlaceLook::of(Database::getConnection(), (int)$record['court_id']);
            unset($record);
        }
        // My bookings: mark each place this person has already reviewed (one review per place), so
        // the "How was it?" card stops asking after a review from any page or phone.
        if (isset($_GET['user_id']) && $records) {
            try {
                $r = $booking->conn->prepare('SELECT DISTINCT court_id FROM reviews WHERE user_id = ?');
                $r->execute([$authId]);
                $done = array_flip(array_map('intval', $r->fetchAll(PDO::FETCH_COLUMN)));
                foreach ($records as &$record) $record['reviewed'] = isset($done[(int)$record['court_id']]);
                unset($record);
            } catch (PDOException $e) { /* no reviews table yet: nothing is reviewed */ }
        }
        if (!empty($publicSlots)) {
            require_once __DIR__ . '/../SlotPrivacy.php';
            $records = array_map([SlotPrivacy::class, 'publicRow'], $records);
        }
        http_response_code(200);
        echo json_encode(["records" => $records]);
    }

    // GET /api/bookings/busy-days?court_id=X&month=YYYY-MM
    // Returns array of days (1–31) that have at least one confirmed booking
    public function busyDays() {
        $court_id = (int)($_GET['court_id'] ?? 0);
        $month    = $_GET['month'] ?? date('Y-m');
        if (!$court_id) {
            http_response_code(400);
            echo json_encode(['message' => 'court_id required']);
            return;
        }
        // Validate month format
        if (!preg_match('/^\d{4}-\d{2}$/', $month)) $month = date('Y-m');
        $start = $month . '-01';
        $end   = date('Y-m-t', strtotime($start)); // last day of month

        $db   = Database::getConnection();
        require_once __DIR__ . '/../VenuePublicationPolicy.php';
        $busyCourt = VenuePublicationPolicy::load($db, $court_id);
        if (!$busyCourt || (!VenuePublicationPolicy::visible($busyCourt) && !VenuePublicationPolicy::canPreview($db, $court_id, Auth::user()))) {
            echo json_encode(['busy_days' => []]);
            return;
        }
        $stmt = $db->prepare(
            "SELECT DISTINCT DAY(start_time) AS day
             FROM bookings
             WHERE court_id = ? AND status != 'cancelled'
               AND DATE(start_time) BETWEEN ? AND ?
             ORDER BY day"
        );
        $stmt->execute([$court_id, $start, $end]);
        $days = $stmt->fetchAll(PDO::FETCH_COLUMN);
        http_response_code(200);
        echo json_encode(['busy_days' => array_map('intval', $days)]);
    }

    // POST /api/bookings
    public function create() {
        $data = json_decode(file_get_contents("php://input"));

        $authUser     = Auth::user();
        $isWalkIn     = !empty($data->guest_name);
        $authId       = $authUser ? (int)$authUser['id'] : 0;
        $sub_court_id = isset($data->sub_court_id) ? (int)$data->sub_court_id : null;

        // Walk-in bookings (created by owner/staff on behalf of guest) don't need a logged-in user_id
        // Regular bookings require an authenticated user
        if (!$isWalkIn && !$authId) {
            http_response_code(401);
            echo json_encode(["message" => "Authentication required"]);
            return;
        }

        if (
            !empty($data->court_id) &&
            !empty($data->start_time) &&
            !empty($data->end_time)
        ) {
            $booking = new Booking();
            $db = Database::getConnection();
            $courtId = (int)$data->court_id;
            $stmt = $db->prepare("SELECT * FROM courts WHERE id=?");
            $stmt->execute([$courtId]);
            $court = $stmt->fetch(PDO::FETCH_ASSOC);

            if ($isWalkIn) {
                if (!$court || !StaffAccess::canAtVenue($db, $courtId, $authUser, 'walk_in')) {
                    http_response_code(403); echo json_encode(['message' => 'Only the venue owner or manager can record walk-ins']); return;
                }
            } else {
                // A player booking: only at a venue that is public and taking bookings.
                // Walk-ins above keep working at a private venue (its desk-only first week).
                require_once __DIR__ . '/../VenuePublicationPolicy.php';
                if (!$court || (!VenuePublicationPolicy::bookable($court) && !VenuePublicationPolicy::canPreview($db, $courtId, $authUser))) {
                    $visible = $court && VenuePublicationPolicy::visible($court);
                    http_response_code($visible ? 409 : 404);
                    echo json_encode(['message' => $court ? VenuePublicationPolicy::closedMessage($court) : 'Venue not found']);
                    return;
                }
            }
            if ($this->refusedByTheHour($court, $isWalkIn)) return;

            $collectionMethod = null;
            // A player may skip online checkout only where the venue has switched pay-at-venue on.
            $payAtVenue = !$isWalkIn && CollectionMethod::playerPaysAtVenue(!empty($data->pay_at_venue), $court ?: null);
            if (!$isWalkIn && !empty($data->pay_at_venue) && !$payAtVenue) {
                http_response_code(422);
                echo json_encode(['message' => 'This venue takes payment online only.']);
                return;
            }
            if ($payAtVenue) {
                $collectionMethod = 'pay_at_venue';
            }
            if ($isWalkIn) {
                $collectionMethod = CollectionMethod::forWalkIn($data->collection_method ?? null);
                if ($collectionMethod === false) {
                    http_response_code(400);
                    echo json_encode(['message' => 'collection_method must be pay_at_venue, cash, or external_upi']);
                    return;
                }
            }

            if (!SlotLock::hold($db, $courtId)) {
                http_response_code(409);
                echo json_encode(['message' => 'This time is being booked. Try again.']);
                return;
            }
            try {
            require_once __DIR__ . '/../CommerceCheckout.php';
            try { CommerceCheckout::validateOpenHours($court ?: [], (string)$data->start_time, (string)$data->end_time); }
            catch (InvalidArgumentException $e) { http_response_code(422); echo json_encode(['message' => $e->getMessage()]); return; }
            if (!$booking->isSlotAvailable($data->court_id, $data->start_time, $data->end_time, $sub_court_id)) {
                http_response_code(409);
                echo json_encode(["message" => "Time slot not available."]);
                return;
            }

            $subCourt = null;
            if ($sub_court_id) {
                $scStmt = $db->prepare("SELECT * FROM sub_courts WHERE id = ? AND court_id = ?");
                $scStmt->execute([$sub_court_id, $courtId]);
                $subCourt = $scStmt->fetch(PDO::FETCH_ASSOC) ?: null;
            }

            $peakErr = $this->peakSubscriptionViolation($court ?: [], $subCourt, $data->start_time, $authId, $isWalkIn);
            if ($peakErr) {
                http_response_code($peakErr['http']);
                echo json_encode($peakErr['json']);
                return;
            }

            // Recalculate total_price server-side using pricing rules (don't trust frontend)
            $serverPrice = $this->calculateBookingPrice(
                $courtId,
                $sub_court_id,
                $data->start_time,
                $data->end_time
            );

            // The booking row references users. A walk-in keeps the guest name
            // and is stored under the owner or manager who recorded it.
            $booking->user_id     = $authId;
            $booking->court_id    = $courtId;
            $booking->start_time  = $data->start_time;
            $booking->end_time    = $data->end_time;
            $booking->type        = $data->type ?? 'hourly';
            $booking->total_price = $serverPrice > 0 ? $serverPrice : ($data->total_price ?? 0);
            if (!$isWalkIn) {
                $policy = CommerceSettings::load($db, $courtId);
                try { CommerceCheckout::validateTime($data->start_time, $data->end_time, $policy); }
                catch (InvalidArgumentException $e) { http_response_code(422); echo json_encode(['message' => $e->getMessage()]); return; }
                if (!$payAtVenue && (!$policy['checkout.enabled'] || $booking->total_price > 0 || $policy['fee.enabled'] || $policy['venue.gst_registered'])) {
                    http_response_code(409); echo json_encode(['message' => 'Use payment checkout to review the configured pricing and taxes']); return;
                }
                $booking->commerce_snapshot = ['version' => 1, 'policy' => $policy, 'price' => CommerceSettings::price((int)round($booking->total_price * 100), $policy)];
            }
            $booking->sub_court_id = $sub_court_id;
            $booking->guest_name  = $isWalkIn ? trim($data->guest_name) : null;
            $booking->guest_phone = $isWalkIn && !empty($data->guest_phone) ? trim($data->guest_phone) : null;
            $booking->notes       = !empty($data->notes) ? trim($data->notes) : null;
            $booking->collection_method = $collectionMethod;

            if ($booking->create()) {
                http_response_code(201);
                $newId = (int)$booking->conn->lastInsertId();
                // A walk-in paid there and then (cash or UPI) is collected now.
                if ($newId > 0 && in_array($collectionMethod, ['cash', 'external_upi'], true)) {
                    $db->prepare('UPDATE bookings SET collected_at = NOW() WHERE id = ?')->execute([$newId]);
                }
                $attendance = WalkInBilling::attendanceOnCreate($isWalkIn, (string)$data->start_time);
                if ($attendance !== null && $newId > 0) {
                    $mark = $db->prepare("UPDATE bookings SET attendance = ? WHERE id = ? AND attendance IS NULL");
                    $mark->execute([$attendance, $newId]);
                }
                $msg = $isWalkIn
                    ? ($attendance === 'checked_in' ? 'Walk-in saved for billing.' : 'Walk-in booking created.')
                    : ($payAtVenue ? 'Booking confirmed. Pay at the venue.' : 'Booking confirmed.');
                $payload = ['message' => $msg, 'id' => $newId];
                if ($attendance !== null) {
                    $payload['attendance'] = $attendance;
                    $payload['recorded_after_play'] = true;
                }
                echo json_encode($payload);

                // Push: notify court owner of new booking
                if (!$isWalkIn && $court && !empty($court['owner_id'])) {
                    $playerName = $authUser['name'] ?? 'Someone';
                    $courtName  = $court['name']    ?? 'your court';
                    $dateStr    = date('D, d M', strtotime($data->start_time));
                    Push::sendToUser(
                        (int)$court['owner_id'],
                        'New Booking',
                        "{$playerName} booked {$courtName} on {$dateStr}",
                        ['type' => 'booking', 'booking_id' => (string)$newId, 'court_id' => (string)$court['id']]
                    );

                    // In-app notification for venue owner
                    try {
                        $db->prepare(
                            "INSERT INTO user_notifications (user_id, type, title, body, court_id) VALUES (?,?,?,?,?)"
                        )->execute([
                            (int)$court['owner_id'],
                            'booking',
                            'New Booking',
                            "{$playerName} booked {$courtName} on {$dateStr}",
                            (int)$court['id']
                        ]);
                    } catch (\PDOException $e) {}
                }


            } else {
                http_response_code(503);
                echo json_encode(["message" => "Unable to create booking."]);
            }
            } catch (PDOException $e) {
                error_log('booking create: ' . $e->getMessage());
                http_response_code(503);
                echo json_encode(['message' => 'Unable to create booking.']);
            } finally {
                SlotLock::release($db, $courtId);
            }
        } else {
            http_response_code(400);
            echo json_encode(["message" => "Incomplete booking data."]);
        }
    }

    /** Only a sports venue is booked by the hour: every other kind has its own booking, for a player and at the desk. */
    private function refusedByTheHour(array $court, bool $isWalkIn): bool
    {
        $category = $court['category'] ?? null;
        if (BusinessCategory::byTheHour($category)) return false;
        http_response_code(422);
        if (!BusinessCategory::byEnquiry($category)) {
            $where = [BusinessCategory::APPOINTMENT => 'Appointments', BusinessCategory::VISIT => 'Visits', BusinessCategory::CLASSES => 'Batches'][BusinessCategory::model($category)] ?? 'its own page';
            echo json_encode(['message' => $isWalkIn
                ? "This business is not booked by the hour. Add it from $where."
                : 'This business is not booked by the hour. Update your app to book it.']);
            return true;
        }
        echo json_encode(['message' => $isWalkIn
            ? 'This place is booked by the session. Add the booking from its month calendar.'
            : (BusinessCategory::bySession($court['category'] ?? null)
                ? 'This place is booked by the session, not by the hour. Update your app to send an enquiry.'
                : 'This business prices each job. Send an enquiry.')]);
        return true;
    }

    /**
     * Calculate booking price using pricing rules (30-min slots × hourly rate / 2).
     * Falls back to court/space base hourly_rate if no rules match.
     */
    public function calculateBookingPrice(int $court_id, ?int $sub_court_id, string $start, string $end): float
    {
        $db = Database::getConnection();

        $cStmt = $db->prepare("SELECT hourly_rate FROM courts WHERE id=?");
        $cStmt->execute([$court_id]);
        $court = $cStmt->fetch(PDO::FETCH_ASSOC);
        $facilityRate = null;
        if ($sub_court_id) {
            $scStmt = $db->prepare("SELECT hourly_rate FROM sub_courts WHERE id=?");
            $scStmt->execute([$sub_court_id]);
            $sc = $scStmt->fetch(PDO::FETCH_ASSOC);
            $facilityRate = $sc['hourly_rate'] ?? null;
        }
        $basePrice = ScheduleRules::baseRate((float)($court['hourly_rate'] ?? 0), $facilityRate);
        $loaded = $db->prepare("SELECT * FROM pricing_rules WHERE court_id=?");
        $loaded->execute([$court_id]);
        $split = ScheduleRules::splitRules($loaded->fetchAll(PDO::FETCH_ASSOC), $sub_court_id);
        return ScheduleRules::quote($start, $end, $basePrice, $split['facility'], $split['venue']);
    }

    // POST /api/bookings/recurring
    // Body: { court_id, sub_court_id?, start_time, end_time,
    //         recurrence_days: [0,1,2,3,4,5,6],  // JS day-of-week (0=Sun)
    //         recurrence_end_date: "YYYY-MM-DD" }
    // Creates one booking per matching date up to recurrence_end_date (max 12 weeks).
    // Returns { bookings:[ids], skipped:[dates] }
    public function createRecurring() {
        $authUser     = Auth::require(); // must be authenticated
        $user_id      = (int)$authUser['id'];
        $data         = json_decode(file_get_contents("php://input"));
        $court_id     = (int)($data->court_id ?? 0);
        $sub_court_id = isset($data->sub_court_id) ? (int)$data->sub_court_id : null;
        $start_time   = $data->start_time ?? ''; // "YYYY-MM-DD HH:MM:SS"
        $end_time     = $data->end_time   ?? '';
        $rec_days     = $data->recurrence_days ?? []; // [0..6]
        $end_date_str = $data->recurrence_end_date ?? '';

        if (!$court_id || !$start_time || !$end_time || empty($rec_days) || !$end_date_str) {
            http_response_code(400); echo json_encode(['message' => 'Missing required fields']); return;
        }
        // A weekly walk-in regular: the owner or a manager books for a guest, like a single walk-in.
        $isWalkIn   = !empty($data->guest_name);
        // Players pay for weekly games through checkout (one payment covers every date).
        if (!$isWalkIn && ($authUser['role'] ?? '') !== 'admin') {
            http_response_code(409);
            echo json_encode(['message' => 'Weekly games are paid through checkout. Update your app if this keeps happening.']);
            return;
        }
        $guestName  = $isWalkIn ? trim($data->guest_name) : null;
        $guestPhone = $isWalkIn && !empty($data->guest_phone) ? trim($data->guest_phone) : null;
        $collectionMethod = null;

        require_once __DIR__ . '/../WeeklySeries.php';
        try { $plan = WeeklySeries::slots((string)$start_time, (string)$end_time, (array)$rec_days, (string)$end_date_str); }
        catch (InvalidArgumentException $e) { http_response_code(400); echo json_encode(['message' => $e->getMessage()]); return; }

        $booking_model = new Booking();
        $booked  = [];
        $skipped = [];

        $dbPeak   = Database::getConnection();
        $courtRow = $dbPeak->prepare('SELECT * FROM courts WHERE id = ?');
        $courtRow->execute([$court_id]);
        $court = $courtRow->fetch(PDO::FETCH_ASSOC) ?: [];
        if ($isWalkIn) {
            if (!$court || !StaffAccess::canAtVenue($dbPeak, (int)$court_id, $authUser, 'walk_in')) {
                http_response_code(403); echo json_encode(['message' => 'Only the venue owner or manager can record walk-ins']); return;
            }
            $collectionMethod = CollectionMethod::forWalkIn($data->collection_method ?? null);
            if ($collectionMethod === false) {
                http_response_code(400); echo json_encode(['message' => 'collection_method must be pay_at_venue, cash, or external_upi']); return;
            }
        }
        if ($this->refusedByTheHour($court, $isWalkIn)) return;
        $subCourt = null;
        if ($sub_court_id) {
            $scStmt = $dbPeak->prepare('SELECT * FROM sub_courts WHERE id = ? AND court_id = ?');
            $scStmt->execute([$sub_court_id, $court_id]);
            $subCourt = $scStmt->fetch(PDO::FETCH_ASSOC) ?: null;
        }

        if (!SlotLock::hold($dbPeak, $court_id)) {
            http_response_code(409);
            echo json_encode(['message' => 'This time is being booked. Try again.']);
            return;
        }
        try {
        $policy = $isWalkIn ? null : CommerceSettings::load($dbPeak, (int)$court_id);
        foreach ($plan as $slot) {
            $dateStr = $slot['date'];
            $slotStart = $slot['start'];
            // The end keeps the first slot's length, so 11 PM to midnight ends the next day.
            $slotEnd = $slot['end'];
            try {
                CommerceCheckout::validateOpenHours($court, $slotStart, $slotEnd);
            } catch (InvalidArgumentException $e) {
                $skipped[] = ['date' => $dateStr, 'reason' => 'closed', 'message' => $e->getMessage()];
                continue;
            }
            if (!$booking_model->isSlotAvailable($court_id, $slotStart, $slotEnd, $sub_court_id)) {
                $skipped[] = ['date' => $dateStr, 'reason' => 'taken', 'message' => 'That time is already booked or blocked.'];
                continue;
            }
            if ($this->peakSubscriptionViolation($court, $subCourt, $slotStart, $user_id, $isWalkIn)) {
                $skipped[] = ['date' => $dateStr, 'reason' => 'members_only', 'message' => 'Peak hours are for members of this venue.'];
                continue;
            }
            $price = $this->calculateBookingPrice($court_id, $sub_court_id, $slotStart, $slotEnd);
            $booking_model->user_id      = $user_id;
            $booking_model->court_id     = $court_id;
            $booking_model->sub_court_id = $sub_court_id;
            $booking_model->start_time   = $slotStart;
            $booking_model->end_time     = $slotEnd;
            $booking_model->type         = 'hourly';
            $booking_model->total_price  = $price > 0 ? $price : 0;
            $booking_model->guest_name   = $guestName;
            $booking_model->guest_phone  = $guestPhone;
            $booking_model->collection_method = $collectionMethod;
            $booking_model->notes        = $isWalkIn ? 'Weekly walk-in' : 'Recurring booking';
            // Same terms as a single booking: a player booking keeps the cancellation terms
            // and price breakdown it was made under; a walk-in is settled at the desk.
            $booking_model->commerce_snapshot = $policy
                ? ['version' => 1, 'policy' => $policy, 'price' => CommerceSettings::price((int)round($booking_model->total_price * 100), $policy)]
                : null;
            try {
                $saved = $booking_model->create();
            } catch (PDOException $e) {
                error_log('recurring booking ' . $court_id . ' ' . $slotStart . ': ' . $e->getMessage());
                $saved = false;
            }
            if ($saved) {
                $booked[] = (int)$booking_model->conn->lastInsertId();
            } else {
                $skipped[] = ['date' => $dateStr, 'reason' => 'not_saved', 'message' => 'This date could not be saved. Try it again on its own.'];
            }
        }
        } finally {
            SlotLock::release($dbPeak, $court_id);
        }

        $result = WeeklySeries::result($booked, $skipped);
        http_response_code($result['http']);
        echo json_encode($result['json']);
    }

}
