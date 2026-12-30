<?php

require_once __DIR__ . '/ScheduleRules.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';
require_once __DIR__ . '/BusinessCategory.php';

/**
 * Halls booked by the session (docs/day-booking/DESIGN.md, PR 2): which sessions
 * are free on which dates, and what each costs on that date.
 *
 * A session on a date is a time window. It is taken by the same things that take a
 * court slot (Booking::isSlotAvailable): a confirmed booking or an open hold on this
 * space or on the whole venue, or a one-off or yearly block. Sessions may overlap,
 * so a booked Morning also takes Full day.
 */
final class DayBooking
{
    public const FREE = 'free';
    public const BOOKED = 'booked';
    public const HELD = 'held';
    public const BLOCKED = 'blocked';
    public const PAST = 'past';

    /**
     * The session's window on a date: [start, end] as 'Y-m-d H:i:s'. A session that starts the
     * day before (a wedding package) begins on the eve of its date; an overnight one ends the next day.
     */
    public static function window(array $session, string $date): array
    {
        $startDate = !empty($session['starts_day_before']) ? date('Y-m-d', strtotime($date . ' -1 day')) : $date;
        $start = $startDate . ' ' . self::time((string)$session['start_time']);
        $endDate = !empty($session['ends_next_day']) ? date('Y-m-d', strtotime($date . ' +1 day')) : $date;
        return [$start, $endDate . ' ' . self::time((string)$session['end_time'])];
    }

    /**
     * Price of a session on a date, in paise, with the rate's label ("Muhurtham").
     * A rate for this session beats a rate for every session; a fixed price beats a
     * percentage; a newer rate beats an older one.
     */
    public static function price(array $session, string $date, array $rates): array
    {
        $base = (int)round((float)$session['price'] * 100);
        $best = null;
        $rank = null;
        foreach ($rates as $r) {
            if ($date < (string)$r['date_from'] || $date > (string)$r['date_to']) continue;
            $sid = $r['session_id'] ?? null;
            if ($sid !== null && $sid !== '' && (int)$sid !== (int)$session['id']) continue;
            $fixed = isset($r['price']) && $r['price'] !== null && $r['price'] !== '';
            $pct = isset($r['percent']) && $r['percent'] !== null && $r['percent'] !== '';
            if (!$fixed && !$pct) continue;
            $key = [($sid !== null && $sid !== '') ? 1 : 0, $fixed ? 1 : 0, (int)$r['id']];
            if ($rank === null || $key > $rank) { $rank = $key; $best = $r; }
        }
        if ($best === null) return ['paise' => $base, 'label' => null];
        $paise = ($best['price'] ?? null) !== null && $best['price'] !== ''
            ? (int)round((float)$best['price'] * 100)
            : (int)round($base * (1 + (float)$best['percent'] / 100) / 100) * 100; // whole rupees
        return ['paise' => max(0, $paise), 'label' => ($best['label'] ?? '') !== '' ? (string)$best['label'] : null];
    }

    /**
     * What a window is, given everything that takes time on this space.
     * $busy: list of ['start', 'end', 'kind' => booked|held|blocked]; $annual: yearly
     * block templates ['start_time', 'end_time']. Booked wins over blocked over held.
     */
    public static function status(string $start, string $end, array $busy, array $annual, string $now): string
    {
        if ($start <= $now) return self::PAST;
        $found = [];
        foreach ($busy as $b) {
            if ($b['start'] < $end && $b['end'] > $start) $found[$b['kind']] = true;
        }
        foreach ($annual as $t) {
            if (ScheduleRules::annualTemplateHits($start, $end, (string)$t['start_time'], (string)$t['end_time'])) $found[self::BLOCKED] = true;
        }
        foreach ([self::BOOKED, self::BLOCKED, self::HELD] as $kind) {
            if (isset($found[$kind])) return $kind;
        }
        return self::FREE;
    }

    /** First and last date of a 'YYYY-MM' month, or null when it is not one. */
    public static function monthRange(string $month): ?array
    {
        if (!preg_match('/^(\d{4})-(0[1-9]|1[0-2])$/', $month, $m)) return null;
        $first = "$month-01";
        return [$first, date('Y-m-t', strtotime($first))];
    }

    /**
     * Every date from $from to $to with each session's status and price.
     * $data: ['sessions', 'rates', 'busy', 'annual'] as loaded by load().
     */
    public static function days(string $from, string $to, array $data, string $now): array
    {
        $out = [];
        for ($d = $from; $d <= $to; $d = date('Y-m-d', strtotime($d . ' +1 day'))) {
            $sessions = [];
            foreach ($data['sessions'] as $s) {
                [$start, $end] = self::window($s, $d);
                $price = self::price($s, $d, $data['rates']);
                $sessions[] = [
                    'date' => $d, // the date it is booked and priced on; a wedding package starts the day before
                    'session_id' => (int)$s['id'],
                    'name' => (string)$s['name'],
                    'start' => $start,
                    'end' => $end,
                    'status' => self::status($start, $end, $data['busy'], $data['annual'], $now),
                    'price' => (float)($price['paise'] / 100),
                    'label' => $price['label'],
                ];
            }
            $out[] = [
                'date' => $d,
                'free' => count(array_filter($sessions, fn($s) => $s['status'] === self::FREE)),
                'sessions' => $sessions,
            ];
        }
        return $out;
    }

    /**
     * Sessions, rates and everything taking time on a space between two dates.
     * $subCourtId null means the whole venue (a venue with no separate halls).
     */
    public static function load(PDO $db, int $courtId, ?int $subCourtId, string $from, string $to, string $now): array
    {
        $space = $subCourtId === null ? '' : ' AND (sub_court_id IS NULL OR sub_court_id = ' . (int)$subCourtId . ')';
        $rangeStart = date('Y-m-d', strtotime($from . ' -1 day')) . ' 00:00:00'; // sessions can start the day before
        $rangeEnd = date('Y-m-d', strtotime($to . ' +2 day')) . ' 00:00:00'; // sessions can end the next day

        $stmt = $db->prepare("SELECT * FROM hall_sessions WHERE court_id = ? AND active = 1$space ORDER BY sort_order, start_time, id");
        $stmt->execute([$courtId]);
        $sessions = $stmt->fetchAll(PDO::FETCH_ASSOC);

        $stmt = $db->prepare('SELECT * FROM hall_date_rates WHERE court_id = ? AND date_to >= ? AND date_from <= ?');
        $stmt->execute([$courtId, $from, $to]);
        $rates = $stmt->fetchAll(PDO::FETCH_ASSOC);

        $busy = [];
        $bookingSpace = $subCourtId === null ? '' : $space;
        $stmt = $db->prepare("SELECT start_time, end_time FROM bookings WHERE court_id = ? AND status = 'confirmed' AND start_time < ? AND end_time > ?$bookingSpace");
        $stmt->execute([$courtId, $rangeEnd, $rangeStart]);
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) $busy[] = ['start' => $r['start_time'], 'end' => $r['end_time'], 'kind' => self::BOOKED];

        $stmt = $db->prepare("SELECT start_time, end_time FROM booking_holds WHERE court_id = ? AND released_at IS NULL AND expires_at > ? AND start_time < ? AND end_time > ?$bookingSpace");
        $stmt->execute([$courtId, $now, $rangeEnd, $rangeStart]);
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) $busy[] = ['start' => $r['start_time'], 'end' => $r['end_time'], 'kind' => self::HELD];

        // Blocks: a venue-wide block covers every hall; a hall's block covers only that hall.
        $blockSpace = $subCourtId === null ? ' AND sub_court_id IS NULL' : $space;
        $stmt = $db->prepare("SELECT start_time, end_time FROM blocked_slots WHERE court_id = ? AND COALESCE(repeat_annually, 0) = 0 AND start_time < ? AND end_time > ?$blockSpace");
        $stmt->execute([$courtId, $rangeEnd, $rangeStart]);
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) $busy[] = ['start' => $r['start_time'], 'end' => $r['end_time'], 'kind' => self::BLOCKED];

        $stmt = $db->prepare("SELECT start_time, end_time FROM blocked_slots WHERE court_id = ? AND COALESCE(repeat_annually, 0) = 1$blockSpace");
        $stmt->execute([$courtId]);
        $annual = $stmt->fetchAll(PDO::FETCH_ASSOC);

        return ['sessions' => $sessions, 'rates' => $rates, 'busy' => $busy, 'annual' => $annual];
    }

    /**
     * The space a calendar is for. A venue with one hall uses it; a venue with several
     * needs one chosen; a venue with none is booked as a whole (null).
     * Returns [subCourtId|null, error|null].
     */
    public static function space(PDO $db, int $courtId, ?int $requested): array
    {
        $stmt = $db->prepare('SELECT id FROM sub_courts WHERE court_id = ? ORDER BY sort_order, id');
        $stmt->execute([$courtId]);
        $ids = array_map('intval', $stmt->fetchAll(PDO::FETCH_COLUMN));
        if ($requested !== null) return in_array($requested, $ids, true) ? [$requested, null] : [null, 'That space is not part of this place'];
        if (count($ids) > 1) return [null, 'Choose which space to book'];
        return [$ids[0] ?? null, null];
    }

    /**
     * Check what a player chose at a place booked by the session: its kind, its booking profile,
     * the space, the sessions (in time order, with today's price) and the event.
     * Payload: sub_court_id, sessions [{date, session_id}], event_type, guests.
     * @throws InvalidArgumentException with a message for the player
     */
    public static function pick(PDO $db, array $court, array $policy, array $payload, string $now): array
    {
        $courtId = (int)$court['id'];
        if (BusinessCategory::model($court['category'] ?? null) !== BusinessCategory::SESSION) throw new InvalidArgumentException('This venue is not booked by the session');
        $stmt = $db->prepare('SELECT * FROM booking_profiles WHERE court_id = ?');
        $stmt->execute([$courtId]);
        $profile = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$profile) throw new InvalidArgumentException('This place is not ready for booking yet');
        $requested = isset($payload['sub_court_id']) && $payload['sub_court_id'] !== null && $payload['sub_court_id'] !== '' ? (int)$payload['sub_court_id'] : null;
        [$space, $error] = self::space($db, $courtId, $requested);
        if ($error !== null) throw new InvalidArgumentException($error);

        $picks = $payload['sessions'] ?? null;
        if (!is_array($picks) || !array_is_list($picks) || !$picks || count($picks) > 30) throw new InvalidArgumentException('Choose between 1 and 30 sessions');
        $stmt = $db->prepare('SELECT * FROM hall_sessions WHERE court_id = ? AND active = 1');
        $stmt->execute([$courtId]);
        $sessions = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $s) $sessions[(int)$s['id']] = $s;

        $dates = [];
        foreach ($picks as $pick) {
            $date = is_array($pick) ? (string)($pick['date'] ?? '') : '';
            if (!preg_match('/^(\d{4})-(\d{2})-(\d{2})$/', $date, $m) || !checkdate((int)$m[2], (int)$m[3], (int)$m[1])) throw new InvalidArgumentException('Each session needs a date as YYYY-MM-DD');
            $dates[] = $date;
        }
        $stmt = $db->prepare('SELECT * FROM hall_date_rates WHERE court_id = ? AND date_to >= ? AND date_from <= ?');
        $stmt->execute([$courtId, min($dates), max($dates)]);
        $rates = $stmt->fetchAll(PDO::FETCH_ASSOC);

        $slots = [];
        foreach ($picks as $i => $pick) {
            $session = $sessions[(int)($pick['session_id'] ?? 0)] ?? null;
            if (!$session) throw new InvalidArgumentException('That session is not offered here');
            if ($session['sub_court_id'] !== null && (int)$session['sub_court_id'] !== (int)$space) throw new InvalidArgumentException('That session is for another space');
            [$start, $end] = self::window($session, $dates[$i]);
            if ($start <= $now) throw new InvalidArgumentException('This date has already passed');
            $notice = (strtotime($start) - strtotime($now)) / 60;
            if ($notice < $policy['booking.minimum_notice_minutes']) throw new InvalidArgumentException('This session is too soon to book online');
            if ($policy['booking.advance_hours'] > 0 && $notice > $policy['booking.advance_hours'] * 60) throw new InvalidArgumentException('This date is too far ahead to book');
            foreach ($slots as $other) {
                if ($start < $other['end_time'] && $end > $other['start_time']) throw new InvalidArgumentException('Selected sessions overlap');
            }
            $price = self::price($session, $dates[$i], $rates);
            $slots[] = ['date' => $dates[$i], 'session_id' => (int)$session['id'], 'name' => (string)$session['name'], 'start_time' => $start, 'end_time' => $end, 'paise' => $price['paise'], 'label' => $price['label']];
        }
        usort($slots, fn($a, $b) => strcmp($a['start_time'], $b['start_time']));

        $eventType = trim((string)($payload['event_type'] ?? ''));
        if (mb_strlen($eventType) < 2 || mb_strlen($eventType) > 30) throw new InvalidArgumentException('Say what the event is (for example, Wedding)');
        $guests = $payload['guests'] ?? null;
        if ($guests !== null && $guests !== '' && (!is_numeric($guests) || (int)$guests < 1 || (int)$guests > 100000)) throw new InvalidArgumentException('Guests must be a number');
        $guests = $guests === null || $guests === '' ? null : (int)$guests;

        return ['profile' => $profile, 'space' => $space, 'slots' => $slots, 'event_type' => $eventType, 'guests' => $guests];
    }

    public static function now(): string
    {
        return (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
    }

    private static function time(string $t): string
    {
        return strlen($t) === 5 ? "$t:00" : $t;
    }
}
