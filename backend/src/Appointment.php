<?php

require_once __DIR__ . '/PlaceLook.php';
require_once __DIR__ . '/BusinessCategory.php';
require_once __DIR__ . '/ServiceBooking.php';
require_once __DIR__ . '/DayBooking.php';
require_once __DIR__ . '/SlotLock.php';
require_once __DIR__ . '/AdminAccess.php';
require_once __DIR__ . '/StaffAccess.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';
require_once __DIR__ . '/Notify.php';
require_once __DIR__ . '/AppointmentPeople.php';
require_once __DIR__ . '/ClinicToken.php';

/**
 * Appointments (docs/services/APPOINTMENTS.md): salons, garages and the like sell fixed-price
 * services of a known length. A customer picks services, a day and a start time; it is booked at
 * once and paid at the shop. The business serves a number of customers at once (chairs, bays):
 * its team space's capacity, counted by overlap as services count events.
 *
 * Each appointment is one bookings row of type 'appointment', with the services as sold in items.
 */
final class Appointment
{
    public const TYPE = 'appointment';
    public const STEP_MINUTES = 15;
    public const LEAD_MINUTES = 30;
    public const AHEAD_DAYS = 30;
    public const TEAM_AHEAD_DAYS = 90;
    public const MAX_ITEMS = 5;
    public const MAX_AT_BUSINESS = 2;
    public const MAX_UPCOMING = 6;
    public const MAX_AT_ONCE = 20;
    public const MAX_MENU = 60;
    public const MIN_MINUTES = 5;
    public const MAX_MINUTES = 480;
    public const MAX_PRICE = 100000;
    public const OPEN = '09:00';
    public const CLOSE = '20:00';
    public const MARKS = ['arrived', 'ready', 'done', 'no_show'];
    /** Vehicles left for the day: a drop-off time, a ready-by time, maybe pickup and drop. */
    public const DROPOFF_KINDS = ['bike_service', 'car_service', 'auto_service', 'car_ac'];
    public const DROPOFF_STEP = 30;

    public static function isAppointment(?string $category): bool
    {
        return BusinessCategory::model($category) === BusinessCategory::APPOINTMENT;
    }

    /** Appointment kinds customers can book. A clinic or dentist is also hidden until its registration is checked (LicenceCheck). */
    public static function isDropOff(?string $category): bool
    {
        return in_array((string)$category, self::DROPOFF_KINDS, true);
    }

    /** Whether the business says it offers pickup and drop (a detail in its setup). */
    public static function offersPickup(?string $category, ?string $details): bool
    {
        $d = json_decode((string)$details, true);
        return self::isDropOff($category) && is_array($d) && !empty($d['pickup']);
    }

    /** A pickup address, or null for none; an address under 10 characters is refused. */
    public static function cleanPickup(mixed $p): ?array
    {
        if (!is_array($p) || trim((string)($p['address'] ?? '')) === '') return null;
        $address = trim(preg_replace('/\s+/', ' ', (string)$p['address']));
        if (mb_strlen($address) < 10) throw new InvalidArgumentException('Enter the full pickup address');
        if (mb_strlen($address) > 300) throw new InvalidArgumentException('Keep the address under 300 characters');
        return ['address' => $address, 'drop' => !empty($p['drop'])];
    }

    /**
     * A ready-by time the business sets: "17:30" on the drop-off day, or a date and time up to
     * 7 days later. It must be after the drop-off.
     */
    public static function cleanReadyBy(mixed $v, string $start): string
    {
        $v = trim((string)$v);
        if (preg_match('/^\d{1,2}:\d{2}$/', $v)) $v = substr($start, 0, 10) . ' ' . self::hhmm($v, '');
        if (!preg_match('/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}(:\d{2})?$/', $v) || strtotime($v) === false) throw new InvalidArgumentException('Choose when it will be ready');
        $at = date('Y-m-d H:i:00', strtotime($v));
        if ($at <= $start) throw new InvalidArgumentException('Ready-by must be after the drop-off');
        if (strtotime($at) > strtotime($start) + 7 * 86400) throw new InvalidArgumentException('Ready-by can be up to 7 days after the drop-off');
        return $at;
    }

    public static function bookable(?string $category): bool
    {
        return self::isAppointment($category) && BusinessCategory::bookable((string)$category);
    }

    /** @return list<string> */
    public static function kinds(): array
    {
        return array_values(array_filter(BusinessCategory::withModel(BusinessCategory::APPOINTMENT), [self::class, 'bookable']));
    }

    // ── Rules (no database) ────────────────────────────────────────────────

    /** "09:00:00" or "9:00" as "09:00"; closing at "00:00" means midnight, the end of the day. */
    public static function hhmm(?string $t, string $default): string
    {
        $t = trim((string)$t);
        if ($t === '') return $default;
        if (!preg_match('/^([01]?\d|2[0-3]):([0-5]\d)(:\d\d)?$/', $t, $m)) throw new InvalidArgumentException('Times are HH:MM, like 09:30');
        return sprintf('%02d:%s', (int)$m[1], $m[2]);
    }

    /** Minutes since midnight; a closing time of 00:00 is 24:00. */
    public static function minutesOf(string $hhmm, bool $closing = false): int
    {
        [$h, $m] = array_map('intval', explode(':', $hhmm));
        $n = $h * 60 + $m;
        return $closing && $n === 0 ? 1440 : $n;
    }

    /** "0,2" (Sunday and Tuesday) from a list of weekday numbers, 0 = Sunday. */
    public static function cleanClosedDays(mixed $days): string
    {
        if ($days === null || $days === '') return '';
        if (is_string($days)) $days = explode(',', $days);
        if (!is_array($days)) throw new InvalidArgumentException('Closed days are weekday numbers, 0 for Sunday to 6 for Saturday');
        $out = [];
        foreach ($days as $d) {
            if (!is_numeric($d) || (int)$d < 0 || (int)$d > 6) throw new InvalidArgumentException('Closed days are weekday numbers, 0 for Sunday to 6 for Saturday');
            $out[(int)$d] = (int)$d;
        }
        if (count($out) === 7) throw new InvalidArgumentException('Keep at least one day open');
        ksort($out);
        return implode(',', $out);
    }

    /** @return list<int> */
    public static function closedList(?string $stored): array
    {
        return $stored === null || $stored === '' ? [] : array_map('intval', explode(',', $stored));
    }

    /** The appointment part of the setup: customers at once, opening hours, closed weekdays. */
    public static function cleanSetup(array $b, array $current): array
    {
        $atOnce = $b['at_once'] ?? $current['at_once'] ?? null;
        if (!is_numeric($atOnce) || (int)$atOnce < 1 || (int)$atOnce > self::MAX_AT_ONCE) {
            throw new InvalidArgumentException('Say how many customers you serve at once (1 to ' . self::MAX_AT_ONCE . ')');
        }
        $open = self::hhmm($b['open_time'] ?? $current['open_time'] ?? null, self::OPEN);
        $close = self::hhmm($b['close_time'] ?? $current['close_time'] ?? null, self::CLOSE);
        if (self::minutesOf($close, true) - self::minutesOf($open) < 60) throw new InvalidArgumentException('Close at least an hour after you open');
        $closed = array_key_exists('closed_days', $b) ? self::cleanClosedDays($b['closed_days']) : (string)($current['closed_days'] ?? '');
        // Clinics can give tokens by session instead of exact times (ClinicToken).
        $out = ['at_once' => (int)$atOnce, 'open_time' => $open, 'close_time' => $close, 'closed_days' => $closed];
        if (array_key_exists('tokens', $b)) $out['tokens'] = ClinicToken::cleanSetup($b['tokens']);
        elseif (array_key_exists('token_setup', $current)) $out['tokens'] = json_decode((string)$current['token_setup'], true) ?: null;
        // Salons and the like: the people who take bookings, and minutes kept free after each customer.
        if (array_key_exists('people', $b)) $out['people'] = AppointmentPeople::cleanPeople($b['people']) ?? [];
        if (array_key_exists('gap_minutes', $b)) $out['gap_minutes'] = AppointmentPeople::cleanGap($b['gap_minutes']);
        return $out;
    }

    /** One service on the menu: name, minutes and price (rupees), shown or hidden. */
    public static function cleanMenuItem(array $b): array
    {
        $name = trim(preg_replace('/\s+/', ' ', (string)($b['name'] ?? '')));
        if (mb_strlen($name) < 2 || mb_strlen($name) > 60) throw new InvalidArgumentException('Name the service (2 to 60 letters)');
        $minutes = $b['minutes'] ?? null;
        if (!is_numeric($minutes) || (int)$minutes != $minutes || (int)$minutes < self::MIN_MINUTES || (int)$minutes > self::MAX_MINUTES || (int)$minutes % 5 !== 0) {
            throw new InvalidArgumentException('Say how long it takes: 5 minutes to 8 hours, in steps of 5');
        }
        $price = $b['price'] ?? null;
        if (!is_numeric($price) || (float)$price < 0 || (float)$price > self::MAX_PRICE) throw new InvalidArgumentException('Enter the price in rupees (0 for free)');
        if (array_key_exists('active', $b) && !is_bool($b['active'])) throw new InvalidArgumentException('Shown: yes or no');
        $out = ['name' => $name, 'minutes' => (int)$minutes, 'price_paise' => (int)round((float)$price * 100), 'active' => array_key_exists('active', $b) ? $b['active'] : true];
        // How to get ready ("12 hours fasting, water is fine"), and the latest start (a fasting test by 10:30).
        if (array_key_exists('prep', $b)) {
            $prep = trim(preg_replace('/\s+/u', ' ', (string)($b['prep'] ?? '')));
            if (mb_strlen($prep) > 200) throw new InvalidArgumentException('Keep the preparation note under 200 letters');
            $out['prep'] = $prep !== '' ? $prep : null;
        }
        if (array_key_exists('latest_start', $b)) {
            $out['latest_start'] = ($b['latest_start'] ?? '') === '' || $b['latest_start'] === null ? null : self::hhmm((string)$b['latest_start'], '');
        }
        return $out;
    }

    /**
     * The services a customer picked, from the business's shown menu, in the order picked:
     * their rows, the total minutes and the total price in paise.
     */
    public static function pickItems(array $menu, mixed $ids): array
    {
        if (!is_array($ids) || !$ids) throw new InvalidArgumentException('Choose a service');
        if (count($ids) > self::MAX_ITEMS) throw new InvalidArgumentException('Up to ' . self::MAX_ITEMS . ' services in one visit');
        $byId = [];
        foreach ($menu as $m) if (!empty($m['active'])) $byId[(int)$m['id']] = $m;
        $items = [];
        $seen = [];
        foreach ($ids as $id) {
            if (!is_numeric($id) || !isset($byId[(int)$id])) throw new InvalidArgumentException('That service is not on the menu now');
            if (isset($seen[(int)$id])) throw new InvalidArgumentException('Each service once');
            $seen[(int)$id] = true;
            $m = $byId[(int)$id];
            $items[] = ['id' => (int)$m['id'], 'name' => $m['name'], 'minutes' => (int)$m['minutes'], 'price' => (int)$m['price_paise'] / 100]
                + (($m['prep'] ?? null) !== null ? ['prep' => $m['prep']] : []);
        }
        // The visit starts by the earliest "book before" time of the services picked.
        $latest = array_filter(array_map(fn($m) => $byId[$m['id']]['latest_start'] ?? null, $items));
        return ['items' => $items, 'minutes' => array_sum(array_column($items, 'minutes')), 'paise' => (int)round(array_sum(array_column($items, 'price')) * 100),
            'latest_start' => $latest ? min($latest) : null];
    }

    /**
     * Start times on $date for a visit of $minutes: every STEP_MINUTES from opening while the visit
     * ends by closing, from LEAD_MINUTES after $now. Each is free while fewer than $atOnce
     * appointments ($intervals) go on at every moment of it. None on a closed weekday.
     * @return list<array{time:string, free:bool}>
     */
    public static function startTimes(string $date, string $open, string $close, int $minutes, array $closedDays, array $intervals, int $atOnce, string $now, int $lead = self::LEAD_MINUTES): array
    {
        return array_map(fn($t) => ['time' => $t['time'], 'free' => $t['free']], self::startTimesBy($date, $open, $close, $minutes, $closedDays,
            fn($start, $end) => ServiceBooking::peak($intervals, $start, $end) < max(1, $atOnce) ? true : null, $now, $lead));
    }

    /**
     * As startTimes, with $free($start, $end) deciding each time: null when taken, else what to
     * book (true, or a person's id). Each time also says who is free: 'person'.
     * @return list<array{time:string, free:bool, person:int|null}>
     */
    public static function startTimesBy(string $date, string $open, string $close, int $minutes, array $closedDays, callable $free, string $now, int $lead = self::LEAD_MINUTES): array
    {
        if (in_array((int)date('w', strtotime($date)), $closedDays, true)) return [];
        $from = self::minutesOf($open);
        $to = self::minutesOf($close, true);
        $earliest = date('Y-m-d H:i:s', strtotime($now) + $lead * 60);
        $out = [];
        for ($t = $from; $t + $minutes <= $to; $t += self::STEP_MINUTES) {
            [$start, $end] = self::window($date, $t, $minutes);
            if ($start < $earliest) continue;
            $who = $free($start, $end);
            $out[] = ['time' => substr($start, 11, 5), 'free' => $who !== null, 'person' => is_int($who) ? $who : null];
        }
        return $out;
    }

    /** [start, end] of a visit starting $startMinutes after midnight on $date. */
    public static function window(string $date, int $startMinutes, int $minutes): array
    {
        $base = strtotime("$date 00:00:00");
        return [date('Y-m-d H:i:s', $base + $startMinutes * 60), date('Y-m-d H:i:s', $base + ($startMinutes + $minutes) * 60)];
    }

    /** "Haircut, Shave" for one line. */
    public static function itemsLine(array $items): string
    {
        return implode(', ', array_column($items, 'name'));
    }

    // ── Database ───────────────────────────────────────────────────────────

    /** The menu, in order; only the shown services unless $all. */
    public static function menu(PDO $db, int $courtId, bool $all = false): array
    {
        $stmt = $db->prepare('SELECT id, name, minutes, price_paise, active, sort_order, prep, latest_start FROM appointment_services WHERE court_id = ?' . ($all ? '' : ' AND active = 1') . ' ORDER BY sort_order, id');
        $stmt->execute([$courtId]);
        return array_map(fn($m) => ['id' => (int)$m['id'], 'name' => $m['name'], 'minutes' => (int)$m['minutes'], 'price_paise' => (int)$m['price_paise'],
            'price' => (int)$m['price_paise'] / 100, 'active' => (bool)$m['active'], 'sort_order' => (int)$m['sort_order'],
            'prep' => $m['prep'] ?? null, 'latest_start' => $m['latest_start'] !== null ? substr($m['latest_start'], 0, 5) : null], $stmt->fetchAll(PDO::FETCH_ASSOC));
    }

    public static function saveMenuItem(PDO $db, array $court, array $b, ?int $itemId): array
    {
        $item = self::cleanMenuItem($b);
        $id = (int)$court['id'];
        if ($itemId === null) {
            $stmt = $db->prepare('SELECT COUNT(*), COALESCE(MAX(sort_order), 0) FROM appointment_services WHERE court_id = ?');
            $stmt->execute([$id]);
            [$count, $last] = $stmt->fetch(PDO::FETCH_NUM);
            if ((int)$count >= self::MAX_MENU) throw new InvalidArgumentException('Up to ' . self::MAX_MENU . ' services on the menu');
            $db->prepare('INSERT INTO appointment_services (court_id, name, minutes, price_paise, active, sort_order, prep, latest_start) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
                ->execute([$id, $item['name'], $item['minutes'], $item['price_paise'], (int)$item['active'], (int)$last + 1, $item['prep'] ?? null,
                    isset($item['latest_start']) ? $item['latest_start'] . ':00' : null]);
        } else {
            $sort = array_key_exists('sort_order', $b) && is_numeric($b['sort_order']) ? (int)$b['sort_order'] : null;
            $upd = $db->prepare('UPDATE appointment_services SET name = ?, minutes = ?, price_paise = ?, active = ?' . ($sort !== null ? ', sort_order = ?' : '') . ' WHERE id = ? AND court_id = ?');
            $args = [$item['name'], $item['minutes'], $item['price_paise'], (int)$item['active']];
            if ($sort !== null) $args[] = $sort;
            $upd->execute(array_merge($args, [$itemId, $id]));
            // Left out by an older app: kept as they were.
            if (array_key_exists('prep', $item)) $db->prepare('UPDATE appointment_services SET prep = ? WHERE id = ? AND court_id = ?')->execute([$item['prep'], $itemId, $id]);
            if (array_key_exists('latest_start', $item)) $db->prepare('UPDATE appointment_services SET latest_start = ? WHERE id = ? AND court_id = ?')
                ->execute([$item['latest_start'] !== null ? $item['latest_start'] . ':00' : null, $itemId, $id]);
            self::itemOf($db, $id, $itemId);
        }
        return self::menu($db, $id, true);
    }

    /** Remove a service. Appointments already booked keep it as it was sold. */
    public static function removeMenuItem(PDO $db, array $court, int $itemId): array
    {
        self::itemOf($db, (int)$court['id'], $itemId);
        $db->prepare('DELETE FROM appointment_services WHERE id = ? AND court_id = ?')->execute([$itemId, (int)$court['id']]);
        return self::menu($db, (int)$court['id'], true);
    }

    private static function itemOf(PDO $db, int $courtId, int $itemId): void
    {
        $stmt = $db->prepare('SELECT id FROM appointment_services WHERE id = ? AND court_id = ?');
        $stmt->execute([$itemId, $courtId]);
        if (!$stmt->fetchColumn()) throw new DomainException('Service not found', 404);
    }

    /** What a place page and the setup show: customers at once, hours, closed weekdays, the menu. */
    public static function setup(PDO $db, array $court, bool $all = false): array
    {
        $stmt = $db->prepare('SELECT closed_days, details, token_setup FROM booking_profiles WHERE court_id = ?');
        $stmt->execute([(int)$court['id']]);
        $profile = $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
        $team = ServiceBooking::team($db, (int)$court['id']);
        return [
            'at_once' => $team ? (int)$team['capacity'] : null,
            'open_time' => self::hhmm($court['open_time'] ?? null, self::OPEN),
            'close_time' => self::hhmm($court['close_time'] ?? null, self::CLOSE),
            // '0' is Sunday: not empty.
            'closed_days' => self::closedList($profile['closed_days'] ?? null),
            // Vehicles: customers pick when they drop off, every half hour, and may ask for pickup.
            'dropoff' => self::isDropOff($court['category'] ?? null),
            'pickup' => self::offersPickup($court['category'] ?? null, $profile['details'] ?? null),
            // A clinic that gives tokens: its sessions, minutes per patient and tokens per session; null for exact times.
            'tokens' => ClinicToken::setupOf($court['category'] ?? null, $profile['token_setup'] ?? null),
            'can_use_tokens' => ClinicToken::isTokenKind($court['category'] ?? null),
            'menu' => array_map(fn($m) => array_diff_key($m, ['price_paise' => 1]), self::menu($db, (int)$court['id'], $all)),
            // The people customers can pick (each serves one at a time), and minutes kept free after each customer.
            'people' => AppointmentPeople::list($db, (int)$court['id']),
            'gap_minutes' => AppointmentPeople::gap($db, (int)$court['id']),
        ];
    }

    /** Store the appointment part of the setup (inside the caller's transaction). */
    public static function saveSetup(PDO $db, int $courtId, array $clean): void
    {
        // With people listed, each takes one customer at a time: they are how many can be booked at once.
        ServiceBooking::saveTeam($db, $courtId, !empty($clean['people']) ? count($clean['people']) : $clean['at_once']);
        if (array_key_exists('people', $clean)) AppointmentPeople::save($db, $courtId, $clean['people']);
        if (array_key_exists('gap_minutes', $clean)) AppointmentPeople::saveGap($db, $courtId, $clean['gap_minutes']);
        $db->prepare('UPDATE courts SET open_time = ?, close_time = ? WHERE id = ?')->execute([$clean['open_time'] . ':00', $clean['close_time'] . ':00', $courtId]);
        $db->prepare('UPDATE booking_profiles SET closed_days = ?, instant_booking = 1 WHERE court_id = ?')->execute([$clean['closed_days'] !== '' ? $clean['closed_days'] : null, $courtId]);
        if (array_key_exists('tokens', $clean)) {
            $db->prepare('UPDATE booking_profiles SET token_setup = ? WHERE court_id = ?')->execute([!empty($clean['tokens']) ? json_encode($clean['tokens']) : null, $courtId]);
        }
    }

    /** A business customers can book appointments with, with its hours; null when not. */
    public static function place(PDO $db, int $courtId): ?array
    {
        $stmt = $db->prepare('SELECT c.*, p.closed_days, p.details, p.token_setup FROM courts c JOIN booking_profiles p ON p.court_id = c.id WHERE c.id = ?');
        $stmt->execute([$courtId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        return $court && self::isAppointment($court['category']) ? $court : null;
    }

    /** GET /places/:id/slots: start times on a date for the picked services. */
    public static function slots(PDO $db, array $court, string $date, mixed $serviceIds, string $now, bool $team = false, mixed $person = null): array
    {
        self::checkDate($date, $now, $team);
        // A token clinic gives tokens by session (GET /places/:id/tokens), not times.
        if (ClinicToken::setupOf($court['category'] ?? null, $court['token_setup'] ?? null)) {
            return ['date' => $date, 'dropoff' => false, 'minutes' => 0, 'total' => 0, 'items' => [], 'times' => [], 'closed' => 'tokens'];
        }
        $picked = self::pickItems(self::menu($db, (int)$court['id']), $serviceIds);
        $open = self::hhmm($court['open_time'] ?? null, self::OPEN);
        $close = self::hhmm($court['close_time'] ?? null, self::CLOSE);
        $dayStart = "$date 00:00:00";
        $dayEnd = date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00';
        $closed = self::closedList($court['closed_days'] ?? null);
        $why = null;
        if (in_array((int)date('w', strtotime($date)), $closed, true)) $why = 'closed';
        elseif (ServiceBooking::blocked($db, (int)$court['id'], $dayStart, $dayEnd)) $why = 'not_taking';
        $space = ServiceBooking::team($db, (int)$court['id']);
        $people = AppointmentPeople::list($db, (int)$court['id']);
        $personId = self::personAsked($people, $person);
        $gap = AppointmentPeople::gap($db, (int)$court['id']);
        $rows = AppointmentPeople::rows($db, (int)$court['id'], $dayStart, $dayEnd);
        // The business can fit a walk-in in now; a customer books from LEAD_MINUTES ahead.
        $times = $why ? [] : self::startTimesBy($date, $open, $close, $picked['minutes'], $closed,
            fn($start, $end) => AppointmentPeople::freeAt($rows, $start, $end, $gap, $people, $personId, (int)($space['capacity'] ?? 1)),
            $now, $team ? -self::STEP_MINUTES : self::LEAD_MINUTES);
        if (!$people) $times = array_map(fn($t) => ['time' => $t['time'], 'free' => $t['free']], $times);
        // A fasting test and the like: customers start by the service's "book before" time.
        if (!$team && $picked['latest_start'] !== null) $times = array_values(array_filter($times, fn($t) => $t['time'] <= $picked['latest_start']));
        // A vehicle is dropped off on the hour or half hour; the shop's team can take one any time.
        if (!$team && self::isDropOff($court['category'] ?? null)) $times = array_values(array_filter($times, fn($t) => self::minutesOf($t['time']) % self::DROPOFF_STEP === 0));
        if (!$why && !$times) $why = substr($now, 0, 10) === $date ? 'too_late' : 'too_long';
        return ['date' => $date, 'dropoff' => self::isDropOff($court['category'] ?? null), 'minutes' => $picked['minutes'], 'total' => $picked['paise'] / 100, 'items' => $picked['items'],
            'open_time' => $open, 'close_time' => $close, 'times' => $times, 'closed' => $why,
            'people' => $people, 'person' => $personId, 'gap_minutes' => $gap, 'latest_start' => $picked['latest_start']];
    }

    /** The person a customer asked for: their id, or null for anyone free. */
    private static function personAsked(array $people, mixed $person): ?int
    {
        if ($person === null || $person === '' || $person === 'any' || $person === 0 || $person === '0') return null;
        if (!is_numeric($person) || !in_array((int)$person, array_column($people, 'id'), true)) throw new InvalidArgumentException('Choose someone from the list, or anyone free');
        return (int)$person;
    }

    private static function checkDate(string $date, string $now, bool $team): void
    {
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date) || !checkdate((int)substr($date, 5, 2), (int)substr($date, 8, 2), (int)substr($date, 0, 4))) {
            throw new InvalidArgumentException('Choose a date');
        }
        $today = substr($now, 0, 10);
        if ($date < $today) throw new InvalidArgumentException('That date has passed');
        $ahead = $team ? self::TEAM_AHEAD_DAYS : self::AHEAD_DAYS;
        if ($date > date('Y-m-d', strtotime("$today +$ahead days"))) throw new InvalidArgumentException("Book up to $ahead days ahead");
    }

    /**
     * POST /places/:id/appointments. A customer books for themselves; the business's team books a
     * phone call or a walk-in with customer_name (and customer_phone). Either takes room the same way.
     */
    public static function book(PDO $db, array $court, array $user, array $b, bool $asTeam): array
    {
        $now = DayBooking::now();
        $courtId = (int)$court['id'];
        if (!$asTeam) {
            if (!VenuePublicationPolicy::visible($court) || !self::bookable($court['category'])) throw new DomainException('Place not found', 404);
            if (!VenuePublicationPolicy::bookable($court)) throw new InvalidArgumentException(VenuePublicationPolicy::closedMessage($court));
            if ((int)$court['owner_id'] === (int)$user['id']) throw new InvalidArgumentException('This is your own business');
        }
        if (ClinicToken::setupOf($court['category'] ?? null, $court['token_setup'] ?? null)) throw new InvalidArgumentException('This clinic gives tokens. Choose a session.');
        $date = (string)($b['date'] ?? '');
        self::checkDate($date, $now, $asTeam);
        $time = self::hhmm($b['time'] ?? null, '');
        if ($time === '') throw new InvalidArgumentException('Choose a time');
        $picked = self::pickItems(self::menu($db, $courtId), $b['service_ids'] ?? null);
        $note = trim((string)($b['note'] ?? ''));
        if (mb_strlen($note) > 300) throw new InvalidArgumentException('Keep the note under 300 characters');
        $name = $phone = null;
        if ($asTeam) {
            $name = trim((string)($b['customer_name'] ?? ''));
            if (mb_strlen($name) < 2 || mb_strlen($name) > 60) throw new InvalidArgumentException("Enter the customer's name");
            $phone = preg_replace('/\D/', '', (string)($b['customer_phone'] ?? ''));
            if ($phone !== '' && strlen($phone) !== 10) throw new InvalidArgumentException('The mobile number has 10 digits');
        }
        $dropOff = self::isDropOff($court['category'] ?? null);
        $pickup = null;
        if ($dropOff && isset($b['pickup'])) {
            $pickup = self::cleanPickup($b['pickup']);
            if ($pickup && !self::offersPickup($court['category'], $court['details'] ?? null)) throw new InvalidArgumentException('This business does not offer pickup');
        }
        $startMin = self::minutesOf($time);
        if (!$asTeam && $picked['latest_start'] !== null && $time > $picked['latest_start']) {
            throw new InvalidArgumentException('Book this by ' . date('g:i A', strtotime($picked['latest_start'])) . '. Choose an earlier time.');
        }
        if (!$asTeam && $startMin % ($dropOff ? self::DROPOFF_STEP : self::STEP_MINUTES) !== 0) throw new InvalidArgumentException('Choose one of the times shown');
        [$start, $end] = self::window($date, $startMin, $picked['minutes']);
        $open = self::minutesOf(self::hhmm($court['open_time'] ?? null, self::OPEN));
        $close = self::minutesOf(self::hhmm($court['close_time'] ?? null, self::CLOSE), true);
        if ($startMin < $open || $startMin + $picked['minutes'] > $close) throw new InvalidArgumentException('That time is outside opening hours');
        if (in_array((int)date('w', strtotime($date)), self::closedList($court['closed_days'] ?? null), true)) throw new InvalidArgumentException('Closed on ' . date('l', strtotime($date)) . 's');
        // A walk-in can start now; a customer books from LEAD_MINUTES ahead.
        $earliest = date('Y-m-d H:i:s', strtotime($now) + ($asTeam ? -self::STEP_MINUTES : self::LEAD_MINUTES) * 60);
        if ($start < $earliest) throw new InvalidArgumentException($asTeam ? 'That time has passed' : 'Choose a time at least ' . self::LEAD_MINUTES . ' minutes from now');
        if (!SlotLock::hold($db, $courtId)) throw new DomainException('The calendar is busy. Try again.', 409);
        try {
            if (ServiceBooking::blocked($db, $courtId, "$date 00:00:00", date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00')) {
                throw new DomainException($asTeam ? 'You stopped taking bookings on this date' : 'Not taking bookings on this date', 409);
            }
            if (!$asTeam) {
                $stmt = $db->prepare("SELECT SUM(court_id = ?), COUNT(*) FROM bookings WHERE user_id = ? AND type = 'appointment' AND status = 'confirmed' AND end_time > ?");
                $stmt->execute([$courtId, (int)$user['id'], $now]);
                [$here, $all] = array_map('intval', $stmt->fetch(PDO::FETCH_NUM));
                if ($here >= self::MAX_AT_BUSINESS) throw new DomainException('You already have ' . self::MAX_AT_BUSINESS . ' appointments coming up here', 409);
                if ($all >= self::MAX_UPCOMING) throw new DomainException('You have ' . self::MAX_UPCOMING . ' appointments coming up. Finish or cancel one first.', 409);
            }
            $team = ServiceBooking::team($db, $courtId);
            if (!$team) throw new DomainException('This business is not set up for appointments yet', 409);
            $people = AppointmentPeople::list($db, $courtId);
            $asked = self::personAsked($people, $b['person_id'] ?? null);
            $gap = AppointmentPeople::gap($db, $courtId);
            $rows = AppointmentPeople::rows($db, $courtId, date('Y-m-d H:i:s', strtotime($start) - 1440 * 60), date('Y-m-d H:i:s', strtotime($end) + 1440 * 60));
            $who = AppointmentPeople::freeAt($rows, $start, $end, $gap, $people, $asked, (int)$team['capacity']);
            if ($who === null) {
                $name = $asked !== null ? array_column($people, 'name', 'id')[$asked] : null;
                throw new DomainException($name !== null ? "$name is busy at that time. Choose another time, or anyone free." : ($asTeam ? 'Every chair is taken at that time' : 'That time was just taken. Choose another.'), 409);
            }
            $personId = is_int($who) ? $who : null;
            $db->prepare("INSERT INTO bookings (user_id, court_id, sub_court_id, start_time, end_time, type, total_price, status, payment_status, collection_method,
                    guest_name, guest_phone, notes, event_type, items, pickup_address, drop_back, person_id) VALUES (?, ?, ?, ?, ?, 'appointment', ?, 'confirmed', 'pending', 'pay_at_venue', ?, ?, ?, ?, ?, ?, ?, ?)")
                ->execute([(int)$user['id'], $courtId, (int)$team['id'], $start, $end, $picked['paise'] / 100, $name, $phone !== '' ? $phone : null,
                    $note !== '' ? $note : null, mb_substr(self::itemsLine($picked['items']), 0, 120), json_encode($picked['items']),
                    $pickup['address'] ?? null, !empty($pickup['drop']) ? 1 : 0, $personId]);
            $id = (int)$db->lastInsertId();
        } finally {
            SlotLock::release($db, $courtId);
        }
        if (!$asTeam) {
            self::tell($db, (int)$court['owner_id'], ($dropOff ? 'New drop-off: ' : 'New appointment: ') . self::itemsLine($picked['items']),
                ($user['name'] ?? 'A customer') . ', ' . date('D j M, g:i A', strtotime($start))
                . ($personId !== null ? ' with ' . array_column($people, 'name', 'id')[$personId] . ($asked === null ? ' (anyone free)' : '') : '')
                . ($pickup ? '. Pickup from ' . $pickup['address'] : ''), $courtId, $id);
        }
        return self::view($db, self::find($db, $id), $asTeam ? 'team' : 'customer');
    }

    public static function find(PDO $db, int $id): ?array
    {
        $stmt = $db->prepare("SELECT b.*, c.name AS place, c.owner_id, c.category, c.location, c.lat, c.lng, c.contact_phone, (SELECT token_setup FROM booking_profiles bp WHERE bp.court_id = c.id) AS token_setup, (SELECT name FROM appointment_people ap WHERE ap.id = b.person_id) AS person_name, u.name AS user_name, u.phone AS user_phone
            FROM bookings b JOIN courts c ON c.id = b.court_id LEFT JOIN users u ON u.id = b.user_id WHERE b.id = ? AND b.type = 'appointment'");
        $stmt->execute([$id]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    /** 'customer' for whoever booked in the app, 'team' for the business's team and KoCourt staff who manage bookings, else null. */
    public static function role(PDO $db, array $a, array $user): ?string
    {
        if (StaffAccess::canAtVenue($db, (int)$a['court_id'], $user, 'booking_changes')) return 'team';
        if ((int)$a['user_id'] === (int)$user['id'] && ($a['guest_name'] ?? null) === null) return 'customer';
        // Checked last, so staff cancelling an appointment of their own do it as the customer.
        if (AdminAccess::allowed($user, 'bookings')) return 'team';
        return null;
    }

    /** Cancel: the customer free until the start, the business with a reason the customer is told. */
    public static function cancel(PDO $db, int $id, array $user, string $reason = ''): array
    {
        $a = self::find($db, $id);
        $role = $a ? self::role($db, $a, $user) : null;
        if (!$a || $role === null) throw new DomainException('Appointment not found', 404);
        if ($a['status'] === 'cancelled') throw new DomainException('This appointment is already cancelled', 409);
        $now = DayBooking::now();
        if ($a['start_time'] <= $now) throw new DomainException('This appointment has started. It cannot be cancelled now.', 409);
        $reason = mb_substr(trim($reason), 0, 200);
        $upd = $db->prepare("UPDATE bookings SET status = 'cancelled' WHERE id = ? AND status = 'confirmed'");
        $upd->execute([$id]);
        if ($upd->rowCount() !== 1) throw new DomainException('This appointment just changed. Reload it.', 409);
        $when = date('D j M, g:i A', strtotime($a['start_time']));
        if ($role === 'customer') {
            self::tell($db, (int)$a['owner_id'], 'Appointment cancelled', ($a['user_name'] ?? 'A customer') . " cancelled $when ({$a['event_type']}). The time is free again.", (int)$a['court_id'], $id);
        } elseif (($a['guest_name'] ?? null) === null) {
            self::tell($db, (int)$a['user_id'], $a['place'] . ' cancelled your appointment', "$when, {$a['event_type']}" . ($reason !== '' ? ": $reason" : '. Book another time.'), (int)$a['court_id'], $id);
        }
        return self::view($db, self::find($db, $id), $role);
    }

    /** The business marks a visit: arrived and done from an hour before it starts, no-show once it has started. */
    public static function mark(PDO $db, int $id, array $user, string $as): array
    {
        $a = self::find($db, $id);
        if (!$a || self::role($db, $a, $user) !== 'team') throw new DomainException('Appointment not found', 404);
        if (!in_array($as, self::MARKS, true)) throw new InvalidArgumentException('Mark it arrived, done or no-show');
        if ($as === 'ready' && !self::isDropOff($a['category'])) throw new InvalidArgumentException('Mark it arrived, done or no-show');
        if ($a['status'] !== 'confirmed') throw new DomainException('This appointment is cancelled', 409);
        $now = DayBooking::now();
        if ($as === 'no_show' && $a['start_time'] > $now) throw new DomainException('Mark a no-show once the time has started', 409);
        if ($as !== 'no_show' && strtotime($a['start_time']) - 3600 > strtotime($now)) throw new DomainException('Mark it on the day, from an hour before', 409);
        // Done means paid at the business: it counts in the owner's desk total from now. A payment already recorded keeps its time.
        $db->prepare("UPDATE bookings SET attendance = ?, collected_at = CASE WHEN collection_method IN ('cash', 'external_upi') THEN collected_at ELSE ? END WHERE id = ?")->execute([$as, $as === 'done' ? $now : null, $id]);
        if ($as === 'ready' && ($a['guest_name'] ?? null) === null) {
            self::tell($db, (int)$a['user_id'], $a['place'] . ': your vehicle is ready',
                (int)$a['drop_back'] === 1 ? "{$a['event_type']} is done. It will be brought back to you." : "{$a['event_type']} is done. Collect it and pay at the shop.", (int)$a['court_id'], $id);
        }
        return self::view($db, self::find($db, $id), 'team');
    }

    /** POST /appointments/:id/ready-by {ready_by}: the business says when a vehicle will be ready; the customer is told. */
    public static function setReadyBy(PDO $db, int $id, array $user, mixed $readyBy): array
    {
        $a = self::find($db, $id);
        if (!$a || self::role($db, $a, $user) !== 'team') throw new DomainException('Appointment not found', 404);
        if (!self::isDropOff($a['category'])) throw new InvalidArgumentException('Only vehicle drop-offs have a ready-by time');
        if ($a['status'] !== 'confirmed') throw new DomainException('This appointment is cancelled', 409);
        $at = self::cleanReadyBy($readyBy, $a['start_time']);
        $db->prepare('UPDATE bookings SET ready_by = ? WHERE id = ?')->execute([$at, $id]);
        if (($a['guest_name'] ?? null) === null) {
            $day = substr($at, 0, 10) === substr($a['start_time'], 0, 10) ? date('g:i A', strtotime($at)) : date('D j M, g:i A', strtotime($at));
            self::tell($db, (int)$a['user_id'], $a['place'] . ": ready by $day", "{$a['event_type']}. We will tell you when it is ready.", (int)$a['court_id'], $id);
        }
        return self::view($db, self::find($db, $id), 'team');
    }

    /** GET /places/:id/appointments?date: the business's day, in time order, with counts. */
    public static function day(PDO $db, array $court, string $date): array
    {
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date)) throw new InvalidArgumentException('Choose a date');
        $stmt = $db->prepare("SELECT b.*, c.name AS place, c.owner_id, c.category, c.location, c.lat, c.lng, c.contact_phone, (SELECT token_setup FROM booking_profiles bp WHERE bp.court_id = c.id) AS token_setup, (SELECT name FROM appointment_people ap WHERE ap.id = b.person_id) AS person_name, u.name AS user_name, u.phone AS user_phone
            FROM bookings b JOIN courts c ON c.id = b.court_id LEFT JOIN users u ON u.id = b.user_id
            WHERE b.court_id = ? AND b.type = 'appointment' AND b.start_time >= ? AND b.start_time < ? ORDER BY b.start_time, b.id");
        $stmt->execute([(int)$court['id'], "$date 00:00:00", date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00']);
        $rows = array_map(fn($a) => self::view($db, $a, 'team'), $stmt->fetchAll(PDO::FETCH_ASSOC));
        $live = array_filter($rows, fn($r) => $r['status'] === 'confirmed');
        // A token clinic: each session's queue, with who is in now and Call next.
        $queues = ClinicToken::setupOf($court['category'] ?? null, $court['token_setup'] ?? null) ? ClinicToken::day($db, $court, $date, DayBooking::now(), true)['sessions'] : null;
        $closed = in_array((int)date('w', strtotime($date)), self::closedList($court['closed_days'] ?? null), true);
        return [
            'date' => $date, 'appointments' => $rows, 'queues' => $queues,
            'count' => count($live), 'total' => array_sum(array_column($live, 'total')),
            'done' => count(array_filter($live, fn($r) => $r['attendance'] === 'done')),
            'closed' => $closed,
            'blocked' => ServiceBooking::blocked($db, (int)$court['id'], "$date 00:00:00", date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00'),
            // The block that stops bookings on this date, so the business can lift it.
            'block_id' => (function () use ($db, $court, $date) {
                $stmt = $db->prepare('SELECT id FROM blocked_slots WHERE court_id = ? AND COALESCE(repeat_annually, 0) = 0 AND start_time < ? AND end_time > ? ORDER BY id LIMIT 1');
                $stmt->execute([(int)$court['id'], date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00', "$date 00:00:00"]);
                $id = $stmt->fetchColumn();
                return $id ? (int)$id : null;
            })(),
        ];
    }

    /** GET /appointments/mine: the customer's appointments, coming up first. */
    public static function mine(PDO $db, array $user): array
    {
        $now = DayBooking::now();
        $stmt = $db->prepare("SELECT b.*, c.name AS place, c.owner_id, c.category, c.location, c.lat, c.lng, c.contact_phone, (SELECT token_setup FROM booking_profiles bp WHERE bp.court_id = c.id) AS token_setup, (SELECT name FROM appointment_people ap WHERE ap.id = b.person_id) AS person_name, NULL AS user_name, NULL AS user_phone
            FROM bookings b JOIN courts c ON c.id = b.court_id
            WHERE b.user_id = ? AND b.type = 'appointment' AND b.guest_name IS NULL ORDER BY b.start_time DESC LIMIT 100");
        $stmt->execute([(int)$user['id']]);
        $rows = array_map(fn($a) => self::view($db, $a, 'customer'), $stmt->fetchAll(PDO::FETCH_ASSOC));
        $upcoming = array_values(array_filter($rows, fn($r) => $r['status'] === 'confirmed' && $r['end'] > $now));
        usort($upcoming, fn($x, $y) => strcmp($x['start'], $y['start']));
        return ['upcoming' => $upcoming, 'past' => array_values(array_filter($rows, fn($r) => !($r['status'] === 'confirmed' && $r['end'] > $now)))];
    }

    /** What the apps show for one appointment. The team also sees who booked and their number. */
    public static function view(PDO $db, array $a, string $role): array
    {
        $now = DayBooking::now();
        $items = json_decode((string)($a['items'] ?? ''), true) ?: [];
        $out = [
            'id' => (int)$a['id'], 'place_id' => (int)$a['court_id'], 'place' => $a['place'], 'category' => $a['category'],
            'start' => $a['start_time'], 'end' => $a['end_time'], 'minutes' => (int)round((strtotime($a['end_time']) - strtotime($a['start_time'])) / 60),
            'items' => $items, 'services' => (string)$a['event_type'], 'total' => (float)$a['total_price'],
            'status' => $a['status'], 'attendance' => $a['attendance'], 'note' => $a['notes'], 'pay' => 'at_place',
            'can_cancel' => $a['status'] === 'confirmed' && $a['start_time'] > $now,
            'location' => $a['location'], 'lat' => $a['lat'], 'lng' => $a['lng'], 'contact_phone' => $a['contact_phone'],
            'created_at' => $a['created_at'],
        ] + PlaceLook::of($db, (int)$a['court_id']);
        if (($token = ClinicToken::viewPart($db, $a)) !== null) $out['token'] = $token;
        // The person serving them, at a salon that lists its people.
        if (($a['person_name'] ?? null) !== null) $out['person'] = ['id' => (int)$a['person_id'], 'name' => $a['person_name']];
        if (self::isDropOff($a['category'])) {
            // The business's own time once set, else the end of the work as an estimate.
            $out['dropoff'] = true;
            $out['ready_by'] = ($a['ready_by'] ?? null) ?: $a['end_time'];
            $out['ready_set'] = ($a['ready_by'] ?? null) !== null;
            $out['pickup'] = ($a['pickup_address'] ?? null) !== null ? ['address' => $a['pickup_address'], 'drop' => (int)($a['drop_back'] ?? 0) === 1] : null;
        }
        if ($role === 'team') {
            $walkIn = ($a['guest_name'] ?? null) !== null;
            $out['source'] = $walkIn ? 'business' : 'app';
            $out['customer'] = ['name' => $walkIn ? $a['guest_name'] : $a['user_name'], 'phone' => $walkIn ? $a['guest_phone'] : $a['user_phone']];
        }
        return $out;
    }

    /** One reminder, about two hours before: run hourly; each appointment is reminded once. */
    public static function reminders(PDO $db, string $now): int
    {
        $stmt = $db->prepare("SELECT b.id, b.user_id, b.court_id, b.start_time, b.event_type, c.name AS place FROM bookings b JOIN courts c ON c.id = b.court_id
            WHERE b.type = 'appointment' AND b.status = 'confirmed' AND b.guest_name IS NULL AND b.start_time > ? AND b.start_time <= ?");
        $stmt->execute([date('Y-m-d H:i:s', strtotime($now) + 3600), date('Y-m-d H:i:s', strtotime($now) + 7200)]);
        $n = 0;
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $a) {
            $sent = Notify::once($db, (int)$a['user_id'], 'appointment', 'Appointment at ' . date('g:i A', strtotime($a['start_time'])),
                "{$a['place']}: {$a['event_type']}. Pay at the shop.", (int)$a['court_id'], "appointment-reminder:{$a['id']}", ['appointment_id' => (string)$a['id']]);
            if ($sent) $n++;
        }
        return $n;
    }

    /** A notification and a push about one appointment, for ClinicToken too. */
    public static function notify(PDO $db, int $userId, string $title, string $body, int $courtId, int $id): void
    {
        self::tell($db, $userId, $title, $body, $courtId, $id);
    }

    private static function tell(PDO $db, int $userId, string $title, string $body, int $courtId, int $id): void
    {
        try {
            Notify::row($db, $userId, 'appointment', $title, $body, $courtId, ['appointment_id' => (string)$id]);
            Push::sendToUser($userId, $title, $body, ['type' => 'appointment', 'court_id' => (string)$courtId, 'appointment_id' => (string)$id]);
        } catch (Throwable $e) {
            error_log('appointment notification failed: ' . $e->getMessage());
        }
    }
}
