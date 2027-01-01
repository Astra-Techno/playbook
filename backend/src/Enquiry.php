<?php

require_once __DIR__ . '/ServiceBooking.php';
require_once __DIR__ . '/DayBooking.php';
require_once __DIR__ . '/CommerceSettings.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';
require_once __DIR__ . '/StaffAccess.php';
require_once __DIR__ . '/Notify.php';

/**
 * Enquiries and quotes for places booked by the session (docs/day-booking/DESIGN.md §6, PR 4).
 *
 *   player: dates + sessions, event, guests, message → enquiry 'new' (dates not held)
 *   venue:  quote (price for everything, note, valid 24/48/72 h or 7/14 days, an optional token
 *           advance instead of the usual advance) → 'quoted', dates held
 *           for that player until the quote expires; a new quote replaces the old one
 *   player: pays the advance at the quoted price → 'booked'
 *   player: one service enquiry sent to up to MAX_SEVERAL businesses of one kind; they share
 *           a request key, and paying one withdraws the family's others
 *   either: decline (venue) or withdraw (player) → the hold is released
 *   cron:   quotes past their time and enquiries unanswered for 14 days → 'expired'
 *
 * Places with instant booking on can also be booked at the listed price without one.
 */
final class Enquiry
{
    public const NEW = 'new';
    public const QUOTED = 'quoted';
    public const BOOKED = 'booked';
    public const DECLINED = 'declined';
    public const EXPIRED = 'expired';
    public const WITHDRAWN = 'withdrawn';

    // 7 and 14 days are for peak dates booked months ahead, while the family decides.
    public const VALID_HOURS = [24, 48, 72, 168, 336];
    public const MIN_TOKEN = 500;
    public const UNANSWERED_DAYS = 14;
    public const EXPIRING_HOURS = 6;
    public const MAX_OPEN_PER_PLACE = 1;
    public const MAX_SEVERAL = 3;

    private const ALLOWED = [
        'quote' => [self::NEW, self::QUOTED],
        'decline' => [self::NEW, self::QUOTED],
        'withdraw' => [self::NEW, self::QUOTED],
        'pay' => [self::QUOTED],
        'expire' => [self::NEW, self::QUOTED],
        'visit' => [self::NEW, self::QUOTED],
    ];

    public static function can(string $status, string $action): bool
    {
        return in_array($status, self::ALLOWED[$action] ?? [], true);
    }

    /**
     * May an order paid for this enquiry still become a booking? Not once the venue declined it,
     * the customer withdrew it, or another order already booked it: that payment is refunded.
     * A quote that ran out while its customer was paying still counts, if the dates are free.
     */
    public static function honoursPayment(?string $status): bool
    {
        return in_array($status, [self::QUOTED, self::EXPIRED], true);
    }

    public static function open(string $status): bool
    {
        return in_array($status, [self::NEW, self::QUOTED], true);
    }

    /** Why the cron should close an enquiry now: 'quote' (quote ran out), 'unanswered', or null. */
    public static function expiry(array $row, string $now): ?string
    {
        if ($row['status'] === self::QUOTED && (string)$row['quote_expires_at'] <= $now) return 'quote';
        if ($row['status'] === self::NEW && (string)$row['created_at'] <= date('Y-m-d H:i:s', strtotime($now . ' -' . self::UNANSWERED_DAYS . ' days'))) return 'unanswered';
        return null;
    }

    /** A quote that runs out within EXPIRING_HOURS gets one reminder to the player. */
    public static function expiringSoon(array $row, string $now): bool
    {
        return $row['status'] === self::QUOTED && (string)$row['quote_expires_at'] > $now
            && (string)$row['quote_expires_at'] <= date('Y-m-d H:i:s', strtotime($now . ' +' . self::EXPIRING_HOURS . ' hours'));
    }

    /**
     * Which balance reminder is due today, by calendar day: 'due-3' and 'due-0' to the player,
     * 'overdue' to the venue the day after. Null on other days.
     */
    public static function balanceReminder(string $dueAt, string $now): ?string
    {
        $days = (int)round((strtotime(substr($dueAt, 0, 10)) - strtotime(substr($now, 0, 10))) / 86400);
        return [3 => 'due-3', 0 => 'due-0', -1 => 'overdue'][$days] ?? null;
    }

    /**
     * A token advance in paise, or the refusal: at least ₹500, and less than the business's usual
     * advance on this price (else it is no token).
     */
    private static function tokenRefusal(PDO $db, int $courtId, int $token, float $price): int
    {
        $stmt = $db->prepare('SELECT advance_percent FROM booking_profiles WHERE court_id = ?');
        $stmt->execute([$courtId]);
        $usual = (int)floor($price * (float)($stmt->fetchColumn() ?: 25) / 100);
        if ($usual <= self::MIN_TOKEN) throw new InvalidArgumentException('This price is too small for a token. Leave the token out.');
        if ($token < self::MIN_TOKEN || $token >= $usual) throw new InvalidArgumentException('The token: ₹' . number_format(self::MIN_TOKEN) . ' to less than the usual advance of ₹' . number_format($usual));
        return $token * 100;
    }

    /** What the family pays now: the token if the quote asks one and it is less, else the usual advance. */
    public static function advanceWith(?int $tokenPaise, int $advancePaise): int
    {
        return $tokenPaise !== null && $tokenPaise > 0 ? min($advancePaise, $tokenPaise) : $advancePaise;
    }

    /** The quote's end, from now and the hours the venue chose. */
    public static function expiresAt(string $now, int $hours): string
    {
        return date('Y-m-d H:i:s', strtotime($now . " +$hours hours"));
    }

    // ── Database ───────────────────────────────────────────────────────────

    public static function find(PDO $db, int $id, bool $lock = false): ?array
    {
        $stmt = $db->prepare('SELECT e.*, c.name AS place, c.owner_id, c.category FROM hall_enquiries e JOIN courts c ON c.id = e.court_id WHERE e.id = ?' . ($lock ? ' FOR UPDATE' : ''));
        $stmt->execute([$id]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    /** Player or the venue's team (with $action); anyone else reads as not found. */
    public static function role(PDO $db, array $enquiry, array $user, string $action = 'bookings'): ?string
    {
        if ((int)$enquiry['user_id'] === (int)$user['id']) return 'player';
        return StaffAccess::canAtVenue($db, (int)$enquiry['court_id'], $user, $action) ? 'venue' : null;
    }

    /** The sessions an enquiry asks for, checked again now (still offered, still ahead). */
    private static function slots(PDO $db, array $court, array $enquiry, string $now): array
    {
        $policy = CommerceSettings::load($db, (int)$court['id']);
        return self::picker($court)($db, $court, $policy, [
            'sub_court_id' => $enquiry['sub_court_id'], 'sessions' => json_decode((string)$enquiry['ranges'], true),
            'event_type' => $enquiry['event_type'], 'guests' => $enquiry['guests'],
        ], $now);
    }

    /** Statuses of the chosen windows; $ignoreHold is this enquiry's own hold. */
    private static function statuses(PDO $db, int $courtId, ?int $space, array $slots, string $now): array
    {
        $stmt = $db->prepare('SELECT category FROM courts WHERE id = ?');
        $stmt->execute([$courtId]);
        if (ServiceBooking::isService($stmt->fetchColumn() ?: null)) return ServiceBooking::statuses($db, $courtId, $slots, $now);
        $dates = array_map(fn($s) => substr($s['start_time'], 0, 10), $slots);
        $data = DayBooking::load($db, $courtId, $space, min($dates), max($dates), $now);
        return array_map(fn($s) => DayBooking::status($s['start_time'], $s['end_time'], $data['busy'], $data['annual'], $now), $slots);
    }

    /** How what was asked for is checked: by session for places, by date and time for services. */
    private static function picker(array $court): callable
    {
        return ServiceBooking::isService($court['category'] ?? null) ? [ServiceBooking::class, 'pick'] : [DayBooking::class, 'pick'];
    }

    public static function create(PDO $db, int $courtId, array $user, array $body): array
    {
        $stmt = $db->prepare('SELECT * FROM courts WHERE id = ?');
        $stmt->execute([$courtId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$court || !VenuePublicationPolicy::visible($court)) throw new DomainException('Place not found', 404);
        if (!VenuePublicationPolicy::bookable($court)) throw new InvalidArgumentException(VenuePublicationPolicy::closedMessage($court));
        if ((int)$court['owner_id'] === (int)$user['id']) throw new InvalidArgumentException('This is your own place');
        $now = DayBooking::now();
        $service = ServiceBooking::isService($court['category'] ?? null);
        $picked = self::picker($court)($db, $court, CommerceSettings::load($db, $courtId), $body, $now);
        $venue = $service ? ServiceBooking::cleanVenue($body) : ['venue_court_id' => null, 'venue_text' => null];
        if ($venue['venue_court_id'] !== null) {
            $stmt = $db->prepare('SELECT id FROM courts WHERE id = ?');
            $stmt->execute([$venue['venue_court_id']]);
            if (!$stmt->fetchColumn()) throw new InvalidArgumentException('That venue is not known');
        }
        foreach (self::statuses($db, $courtId, $picked['space'], $picked['slots'], $now) as $i => $status) {
            if (in_array($status, [DayBooking::BOOKED, DayBooking::BLOCKED, DayBooking::PAST], true)) {
                $day = date('D j M', strtotime($picked['slots'][$i]['start_time']));
                // A service full of work is "fully booked"; one that is not working that day is "not available".
                $why = $service && $status === DayBooking::BOOKED ? ' is fully booked' : ' is not available';
                throw new DomainException($service ? $day . $why : "$day, {$picked['slots'][$i]['name']} is not available", 409);
            }
        }
        // Already booked with this business on one of these dates: a second enquiry would only
        // ask for the same job again (the booked one is in My bookings).
        $mine = $db->prepare("SELECT MIN(start_time) FROM bookings WHERE court_id = ? AND user_id = ? AND status = 'confirmed' AND start_time < ? AND end_time > ?");
        foreach ($picked['slots'] as $s) {
            $dayStart = substr($s['start_time'], 0, 10) . ' 00:00:00';
            $dayEnd = date('Y-m-d', strtotime(substr($s['start_time'], 0, 10) . ' +1 day')) . ' 00:00:00';
            $mine->execute([$courtId, (int)$user['id'], max($dayEnd, $s['end_time']), min($dayStart, $s['start_time'])]);
            $at = $mine->fetchColumn();
            if ($at) throw new DomainException('You already booked ' . $court['name'] . ' for ' . date('D j M', strtotime($at)) . '. See it in My bookings.', 409);
        }
        $stmt = $db->prepare("SELECT COUNT(*) FROM hall_enquiries WHERE court_id = ? AND user_id = ? AND status IN ('new', 'quoted')");
        $stmt->execute([$courtId, (int)$user['id']]);
        if ((int)$stmt->fetchColumn() >= self::MAX_OPEN_PER_PLACE) throw new DomainException('You already have an open enquiry here. Withdraw it to send a new one.', 409);
        $message = trim((string)($body['message'] ?? ''));
        if (mb_strlen($message) > 500) throw new InvalidArgumentException('Keep the message under 500 characters');
        $ranges = array_map(fn($s) => $service ? ['date' => $s['date'], 'from' => $s['from'], 'to' => $s['to']] : ['date' => $s['date'], 'session_id' => $s['session_id']], $picked['slots']);
        $first = $picked['slots'][0];
        $firstDay = min(array_map(fn($s) => substr($s['start_time'], 0, 10), $picked['slots']));
        // Home work: the customer can ask the business to see the site before it prices the job.
        $visit = $service ? ServiceBooking::cleanVisitWish($body, $court['category'] ?? null, substr($now, 0, 10), $firstDay) : null;
        $db->prepare('INSERT INTO hall_enquiries (court_id, user_id, sub_court_id, ranges, event_type, guests, message, status, venue_court_id, venue_text, visit_on, visit_window) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)')
            ->execute([$courtId, (int)$user['id'], $picked['space'], json_encode($ranges), $picked['event_type'], $picked['guests'], $message !== '' ? $message : null, self::NEW,
                $venue['venue_court_id'], $venue['venue_text'], $visit['visit_on'] ?? null, $visit['visit_window'] ?? null]);
        $id = (int)$db->lastInsertId();
        self::tell($db, (int)$court['owner_id'], 'enquiry', 'New enquiry: ' . $picked['event_type'],
            ($user['name'] ?? 'A customer') . ' asked about ' . date('D j M', strtotime($first['start_time']))
                . (count($ranges) > 1 ? ' (' . count($ranges) . ($service ? ' dates)' : ' sessions)') : ($service ? '' : ', ' . $first['name'])) . ($service ? '' : ' at ' . $court['name'])
                . ($visit ? '. They ask for a site visit first: ' . date('D j M', strtotime($visit['visit_on'])) . ', ' . ServiceBooking::windowLabel($visit['visit_window']) . '.' : ''),
            $courtId, ['enquiry_id' => $id]);
        return self::find($db, $id);
    }

    /**
     * POST /enquiries/:id/visit {at: 'Y-m-d H:i'}: the business sets when it comes to see the site,
     * before the work starts. The customer is told; the price follows as a quote.
     */
    public static function visit(PDO $db, int $id, array $user, array $body): array
    {
        $enquiry = self::find($db, $id);
        if (!$enquiry || self::role($db, $enquiry, $user, 'booking_changes') !== 'venue') throw new DomainException('Enquiry not found', 404);
        if (!ServiceBooking::asksSiteVisit($enquiry['category'] ?? null)) throw new InvalidArgumentException('This business does not do site visits');
        if (!self::can($enquiry['status'], 'visit')) throw new DomainException('This enquiry is ' . $enquiry['status'], 409);
        $starts = [];
        foreach (json_decode((string)$enquiry['ranges'], true) ?: [] as $r) $starts[] = ServiceBooking::window($r['date'], $r['from'] ?? null, $r['to'] ?? null)[0];
        $at = ServiceBooking::cleanVisitAt($body['at'] ?? '', DayBooking::now(), $starts ? min($starts) : '9999-12-31 00:00:00');
        $db->prepare('UPDATE hall_enquiries SET visit_at = ? WHERE id = ?')->execute([$at, $id]);
        $where = ServiceBooking::venueLine($db, $enquiry);
        self::tell($db, (int)$enquiry['user_id'], 'enquiry', 'Site visit: ' . date('D j M, g:i A', strtotime($at)),
            $enquiry['place'] . ' will come to see the site' . ($where ? " at $where" : '') . ' on ' . date('D j M, g:i A', strtotime($at)) . '. Then they will send a price.',
            (int)$enquiry['court_id'], ['enquiry_id' => $id]);
        return self::find($db, $id);
    }

    /**
     * POST /enquiries/several: the same enquiry to 2 to MAX_SEVERAL service businesses of one
     * kind. Each business that can take it gets its own enquiry; those that cannot (full, not
     * working that day, an enquiry already open there) are listed with the reason. At least one
     * must go through.
     */
    public static function createSeveral(PDO $db, array $user, array $body): array
    {
        $ids = array_values(array_unique(array_map('intval', is_array($body['place_ids'] ?? null) ? $body['place_ids'] : [])));
        if (count($ids) < 2 || count($ids) > self::MAX_SEVERAL) throw new InvalidArgumentException('Choose 2 to ' . self::MAX_SEVERAL . ' businesses');
        $in = implode(',', array_fill(0, count($ids), '?'));
        $stmt = $db->prepare("SELECT id, name, category FROM courts WHERE id IN ($in)");
        $stmt->execute($ids);
        $places = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $c) $places[(int)$c['id']] = $c;
        if (count($places) !== count($ids)) throw new DomainException('Place not found', 404);
        $kinds = array_unique(array_column($places, 'category'));
        if (count($kinds) !== 1 || !ServiceBooking::isService($kinds[0] ?? null)) throw new InvalidArgumentException('Send one enquiry to businesses of the same kind, such as caterers');
        $key = bin2hex(random_bytes(12));
        $sent = [];
        $refused = [];
        foreach ($ids as $id) {
            try {
                $e = self::create($db, $id, $user, $body);
                $db->prepare('UPDATE hall_enquiries SET request_key = ? WHERE id = ?')->execute([$key, (int)$e['id']]);
                $sent[] = self::find($db, (int)$e['id']);
            } catch (InvalidArgumentException | DomainException $ex) {
                $refused[] = ['place_id' => $id, 'place' => $places[$id]['name'], 'message' => $ex->getMessage(), 'form' => $ex instanceof InvalidArgumentException];
            }
        }
        if (!$sent) {
            // The same reason everywhere is the form's (no event, no venue…): say it once.
            $reasons = array_unique(array_column($refused, 'message'));
            if (count($reasons) === 1) {
                if ($refused[0]['form']) throw new InvalidArgumentException($reasons[0]);
                throw new DomainException($reasons[0], 409);
            }
            throw new DomainException('None of them can take it. ' . implode(' ', array_map(fn($r) => $r['place'] . ': ' . rtrim($r['message'], '.') . '.', $refused)), 409);
        }
        $refused = array_map(fn($r) => array_diff_key($r, ['form' => 1]), $refused);
        return ['request_key' => $key, 'sent' => $sent, 'refused' => $refused];
    }

    /** The venue's price for everything asked, held for the player until it runs out. */
    public static function quote(PDO $db, int $id, array $user, array $body): array
    {
        $price = $body['price'] ?? null;
        if (!is_numeric($price) || (float)$price <= 0 || (float)$price > 10000000) throw new InvalidArgumentException('Enter the price for all the sessions');
        $hours = (int)($body['valid_hours'] ?? 48);
        if (!in_array($hours, self::VALID_HOURS, true)) throw new InvalidArgumentException('A quote is valid for 24, 48 or 72 hours, or 7 or 14 days');
        $token = $body['token'] ?? null;
        $token = $token === null || $token === '' || $token === 0 ? null : $token;
        if ($token !== null && (!is_numeric($token) || (int)$token != $token)) throw new InvalidArgumentException('The token in whole rupees');
        $note = trim((string)($body['note'] ?? ''));
        if (mb_strlen($note) > 300) throw new InvalidArgumentException('Keep the note under 300 characters');
        require_once __DIR__ . '/SlotLock.php';
        $enquiry = self::find($db, $id);
        if (!$enquiry || self::role($db, $enquiry, $user, 'booking_changes') !== 'venue') throw new DomainException('Enquiry not found', 404);
        $courtId = (int)$enquiry['court_id'];
        if (!SlotLock::hold($db, $courtId)) throw new DomainException('The calendar is busy. Try again.', 409);
        try {
            $db->beginTransaction();
            $enquiry = self::find($db, $id, true);
            if (!self::can($enquiry['status'], 'quote')) throw new DomainException('This enquiry is ' . $enquiry['status'], 409);
            $now = DayBooking::now();
            self::release($db, $enquiry['hold_key'], $now);
            $stmt = $db->prepare('SELECT * FROM courts WHERE id = ?');
            $stmt->execute([$courtId]);
            $picked = self::slots($db, $stmt->fetch(PDO::FETCH_ASSOC), $enquiry, $now);
            foreach (self::statuses($db, $courtId, $picked['space'], $picked['slots'], $now) as $i => $status) {
                if ($status !== DayBooking::FREE) {
                    $why = $status === DayBooking::HELD ? 'is held for another quote' : 'is not free';
                    $what = ServiceBooking::isService($enquiry['category'] ?? null) ? '' : ', ' . $picked['slots'][$i]['name'];
                    throw new DomainException(date('D j M', strtotime($picked['slots'][$i]['start_time'])) . "$what $why", 409);
                }
            }
            $expires = self::expiresAt($now, $hours);
            // A hold cannot run past the start of the event.
            $first = min(array_column($picked['slots'], 'start_time'));
            if ($expires >= $first) throw new InvalidArgumentException('The hold would end after the event starts. Choose a shorter one.');
            $tokenPaise = $token !== null ? self::tokenRefusal($db, $courtId, (int)$token, (float)$price) : null;
            $key = 'enq' . $id . '_' . bin2hex(random_bytes(8));
            $hold = $db->prepare('INSERT INTO booking_holds (hold_key, user_id, court_id, sub_court_id, start_time, end_time, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?)');
            foreach ($picked['slots'] as $s) $hold->execute([$key, (int)$enquiry['user_id'], $courtId, $picked['space'], $s['start_time'], $s['end_time'], $expires]);
            $paise = (int)round((float)$price * 100);
            $db->prepare('UPDATE hall_enquiries SET status = ?, quote_paise = ?, quote_note = ?, quote_expires_at = ?, hold_key = ?, token_paise = ? WHERE id = ?')
                ->execute([self::QUOTED, $paise, $note !== '' ? $note : null, $expires, $key, $tokenPaise, $id]);
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        } finally {
            SlotLock::release($db, $courtId);
        }
        self::tell($db, (int)$enquiry['user_id'], 'enquiry', 'Quote from ' . $enquiry['place'],
            '₹' . number_format($paise / 100) . ' for your ' . $enquiry['event_type'] . '. The dates are held for you until ' . date('D j M, g:i A', strtotime($expires)) . '.'
                . ($tokenPaise !== null ? ' Pay a token of ₹' . number_format($tokenPaise / 100) . ' to book the date; the rest is due later.' : ''),
            $courtId, ['enquiry_id' => $id]);
        return self::find($db, $id);
    }

    /** decline (venue) or withdraw (player): the enquiry closes and its dates are free again. */
    public static function close(PDO $db, int $id, array $user, string $action, string $reason = ''): array
    {
        $enquiry = self::find($db, $id);
        $role = $enquiry ? self::role($db, $enquiry, $user, 'booking_changes') : null;
        if (!$enquiry || $role !== ($action === 'decline' ? 'venue' : 'player')) throw new DomainException('Enquiry not found', 404);
        if (!self::can($enquiry['status'], $action)) throw new DomainException('This enquiry is ' . $enquiry['status'], 409);
        $now = DayBooking::now();
        $status = $action === 'decline' ? self::DECLINED : self::WITHDRAWN;
        $upd = $db->prepare("UPDATE hall_enquiries SET status = ? WHERE id = ? AND status IN ('new', 'quoted')");
        $upd->execute([$status, $id]);
        if ($upd->rowCount() !== 1) throw new DomainException('This enquiry just changed. Reload it.', 409);
        self::release($db, $enquiry['hold_key'], $now);
        $reason = mb_substr(trim($reason), 0, 200);
        if ($action === 'decline') {
            self::tell($db, (int)$enquiry['user_id'], 'enquiry', $enquiry['place'] . ' cannot take your booking',
                'Your ' . $enquiry['event_type'] . ' enquiry was declined' . ($reason !== '' ? ": $reason" : '.'), (int)$enquiry['court_id'], ['enquiry_id' => $id]);
        } else {
            self::tell($db, (int)$enquiry['owner_id'], 'enquiry', 'Enquiry withdrawn',
                'A customer withdrew their ' . $enquiry['event_type'] . ' enquiry. The dates are free again.', (int)$enquiry['court_id'], ['enquiry_id' => $id]);
        }
        return self::find($db, $id);
    }

    /** Checkout with a quote: the player's own open, unexpired quote at this place. */
    public static function forPayment(PDO $db, int $id, ?int $userId, int $courtId, string $now): array
    {
        $enquiry = self::find($db, $id);
        if (!$enquiry || $userId === null || (int)$enquiry['user_id'] !== $userId || (int)$enquiry['court_id'] !== $courtId) throw new InvalidArgumentException('Quote not found');
        if (!self::can($enquiry['status'], 'pay')) throw new InvalidArgumentException($enquiry['status'] === self::BOOKED ? 'This quote is already booked' : 'There is no open quote to pay');
        if ((string)$enquiry['quote_expires_at'] <= $now) throw new InvalidArgumentException('This quote has expired. Ask the place for a new one.');
        return $enquiry;
    }

    /** The order paid: the enquiry is booked and its bookings point back to it. */
    public static function booked(PDO $db, int $id, string $group, array $bookingIds): void
    {
        $db->prepare('UPDATE hall_enquiries SET status = ?, booking_group = ? WHERE id = ?')->execute([self::BOOKED, $group, $id]);
        if ($bookingIds) {
            $in = implode(',', array_fill(0, count($bookingIds), '?'));
            $db->prepare("UPDATE bookings SET enquiry_id = ? WHERE id IN ($in)")->execute(array_merge([$id], $bookingIds));
        }
        self::closeOthers($db, $id);
    }

    /**
     * One of several enquiries was booked: the family's others in the same request are withdrawn,
     * their held dates freed, and each business told. Returns how many were closed.
     */
    public static function closeOthers(PDO $db, int $bookedId): int
    {
        $stmt = $db->prepare("SELECT o.id, o.hold_key, o.court_id, o.event_type, c.owner_id FROM hall_enquiries e
            JOIN hall_enquiries o ON o.request_key = e.request_key AND o.id <> e.id AND o.user_id = e.user_id AND o.status IN ('new', 'quoted')
            JOIN courts c ON c.id = o.court_id
            WHERE e.id = ? AND e.request_key IS NOT NULL");
        $stmt->execute([$bookedId]);
        $now = DayBooking::now();
        $n = 0;
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $o) {
            $upd = $db->prepare("UPDATE hall_enquiries SET status = ? WHERE id = ? AND status IN ('new', 'quoted')");
            $upd->execute([self::WITHDRAWN, (int)$o['id']]);
            if ($upd->rowCount() !== 1) continue;
            self::release($db, $o['hold_key'], $now);
            self::tell($db, (int)$o['owner_id'], 'enquiry', 'The customer chose another business',
                'They booked someone else for their ' . $o['event_type'] . '. The dates are free again.', (int)$o['court_id'], ['enquiry_id' => (int)$o['id']]);
            $n++;
        }
        return $n;
    }

    public static function release(PDO $db, ?string $holdKey, string $now): void
    {
        if ($holdKey === null || $holdKey === '') return;
        $db->prepare('UPDATE booking_holds SET released_at = ? WHERE hold_key = ? AND released_at IS NULL')->execute([$now, $holdKey]);
    }

    /** What the apps show for one enquiry. The venue also sees who asked. */
    public static function view(PDO $db, array $e, string $role): array
    {
        $ranges = json_decode((string)$e['ranges'], true) ?: [];
        $names = [];
        if ($ranges) {
            $stmt = $db->prepare('SELECT id, name, start_time, end_time, ends_next_day, starts_day_before FROM hall_sessions WHERE court_id = ?');
            $stmt->execute([(int)$e['court_id']]);
            foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $s) $names[(int)$s['id']] = $s;
        }
        $out = [
            'id' => (int)$e['id'], 'place_id' => (int)$e['court_id'], 'place' => $e['place'], 'sub_court_id' => $e['sub_court_id'] !== null ? (int)$e['sub_court_id'] : null,
            'status' => $e['status'], 'event_type' => $e['event_type'], 'guests' => $e['guests'] !== null ? (int)$e['guests'] : null, 'message' => $e['message'],
            'sessions' => array_map(function ($r) use ($names) {
                if (array_key_exists('from', $r)) {
                    // A service: the date's own times.
                    [$a, $b] = ServiceBooking::window($r['date'], $r['from'], $r['to']);
                    return ['date' => $r['date'], 'session_id' => null, 'name' => date('g:i A', strtotime($a)) . ' – ' . date('g:i A', strtotime($b)), 'start' => $a, 'end' => $b];
                }
                $s = $names[(int)$r['session_id']] ?? null;
                $w = $s ? DayBooking::window($s, $r['date']) : [null, null];
                return ['date' => $r['date'], 'session_id' => (int)$r['session_id'], 'name' => $s['name'] ?? null, 'start' => $w[0], 'end' => $w[1]];
            }, $ranges),
            'quote' => $e['quote_paise'] !== null ? ['price' => (int)$e['quote_paise'] / 100, 'note' => $e['quote_note'], 'expires_at' => $e['quote_expires_at'],
                'token' => isset($e['token_paise']) && $e['token_paise'] !== null ? (int)$e['token_paise'] / 100 : null] : null,
            'payment_id' => ($e['booking_group'] ?? null) ? (int)substr((string)$e['booking_group'], 1) : null,
            'model' => BusinessCategory::model($e['category'] ?? null),
            'venue' => ServiceBooking::venueLine($db, $e),
            'venue_court_id' => isset($e['venue_court_id']) && $e['venue_court_id'] !== null ? (int)$e['venue_court_id'] : null,
            'category' => $e['category'] ?? null,
            // Home work: the visit the customer asked for, and the time the business set.
            'site_visit' => !empty($e['visit_on']) || !empty($e['visit_at']) ? [
                'wanted_on' => $e['visit_on'] ?? null, 'window' => $e['visit_window'] ?? null, 'window_label' => ServiceBooking::windowLabel($e['visit_window'] ?? null),
                'at' => $e['visit_at'] ?? null,
            ] : null,
            'can_set_visit' => ServiceBooking::asksSiteVisit($e['category'] ?? null),
            'created_at' => $e['created_at'], 'updated_at' => $e['updated_at'],
        ];
        // Only the family sees which other businesses got the same enquiry.
        if ($role === 'player') $out['request_key'] = $e['request_key'] ?? null;
        if ($role === 'venue') {
            $stmt = $db->prepare('SELECT name, phone FROM users WHERE id = ?');
            $stmt->execute([(int)$e['user_id']]);
            $out['customer'] = $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
        }
        return $out;
    }

    /** In-app notification and push; a failed push never undoes the change. */
    public static function tell(PDO $db, int $userId, string $type, string $title, string $body, int $courtId, array $data): void
    {
        try {
            Notify::row($db, $userId, $type, $title, $body, $courtId, $data);
            Push::sendToUser($userId, $title, $body, ['type' => $type, 'court_id' => (string)$courtId] + array_map('strval', $data));
        } catch (Throwable $e) {
            error_log('enquiry notification failed: ' . $e->getMessage());
        }
    }
}
