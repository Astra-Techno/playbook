<?php

require_once __DIR__ . '/BusinessCategory.php';
require_once __DIR__ . '/DayBooking.php';
require_once __DIR__ . '/ScheduleRules.php';

/**
 * Businesses priced per job (BusinessCategory model 'quote'): caterers, decorators,
 * photographers, nadaswaram… (docs/services/WEDDING_SERVICES.md).
 *
 * They ride the hall booking path: an enquiry for dates, a quote, an advance, a balance,
 * one cancellation for the whole order. What differs:
 * - no sessions: the family gives each date's start and end times
 * - the business works at the family's venue (a hall booked in the app, or an address)
 * - it can cover a number of events at the same time: its one space ("team") is shared,
 *   with that number as its capacity, so the payment checks count bookings against it
 */
final class ServiceBooking
{
    public const MAX_DATES = 7;
    public const MAX_AT_ONCE = 20;
    public const FROM = '06:00';
    public const TO = '22:00';
    public const TEAM = 'Bookings';

    public static function isService(?string $category): bool
    {
        return BusinessCategory::model($category) === BusinessCategory::QUOTE;
    }

    // ── Rules (no database) ────────────────────────────────────────────────

    /** One date's window: [start, end] as 'Y-m-d H:i:s'; an end at or before the start is the next day. */
    public static function window(string $date, ?string $from, ?string $to): array
    {
        $from = $from === null || $from === '' ? self::FROM : $from;
        $to = $to === null || $to === '' ? self::TO : $to;
        foreach ([$from, $to] as $t) {
            if (!preg_match('/^([01]\d|2[0-3]):[0-5]\d$/', $t)) throw new InvalidArgumentException('Times are HH:MM, like 06:30');
        }
        $start = "$date $from:00";
        $end = ($to <= $from ? date('Y-m-d', strtotime("$date +1 day")) : $date) . " $to:00";
        return [$start, $end];
    }

    /** A date's status, from what is booked and held against how many events the business covers at once. */
    public static function status(int $confirmed, int $held, int $atOnce, bool $blocked, bool $past): string
    {
        if ($past) return DayBooking::PAST;
        if ($blocked) return DayBooking::BLOCKED;
        if ($confirmed >= max(1, $atOnce)) return DayBooking::BOOKED;
        if ($confirmed + $held >= max(1, $atOnce)) return DayBooking::HELD;
        return DayBooking::FREE;
    }

    /**
     * The most of $intervals ([start, end] pairs) going on at any moment inside [from, to):
     * how many events the business is already covering at its busiest.
     */
    public static function peak(array $intervals, string $from, string $to): int
    {
        $points = [];
        foreach ($intervals as [$a, $b]) {
            $a = max($a, $from);
            $b = min($b, $to);
            if ($a >= $b) continue;
            $points[] = [$a, 1];
            $points[] = [$b, -1];
        }
        // Ends before starts at the same moment: back-to-back events do not overlap.
        usort($points, fn($x, $y) => strcmp($x[0], $y[0]) ?: $x[1] <=> $y[1]);
        $now = $max = 0;
        foreach ($points as [, $step]) $max = max($max, $now += $step);
        return $max;
    }

    /** The service part of the setup: events at once, a starting price, how far it travels. */
    public static function cleanSetup(array $b, array $current): array
    {
        $out = [];
        if (array_key_exists('events_at_once', $b)) {
            $n = $b['events_at_once'];
            if (!is_numeric($n) || floor((float)$n) != (float)$n || (int)$n < 1 || (int)$n > self::MAX_AT_ONCE) throw new InvalidArgumentException('Events at the same time: 1 to ' . self::MAX_AT_ONCE);
            $out['events_at_once'] = (int)$n;
        }
        if (array_key_exists('price_from', $b)) {
            $p = $b['price_from'];
            if ($p !== null && $p !== '' && (!is_numeric($p) || (float)$p < 1 || (float)$p > 10000000)) throw new InvalidArgumentException('Starting price: a number of rupees');
            $out['price_from_paise'] = $p === null || $p === '' ? null : (int)round((float)$p * 100);
        }
        if (array_key_exists('area_km', $b)) {
            $k = $b['area_km'];
            if ($k !== null && $k !== '' && (!is_numeric($k) || floor((float)$k) != (float)$k || (int)$k < 1 || (int)$k > 500)) throw new InvalidArgumentException('Travels up to: 1 to 500 km');
            $out['service_area_km'] = $k === null || $k === '' ? null : (int)$k;
        }
        return $out + $current;
    }

    /** Home and building work: the business usually sees the site before it prices the job. */
    public const SITE_VISIT_KINDS = ['painter', 'mason', 'waterproofing', 'welding', 'cctv', 'solar', 'borewell_drilling', 'packers_movers', 'interior_designer'];
    /** The part of the day a customer can ask for: [from, to]. */
    public const VISIT_WINDOWS = ['morning' => ['09:00', '12:00'], 'afternoon' => ['12:00', '16:00'], 'evening' => ['16:00', '19:00']];
    public const VISIT_DAYS = 14;

    public static function asksSiteVisit(?string $category): bool
    {
        return in_array((string)$category, self::SITE_VISIT_KINDS, true);
    }

    /** "9 AM – 12 PM" for a window name. */
    public static function windowLabel(?string $window): ?string
    {
        $w = self::VISIT_WINDOWS[(string)$window] ?? null;
        return $w ? date('g A', strtotime("2000-01-01 {$w[0]}")) . ' – ' . date('g A', strtotime("2000-01-01 {$w[1]}")) : null;
    }

    /**
     * The visit a customer asks for with the enquiry: {site_visit: {date, window}}, or none.
     * Only kinds that visit the site; today to VISIT_DAYS ahead, and on or before the first job date.
     */
    public static function cleanVisitWish(array $b, ?string $category, string $today, string $firstJob): ?array
    {
        $v = $b['site_visit'] ?? null;
        if ($v === null || $v === false || $v === []) return null;
        if (!self::asksSiteVisit($category)) throw new InvalidArgumentException('This business does not do site visits');
        if (!is_array($v)) throw new InvalidArgumentException('Choose a day and a time for the site visit');
        $date = (string)($v['date'] ?? '');
        $window = (string)($v['window'] ?? '');
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date) || !strtotime($date)) throw new InvalidArgumentException('Choose a day for the site visit');
        if (!isset(self::VISIT_WINDOWS[$window])) throw new InvalidArgumentException('Choose morning, afternoon or evening for the site visit');
        if ($date < $today || $date > date('Y-m-d', strtotime($today . ' +' . self::VISIT_DAYS . ' days'))) {
            throw new InvalidArgumentException('A site visit can be from today to ' . self::VISIT_DAYS . ' days ahead');
        }
        if ($date > $firstJob) throw new InvalidArgumentException('The site visit must be before the work starts');
        return ['visit_on' => $date, 'visit_window' => $window];
    }

    /** The time the business sets for the visit: 'Y-m-d H:i', from now to 30 days, between 7 AM and 9 PM, before the work. */
    public static function cleanVisitAt($at, string $now, string $firstJobStart): string
    {
        $at = trim((string)$at);
        if (!preg_match('/^\d{4}-\d{2}-\d{2}[ T]([01]\d|2[0-3]):[0-5]\d$/', $at) || ($t = strtotime($at)) === false) throw new InvalidArgumentException('Choose a day and time for the visit');
        $at = date('Y-m-d H:i:s', $t);
        if ($at <= $now) throw new InvalidArgumentException('Choose a visit time in the future');
        if ($t > strtotime($now . ' +30 days')) throw new InvalidArgumentException('A visit can be up to 30 days ahead');
        $hm = date('H:i', $t);
        if ($hm < '07:00' || $hm > '21:00') throw new InvalidArgumentException('Choose a visit time between 7 AM and 9 PM');
        if ($at >= $firstJobStart) throw new InvalidArgumentException('The visit must be before the work starts');
        return $at;
    }

    /** Where the event is: a place in the app, or an address. Exactly one is needed. */
    public static function cleanVenue(array $b): array
    {
        $courtId = isset($b['venue_court_id']) && $b['venue_court_id'] !== null && $b['venue_court_id'] !== '' ? $b['venue_court_id'] : null;
        $text = trim((string)($b['venue_text'] ?? ''));
        if ($courtId !== null && (!is_numeric($courtId) || (int)$courtId < 1)) throw new InvalidArgumentException('That venue is not known');
        if ($courtId === null && (mb_strlen($text) < 3 || mb_strlen($text) > 200)) throw new InvalidArgumentException('Say where the event is: a hall in the app, or its address');
        return ['venue_court_id' => $courtId !== null ? (int)$courtId : null, 'venue_text' => $courtId !== null ? null : $text];
    }

    // ── Database ───────────────────────────────────────────────────────────

    /** The business's one shared space, or null before setup. */
    public static function team(PDO $db, int $courtId): ?array
    {
        $stmt = $db->prepare('SELECT * FROM sub_courts WHERE court_id = ? ORDER BY sort_order, id LIMIT 1');
        $stmt->execute([$courtId]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    /** Create or resize the team space. */
    public static function saveTeam(PDO $db, int $courtId, int $atOnce): int
    {
        $team = self::team($db, $courtId);
        if ($team) {
            $db->prepare("UPDATE sub_courts SET capacity = ?, booking_mode = 'shared' WHERE id = ?")->execute([$atOnce, (int)$team['id']]);
            return (int)$team['id'];
        }
        $db->prepare("INSERT INTO sub_courts (court_id, name, capacity, booking_mode, sort_order) VALUES (?, ?, ?, 'shared', 0)")->execute([$courtId, self::TEAM, $atOnce]);
        return (int)$db->lastInsertId();
    }

    /**
     * Check what a family asked a service business for: its profile, its team, the dates with
     * their times (in time order), the event. Payload: dates [{date, from, to}] (or sessions,
     * as an enquiry stores them), event_type, guests.
     * Returns the same shape as DayBooking::pick, so checkout and enquiries take either.
     */
    public static function pick(PDO $db, array $court, array $policy, array $payload, string $now): array
    {
        $courtId = (int)$court['id'];
        if (!self::isService($court['category'] ?? null)) throw new InvalidArgumentException('This business is not booked by quote');
        $stmt = $db->prepare('SELECT * FROM booking_profiles WHERE court_id = ?');
        $stmt->execute([$courtId]);
        $profile = $stmt->fetch(PDO::FETCH_ASSOC);
        $team = self::team($db, $courtId);
        if (!$profile || !$team) throw new InvalidArgumentException('This business is not ready for bookings yet');

        $picks = $payload['dates'] ?? $payload['sessions'] ?? null;
        if (!is_array($picks) || !array_is_list($picks) || !$picks || count($picks) > self::MAX_DATES) throw new InvalidArgumentException('Choose between 1 and ' . self::MAX_DATES . ' dates');
        $slots = [];
        foreach ($picks as $pick) {
            $date = is_array($pick) ? (string)($pick['date'] ?? '') : '';
            if (!preg_match('/^(\d{4})-(\d{2})-(\d{2})$/', $date, $m) || !checkdate((int)$m[2], (int)$m[3], (int)$m[1])) throw new InvalidArgumentException('Each date is YYYY-MM-DD');
            $from = isset($pick['from']) ? (string)$pick['from'] : null;
            $to = isset($pick['to']) ? (string)$pick['to'] : null;
            [$start, $end] = self::window($date, $from, $to);
            if ($start <= $now) throw new InvalidArgumentException('This date has already passed');
            $notice = (strtotime($start) - strtotime($now)) / 60;
            if ($notice < $policy['booking.minimum_notice_minutes']) throw new InvalidArgumentException('This date is too soon to book online');
            if ($policy['booking.advance_hours'] > 0 && $notice > $policy['booking.advance_hours'] * 60) throw new InvalidArgumentException('This date is too far ahead to book');
            foreach ($slots as $other) {
                if ($start < $other['end_time'] && $end > $other['start_time']) throw new InvalidArgumentException('Two of the dates overlap');
            }
            $slots[] = ['date' => $date, 'session_id' => null, 'from' => substr($start, 11, 5), 'to' => substr($end, 11, 5),
                'name' => date('g:i A', strtotime($start)) . ' – ' . date('g:i A', strtotime($end)),
                'start_time' => $start, 'end_time' => $end, 'paise' => 0, 'label' => null];
        }
        usort($slots, fn($a, $b) => strcmp($a['start_time'], $b['start_time']));

        $eventType = trim((string)($payload['event_type'] ?? ''));
        if (mb_strlen($eventType) < 2 || mb_strlen($eventType) > 30) throw new InvalidArgumentException('Say what the event is (for example, Wedding)');
        $guests = $payload['guests'] ?? null;
        if ($guests !== null && $guests !== '' && (!is_numeric($guests) || (int)$guests < 1 || (int)$guests > 100000)) throw new InvalidArgumentException('Guests must be a number');
        $guests = $guests === null || $guests === '' ? null : (int)$guests;

        return ['profile' => $profile, 'space' => (int)$team['id'], 'slots' => $slots, 'event_type' => $eventType, 'guests' => $guests];
    }

    /**
     * What is booked, held and blocked over one window: the most events booked at once in it,
     * the most booked or held at once (each net of the other), and whether it is blocked.
     */
    private static function load(PDO $db, int $courtId, string $start, string $end, string $now): array
    {
        $stmt = $db->prepare("SELECT start_time, end_time FROM bookings WHERE court_id = ? AND status = 'confirmed' AND start_time < ? AND end_time > ?");
        $stmt->execute([$courtId, $end, $start]);
        $booked = array_map(fn($r) => [$r['start_time'], $r['end_time']], $stmt->fetchAll(PDO::FETCH_ASSOC));
        $stmt = $db->prepare('SELECT start_time, end_time FROM booking_holds WHERE court_id = ? AND released_at IS NULL AND expires_at > ? AND start_time < ? AND end_time > ?');
        $stmt->execute([$courtId, $now, $end, $start]);
        $holds = array_map(fn($r) => [$r['start_time'], $r['end_time']], $stmt->fetchAll(PDO::FETCH_ASSOC));
        $confirmed = self::peak($booked, $start, $end);
        $held = self::peak(array_merge($booked, $holds), $start, $end) - $confirmed;
        return [$confirmed, $held, self::blocked($db, $courtId, $start, $end)];
    }

    /** Whether the business stopped taking work at any moment of [start, end): a blocked date, or one blocked every year. */
    public static function blocked(PDO $db, int $courtId, string $start, string $end): bool
    {
        $stmt = $db->prepare('SELECT COUNT(*) FROM blocked_slots WHERE court_id = ? AND COALESCE(repeat_annually, 0) = 0 AND start_time < ? AND end_time > ?');
        $stmt->execute([$courtId, $end, $start]);
        if ((int)$stmt->fetchColumn() > 0) return true;
        $stmt = $db->prepare('SELECT start_time, end_time FROM blocked_slots WHERE court_id = ? AND COALESCE(repeat_annually, 0) = 1');
        $stmt->execute([$courtId]);
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $t) {
            if (ScheduleRules::annualTemplateHits($start, $end, (string)$t['start_time'], (string)$t['end_time'])) return true;
        }
        return false;
    }

    /** Statuses of picked windows (DayBooking constants), in order. */
    public static function statuses(PDO $db, int $courtId, array $slots, string $now): array
    {
        $atOnce = (int)(self::team($db, $courtId)['capacity'] ?? 1);
        return array_map(function ($s) use ($db, $courtId, $atOnce, $now) {
            [$confirmed, $held, $blocked] = self::load($db, $courtId, $s['start_time'], $s['end_time'], $now);
            return self::status($confirmed, $held, $atOnce, $blocked, $s['start_time'] <= $now);
        }, $slots);
    }

    /** Each date from $from to $to: its status for the whole day, and how many more events it can take. */
    public static function days(PDO $db, int $courtId, string $from, string $to, string $now): array
    {
        $atOnce = max(1, (int)(self::team($db, $courtId)['capacity'] ?? 1));
        $today = substr($now, 0, 10);
        $out = [];
        for ($d = $from; $d <= $to; $d = date('Y-m-d', strtotime($d . ' +1 day'))) {
            [$confirmed, $held, $blocked] = self::load($db, $courtId, "$d 00:00:00", date('Y-m-d', strtotime("$d +1 day")) . ' 00:00:00', $now);
            $status = self::status($confirmed, $held, $atOnce, $blocked, $d <= $today);
            $out[] = ['date' => $d, 'status' => $status, 'left' => $status === DayBooking::FREE ? max(0, $atOnce - $confirmed - $held) : 0];
        }
        return $out;
    }

    /** The venue an enquiry names, for showing it: a place's name and address, or the address given. */
    public static function venueLine(PDO $db, array $enquiry): ?string
    {
        if (!empty($enquiry['venue_court_id'])) {
            $stmt = $db->prepare('SELECT name, location FROM courts WHERE id = ?');
            $stmt->execute([(int)$enquiry['venue_court_id']]);
            $c = $stmt->fetch(PDO::FETCH_ASSOC);
            if ($c) return trim($c['name'] . ($c['location'] ? ', ' . $c['location'] : ''));
        }
        return $enquiry['venue_text'] ?? null;
    }
}
