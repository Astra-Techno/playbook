<?php

require_once __DIR__ . '/../PlaceLook.php';
require_once __DIR__ . '/../DayBooking.php';
require_once __DIR__ . '/../Models/Court.php';
require_once __DIR__ . '/../VenuePublicationPolicy.php';
require_once __DIR__ . '/../DayBookingMoney.php';
require_once __DIR__ . '/../StaffAccess.php';
require_once __DIR__ . '/../BusinessCategory.php';
require_once __DIR__ . '/../ServiceBooking.php';
require_once __DIR__ . '/../Appointment.php';
require_once __DIR__ . '/../Visit.php';
require_once __DIR__ . '/../ClassBatch.php';
require_once __DIR__ . '/../PlaceSummary.php';
require_once __DIR__ . '/ExploreController.php';

/**
 * Places booked by the session (halls, farm houses, studios…) and businesses priced per job
 * (caterers, decorators, photographers…): BusinessCategory models 'session' and 'quote'.
 * One set of endpoints for all of them; the category only changes labels, details and
 * filters, and a service's calendar is by date, not by session. Only places players can see are served; a sports venue or a
 * hidden place reads as not found.
 *
 *   GET /places/categories                 every kind of business, its booking model and details
 *   GET /places?category&lat&lng&date&guests&<detail filters>   places to book
 *   GET /places/:id                        profile, spaces, sessions
 *   GET /places/:id/calendar?month&sub_court_id   status and price per date and session;
 *                                          for a service, status and events still open per date
 *   GET /places/orders/:paymentId          a booking: sessions, advance, balance (booker, venue)
 *   POST /places/installments/:id/collect  the venue records a balance paid at the venue {method}
 */
class PlaceController
{
    private const MAX_LIST = 50;
    /** How many cards say when they are next free (each check reads a diary). */
    private const FREE_CHECK = 20;

    public function handle(array $seg): void
    {
        header('Content-Type: application/json');
        $db = Database::getConnection();
        $ref = isset($seg[2]) && ctype_digit((string)$seg[2]) ? (int)$seg[2] : 0;
        if (($seg[1] ?? '') === 'orders' && $_SERVER['REQUEST_METHOD'] === 'GET') { $this->order($db, Auth::require(), $ref); return; }
        if (($seg[1] ?? '') === 'installments' && ($seg[3] ?? '') === 'collect' && $_SERVER['REQUEST_METHOD'] === 'POST') { $this->collect($db, Auth::require(), $ref); return; }
        if ($_SERVER['REQUEST_METHOD'] !== 'GET') { $this->fail(405, 'Method not allowed'); return; }
        if (($seg[1] ?? '') === 'categories') { $this->json(['categories' => BusinessCategory::catalogue()]); return; }
        $id = isset($seg[1]) && ctype_digit((string)$seg[1]) ? (int)$seg[1] : null;
        if (!isset($seg[1])) { $this->index($db, $_GET); return; }
        if ($id === null) { $this->fail(404, 'Not found'); return; }
        $court = $this->place($db, $id);
        if (!$court) { $this->fail(404, 'Place not found'); return; }
        if (!isset($seg[2])) { $this->json($this->show($db, $court)); return; }
        if ($seg[2] === 'calendar') { $this->calendar($db, $court, $_GET); return; }
        $this->fail(404, 'Not found');
    }

    /** A place booked by the session that players can see, with its booking profile. */
    /** Every kind served here: places by the session, then services priced per job. */
    private static function kinds(): array
    {
        return array_merge(BusinessCategory::withModel(BusinessCategory::SESSION), BusinessCategory::withModel(BusinessCategory::QUOTE), Appointment::kinds(), Visit::kinds(), ClassBatch::kinds());
    }

    private function place(PDO $db, int $id): ?array
    {
        $in = implode(',', array_fill(0, count(self::kinds()), '?'));
        $stmt = $db->prepare("SELECT c.*, p.capacity, p.details, p.advance_percent, p.balance_due_days, p.balance_online, p.instant_booking, p.price_from_paise, p.service_area_km, p.closed_days
            FROM courts c JOIN booking_profiles p ON p.court_id = c.id
            WHERE c.id = ? AND c.category IN ($in)");
        $stmt->execute(array_merge([$id], self::kinds()));
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        return $court && VenuePublicationPolicy::visible($court) ? $court : null;
    }

    private static function details(?string $json): array
    {
        $d = json_decode((string)$json, true);
        return is_array($d) ? $d : [];
    }

    private function index(PDO $db, array $q): void
    {
        // Without a category, the places by the session; services are asked for by their kind.
        $categories = BusinessCategory::withModel(BusinessCategory::SESSION);
        if (isset($q['category']) && in_array($q['category'], self::kinds(), true)) $categories = self::kinds();
        if (isset($q['category']) && $q['category'] !== '') {
            if (!in_array($q['category'], $categories, true)) { $this->fail(400, 'Unknown kind of place'); return; }
            $categories = [(string)$q['category']];
        }
        $in = implode(',', array_fill(0, count($categories), '?'));
        $args = $categories;
        $where = ["c.category IN ($in)", VenuePublicationPolicy::visibleSql('c')];
        $guests = isset($q['guests']) && ctype_digit((string)$q['guests']) ? (int)$q['guests'] : 0;
        if ($guests > 0) { $where[] = 'p.capacity >= ?'; $args[] = $guests; }
        $sql = "SELECT c.id, c.name, c.category, c.location, c.landmark, c.lat, c.lng, " . Court::photoSql('c') . " AS image_url, c.accepting_bookings,
                       p.capacity, p.details, p.instant_booking,
                       p.service_area_km,
                       COALESCE((SELECT MIN(s.price) FROM hall_sessions s WHERE s.court_id = c.id AND s.active = 1),
                                (SELECT MIN(a.price_paise) / 100 FROM appointment_services a WHERE a.court_id = c.id AND a.active = 1),
                                (SELECT MIN(cb.fee_paise) / 100 FROM class_batches cb WHERE cb.court_id = c.id AND cb.status = 'open'),
                                p.price_from_paise / 100) AS from_price,
                       p.closed_days, c.open_time, c.close_time,
                       (SELECT AVG(r.rating) FROM reviews r WHERE r.court_id = c.id) AS rating,
                       (SELECT COUNT(*) FROM reviews r WHERE r.court_id = c.id) AS reviews
                FROM courts c JOIN booking_profiles p ON p.court_id = c.id
                WHERE " . implode(' AND ', $where);
        $stmt = $db->prepare($sql);
        $stmt->execute($args);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);

        $lat = is_numeric($q['lat'] ?? null) ? (float)$q['lat'] : null;
        $lng = is_numeric($q['lng'] ?? null) ? (float)$q['lng'] : null;
        $date = isset($q['date']) && preg_match('/^\d{4}-\d{2}-\d{2}$/', (string)$q['date']) ? (string)$q['date'] : null;
        $now = DayBooking::now();
        $out = [];
        foreach ($rows as $r) {
            $raw = $r;
            $r['rating'] = $r['rating'] !== null ? round((float)$r['rating'], 1) : null;
            $r['reviews'] = (int)$r['reviews'];
            $r['details'] = self::details($r['details']);
            $r['image_url'] = Court::photoUrl($r['image_url']);
            if (!BusinessCategory::matches($r['category'], $r['details'], $q)) continue;
            $r['capacity'] = $r['capacity'] !== null ? (int)$r['capacity'] : null;
            $r['instant_booking'] = (int)$r['instant_booking'] === 1;
            $r['distance_km'] = ($lat !== null && $lng !== null && $r['lat'] !== null && $r['lng'] !== null)
                ? round(self::km($lat, $lng, (float)$r['lat'], (float)$r['lng']), 1) : null;
            $r['from_price'] = $r['from_price'] !== null ? (float)$r['from_price'] : null;
            $r['area_km'] = $r['service_area_km'] !== null ? (int)$r['service_area_km'] : null;
            // Booked by time (appointments, visits): hours and closed weekdays.
            $byTime = Appointment::isAppointment($r['category']) || Visit::isVisit($r['category']);
            $closedDays = Appointment::closedList($r['closed_days']);
            if ($byTime) {
                $r['hours'] = ['open_time' => Appointment::hhmm($r['open_time'], Appointment::OPEN), 'close_time' => Appointment::hhmm($r['close_time'], Appointment::CLOSE),
                    'closed_days' => $closedDays];
            }
            // A visit business always has a travel distance (the default until it sets one).
            if (Visit::isVisit($r['category']) && $r['area_km'] === null) $r['area_km'] = Visit::DEFAULT_AREA_KM;
            unset($r['service_area_km'], $r['closed_days'], $r['open_time'], $r['close_time']);
            $isClass = ClassBatch::isClass($r['category']);
            if ($isClass) {
                // A class lists its batches with seats left, and on a date those meeting that day.
                $batches = ClassBatch::batches($db, (int)$r['id'], false);
                $r['batches'] = count($batches);
                $r['with_seats'] = count(array_filter($batches, fn($b) => $b['left'] > 0));
                if ($date !== null) {
                    $weekday = (int)date('N', strtotime($date));
                    $r['free_sessions'] = count(array_filter($batches, fn($b) => $b['left'] > 0 && in_array($weekday, $b['weekdays'], true)
                        && ($b['starts_on'] === null || $b['starts_on'] <= $date)));
                    if ($r['free_sessions'] === 0) continue;
                }
            }
            // A service lists only near enough to come, when it says how far it travels.
            if ($r['area_km'] !== null && $r['distance_km'] !== null && $r['distance_km'] > $r['area_km']) continue;
            if ($date !== null && !$isClass) {
                // Free on that date in any space of the place.
                // An appointment business counts as free on a day it is open.
                $r['free_sessions'] = $byTime
                    ? (in_array((int)date('w', strtotime($date)), $closedDays, true)
                        || ServiceBooking::blocked($db, (int)$r['id'], "$date 00:00:00", date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00') ? 0 : 1)
                    : (ServiceBooking::isService($r['category'])
                        ? (ServiceBooking::days($db, (int)$r['id'], $date, $date, $now)[0]['left'] ?? 0)
                        : $this->freeOn($db, (int)$r['id'], $date, $now));
                if ($r['free_sessions'] === 0) continue;
            }
            $r['_row'] = $raw;
            $out[] = $r;
        }
        $out = array_slice(self::sorted($out, (string)($q['sort'] ?? 'nearby')), 0, self::MAX_LIST);
        // The first cards say when they are next free (today, else tomorrow), as on Home.
        foreach ($out as $i => &$r) {
            $r['free'] = $date === null && $i < self::FREE_CHECK
                ? (ExploreController::freeToday($db, $r, $now) ?? ExploreController::freeToday($db, $r, $now, 1)) : null;
            unset($r['_row']);
        }
        unset($r);
        $this->json(['places' => $out]);
    }

    /** ?sort=: nearby (default), rating (liked by many first) or price (lowest first, no price last). */
    public static function sorted(array $rows, string $sort): array
    {
        $near = fn($a, $b) => ($a['distance_km'] ?? INF) <=> ($b['distance_km'] ?? INF) ?: strcmp($a['name'], $b['name']);
        usort($rows, match ($sort) {
            'rating' => fn($a, $b) => ExploreController::score($b) <=> ExploreController::score($a) ?: $near($a, $b),
            'price' => fn($a, $b) => ($a['from_price'] ?? INF) <=> ($b['from_price'] ?? INF) ?: $near($a, $b),
            default => $near,
        });
        return $rows;
    }

    private function freeOn(PDO $db, int $courtId, string $date, string $now): int
    {
        $stmt = $db->prepare('SELECT id FROM sub_courts WHERE court_id = ?');
        $stmt->execute([$courtId]);
        $spaces = array_map('intval', $stmt->fetchAll(PDO::FETCH_COLUMN)) ?: [null];
        $free = 0;
        foreach ($spaces as $space) {
            $day = DayBooking::days($date, $date, DayBooking::load($db, $courtId, $space, $date, $date, $now), $now);
            $free += $day[0]['free'] ?? 0;
        }
        return $free;
    }

    private function show(PDO $db, array $c): array
    {
        $stmt = $db->prepare('SELECT id, name, description, capacity, image_url FROM sub_courts WHERE court_id = ? ORDER BY sort_order, id');
        $stmt->execute([(int)$c['id']]);
        $spaces = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $stmt = $db->prepare('SELECT id, sub_court_id, name, start_time, end_time, ends_next_day, starts_day_before, price FROM hall_sessions WHERE court_id = ? AND active = 1 ORDER BY sort_order, start_time, id');
        $stmt->execute([(int)$c['id']]);
        $sessions = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $stmt = $db->prepare('SELECT url FROM court_photos WHERE court_id = ? AND pending = 0 ORDER BY sort_order, id');
        $stmt->execute([(int)$c['id']]);
        $photos = array_values(array_filter(array_map([Court::class, 'photoUrl'], $stmt->fetchAll(PDO::FETCH_COLUMN))));
        $category = BusinessCategory::ALL[$c['category']];
        return [
            'place' => [
                'id' => (int)$c['id'], 'name' => $c['name'], 'description' => $c['description'], 'location' => $c['location'],
                'landmark' => $c['landmark'], 'lat' => $c['lat'], 'lng' => $c['lng'], 'image_url' => Court::photoUrl($c['image_url']) ?? ($photos[0] ?? null),
                'contact_phone' => $c['contact_phone'], 'accepting_bookings' => (int)($c['accepting_bookings'] ?? 1) === 1,
                'photos' => $photos,
                'is_verified' => (int)($c['is_verified'] ?? 0) === 1,
                // Electricians and health care: the licence a KoCourt admin checked.
                'licence' => LicenceCheck::shown($db, $c),
            ],
            'category' => ['key' => $c['category'], 'label' => $category['label'], 'label_ta' => BusinessCategory::label($c['category'], 'ta'),
                'model' => $category['model'], 'capacity_label' => $category['capacity_label']],
            'profile' => [
                'capacity' => $c['capacity'] !== null ? (int)$c['capacity'] : null,
                // An object even when empty: PHP's [] would reach the apps as a list.
                'details' => (object)self::details($c['details']),
                'advance_percent' => (float)$c['advance_percent'],
                'balance_due_days' => (int)$c['balance_due_days'], 'balance_online' => (bool)$c['balance_online'],
                'instant_booking' => (bool)$c['instant_booking'],
            ],
            'summary' => PlaceSummary::of($db, (int)$c['id'], DayBooking::now()),
            'service' => ServiceBooking::isService($c['category']) ? [
                'price_from' => $c['price_from_paise'] !== null ? (int)$c['price_from_paise'] / 100 : null,
                'area_km' => $c['service_area_km'] !== null ? (int)$c['service_area_km'] : null,
                'site_visit' => ServiceBooking::asksSiteVisit($c['category']),
            ] : null,
            'appointment' => Appointment::isAppointment($c['category']) ? Appointment::setup($db, $c) : null,
            'visit' => Visit::isVisit($c['category']) ? Visit::setup($db, $c) : null,
            'class' => ClassBatch::isClass($c['category']) ? ClassBatch::summary($db, (int)$c['id']) : null,
            'spaces' => ServiceBooking::isService($c['category']) || Appointment::isAppointment($c['category']) || Visit::isVisit($c['category']) || ClassBatch::isClass($c['category']) ? [] : $spaces,
            'sessions' => array_map(fn($s) => [
                'id' => (int)$s['id'], 'sub_court_id' => $s['sub_court_id'] !== null ? (int)$s['sub_court_id'] : null,
                'name' => $s['name'], 'start_time' => $s['start_time'], 'end_time' => $s['end_time'],
                'ends_next_day' => (bool)$s['ends_next_day'], 'starts_day_before' => (bool)$s['starts_day_before'], 'price' => (float)$s['price'],
            ], $sessions),
        ];
    }

    private function calendar(PDO $db, array $c, array $q): void
    {
        $now = DayBooking::now();
        $month = (string)($q['month'] ?? substr($now, 0, 7));
        $range = DayBooking::monthRange($month);
        if (!$range) { $this->fail(400, 'month must be YYYY-MM'); return; }
        if (ServiceBooking::isService($c['category'])) {
            $this->json(['month' => $month, 'days' => ServiceBooking::days($db, (int)$c['id'], $range[0], $range[1], $now)]);
            return;
        }
        if (ClassBatch::isClass($c['category'])) {
            // A class has batches, not dates to book.
            $this->json(['month' => $month, 'days' => []]);
            return;
        }
        if (Appointment::isAppointment($c['category']) || Visit::isVisit($c['category'])) {
            // Open, closed or past by date; the times come from /places/:id/slots (or /windows).
            $closed = Appointment::closedList($c['closed_days'] ?? null);
            $today = substr($now, 0, 10);
            $last = date('Y-m-d', strtotime("$today +" . Appointment::AHEAD_DAYS . ' days'));
            $days = [];
            for ($d = $range[0]; $d <= $range[1]; $d = date('Y-m-d', strtotime("$d +1 day"))) {
                $status = $d < $today || $d > $last ? DayBooking::PAST
                    : (in_array((int)date('w', strtotime($d)), $closed, true) || ServiceBooking::blocked($db, (int)$c['id'], "$d 00:00:00", date('Y-m-d', strtotime("$d +1 day")) . ' 00:00:00') ? DayBooking::BLOCKED : DayBooking::FREE);
                $days[] = ['date' => $d, 'status' => $status];
            }
            $this->json(['month' => $month, 'days' => $days]);
            return;
        }
        $requested = isset($q['sub_court_id']) && ctype_digit((string)$q['sub_court_id']) ? (int)$q['sub_court_id'] : null;
        [$space, $error] = DayBooking::space($db, (int)$c['id'], $requested);
        if ($error !== null) { $this->fail(400, $error); return; }
        $data = DayBooking::load($db, (int)$c['id'], $space, $range[0], $range[1], $now);
        $this->json(['month' => $month, 'sub_court_id' => $space, 'days' => DayBooking::days($range[0], $range[1], $data, $now)]);
    }

    /** The order's sessions and money, for the person who booked or the venue's team. */
    private function order(PDO $db, array $user, int $paymentId): void
    {
        $stmt = $db->prepare("SELECT b.id, b.user_id, b.court_id, b.sub_court_id, b.start_time, b.end_time, b.status, b.total_price, b.event_type, b.guests, b.commerce_snapshot, c.name AS venue, c.contact_phone, c.location, c.category,
                e.venue_court_id, e.venue_text
            FROM bookings b JOIN courts c ON c.id = b.court_id LEFT JOIN hall_enquiries e ON e.id = b.enquiry_id
            WHERE b.payment_id = ? AND b.type = 'day' ORDER BY b.start_time");
        $stmt->execute([$paymentId]);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $mine = $rows && (int)$rows[0]['user_id'] === (int)$user['id'];
        if (!$rows || (!$mine && !StaffAccess::canAtVenue($db, (int)$rows[0]['court_id'], $user, 'bookings'))) { $this->fail(404, 'Booking not found'); return; }
        $stmt = $db->prepare('SELECT id, kind, amount_paise, due_at, status, collection_method, paid_at FROM booking_installments WHERE booking_group = ? ORDER BY id');
        $stmt->execute([DayBookingMoney::group($paymentId)]);
        $parts = array_map(fn($i) => [
            'id' => (int)$i['id'], 'kind' => $i['kind'], 'amount' => (int)$i['amount_paise'] / 100, 'due_at' => $i['due_at'],
            'status' => $i['status'], 'paid_online' => $i['collection_method'] === 'online', 'paid_at' => $i['paid_at'],
        ], $stmt->fetchAll(PDO::FETCH_ASSOC));
        $stmt = $db->prepare('SELECT balance_online FROM booking_profiles WHERE court_id = ?');
        $stmt->execute([(int)$rows[0]['court_id']]);
        $this->json([
            'payment_id' => $paymentId, 'venue' => $rows[0]['venue'], 'court_id' => (int)$rows[0]['court_id'],
            'location' => $rows[0]['location'], 'contact_phone' => $rows[0]['contact_phone'],
            // A service works at the family's venue: say where, and that this is a service.
            'model' => BusinessCategory::model($rows[0]['category']),
            'event_venue' => ServiceBooking::isService($rows[0]['category']) ? ServiceBooking::venueLine($db, $rows[0]) : null,
            'event_type' => $rows[0]['event_type'], 'guests' => $rows[0]['guests'] !== null ? (int)$rows[0]['guests'] : null,
            'status' => count(array_filter($rows, fn($r) => $r['status'] === 'confirmed')) ? 'confirmed' : 'cancelled',
            'total' => array_sum(array_map(fn($r) => (float)$r['total_price'], $rows)),
            'balance_online' => (int)$stmt->fetchColumn() === 1,
            'sessions' => array_map(fn($r) => ['booking_id' => (int)$r['id'], 'start' => $r['start_time'], 'end' => $r['end_time'], 'status' => $r['status'], 'price' => (float)$r['total_price']], $rows),
            'installments' => $parts,
            // The booking's own cancellation terms, so the ticket can show them as dates.
            'cancellation' => self::terms($rows[0]['commerce_snapshot'] ?? null),
        ] + PlaceLook::of($db, (int)$rows[0]['court_id']));
    }

    /** The cancellation part of a booking's stored terms, or null when it has none. */
    private static function terms(?string $snapshot): ?array
    {
        $policy = json_decode((string)$snapshot, true)['policy'] ?? null;
        if (!is_array($policy)) return null;
        return array_intersect_key($policy, array_flip([
            'cancellation.enabled', 'cancellation.full_hours', 'cancellation.partial_hours',
            'cancellation.partial_percent', 'cancellation.late_percent', 'refund.expected_days',
        ]));
    }

    /** The venue took the balance in cash or by UPI at the venue. */
    private function collect(PDO $db, array $user, int $installmentId): void
    {
        $body = json_decode(file_get_contents('php://input') ?: '{}', true) ?: [];
        $method = (string)($body['method'] ?? '');
        if (!in_array($method, ['cash', 'external_upi'], true)) { $this->fail(422, 'Say how it was paid: cash or external_upi'); return; }
        $db->beginTransaction();
        try {
            $stmt = $db->prepare("SELECT * FROM booking_installments WHERE id = ? AND kind = 'balance' FOR UPDATE");
            $stmt->execute([$installmentId]);
            $installment = $stmt->fetch(PDO::FETCH_ASSOC);
            $stmt = $db->prepare("SELECT court_id FROM bookings WHERE booking_group = ? AND status = 'confirmed' LIMIT 1");
            $stmt->execute([(string)($installment['booking_group'] ?? '')]);
            $courtId = $stmt->fetchColumn();
            if (!$installment || ($courtId === false && $installment['status'] === 'due')) {
                $db->rollBack();
                $this->fail(404, 'Balance not found');
                return;
            }
            if ($courtId === false || !StaffAccess::canAtVenue($db, (int)$courtId, $user, 'booking_changes')) { $db->rollBack(); $this->fail(404, 'Balance not found'); return; }
            if ($installment['status'] !== 'due') { $db->rollBack(); $this->fail(409, 'This balance is already settled'); return; }
            $now = DayBooking::now();
            $db->prepare("UPDATE booking_installments SET status = 'paid', collection_method = ?, paid_at = ?, recorded_by = ? WHERE id = ?")
                ->execute([$method, $now, (int)$user['id'], $installmentId]);
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        }
        $this->json(['message' => 'Balance recorded as paid at the venue.', 'installment_id' => $installmentId, 'method' => $method]);
    }

    private static function km(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);
        $a = sin($dLat / 2) ** 2 + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;
        return 6371 * 2 * asin(min(1, sqrt($a)));
    }

    private function json(array $data): void
    {
        echo json_encode($data);
    }

    private function fail(int $code, string $message): void
    {
        http_response_code($code);
        echo json_encode(['error' => $message]);
    }
}
