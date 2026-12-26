<?php

require_once __DIR__ . '/../BusinessCategory.php';
require_once __DIR__ . '/../VenuePublicationPolicy.php';
require_once __DIR__ . '/../DayBooking.php';
require_once __DIR__ . '/../DayBookingMoney.php';
require_once __DIR__ . '/../ClassBatch.php';
require_once __DIR__ . '/../Models/Court.php';
require_once __DIR__ . '/PlacesController.php';

/**
 * The customer app's Home: which sections have businesses near the customer, and what is
 * coming up for them.
 *
 *   GET /explore/sections?lat&lng   every section, in menu order: [{key, label, label_ta, count, unlisted,
 *                                   kinds: [{key, label, label_ta, count}]}]. count and kinds: businesses
 *                                   on KoCourt near the customer; unlisted: places found on Google Maps
 *                                   near them that are not on KoCourt yet (from what is stored).
 *   GET /explore/upcoming           (signed in) bookings still to come, with balances due, and
 *                                   quotes to pay: [{kind, ...}]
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
            $sections[$sector]['kinds'][] = ['key' => $kind, 'label' => BusinessCategory::label($kind), 'label_ta' => BusinessCategory::label($kind, 'ta'), 'count' => $n];
        }
        $kindOrder = array_flip(array_keys(BusinessCategory::ALL));
        foreach ($sections as &$s) usort($s['kinds'], fn($a, $b) => ($kindOrder[$a['key']] ?? 999) <=> ($kindOrder[$b['key']] ?? 999));
        unset($s);
        return array_values($sections);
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
