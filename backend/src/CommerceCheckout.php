<?php
require_once __DIR__ . '/Offers.php';
require_once __DIR__ . '/Points.php';
require_once __DIR__ . '/CommerceSettings.php';
require_once __DIR__ . '/BookingAddons.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';

class CommerceCheckout {
    public static function validateTime(string $start, string $end, array $policy): void {
        $zone = new DateTimeZone('Asia/Kolkata');
        $a = DateTimeImmutable::createFromFormat('!Y-m-d H:i:s', $start, $zone);
        $b = DateTimeImmutable::createFromFormat('!Y-m-d H:i:s', $end, $zone);
        if (!$a || !$b || $a->format('Y-m-d H:i:s') !== $start || $b->format('Y-m-d H:i:s') !== $end || $b <= $a || $b->getTimestamp() - $a->getTimestamp() > 86400) throw new InvalidArgumentException('Invalid booking time range (maximum 24 hours)');
        if ($a->getTimestamp() <= time()) throw new InvalidArgumentException('This time has already passed');
        if ($a->format('i:s') !== '00:00' && $a->format('i:s') !== '30:00') throw new InvalidArgumentException('Booking must start on a half-hour boundary');
        if ($b->format('i:s') !== '00:00' && $b->format('i:s') !== '30:00') throw new InvalidArgumentException('Booking must end on a half-hour boundary');
        $notice = ($a->getTimestamp() - time()) / 60;
        if ($notice < $policy['booking.minimum_notice_minutes']) throw new InvalidArgumentException('Booking is too close to the session start');
        if ($policy['booking.advance_hours'] > 0 && $notice > $policy['booking.advance_hours'] * 60) throw new InvalidArgumentException('Booking exceeds the advance booking window');
    }

    /**
     * A booking must sit inside the venue's opening hours. The apps only offer open hours,
     * but the server accepted any time (a 2-3 AM slot at a venue open 5 AM-11 PM, or an
     * owner's walk-in before opening). Close 00:00 means midnight; overnight hours
     * (close before open) are not checked.
     */
    public static function validateOpenHours(array $court, string $start, string $end): void {
        $open = substr((string)($court['open_time'] ?? ''), 0, 5);
        $close = substr((string)($court['close_time'] ?? ''), 0, 5);
        if (!preg_match('/^\d\d:\d\d$/', $open) || !preg_match('/^\d\d:\d\d$/', $close)) return;
        if ($close === '00:00') $close = '24:00';
        if ($close <= $open) return;
        $startDay = substr($start, 0, 10);
        $from = substr($start, 11, 5);
        $to = substr($end, 0, 10) === $startDay ? substr($end, 11, 5) : (substr($end, 11, 5) === '00:00' ? '24:00' : '99:99');
        if ($from < $open || $to > $close) {
            $label = fn(string $t) => $t === '24:00' ? 'midnight' : date('g:i A', strtotime("2000-01-01 $t"));
            throw new InvalidArgumentException('This venue is open ' . $label($open) . ' to ' . $label($close) . '.');
        }
    }

    /**
     * A booking's stored price after part of it was refunded at payment time
     * (add-ons sold out before the payment landed). Cancellation refunds are
     * worked out from this snapshot, so it must no longer count the refunded part.
     * Amounts are paise; tax shrinks in proportion to each component's total.
     */
    public static function withoutRefundedPart(array $snapshot, int $venuePaise, int $feePaise, string $reason): array {
        foreach (['venue' => $venuePaise, 'fee' => $feePaise] as $component => $cut) {
            $part = $snapshot['price'][$component] ?? ['base' => 0, 'tax' => 0, 'total' => 0];
            $total = (int)($part['total'] ?? 0);
            $left = max(0, $total - max(0, $cut));
            $tax = $total > 0 ? (int)round((int)($part['tax'] ?? 0) * $left / $total) : 0;
            $snapshot['price'][$component] = ['base' => $left - $tax, 'tax' => $tax, 'total' => $left];
        }
        $snapshot['price']['total'] = $snapshot['price']['venue']['total'] + $snapshot['price']['fee']['total'];
        $snapshot['refunded_at_payment'][] = ['reason' => $reason, 'venue' => max(0, $venuePaise), 'fee' => max(0, $feePaise)];
        return $snapshot;
    }

    public static function quote(PDO $db, string $type, array $payload, ?int $userId = null): array {
        require_once __DIR__ . '/Controllers/BookingController.php';
        // Paying the balance of a booking that exists is not a new booking: a paused venue still takes it.
        if ($type === 'balance') return self::quoteBalance($db, $payload, $userId);
        $courtId = (int)($payload['court_id'] ?? 0);
        $stmt = $db->prepare('SELECT * FROM courts WHERE id = ?');
        $stmt->execute([$courtId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$court) throw new InvalidArgumentException('Venue not found');
        // Quotes and new orders only for venues players can book. A private (draft,
        // under review, pending claim, suspended) venue reads as not found; a paused one says so.
        // Paying an order that already exists goes through settle(), which this does not block.
        if (!VenuePublicationPolicy::bookable($court)) throw new InvalidArgumentException(VenuePublicationPolicy::closedMessage($court));
        $policy = CommerceSettings::load($db, $courtId);
        if (!$policy['checkout.enabled']) throw new InvalidArgumentException('Online payments are currently paused');
        $subCourtId = !empty($payload['sub_court_id']) ? (int)$payload['sub_court_id'] : null;
        if ($subCourtId) {
            $stmt = $db->prepare('SELECT id FROM sub_courts WHERE id = ? AND court_id = ?');
            $stmt->execute([$subCourtId, $courtId]);
            if (!$stmt->fetchColumn()) throw new InvalidArgumentException('Space does not belong to this venue');
        }
        if ($type === 'day') return self::quoteDay($db, $court, $policy, $payload, $userId);
        // A hall, farm house or studio has no hourly slots or memberships to sell, whatever an old app or link asks for.
        if (BusinessCategory::bySession($court['category'] ?? null)) throw new InvalidArgumentException('This place is booked by the session, not by the hour. Update your app to send an enquiry.');
        if (BusinessCategory::byEnquiry($court['category'] ?? null)) throw new InvalidArgumentException('This business prices each job. Send an enquiry.');
        // A salon, home service or class sells from its own menu or batches; its hourly rate is only a starting price.
        if (!BusinessCategory::byTheHour($court['category'] ?? null)) throw new InvalidArgumentException('This business is not booked by the hour. Update your app to book it.');
        $amount = 0;
        $slotAmounts = [];
        $addons = ['lines' => [], 'paise' => 0];
        if ($type === 'booking') {
            $slots = $payload['slots'] ?? [['start_time' => $payload['start_time'] ?? '', 'end_time' => $payload['end_time'] ?? '']];
            if (!is_array($slots) || !array_is_list($slots) || !$slots || count($slots) > 48) throw new InvalidArgumentException('Select between 1 and 48 time ranges');
            $calculator = new BookingController();
            foreach ($slots as $i => $slot) {
                self::validateTime((string)($slot['start_time'] ?? ''), (string)($slot['end_time'] ?? ''), $policy);
                self::validateOpenHours($court, (string)$slot['start_time'], (string)$slot['end_time']);
                foreach (array_slice($slots, 0, $i) as $other) {
                    if ($slot['start_time'] < $other['end_time'] && $slot['end_time'] > $other['start_time']) throw new InvalidArgumentException('Selected time ranges overlap');
                }
                $price = (int)round($calculator->calculateBookingPrice($courtId, $subCourtId, $slot['start_time'], $slot['end_time']) * 100);
                $slotAmounts[] = $price;
                $amount += $price;
            }
            $slotBases = $slotAmounts;
            // Add-on rentals ride on the first slot: its refunds, earnings and tax then cover them.
            $addons = BookingAddons::quote($db, $courtId, $payload['addons'] ?? null, min(array_column($slots, 'start_time')), max(array_column($slots, 'end_time')));
            unset($payload['addons']);
            if ($addons['lines']) {
                $payload['addons'] = $addons['lines'];
                $slotAmounts[0] += $addons['paise'];
                $amount += $addons['paise'];
            }
        } elseif ($type === 'subscription') {
            $stmt = $db->prepare('SELECT price, duration_days, slot_type FROM plans WHERE id = ? AND court_id = ?');
            $stmt->execute([(int)($payload['plan_id'] ?? 0), $courtId]);
            $plan = $stmt->fetch(PDO::FETCH_ASSOC);
            if (!$plan) throw new InvalidArgumentException('Plan not found');
            $amount = (int)round((float)$plan['price'] * 100);
            $payload['duration_days'] = (int)$plan['duration_days'];
            $payload['slot_type'] = $plan['slot_type'];
        } else {
            throw new InvalidArgumentException('Invalid payment type');
        }
        if ($amount <= 0) throw new InvalidArgumentException('Venue price must be positive');
        // The business's offer comes off its own price; KoCourt's fee is still worked out on the full price.
        $offers = null;
        if ($type === 'booking') {
            // Offers and points never stop a checkout: without their tables (before the migration) it goes ahead without them.
            try {
                $offers = Offers::forQuote($db, $courtId, $userId, $slots, $slotBases, $payload['offer'] ?? null, isset($payload['offer_code']) ? (string)$payload['offer_code'] : null, date('Y-m-d'));
            } catch (PDOException $e) { $offers = null; }
        }
        $off = min($offers['off'] ?? 0, $amount);
        $price = CommerceSettings::price($amount - $off, $policy, $amount);
        // Something is always paid online (at least ₹1): a free game with no fee keeps ₹1 of the price.
        while ($off > 0 && $price['total'] < 100) {
            $off = max(0, $off - (100 - $price['total']));
            $price = CommerceSettings::price($amount - $off, $policy, $amount);
        }
        // KoCourt points pay toward KoCourt's own fee only.
        $points = null;
        $hasPoints = true;
        if ($type === 'booking' && $userId !== null) {
            try { Points::balance($db, $userId); } catch (PDOException $e) { $hasPoints = false; }
        }
        if ($type === 'booking' && $userId !== null && $hasPoints) {
            [$canUse, $canPaise] = Points::usable($db, $userId, $price['fee']['total']);
            $use = !empty($payload['use_points']) ? $canPaise : 0;
            // Points never take the payment below ₹1.
            if ($use > 0 && $price['total'] - $use < 100) $use = max(0, intdiv($price['total'] - 100, Points::PAISE) * Points::PAISE);
            if ($use > 0) {
                $price['fee'] = Points::feeAfter($price['fee'], $use);
                $price['total'] = $price['venue']['total'] + $price['fee']['total'];
            }
            $points = ['balance' => Points::balance($db, $userId), 'usable' => $canUse, 'usable_paise' => $canPaise,
                'used' => $use / Points::PAISE, 'used_paise' => $use, 'earn' => Points::earnFor($price['total'])];
        }
        $payload['total_price'] = $price['venue']['total'] / 100;
        $payload['court_id'] = $courtId;
        $payload['sub_court_id'] = $subCourtId;
        $payload['type'] = 'hourly';
        $snapshots = [];
        $allocated = ['venue' => ['base' => 0, 'tax' => 0, 'total' => 0], 'fee' => ['base' => 0, 'tax' => 0, 'total' => 0]];
        foreach ($slotAmounts as $i => $raw) {
            $parts = [];
            foreach (['venue', 'fee'] as $component) {
                foreach (['base', 'tax'] as $field) {
                    $value = $i === count($slotAmounts) - 1 ? $price[$component][$field] - $allocated[$component][$field] : (int)floor($price[$component][$field] * $raw / $amount);
                    $parts[$component][$field] = $value;
                    $allocated[$component][$field] += $value;
                }
                $parts[$component]['total'] = $parts[$component]['base'] + $parts[$component]['tax'];
            }
            $parts['total'] = $parts['venue']['total'] + $parts['fee']['total'];
            $payload['slots'][$i] = ['start_time' => $slots[$i]['start_time'], 'end_time' => $slots[$i]['end_time'], 'total_price' => $parts['venue']['total'] / 100];
            $snapshots[] = ['version' => 1, 'policy' => $policy, 'price' => $parts];
        }
        $snapshot = ['version' => 1, 'policy' => $policy, 'price' => $price, 'slots' => $snapshots, 'processing_estimate' => CommerceSettings::estimateCost($price['total'], $policy)];
        if ($off > 0 && $offers['applied']) {
            $a = $offers['applied'];
            // "id" first: Offers::timesUsed finds the offer by this text.
            $snapshot['offer'] = ['id' => $a['id'], 'kind' => $a['kind'], 'title' => $a['title'], 'title_ta' => $a['title_ta'], 'paise' => $off, 'funded_by' => 'place', 'full_venue_paise' => $amount];
        }
        if ($points && $points['used'] > 0) $snapshot['points'] = ['used' => $points['used'], 'paise' => $points['used_paise']];
        if ($addons['lines']) {
            // The add-ons' share of the first slot, refunded if the kit is gone by the time payment lands.
            $first = $snapshots[0]['price'];
            $share = fn (int $total) => (int)floor($total * $addons['paise'] / $slotAmounts[0]);
            $snapshot['addons'] = [
                'lines' => $addons['lines'],
                'paise' => $addons['paise'],
                'refund' => ['venue' => $share($first['venue']['total']), 'fee' => $share($first['fee']['total'])],
                'start' => min(array_column($payload['slots'], 'start_time')),
                'end' => max(array_column($payload['slots'], 'end_time')),
            ];
        }
        $hash = hash('sha256', json_encode([$type, $payload, $snapshot]));
        $out = ['payload' => $payload, 'snapshot' => $snapshot, 'quote_hash' => $hash, 'amount' => $price['total'] / 100];
        if ($offers !== null) $out['offers'] = ['list' => $offers['list'], 'applied' => $offers['applied']['id'] ?? null, 'saving' => $off / 100, 'code' => $offers['code']];
        if ($points !== null) $out['points'] = $points;
        if ($type === 'booking') {
            // What comes back if it is cancelled, shown before paying (docs/trust/TRUST.md).
            require_once __DIR__ . '/Trust.php';
            $first = min(array_column($payload['slots'], 'start_time'));
            $startTs = (new DateTimeImmutable($first, new DateTimeZone('Asia/Kolkata')))->getTimestamp();
            $out['cancel'] = Trust::steps($policy, $startTs, $price['venue']['total'], $price['fee']['total'], time());
        }
        return $out;
    }

    /**
     * A place booked by the session: a hall, farm house or studio (BusinessCategory::SESSION).
     * Payload: court_id, sub_court_id (when the place has several spaces), sessions
     * [{date, session_id}], event_type, guests.
     * The order charges the advance and the platform fee; each session becomes one booking.
     */
    private static function quoteDay(PDO $db, array $court, array $policy, array $payload, ?int $userId): array {
        require_once __DIR__ . '/DayBooking.php';
        require_once __DIR__ . '/DayBookingMoney.php';
        $courtId = (int)$court['id'];
        $now = DayBooking::now();
        // A quoted enquiry fixes the sessions, the event and the price; otherwise the place must take instant bookings.
        $enquiry = null;
        if (!empty($payload['enquiry_id'])) {
            require_once __DIR__ . '/Enquiry.php';
            $enquiry = Enquiry::forPayment($db, (int)$payload['enquiry_id'], $userId, $courtId, $now);
            $payload = ['court_id' => $courtId, 'sub_court_id' => $enquiry['sub_court_id'], 'sessions' => json_decode((string)$enquiry['ranges'], true),
                'event_type' => $enquiry['event_type'], 'guests' => $enquiry['guests'], 'enquiry_id' => (int)$enquiry['id']];
        }
        // A service business is checked by date and time, a place by session; the rest is the same.
        require_once __DIR__ . '/ServiceBooking.php';
        $service = ServiceBooking::isService($court['category'] ?? null);
        if ($service && !$enquiry) throw new InvalidArgumentException('This business prices each job. Send an enquiry.');
        ['profile' => $profile, 'space' => $space, 'slots' => $slots, 'event_type' => $eventType, 'guests' => $guests] = $service
            ? ServiceBooking::pick($db, $court, $policy, $payload, $now)
            : DayBooking::pick($db, $court, $policy, $payload, $now);
        if (!$enquiry && (int)$profile['instant_booking'] !== 1) throw new InvalidArgumentException('This place agrees the price with you first. Send an enquiry.');

        $weights = array_column($slots, 'paise');
        $venuePaise = $enquiry ? (int)$enquiry['quote_paise'] : array_sum($weights);
        if (array_sum($weights) <= 0) $weights = array_fill(0, count($slots), 1);
        if ($venuePaise <= 0) throw new InvalidArgumentException('Venue price must be positive');
        $full = CommerceSettings::price($venuePaise, $policy);
        $split = DayBookingMoney::split($full['venue']['total'], (float)$profile['advance_percent'], (int)$profile['balance_due_days'], $slots[0]['start_time'], $now);
        // A quote with a token advance: the family pays the token now to book the date; the rest is the balance.
        if ($enquiry && $split['balance_due_at'] !== null && !empty($enquiry['token_paise'])) {
            $advance = Enquiry::advanceWith((int)$enquiry['token_paise'], $split['advance']);
            $split = ['advance' => $advance, 'balance' => $full['venue']['total'] - $advance, 'balance_due_at' => $split['balance_due_at']];
        }
        $charged = DayBookingMoney::charged($full, $split['advance']);

        // Each session's share of the full price (its booking's price) and of what is paid now (its refund terms).
        $fullShares = DayBookingMoney::shares($full['venue']['total'], $weights);
        $paidShares = [];
        foreach (['venue', 'fee'] as $c) {
            foreach (['base', 'tax'] as $f) $paidShares[$c][$f] = DayBookingMoney::shares((int)$charged[$c][$f], $weights);
        }
        $out = [];
        $snapshots = [];
        foreach ($slots as $i => $slot) {
            $parts = [];
            foreach (['venue', 'fee'] as $c) {
                $parts[$c] = ['base' => $paidShares[$c]['base'][$i], 'tax' => $paidShares[$c]['tax'][$i]];
                $parts[$c]['total'] = $parts[$c]['base'] + $parts[$c]['tax'];
            }
            $parts['total'] = $parts['venue']['total'] + $parts['fee']['total'];
            $out[] = ['start_time' => $slot['start_time'], 'end_time' => $slot['end_time'], 'total_price' => $fullShares[$i] / 100,
                'date' => $slot['date'], 'session_id' => $slot['session_id'], 'name' => $slot['name'], 'label' => $slot['label']];
            $snapshots[] = ['version' => 1, 'policy' => $policy, 'price' => $parts, 'day' => ['full_venue' => $fullShares[$i]]];
        }
        $payload = [
            'court_id' => $courtId, 'sub_court_id' => $space, 'type' => 'day',
            'event_type' => $eventType, 'guests' => $guests, 'enquiry_id' => $enquiry ? (int)$enquiry['id'] : null,
            'slots' => $out, 'total_price' => $full['venue']['total'] / 100,
        ];
        $snapshot = [
            'version' => 1, 'policy' => $policy, 'price' => $charged, 'slots' => $snapshots,
            'processing_estimate' => CommerceSettings::estimateCost($charged['total'], $policy),
            'day' => [
                'full' => $full, 'advance' => $split['advance'], 'balance' => $split['balance'],
                'balance_due_at' => $split['balance_due_at'], 'advance_percent' => (float)$profile['advance_percent'],
                'balance_online' => (int)$profile['balance_online'] === 1,
            ],
        ];
        $hash = hash('sha256', json_encode(['day', $payload, $snapshot]));
        return ['payload' => $payload, 'snapshot' => $snapshot, 'quote_hash' => $hash, 'amount' => $charged['total'] / 100];
    }

    /** The balance of a session booking, paid online when the place allows it. Payload: installment_id. */
    private static function quoteBalance(PDO $db, array $payload, ?int $userId): array {
        require_once __DIR__ . '/DayBookingMoney.php';
        $stmt = $db->prepare("SELECT * FROM booking_installments WHERE id = ? AND kind = 'balance'");
        $stmt->execute([(int)($payload['installment_id'] ?? 0)]);
        $installment = $stmt->fetch(PDO::FETCH_ASSOC);
        $advanceId = $installment ? DayBookingMoney::paymentOf((string)$installment['booking_group']) : null;
        $advance = null;
        if ($advanceId) {
            $stmt = $db->prepare('SELECT * FROM payments WHERE id = ?');
            $stmt->execute([$advanceId]);
            $advance = $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
        }
        if (!$advance || $userId === null || (int)$advance['user_id'] !== $userId) throw new InvalidArgumentException('Balance not found');
        if ($installment['status'] !== 'due') throw new InvalidArgumentException('This balance is already settled');
        $stmt = $db->prepare("SELECT court_id, MIN(start_time) AS first_start FROM bookings WHERE payment_id = ? AND status = 'confirmed' GROUP BY court_id");
        $stmt->execute([$advanceId]);
        $booked = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$booked || $booked['first_start'] <= (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s')) throw new InvalidArgumentException('This booking can no longer be paid online');
        $courtId = (int)$booked['court_id'];
        $stmt = $db->prepare('SELECT balance_online FROM booking_profiles WHERE court_id = ?');
        $stmt->execute([$courtId]);
        if ((int)$stmt->fetchColumn() !== 1) throw new InvalidArgumentException('Pay the balance at the venue');
        $policy = CommerceSettings::load($db, $courtId);
        if (!$policy['checkout.enabled']) throw new InvalidArgumentException('Online payments are currently paused');
        $terms = json_decode((string)$advance['commerce_snapshot'], true) ?: [];
        $price = DayBookingMoney::balancePrice((int)$installment['amount_paise'], $terms['day']['full'] ?? []);
        $payload = ['installment_id' => (int)$installment['id'], 'court_id' => $courtId, 'group' => (string)$installment['booking_group']];
        $snapshot = ['version' => 1, 'policy' => $policy, 'price' => $price, 'processing_estimate' => CommerceSettings::estimateCost($price['total'], $policy)];
        $hash = hash('sha256', json_encode(['balance', $payload, $snapshot]));
        return ['payload' => $payload, 'snapshot' => $snapshot, 'quote_hash' => $hash, 'amount' => $price['total'] / 100];
    }
}
