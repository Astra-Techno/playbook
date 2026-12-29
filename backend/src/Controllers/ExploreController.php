<?php

require_once __DIR__ . '/../BusinessCategory.php';
require_once __DIR__ . '/../VenuePublicationPolicy.php';
require_once __DIR__ . '/../DayBooking.php';
require_once __DIR__ . '/../DayBookingMoney.php';
require_once __DIR__ . '/../ClassBatch.php';
require_once __DIR__ . '/../Models/Court.php';
require_once __DIR__ . '/PlacesController.php';
require_once __DIR__ . '/../Appointment.php';
require_once __DIR__ . '/../Visit.php';
require_once __DIR__ . '/../ServiceBooking.php';
require_once __DIR__ . '/../HomeCards.php';

/**
 * The customer app's Home: which sections have businesses near the customer, and what is
 * coming up for them.
 *
 *   GET /explore/sections?lat&lng   every section, in menu order: [{key, label, label_ta, count, unlisted,
 *                                   kinds: [{key, label, label_ta, count}]}]. count and kinds: businesses
 *                                   on KoCourt near the customer; unlisted: places found on Google Maps
 *                                   near them that are not on KoCourt yet (from what is stored).
 *   GET /explore/near?lat&lng       Home's rows across every kind of business near the customer:
 *                                   popular: the best rated and nearest, at most 2 a section
 *                                   free_now: places and services with room today, soonest first
 *                                   Each: {id, name, category, kind, kind_ta, section, location, distance_km,
 *                                   image_url, rating, reviews, from_price, unit, page (court|place), free}
 *   GET /explore/upcoming           (signed in) bookings still to come, with balances due, and
 *                                   quotes to pay: [{kind, ...}]
 *   GET /explore/again              (signed in) "Book again": {again: Discovery::again() or null}
 *   GET /explore/home?lat&lng       the rest of Home: banners and collections (set by admins; each
 *                                   collection with how many places near the customer it holds),
 *                                   trending: the most booked this week, top_rated: the best liked.
 *                                   Cards as above, with booked_week.
 */
class ExploreController
{
    /** How far a court or a place counts as near. A service uses the distance it travels instead. */
    public const NEAR_KM = 50;

    /** The order of the menu: what most customers come for first. */
    public const ORDER = ['sports', 'venues', 'events', 'vehicles', 'home', 'repairs', 'beauty', 'health', 'learning', 'everyday', 'pets'];

    private const UPCOMING_MAX = 8;

    public function handle(array $seg): void
    {
        header('Content-Type: application/json');
        if ($_SERVER['REQUEST_METHOD'] !== 'GET') { $this->out(405, ['message' => 'Method not allowed']); return; }
        $db = Database::getConnection();
        $what = $seg[1] ?? '';
        if ($what === 'sections') { $this->out(200, ['sections' => self::sections($db, self::coord($_GET['lat'] ?? null), self::coord($_GET['lng'] ?? null))]); return; }
        if ($what === 'near') {
            // ?section=: one section's landing (Halls, Beauty…); ?day=today|tomorrow|weekend: which day "free" means.
            $section = in_array($_GET['section'] ?? '', self::ORDER, true) ? (string)$_GET['section'] : null;
            $now = DayBooking::now();
            $this->out(200, self::near_rows($db, self::coord($_GET['lat'] ?? null), self::coord($_GET['lng'] ?? null), $now, $section, self::aheadDays((string)($_GET['day'] ?? 'today'), $now)));
            return;
        }
        if ($what === 'home') {
            $this->out(200, self::home($db, self::coord($_GET['lat'] ?? null), self::coord($_GET['lng'] ?? null), DayBooking::now()));
            return;
        }
        if ($what === 'again') {
            // "Book again": the customer's weekly habit at a sports place, when it is free.
            require_once __DIR__ . '/../Discovery.php';
            $user = Auth::require();
            $this->out(200, ['again' => Discovery::again($db, (int)$user['id'], DayBooking::now())]);
            return;
        }
        if ($what === 'upcoming') { $user = Auth::require(); $this->out(200, ['items' => self::upcoming($db, (int)$user['id'], DayBooking::now())]); return; }
        $this->out(404, ['message' => 'Not found']);
    }

    private static function coord($v): ?float
    {
        return is_numeric($v) ? (float)$v : null;
    }

    /**
     * Every section. Each has its businesses on KoCourt near ($lat, $lng) (all of them when no
     * location is known), and the count of Google Maps places near them that are not on KoCourt.
     * A section with neither still shows: its landing searches Google the first time it opens.
     */
    public static function sections(PDO $db, ?float $lat, ?float $lng): array
    {
        $bookable = array_values(array_filter(array_keys(BusinessCategory::ALL), [BusinessCategory::class, 'bookable']));
        $counts = [];
        // Courts booked by the hour: every live venue whose kind is a sport.
        $stmt = $db->query('SELECT c.category, c.lat, c.lng FROM courts c WHERE ' . VenuePublicationPolicy::visibleSql('c') . ' AND ' . Court::hourlyOnlySql('c'));
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) {
            if (self::near($lat, $lng, $r, self::NEAR_KM)) $counts['sports'] = ($counts['sports'] ?? 0) + 1;
        }
        // Places and services: set up (a booking profile) and live, within reach.
        $others = array_values(array_filter($bookable, fn($k) => BusinessCategory::model($k) !== BusinessCategory::SLOT));
        if ($others) {
            $in = implode(',', array_fill(0, count($others), '?'));
            $stmt = $db->prepare("SELECT c.category, c.lat, c.lng, p.service_area_km FROM courts c JOIN booking_profiles p ON p.court_id = c.id
                WHERE c.category IN ($in) AND " . VenuePublicationPolicy::visibleSql('c'));
            $stmt->execute($others);
            foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) {
                $reach = $r['service_area_km'] !== null ? (int)$r['service_area_km'] : self::NEAR_KM;
                if (!self::near($lat, $lng, $r, $reach)) continue;
                $counts[$r['category']] = ($counts[$r['category']] ?? 0) + 1;
            }
        }
        $unlisted = $lat !== null && $lng !== null ? PlacesController::countsNear($db, $lat, $lng) : [];
        $sections = [];
        foreach (self::ORDER as $sector) {
            $sections[$sector] = ['key' => $sector, 'label' => BusinessCategory::label($sector, 'en', 'sector'), 'label_ta' => BusinessCategory::label($sector, 'ta', 'sector'),
                'count' => 0, 'unlisted' => $unlisted[$sector] ?? 0, 'kinds' => []];
        }
        foreach ($counts as $kind => $n) {
            $sector = BusinessCategory::ALL[$kind]['sector'] ?? 'sports';
            if (!isset($sections[$sector])) continue;
            $sections[$sector]['count'] += $n;
            $sections[$sector]['kinds'][] = ['key' => $kind, 'label' => BusinessCategory::label($kind), 'label_ta' => BusinessCategory::label($kind, 'ta'), 'count' => $n,
                'icon' => BusinessCategory::ALL[$kind]['icon'] ?? null];
        }
        $kindOrder = array_flip(array_keys(BusinessCategory::ALL));
        foreach ($sections as &$s) usort($s['kinds'], fn($a, $b) => ($kindOrder[$a['key']] ?? 999) <=> ($kindOrder[$b['key']] ?? 999));
        unset($s);
        return array_values($sections);
    }

    private const POPULAR_MAX = 8;
    private const POPULAR_PER_SECTION = 2;
    private const FREE_MAX = 8;
    /** How many of the nearest are checked for room today (each check reads its diary). */
    private const FREE_CHECK = 30;

    /** Every business near the customer that they can book, nearest first, with its card details. */
    public static function candidates(PDO $db, ?float $lat, ?float $lng): array
    {
        $rows = [];
        $photo = Court::photoSql('c');
        $rating = "(SELECT AVG(r.rating) FROM reviews r WHERE r.court_id = c.id) AS rating, (SELECT COUNT(*) FROM reviews r WHERE r.court_id = c.id) AS reviews";
        $stmt = $db->query("SELECT c.id, c.name, c.category, c.location, c.lat, c.lng, $photo AS image_url,
                c.hourly_rate AS from_price, NULL AS service_area_km, $rating
            FROM courts c WHERE " . VenuePublicationPolicy::visibleSql('c') . ' AND ' . Court::hourlyOnlySql('c'));
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) { $r['page'] = 'court'; $rows[] = $r; }
        $others = array_values(array_filter(array_keys(BusinessCategory::ALL),
            fn($k) => BusinessCategory::bookable($k) && BusinessCategory::model($k) !== BusinessCategory::SLOT));
        if ($others) {
            $in = implode(',', array_fill(0, count($others), '?'));
            $stmt = $db->prepare("SELECT c.id, c.name, c.category, c.location, c.lat, c.lng, $photo AS image_url,
                    COALESCE((SELECT MIN(s.price) FROM hall_sessions s WHERE s.court_id = c.id AND s.active = 1),
                             (SELECT MIN(a.price_paise) / 100 FROM appointment_services a WHERE a.court_id = c.id AND a.active = 1),
                             (SELECT MIN(cb.fee_paise) / 100 FROM class_batches cb WHERE cb.court_id = c.id AND cb.status = 'open'),
                             p.price_from_paise / 100) AS from_price,
                    p.service_area_km, $rating, p.closed_days, c.open_time, c.close_time
                FROM courts c JOIN booking_profiles p ON p.court_id = c.id
                WHERE c.category IN ($in) AND " . VenuePublicationPolicy::visibleSql('c'));
            $stmt->execute($others);
            foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) { $r['page'] = 'place'; $rows[] = $r; }
        }
        $booked = self::bookedThisWeek($db, DayBooking::now());
        $out = [];
        foreach ($rows as $r) {
            $isSports = $r['page'] === 'court';
            $kind = $isSports ? 'sports' : (string)$r['category'];
            $reach = $r['service_area_km'] !== null ? (int)$r['service_area_km'] : (Visit::isVisit($kind) ? Visit::DEFAULT_AREA_KM : self::NEAR_KM);
            if (!self::near($lat, $lng, $r, $reach)) continue;
            $model = $isSports ? BusinessCategory::SLOT : BusinessCategory::model($kind);
            $unit = match (true) {
                $isSports => 'hour',
                ClassBatch::isClass($kind) => 'month',
                Visit::isVisit($kind) => 'visit',
                Appointment::isAppointment($kind) => 'from',
                $model === BusinessCategory::SESSION => 'session',
                default => 'job',
            };
            $out[] = [
                'id' => (int)$r['id'], 'name' => $r['name'], 'category' => $isSports ? ($r['category'] ?: 'sports') : $kind,
                'kind' => $isSports ? ($r['category'] ? BusinessCategory::label((string)$r['category']) : 'Sports') : BusinessCategory::label($kind),
                'kind_ta' => $isSports ? ($r['category'] ? BusinessCategory::label((string)$r['category'], 'ta') : BusinessCategory::label('sports', 'ta', 'sector')) : BusinessCategory::label($kind, 'ta'),
                'section' => $isSports ? 'sports' : (BusinessCategory::ALL[$kind]['sector'] ?? 'everyday'),
                'location' => $r['location'],
                'distance_km' => $lat !== null && $lng !== null && is_numeric($r['lat']) && is_numeric($r['lng']) ? round(self::km($lat, $lng, (float)$r['lat'], (float)$r['lng']), 1) : null,
                'image_url' => Court::photoUrl($r['image_url']),
                'rating' => $r['rating'] !== null ? round((float)$r['rating'], 1) : null,
                'reviews' => (int)$r['reviews'],
                'from_price' => $r['from_price'] !== null && (float)$r['from_price'] > 0 ? (float)$r['from_price'] : null,
                'unit' => $unit, 'page' => $r['page'], 'free' => null,
                'booked_week' => $booked[(int)$r['id']] ?? 0,
                '_row' => $r,
            ];
        }
        usort($out, fn($a, $b) => ($a['distance_km'] ?? INF) <=> ($b['distance_km'] ?? INF) ?: $a['id'] <=> $b['id']);
        return $out;
    }

    /** Days from today for a landing's "free" chips: today 0, tomorrow 1, this weekend the coming Saturday (0 on a weekend). */
    public static function aheadDays(string $day, string $now): int
    {
        if ($day === 'tomorrow') return 1;
        if ($day !== 'weekend') return 0;
        $weekday = (int)date('N', strtotime(substr($now, 0, 10)));
        return $weekday >= 6 ? 0 : 6 - $weekday;
    }

    /**
     * GET /explore/near: popular and free today, across every section, or within one
     * $section (its landing page) and free $ahead days on.
     */
    public static function near_rows(PDO $db, ?float $lat, ?float $lng, string $now, ?string $section = null, int $ahead = 0): array
    {
        $all = self::candidates($db, $lat, $lng);
        if ($section !== null) $all = array_values(array_filter($all, fn($r) => $r['section'] === $section));
        // Popular: rated well by many, then near; across sections a few from each so one kind does not fill the row.
        $ranked = $all;
        usort($ranked, fn($a, $b) => self::score($b) <=> self::score($a) ?: ($a['distance_km'] ?? INF) <=> ($b['distance_km'] ?? INF));
        $popular = $section !== null ? array_slice($ranked, 0, self::POPULAR_MAX) : self::fewEach($ranked, self::POPULAR_MAX);
        // Free now: the nearest that still have room today. Sports courts are left to the apps,
        // which already show each court's free hours.
        $free = [];
        foreach (array_slice(self::takeTurns(array_values(array_filter($all, fn($r) => $r['page'] === 'place'))), 0, self::FREE_CHECK) as $r) {
            // Today, after closing time: the first room tomorrow.
            $f = self::freeToday($db, $r, $now, $ahead) ?? ($ahead === 0 ? self::freeToday($db, $r, $now, 1) : null);
            if ($f === null) continue;
            $r['free'] = $f;
            $free[] = $r;
        }
        usort($free, fn($a, $b) => $a['free']['day'] <=> $b['free']['day'] ?: strcmp($a['free']['at'] ?? '99:99', $b['free']['at'] ?? '99:99') ?: ($a['distance_km'] ?? INF) <=> ($b['distance_km'] ?? INF));
        $clean = fn($rows) => array_values(array_map(function ($r) { unset($r['_row']); return $r; }, $rows));
        $free = $section !== null ? array_slice($free, 0, self::FREE_MAX) : self::fewEach($free, self::FREE_MAX);
        return ['popular' => $clean($popular), 'free_now' => $clean($free)];
    }

    private const TRENDING_MAX = 8;
    private const TOP_RATED_MAX = 5;

    /** Bookings made in the 7 days to $now for each business (a day booking of several days counts once). */
    public static function bookedThisWeek(PDO $db, string $now): array
    {
        $s = $db->prepare("SELECT court_id, COUNT(DISTINCT COALESCE(booking_group, CONCAT('b', id))) AS n FROM bookings
            WHERE created_at >= ? AND status <> 'cancelled' GROUP BY court_id");
        $s->execute([date('Y-m-d H:i:s', strtotime($now) - 7 * 86400)]);
        $out = [];
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) $out[(int)$r['court_id']] = (int)$r['n'];
        return $out;
    }

    /** GET /explore/home: banners, collections with their counts near the customer, trending and top rated. */
    public static function home(PDO $db, ?float $lat, ?float $lng, string $now): array
    {
        $all = self::candidates($db, $lat, $lng);
        $cards = HomeCards::live($db, substr($now, 0, 10));
        $collections = array_map(function ($c) use ($all) {
            $c['count'] = count(array_filter($all, fn($r) => $r['section'] === $c['section'] && ($c['kind'] === null || $r['category'] === $c['kind'])));
            return $c;
        }, $cards['collection']);
        $clean = fn($rows) => array_values(array_map(function ($r) { unset($r['_row']); return $r; }, $rows));
        return [
            'banners' => $cards['banner'],
            'collections' => $collections,
            'trending' => $clean(self::trending($all)),
            'top_rated' => $clean(self::topRated($all)),
        ];
    }

    /** Booked most this week, then better liked, then nearer; a few from each section. */
    public static function trending(array $rows): array
    {
        $rows = array_values(array_filter($rows, fn($r) => $r['booked_week'] > 0));
        usort($rows, fn($a, $b) => $b['booked_week'] <=> $a['booked_week'] ?: self::score($b) <=> self::score($a) ?: ($a['distance_km'] ?? INF) <=> ($b['distance_km'] ?? INF));
        return self::fewEach($rows, self::TRENDING_MAX);
    }

    /** The best liked with at least one review, by rating weighted by how many reviewed, then nearer. */
    public static function topRated(array $rows): array
    {
        $rows = array_values(array_filter($rows, fn($r) => $r['rating'] !== null && $r['reviews'] > 0));
        usort($rows, fn($a, $b) => self::score($b) <=> self::score($a) ?: $b['reviews'] <=> $a['reviews'] ?: ($a['distance_km'] ?? INF) <=> ($b['distance_km'] ?? INF));
        return array_slice($rows, 0, self::TOP_RATED_MAX);
    }

    /** The first $max rows in order, at most POPULAR_PER_SECTION from one section, so one kind does not fill a row. */
    public static function fewEach(array $rows, int $max): array
    {
        $out = [];
        $per = [];
        foreach ($rows as $r) {
            if (($per[$r['section']] ?? 0) >= self::POPULAR_PER_SECTION) continue;
            $per[$r['section']] = ($per[$r['section']] ?? 0) + 1;
            $out[] = $r;
            if (count($out) >= $max) break;
        }
        return $out;
    }

    /** The rows with the sections taking turns (the first of each, then the second…), each section's in order. */
    public static function takeTurns(array $rows): array
    {
        $by = [];
        foreach ($rows as $r) $by[$r['section']][] = $r;
        $out = [];
        for ($i = 0; count($out) < count($rows); $i++) {
            foreach ($by as $list) if (isset($list[$i])) $out[] = $list[$i];
        }
        return $out;
    }

    /** Liked by many: the rating counts more as reviews add up; a place with none scores 0. */
    public static function score(array $r): float
    {
        return $r['rating'] === null ? 0.0 : $r['rating'] * min(1.0, 0.4 + $r['reviews'] / 10);
    }

    /**
     * Room today, or $ahead days on: {day: 0 today | 1 tomorrow, at: 'HH:MM'} the first time a salon, clinic or service can take a customer
     * (for a home visit, the start of the first window), {at: null} for a hall or service free
     * today, or null when it is full, closed or has nothing set up to book.
     */
    public static function freeToday(PDO $db, array $card, string $now, int $ahead = 0): ?array
    {
        $kind = $card['category'];
        $court = $card['_row'];
        $today = date('Y-m-d', strtotime(substr($now, 0, 10) . " +$ahead day"));
        $room = fn(?string $at) => ['day' => $ahead, 'at' => $at];
        try {
            if (Appointment::isAppointment($kind) || Visit::isVisit($kind)) {
                $menu = array_values(array_filter(Appointment::menu($db, (int)$court['id']), fn($m) => !empty($m['active'])));
                if (!$menu) return null;
                usort($menu, fn($a, $b) => (int)$a['minutes'] <=> (int)$b['minutes']);
                $ids = [(int)$menu[0]['id']];
                if (Appointment::isAppointment($kind)) {
                    $slots = Appointment::slots($db, $court, $today, $ids, $now);
                    foreach ($slots['times'] as $t) if (!empty($t['free'])) return $room($t['time']);
                    return null;
                }
                $slots = Visit::slots($db, $court, $today, $ids, $now);
                foreach ($slots['windows'] as $w) if (!empty($w['free'])) return $room($w['from']);
                return null;
            }
            if (ClassBatch::isClass($kind)) return null;
            if (ServiceBooking::isService($kind)) {
                $left = ServiceBooking::days($db, (int)$court['id'], $today, $today, $now)[0]['left'] ?? 0;
                return $left > 0 ? $room(null) : null;
            }
            $stmt = $db->prepare('SELECT id FROM sub_courts WHERE court_id = ?');
            $stmt->execute([(int)$court['id']]);
            foreach (array_map('intval', $stmt->fetchAll(PDO::FETCH_COLUMN)) ?: [null] as $space) {
                $day = DayBooking::days($today, $today, DayBooking::load($db, (int)$court['id'], $space, $today, $today, $now), $now);
                if (($day[0]['free'] ?? 0) > 0) return $room(null);
            }
        } catch (InvalidArgumentException $e) {
            return null;
        }
        return null;
    }

    /** True when the business is within $km, or when either side has no location. */
    public static function near(?float $lat, ?float $lng, array $row, int $km): bool
    {
        if ($lat === null || $lng === null || !is_numeric($row['lat'] ?? null) || !is_numeric($row['lng'] ?? null)) return true;
        return self::km($lat, $lng, (float)$row['lat'], (float)$row['lng']) <= $km;
    }

    public static function km(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);
        $a = sin($dLat / 2) ** 2 + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;
        return 6371 * 2 * asin(min(1, sqrt($a)));
    }

    /**
     * What is coming up for a customer, soonest first:
     *   booking   a court booking         {booking_id, venue, court_id, start, end}
     *   day       a hall or service order  {payment_id (null when entered at the desk), venue, court_id, category, model,
     *             start, end, sessions, event_type, balance: {installment_id, amount, due_at} while one is due, or null}
     *   quote     a price to pay           {enquiry_id, venue, court_id, price, expires_at, start}
     *   appointment  at a salon, garage…    {appointment_id, venue, court_id, category, start, end, services, total}
     *   visit     a home service coming   {visit_id, venue, court_id, category, start, end (the arrival window), services, total, attendance}
     *   class     a class today or tomorrow, or a fee due within 2 days or late
     *                                     {student_id, venue, court_id, category, batch, student, start, end (the next class), fee, due_on, fee_state}
     * Things to act on (a quote, a balance due within 7 days) come before the rest.
     */
    public static function upcoming(PDO $db, int $userId, string $now): array
    {
        $items = [];
        $stmt = $db->prepare("SELECT b.id, b.type, b.payment_id, b.court_id, b.start_time, b.end_time, b.event_type, b.total_price, b.guest_name, b.attendance, c.name AS venue, c.category
            FROM bookings b JOIN courts c ON c.id = b.court_id
            WHERE b.user_id = ? AND b.status = 'confirmed' AND b.end_time > ? ORDER BY b.start_time LIMIT 60");
        $stmt->execute([$userId, $now]);
        $orders = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $b) {
            if ($b['type'] === 'appointment') {
                // A business's own phone or walk-in booking is not the business owner's appointment.
                if ($b['guest_name'] !== null) continue;
                $items[] = ['kind' => 'appointment', 'appointment_id' => (int)$b['id'], 'venue' => $b['venue'], 'court_id' => (int)$b['court_id'], 'category' => $b['category'],
                    'start' => $b['start_time'], 'end' => $b['end_time'], 'services' => $b['event_type'], 'total' => (float)$b['total_price']];
                continue;
            }
            if ($b['type'] === 'visit') {
                // A business's own phone booking is not the owner's visit; a finished one is not coming.
                if ($b['guest_name'] !== null || in_array($b['attendance'], ['done', 'no_access'], true)) continue;
                $items[] = ['kind' => 'visit', 'visit_id' => (int)$b['id'], 'venue' => $b['venue'], 'court_id' => (int)$b['court_id'], 'category' => $b['category'],
                    'start' => $b['start_time'], 'end' => $b['end_time'], 'services' => $b['event_type'], 'total' => (float)$b['total_price'], 'attendance' => $b['attendance']];
                continue;
            }
            if ($b['type'] === 'day') {
                // One order of many sessions or dates is one item; one entered without a payment stands alone.
                $key = $b['payment_id'] ? (int)$b['payment_id'] : 'b' . $b['id'];
                if (isset($orders[$key])) { $orders[$key]['sessions']++; $orders[$key]['end'] = max($orders[$key]['end'], $b['end_time']); continue; }
                $orders[$key] = ['kind' => 'day', 'payment_id' => $b['payment_id'] ? (int)$b['payment_id'] : null, 'venue' => $b['venue'], 'court_id' => (int)$b['court_id'], 'category' => $b['category'],
                    'model' => BusinessCategory::model($b['category']), 'start' => $b['start_time'], 'end' => $b['end_time'], 'sessions' => 1, 'event_type' => $b['event_type'], 'balance' => null];
                continue;
            }
            $items[] = ['kind' => 'booking', 'booking_id' => (int)$b['id'], 'venue' => $b['venue'], 'court_id' => (int)$b['court_id'], 'start' => $b['start_time'], 'end' => $b['end_time']];
        }
        // Quotes waiting for the customer to pay the advance.
        $stmt = $db->prepare("SELECT e.id, e.court_id, e.quote_paise, e.quote_expires_at, e.ranges, c.name AS venue
            FROM hall_enquiries e JOIN courts c ON c.id = e.court_id
            WHERE e.user_id = ? AND e.status = 'quoted' AND e.quote_expires_at > ?");
        $stmt->execute([$userId, $now]);
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $e) {
            $ranges = json_decode((string)$e['ranges'], true) ?: [];
            $first = $ranges[0]['date'] ?? null;
            $items[] = ['kind' => 'quote', 'enquiry_id' => (int)$e['id'], 'court_id' => (int)$e['court_id'], 'venue' => $e['venue'],
                'price' => $e['quote_paise'] !== null ? (int)$e['quote_paise'] / 100 : null, 'expires_at' => $e['quote_expires_at'], 'start' => $first ? "$first 00:00:00" : null];
        }
        // Balances still to pay on orders that are still ahead.
        $stmt = $db->prepare("SELECT i.id, i.booking_group, i.amount_paise, i.due_at, MIN(b.start_time) AS start, MAX(b.payment_id) AS payment_id, MAX(c.name) AS venue
            FROM booking_installments i JOIN bookings b ON b.booking_group = i.booking_group AND b.status = 'confirmed' JOIN courts c ON c.id = b.court_id
            WHERE b.user_id = ? AND i.kind = 'balance' AND i.status = 'due'
            GROUP BY i.id, i.booking_group, i.amount_paise, i.due_at HAVING MAX(b.end_time) > ?");
        $stmt->execute([$userId, $now]);
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $i) {
            // The balance rides on its order's card.
            $key = (int)$i['payment_id'];
            if (!isset($orders[$key])) continue;
            $orders[$key]['balance'] = ['installment_id' => (int)$i['id'], 'amount' => (int)$i['amount_paise'] / 100, 'due_at' => $i['due_at']];
        }
        $items = array_merge($items, array_values($orders));
        // Classes: the next one when it is today or tomorrow, or a fee to pay soon.
        $today = substr($now, 0, 10);
        $dayAfter = date('Y-m-d', strtotime("$today +2 days"));
        foreach (ClassBatch::mine($db, ['id' => $userId])['active'] as $s) {
            $feeSoon = $s['fee'] > 0 && in_array($s['fee_state'], ['first', 'due', 'overdue'], true) && $s['due_on'] <= $dayAfter;
            if (!$feeSoon && $s['next']['start'] >= "$dayAfter 00:00:00") continue;
            $items[] = ['kind' => 'class', 'student_id' => $s['id'], 'venue' => $s['place'], 'court_id' => $s['place_id'], 'category' => $s['category'],
                'batch' => $s['batch'], 'student' => $s['student'], 'start' => $s['next']['start'], 'end' => $s['next']['end'],
                'fee' => $s['fee'], 'due_on' => $feeSoon ? $s['due_on'] : null, 'fee_state' => $s['fee_state']];
        }
        $soon = date('Y-m-d H:i:s', strtotime($now . ' +7 days'));
        // To act on first: a quote to pay, a balance due within a week (or overdue).
        $act = fn($x) => $x['kind'] === 'quote' || ($x['kind'] === 'class' && $x['due_on'] !== null && $x['due_on'] <= $today) || ($x['kind'] === 'day' && $x['balance'] && $x['balance']['due_at'] !== null && $x['balance']['due_at'] <= $soon) ? 0 : 1;
        usort($items, fn($a, $b) => $act($a) <=> $act($b) ?: strcmp((string)($a['start'] ?? '9'), (string)($b['start'] ?? '9')));
        return array_slice($items, 0, self::UPCOMING_MAX);
    }

    private function out(int $code, array $body): void
    {
        http_response_code($code);
        echo json_encode($body);
    }
}
