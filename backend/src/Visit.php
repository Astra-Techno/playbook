<?php

require_once __DIR__ . '/PlaceLook.php';
require_once __DIR__ . '/Appointment.php';
require_once __DIR__ . '/VisitCare.php';

/**
 * Visits (docs/services/VISITS.md): home services come to the customer for fixed-price jobs. A
 * customer picks jobs, a day and a two-hour arrival window, and gives the address and map spot;
 * it is booked at once and paid after the work. The business makes a number of visits in each
 * window (its team space's capacity) and travels up to service_area_km from its location.
 *
 * Each visit is one bookings row of type 'visit': start and end are the window, the jobs as sold
 * are in items, the address in venue_text and the spot in visit_lat and visit_lng. The menu,
 * hours and closed weekdays are the appointment engine's.
 */
final class Visit
{
    public const TYPE = 'visit';
    public const WINDOW_MINUTES = 120;
    public const LEAD_MINUTES = 60;
    public const MAX_AT_BUSINESS = 2;
    public const MAX_UPCOMING = 6;
    public const MIN_AREA_KM = 1;
    public const MAX_AREA_KM = 50;
    public const DEFAULT_AREA_KM = 10;
    public const MARKS = ['on_the_way', 'done', 'no_access'];
    public const MARK_EARLY_MINUTES = 120;

    public static function isVisit(?string $category): bool
    {
        return BusinessCategory::model($category) === BusinessCategory::VISIT;
    }

    /** Visit kinds customers can book. An electrician or pest control is also hidden until its licence is checked (LicenceCheck). */
    public static function bookable(?string $category): bool
    {
        return self::isVisit($category) && BusinessCategory::bookable((string)$category);
    }

    /** @return list<string> */
    public static function kinds(): array
    {
        return array_values(array_filter(BusinessCategory::withModel(BusinessCategory::VISIT), [self::class, 'bookable']));
    }

    // ── Rules (no database) ────────────────────────────────────────────────

    /** The visit part of the setup: visits per window, hours, closed weekdays and travel distance. */
    public static function cleanSetup(array $b, array $current): array
    {
        try {
            $clean = Appointment::cleanSetup($b, $current);
        } catch (InvalidArgumentException $e) {
            // The same rule, in a visit's words.
            if (str_starts_with($e->getMessage(), 'Say how many customers')) throw new InvalidArgumentException('Say how many visits you can make in each two-hour window (1 to ' . Appointment::MAX_AT_ONCE . ')');
            throw $e;
        }
        if (Appointment::minutesOf($clean['close_time'], true) - Appointment::minutesOf($clean['open_time']) < self::WINDOW_MINUTES) {
            throw new InvalidArgumentException('Work at least two hours a day, for one arrival window');
        }
        $km = array_key_exists('area_km', $b) ? $b['area_km'] : ($current['area_km'] ?? self::DEFAULT_AREA_KM);
        if (!is_numeric($km) || (int)$km != $km || (int)$km < self::MIN_AREA_KM || (int)$km > self::MAX_AREA_KM) {
            throw new InvalidArgumentException('Say how far you travel: ' . self::MIN_AREA_KM . ' to ' . self::MAX_AREA_KM . ' km');
        }
        return $clean + ['area_km' => (int)$km] + VisitCare::cleanSetup($b);
    }

    /**
     * Arrival windows on $date: two hours each from opening while they end by closing, from
     * $lead minutes after $now. Each is free while fewer than $perWindow visits are booked in it.
     * None on a closed weekday.
     * @return list<array{from:string, to:string, free:bool, left:int}>
     */
    public static function windows(string $date, string $open, string $close, array $closedDays, array $intervals, int $perWindow, string $now, int $lead = self::LEAD_MINUTES): array
    {
        if (in_array((int)date('w', strtotime($date)), $closedDays, true)) return [];
        $from = Appointment::minutesOf($open);
        $to = Appointment::minutesOf($close, true);
        $earliest = date('Y-m-d H:i:s', strtotime($now) + $lead * 60);
        $out = [];
        for ($t = $from; $t + self::WINDOW_MINUTES <= $to; $t += self::WINDOW_MINUTES) {
            [$start, $end] = Appointment::window($date, $t, self::WINDOW_MINUTES);
            // The team can book the window under way; a customer from $lead ahead of its start.
            if ($lead >= 0 ? $start < $earliest : $end <= $now) continue;
            $taken = ServiceBooking::peak($intervals, $start, $end);
            $out[] = ['from' => substr($start, 11, 5), 'to' => substr($end, 11, 5), 'free' => $taken < max(1, $perWindow), 'left' => max(0, max(1, $perWindow) - $taken)];
        }
        return $out;
    }

    /** Straight-line distance in km between two map spots. */
    public static function km(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $r = 6371.0;
        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);
        $a = sin($dLat / 2) ** 2 + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;
        return 2 * $r * asin(min(1.0, sqrt($a)));
    }

    /** The visit's address and map spot, checked; the spot must be within $areaKm of the business. */
    public static function cleanWhere(array $b, ?array $business, int $areaKm, bool $asTeam): array
    {
        $address = trim(preg_replace('/\s+/', ' ', (string)($b['address'] ?? '')));
        if (mb_strlen($address) < 8) throw new InvalidArgumentException('Enter the address: house, street and area');
        if (mb_strlen($address) > 200) throw new InvalidArgumentException('Keep the address under 200 characters');
        $lat = $b['lat'] ?? null;
        $lng = $b['lng'] ?? null;
        $hasSpot = is_numeric($lat) && is_numeric($lng) && abs((float)$lat) <= 90 && abs((float)$lng) <= 180 && !((float)$lat == 0 && (float)$lng == 0);
        // A phone booking may give the address alone; a customer always marks the spot.
        if (!$hasSpot) {
            if (!$asTeam) throw new InvalidArgumentException('Mark the spot on the map');
            return ['address' => $address, 'lat' => null, 'lng' => null, 'km' => null];
        }
        $km = null;
        if ($business !== null) {
            $km = round(self::km((float)$business['lat'], (float)$business['lng'], (float)$lat, (float)$lng), 1);
            if (!$asTeam && $km > $areaKm) throw new InvalidArgumentException("This address is $km km away. They travel up to $areaKm km.");
        }
        return ['address' => $address, 'lat' => round((float)$lat, 7), 'lng' => round((float)$lng, 7), 'km' => $km];
    }

    // ── Database ───────────────────────────────────────────────────────────

    /** A business customers can book visits with, with its hours and travel distance; null when not. */
    public static function place(PDO $db, int $courtId): ?array
    {
        $stmt = $db->prepare('SELECT c.*, p.closed_days, p.service_area_km FROM courts c JOIN booking_profiles p ON p.court_id = c.id WHERE c.id = ?');
        $stmt->execute([$courtId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        return $court && self::isVisit($court['category']) ? $court : null;
    }

    /** The business's base on the map, or null when it has none. */
    public static function base(array $court): ?array
    {
        $lat = $court['lat'] ?? null;
        $lng = $court['lng'] ?? null;
        if (!is_numeric($lat) || !is_numeric($lng) || ((float)$lat == 0 && (float)$lng == 0)) return null;
        return ['lat' => (float)$lat, 'lng' => (float)$lng];
    }

    public static function areaKm(array $court): int
    {
        return isset($court['service_area_km']) && $court['service_area_km'] !== null ? (int)$court['service_area_km'] : self::DEFAULT_AREA_KM;
    }

    /** What a place page and the setup show: visits per window, hours, closed days, distance, the menu. */
    public static function setup(PDO $db, array $court, bool $all = false): array
    {
        $out = Appointment::setup($db, $court, $all);
        $stmt = $db->prepare('SELECT service_area_km FROM booking_profiles WHERE court_id = ?');
        $stmt->execute([(int)$court['id']]);
        $km = $stmt->fetchColumn();
        return [
            'per_window' => $out['at_once'],
            'window_minutes' => self::WINDOW_MINUTES,
            'open_time' => $out['open_time'], 'close_time' => $out['close_time'], 'closed_days' => $out['closed_days'],
            'area_km' => $km !== false && $km !== null ? (int)$km : null,
            'has_location' => self::base($court) !== null,
            'menu' => $out['menu'],
        ] + VisitCare::setupOf($db, (int)$court['id']);
    }

    /** Store the visit part of the setup (inside the caller's transaction). */
    public static function saveSetup(PDO $db, int $courtId, array $clean): void
    {
        Appointment::saveSetup($db, $courtId, $clean);
        $db->prepare('UPDATE booking_profiles SET service_area_km = ? WHERE court_id = ?')->execute([$clean['area_km'], $courtId]);
        VisitCare::save($db, $courtId, $clean);
    }

    /** Visits booked over [from, to): [start, end] pairs. */
    private static function intervals(PDO $db, int $courtId, string $from, string $to): array
    {
        $stmt = $db->prepare("SELECT start_time, end_time FROM bookings WHERE court_id = ? AND status = 'confirmed' AND start_time < ? AND end_time > ?");
        $stmt->execute([$courtId, $to, $from]);
        return array_map(fn($r) => [$r['start_time'], $r['end_time']], $stmt->fetchAll(PDO::FETCH_ASSOC));
    }

    /** GET /places/:id/windows: arrival windows on a date for the picked jobs. */
    public static function slots(PDO $db, array $court, string $date, mixed $serviceIds, string $now, bool $team = false): array
    {
        self::checkDate($date, $now, $team);
        $picked = Appointment::pickItems(Appointment::menu($db, (int)$court['id']), $serviceIds);
        $open = Appointment::hhmm($court['open_time'] ?? null, Appointment::OPEN);
        $close = Appointment::hhmm($court['close_time'] ?? null, Appointment::CLOSE);
        $dayStart = "$date 00:00:00";
        $dayEnd = date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00';
        $closed = Appointment::closedList($court['closed_days'] ?? null);
        $why = null;
        if (in_array((int)date('w', strtotime($date)), $closed, true)) $why = 'closed';
        elseif (ServiceBooking::blocked($db, (int)$court['id'], $dayStart, $dayEnd)) $why = 'not_taking';
        $space = ServiceBooking::team($db, (int)$court['id']);
        $windows = $why ? [] : self::windows($date, $open, $close, $closed, self::intervals($db, (int)$court['id'], $dayStart, $dayEnd),
            (int)($space['capacity'] ?? 1), $now, $team ? -1 : self::LEAD_MINUTES);
        // Today, an urgent visit from now, when the business takes them.
        $care = VisitCare::setupOf($db, (int)$court['id']);
        $urgent = $date === substr($now, 0, 10) ? VisitCare::urgentNow($care['urgent'], $now, $open, $close, $closed, $why === 'not_taking',
            self::intervals($db, (int)$court['id'], $dayStart, $dayEnd), (int)($space['capacity'] ?? 1)) : null;
        if (!$why && !$windows && !$urgent) $why = 'too_late';
        return ['date' => $date, 'minutes' => $picked['minutes'], 'total' => $picked['paise'] / 100, 'items' => $picked['items'],
            'open_time' => $open, 'close_time' => $close, 'area_km' => self::areaKm($court), 'windows' => $windows, 'closed' => $why,
            'urgent' => $urgent, 'repeat_months' => $care['repeat_months']];
    }

    private static function checkDate(string $date, string $now, bool $team): void
    {
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date) || !checkdate((int)substr($date, 5, 2), (int)substr($date, 8, 2), (int)substr($date, 0, 4))) {
            throw new InvalidArgumentException('Choose a date');
        }
        $today = substr($now, 0, 10);
        if ($date < $today) throw new InvalidArgumentException('That date has passed');
        $ahead = $team ? Appointment::TEAM_AHEAD_DAYS : Appointment::AHEAD_DAYS;
        if ($date > date('Y-m-d', strtotime("$today +$ahead days"))) throw new InvalidArgumentException("Book up to $ahead days ahead");
    }

    /**
     * POST /places/:id/visits. A customer books for their address; the business's team books a
     * phone call with customer_name (and customer_phone). Either takes room in the window.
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
        $base = self::base($court);
        if (!$asTeam && $base === null) throw new DomainException('This business has not set its location yet', 409);
        $date = (string)($b['date'] ?? '');
        self::checkDate($date, $now, $asTeam);
        $care = VisitCare::setupOf($db, $courtId);
        $urgent = !empty($b['urgent']);
        $from = $urgent ? '' : Appointment::hhmm($b['window'] ?? null, '');
        if (!$urgent && $from === '') throw new InvalidArgumentException('Choose an arrival window');
        $repeat = VisitCare::cleanRepeat($b['repeat_months'] ?? null, $care['repeat_months']);
        $picked = Appointment::pickItems(Appointment::menu($db, $courtId), $b['service_ids'] ?? null);
        $where = self::cleanWhere($b, $base, self::areaKm($court), $asTeam);
        $note = trim((string)($b['note'] ?? ''));
        if (mb_strlen($note) > 300) throw new InvalidArgumentException('Keep the note under 300 characters');
        $name = $phone = null;
        if ($asTeam) {
            $name = trim((string)($b['customer_name'] ?? ''));
            if (mb_strlen($name) < 2 || mb_strlen($name) > 60) throw new InvalidArgumentException("Enter the customer's name");
            $phone = preg_replace('/\D/', '', (string)($b['customer_phone'] ?? ''));
            if ($phone !== '' && strlen($phone) !== 10) throw new InvalidArgumentException('The mobile number has 10 digits');
        }
        $open = Appointment::minutesOf(Appointment::hhmm($court['open_time'] ?? null, Appointment::OPEN));
        $close = Appointment::minutesOf(Appointment::hhmm($court['close_time'] ?? null, Appointment::CLOSE), true);
        if (in_array((int)date('w', strtotime($date)), Appointment::closedList($court['closed_days'] ?? null), true)) throw new InvalidArgumentException('Closed on ' . date('l', strtotime($date)) . 's');
        $fee = 0;
        if ($urgent) {
            // As soon as possible: from now, within the business's arrival time.
            if ($date !== substr($now, 0, 10)) throw new InvalidArgumentException('Urgent visits are for today');
            $u = VisitCare::urgentNow($care['urgent'], $now, Appointment::hhmm($court['open_time'] ?? null, Appointment::OPEN), Appointment::hhmm($court['close_time'] ?? null, Appointment::CLOSE),
                Appointment::closedList($court['closed_days'] ?? null), false, [], 1);
            if ($u === null) throw new InvalidArgumentException($care['urgent'] === null ? 'They do not take urgent jobs' : 'They are not taking urgent jobs right now. Choose a window.');
            [$start, $end] = [$u['start'], $u['end']];
            $fee = (int)round($u['fee'] * 100);
        } else {
            $startMin = Appointment::minutesOf($from);
            if (($startMin - $open) % self::WINDOW_MINUTES !== 0 || $startMin < $open || $startMin + self::WINDOW_MINUTES > $close) {
                throw new InvalidArgumentException('Choose one of the windows shown');
            }
            [$start, $end] = Appointment::window($date, $startMin, self::WINDOW_MINUTES);
            if ($asTeam ? $end <= $now : $start < date('Y-m-d H:i:s', strtotime($now) + self::LEAD_MINUTES * 60)) {
                throw new InvalidArgumentException($asTeam ? 'That window has passed' : 'Choose a window starting at least an hour from now');
            }
        }
        // The urgent charge is listed with the jobs, so the bill shows it.
        $items = $fee > 0 ? array_merge($picked['items'], [['id' => 0, 'name' => 'Urgent visit', 'minutes' => 0, 'price' => $fee / 100]]) : $picked['items'];
        if (!SlotLock::hold($db, $courtId)) throw new DomainException('The calendar is busy. Try again.', 409);
        try {
            if (ServiceBooking::blocked($db, $courtId, "$date 00:00:00", date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00')) {
                throw new DomainException($asTeam ? 'You stopped taking bookings on this date' : 'Not taking bookings on this date', 409);
            }
            if (!$asTeam) {
                $stmt = $db->prepare("SELECT SUM(court_id = ?), COUNT(*) FROM bookings WHERE user_id = ? AND type = 'visit' AND status = 'confirmed' AND guest_name IS NULL AND end_time > ?");
                $stmt->execute([$courtId, (int)$user['id'], $now]);
                [$here, $all] = array_map('intval', $stmt->fetch(PDO::FETCH_NUM));
                if ($here >= self::MAX_AT_BUSINESS) throw new DomainException('You already have ' . self::MAX_AT_BUSINESS . ' visits coming up from them', 409);
                if ($all >= self::MAX_UPCOMING) throw new DomainException('You have ' . self::MAX_UPCOMING . ' visits coming up. Finish or cancel one first.', 409);
            }
            $team = ServiceBooking::team($db, $courtId);
            if (!$team) throw new DomainException('This business is not set up for visits yet', 409);
            if (ServiceBooking::peak(self::intervals($db, $courtId, $start, $end), $start, $end) >= max(1, (int)$team['capacity'])) {
                throw new DomainException($urgent ? 'Everyone is busy right now. Choose a window.' : ($asTeam ? 'This window is full' : 'That window just filled up. Choose another.'), 409);
            }
            $db->prepare("INSERT INTO bookings (user_id, court_id, sub_court_id, start_time, end_time, type, total_price, status, payment_status, collection_method,
                    guest_name, guest_phone, notes, event_type, items, venue_text, visit_lat, visit_lng, urgent, repeat_months)
                    VALUES (?, ?, ?, ?, ?, 'visit', ?, 'confirmed', 'pending', 'pay_at_venue', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
                ->execute([(int)$user['id'], $courtId, (int)$team['id'], $start, $end, ($picked['paise'] + $fee) / 100, $name, $phone !== '' ? $phone : null,
                    $note !== '' ? $note : null, mb_substr(Appointment::itemsLine($picked['items']), 0, 120), json_encode($items),
                    $where['address'], $where['lat'], $where['lng'], $urgent ? 1 : 0, $repeat]);
            $id = (int)$db->lastInsertId();
        } finally {
            SlotLock::release($db, $courtId);
        }
        if (!$asTeam) {
            self::tell($db, (int)$court['owner_id'], ($urgent ? 'URGENT visit now: ' : 'New visit: ') . Appointment::itemsLine($picked['items']),
                ($user['name'] ?? 'A customer') . ', ' . self::whenLine($start, $end) . ($where['km'] !== null ? " · {$where['km']} km" : ''), $courtId, $id);
        }
        return self::view(self::find($db, $id), $asTeam ? 'team' : 'customer');
    }

    /** "Wed 6 Jan, 9–11 AM". */
    public static function whenLine(string $start, string $end): string
    {
        $a = strtotime($start);
        $b = strtotime($end);
        $fmt = fn($t, $half) => date('i', $t) === '00' ? date('g', $t) . ($half ? ' ' . date('A', $t) : '') : date('g:i', $t) . ($half ? ' ' . date('A', $t) : '');
        $same = date('A', $a) === date('A', $b);
        return date('D j M', $a) . ', ' . $fmt($a, !$same) . '–' . $fmt($b, true);
    }

    public static function find(PDO $db, int $id): ?array
    {
        $stmt = $db->prepare("SELECT b.*, c.name AS place, c.owner_id, c.category, c.location, c.contact_phone, u.name AS user_name, u.phone AS user_phone
            FROM bookings b JOIN courts c ON c.id = b.court_id LEFT JOIN users u ON u.id = b.user_id WHERE b.id = ? AND b.type = 'visit'");
        $stmt->execute([$id]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    /** 'customer' for whoever booked in the app, 'team' for the business's team, else null. */
    public static function role(PDO $db, array $v, array $user): ?string
    {
        return Appointment::role($db, $v, $user);
    }

    /** Cancel: the customer free until the window starts, the business with a reason the customer is told. */
    public static function cancel(PDO $db, int $id, array $user, string $reason = ''): array
    {
        $v = self::find($db, $id);
        $role = $v ? self::role($db, $v, $user) : null;
        if (!$v || $role === null) throw new DomainException('Visit not found', 404);
        if ($v['status'] === 'cancelled') throw new DomainException('This visit is already cancelled', 409);
        if ($v['start_time'] <= DayBooking::now()) throw new DomainException('This visit window has started. Call them to change it.', 409);
        $reason = mb_substr(trim($reason), 0, 200);
        $upd = $db->prepare("UPDATE bookings SET status = 'cancelled' WHERE id = ? AND status = 'confirmed'");
        $upd->execute([$id]);
        if ($upd->rowCount() !== 1) throw new DomainException('This visit just changed. Reload it.', 409);
        $when = self::whenLine($v['start_time'], $v['end_time']);
        if ($role === 'customer') {
            self::tell($db, (int)$v['owner_id'], 'Visit cancelled', ($v['user_name'] ?? 'A customer') . " cancelled $when ({$v['event_type']}). The window has room again.", (int)$v['court_id'], $id);
        } elseif (($v['guest_name'] ?? null) === null) {
            self::tell($db, (int)$v['user_id'], $v['place'] . ' cancelled your visit', "$when, {$v['event_type']}" . ($reason !== '' ? ": $reason" : '. Book another window.'), (int)$v['court_id'], $id);
        }
        return self::view(self::find($db, $id), $role);
    }

    /** The business marks a visit: on the way and done from two hours before the window, no one home once it has started. */
    public static function mark(PDO $db, int $id, array $user, string $as): array
    {
        $v = self::find($db, $id);
        if (!$v || self::role($db, $v, $user) !== 'team') throw new DomainException('Visit not found', 404);
        if (!in_array($as, self::MARKS, true)) throw new InvalidArgumentException('Mark it on the way, done or no one home');
        if ($v['status'] !== 'confirmed') throw new DomainException('This visit is cancelled', 409);
        $now = DayBooking::now();
        if ($as === 'no_access' && $v['start_time'] > $now) throw new DomainException('Mark no one home once the window has started', 409);
        if ($as !== 'no_access' && strtotime($v['start_time']) - self::MARK_EARLY_MINUTES * 60 > strtotime($now)) throw new DomainException('Mark it on the day, from two hours before the window', 409);
        if ($as === 'on_the_way' && in_array($v['attendance'], ['done', 'no_access'], true)) throw new DomainException('This visit is already finished', 409);
        // Done means paid at the business: it counts in the owner's desk total from now. A payment already recorded keeps its time.
        $db->prepare("UPDATE bookings SET attendance = ?, collected_at = CASE WHEN collection_method IN ('cash', 'external_upi') THEN collected_at ELSE ? END WHERE id = ?")->execute([$as, $as === 'done' ? $now : null, $id]);
        // The customer hears when someone sets out; done and no one home are for the business's books.
        if ($as === 'on_the_way' && $v['attendance'] !== 'on_the_way' && ($v['guest_name'] ?? null) === null) {
            self::tell($db, (int)$v['user_id'], $v['place'] . ' is on the way', "For {$v['event_type']}. Keep your phone near you.", (int)$v['court_id'], $id);
        }
        return self::view(self::find($db, $id), 'team');
    }

    /** GET /places/:id/visits?date: the business's day, by window, with counts. */
    public static function day(PDO $db, array $court, string $date): array
    {
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date)) throw new InvalidArgumentException('Choose a date');
        $next = date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00';
        $stmt = $db->prepare("SELECT b.*, c.name AS place, c.owner_id, c.category, c.location, c.contact_phone, u.name AS user_name, u.phone AS user_phone
            FROM bookings b JOIN courts c ON c.id = b.court_id LEFT JOIN users u ON u.id = b.user_id
            WHERE b.court_id = ? AND b.type = 'visit' AND b.start_time >= ? AND b.start_time < ? ORDER BY b.start_time, b.id");
        $stmt->execute([(int)$court['id'], "$date 00:00:00", $next]);
        $rows = array_map(fn($v) => self::view($v, 'team'), $stmt->fetchAll(PDO::FETCH_ASSOC));
        $live = array_filter($rows, fn($r) => $r['status'] === 'confirmed');
        $base = Appointment::day($db, $court, $date);
        return [
            'date' => $date, 'visits' => $rows,
            'count' => count($live), 'total' => array_sum(array_column($live, 'total')),
            'done' => count(array_filter($live, fn($r) => $r['attendance'] === 'done')),
            'closed' => $base['closed'], 'blocked' => $base['blocked'], 'block_id' => $base['block_id'],
        ];
    }

    /** GET /visits/mine: the customer's visits, coming up first. */
    public static function mine(PDO $db, array $user): array
    {
        $now = DayBooking::now();
        $stmt = $db->prepare("SELECT b.*, c.name AS place, c.owner_id, c.category, c.location, c.contact_phone, NULL AS user_name, NULL AS user_phone
            FROM bookings b JOIN courts c ON c.id = b.court_id
            WHERE b.user_id = ? AND b.type = 'visit' AND b.guest_name IS NULL ORDER BY b.start_time DESC LIMIT 100");
        $stmt->execute([(int)$user['id']]);
        $rows = array_map(fn($v) => self::view($v, 'customer'), $stmt->fetchAll(PDO::FETCH_ASSOC));
        $upcoming = array_values(array_filter($rows, fn($r) => $r['status'] === 'confirmed' && $r['end'] > $now));
        usort($upcoming, fn($x, $y) => strcmp($x['start'], $y['start']));
        return ['upcoming' => $upcoming, 'past' => array_values(array_filter($rows, fn($r) => !($r['status'] === 'confirmed' && $r['end'] > $now)))];
    }

    /**
     * What the apps show for one visit. The address and spot are the customer's own; the team
     * sees them for its visits, with who booked and their number.
     */
    public static function view(array $v, string $role): array
    {
        $now = DayBooking::now();
        $out = [
            'id' => (int)$v['id'], 'place_id' => (int)$v['court_id'], 'place' => $v['place'], 'category' => $v['category'],
            'start' => $v['start_time'], 'end' => $v['end_time'], 'window' => self::whenLine($v['start_time'], $v['end_time']),
            'items' => json_decode((string)($v['items'] ?? ''), true) ?: [], 'services' => (string)$v['event_type'], 'total' => (float)$v['total_price'],
            'status' => $v['status'], 'attendance' => $v['attendance'], 'note' => $v['notes'], 'pay' => 'after_work',
            'address' => $v['venue_text'], 'lat' => $v['visit_lat'] !== null ? (float)$v['visit_lat'] : null, 'lng' => $v['visit_lng'] !== null ? (float)$v['visit_lng'] : null,
            'can_cancel' => $v['status'] === 'confirmed' && $v['start_time'] > $now,
            'contact_phone' => $v['contact_phone'], 'created_at' => $v['created_at'],
            // As soon as possible today; and every 3 or 6 months, with the next one due.
            'urgent' => (int)($v['urgent'] ?? 0) === 1,
            'repeat_months' => ($v['repeat_months'] ?? null) !== null ? (int)$v['repeat_months'] : null,
            'next_due' => ($v['repeat_months'] ?? null) !== null && $v['status'] === 'confirmed' ? VisitCare::nextDue($v['start_time'], (int)$v['repeat_months']) : null,
        ] + PlaceLook::of(Database::getConnection(), (int)$v['court_id']);
        if ($role === 'team') {
            $byPhone = ($v['guest_name'] ?? null) !== null;
            $out['source'] = $byPhone ? 'business' : 'app';
            $out['customer'] = ['name' => $byPhone ? $v['guest_name'] : $v['user_name'], 'phone' => $byPhone ? $v['guest_phone'] : $v['user_phone']];
        }
        return $out;
    }

    /** One reminder, about two hours before the window: run hourly; each visit is reminded once. */
    public static function reminders(PDO $db, string $now): int
    {
        $stmt = $db->prepare("SELECT b.id, b.user_id, b.court_id, b.start_time, b.end_time, b.event_type, c.name AS place FROM bookings b JOIN courts c ON c.id = b.court_id
            WHERE b.type = 'visit' AND b.status = 'confirmed' AND b.guest_name IS NULL AND b.start_time > ? AND b.start_time <= ?");
        $stmt->execute([date('Y-m-d H:i:s', strtotime($now) + 3600), date('Y-m-d H:i:s', strtotime($now) + 7200)]);
        $n = 0;
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $v) {
            // "Cool Air AC Care comes 2–4 PM": the window without the day, which is today.
            $window = explode(', ', self::whenLine($v['start_time'], $v['end_time']), 2)[1];
            $sent = Notify::once($db, (int)$v['user_id'], 'visit', "{$v['place']} comes $window",
                "{$v['event_type']}. Pay after the work.", (int)$v['court_id'], "visit-reminder:{$v['id']}", ['visit_id' => (string)$v['id']]);
            if ($sent) $n++;
        }
        return $n;
    }

    private static function tell(PDO $db, int $userId, string $title, string $body, int $courtId, int $id): void
    {
        try {
            Notify::row($db, $userId, 'visit', $title, $body, $courtId, ['visit_id' => (string)$id]);
            Push::sendToUser($userId, $title, $body, ['type' => 'visit', 'court_id' => (string)$courtId, 'visit_id' => (string)$id]);
        } catch (Throwable $e) {
            error_log('visit notification failed: ' . $e->getMessage());
        }
    }
}
