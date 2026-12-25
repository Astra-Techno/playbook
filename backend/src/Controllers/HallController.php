<?php

require_once __DIR__ . '/../DayBooking.php';
require_once __DIR__ . '/../VenuePublicationPolicy.php';
require_once __DIR__ . '/../DayBookingMoney.php';
require_once __DIR__ . '/../StaffAccess.php';

/**
 * Public hall endpoints (day booking PR 2). Only venues with category 'hall' that
 * players can see are served; anything else reads as not found.
 *
 *   GET /halls?lat&lng&date&guests&ac      hall list for the Halls tab
 *   GET /halls/:id                         profile, halls, sessions
 *   GET /halls/:id/calendar?month&sub_court_id   status and price per date and session
 *   GET /halls/orders/:paymentId           a hall booking: sessions, advance, balance (booker, venue)
 *   POST /halls/installments/:id/collect   the venue records a balance paid at the venue {method}
 */
class HallController
{
    private const MAX_LIST = 50;

    public function handle(array $seg): void
    {
        header('Content-Type: application/json');
        $db = Database::getConnection();
        $ref = isset($seg[2]) && ctype_digit((string)$seg[2]) ? (int)$seg[2] : 0;
        if (($seg[1] ?? '') === 'orders' && $_SERVER['REQUEST_METHOD'] === 'GET') { $this->order($db, Auth::require(), $ref); return; }
        if (($seg[1] ?? '') === 'installments' && ($seg[3] ?? '') === 'collect' && $_SERVER['REQUEST_METHOD'] === 'POST') { $this->collect($db, Auth::require(), $ref); return; }
        if ($_SERVER['REQUEST_METHOD'] !== 'GET') { $this->fail(405, 'Method not allowed'); return; }
        $id = isset($seg[1]) && ctype_digit((string)$seg[1]) ? (int)$seg[1] : null;
        if (!isset($seg[1])) { $this->json($this->index($db, $_GET)); return; }
        if ($id === null) { $this->fail(404, 'Not found'); return; }
        $court = $this->hall($db, $id);
        if (!$court) { $this->fail(404, 'Hall not found'); return; }
        if (!isset($seg[2])) { $this->json($this->show($db, $court)); return; }
        if ($seg[2] === 'calendar') { $this->calendar($db, $court, $_GET); return; }
        $this->fail(404, 'Not found');
    }

    private function hall(PDO $db, int $id): ?array
    {
        $stmt = $db->prepare("SELECT c.*, h.seating_capacity, h.dining_capacity, h.ac, h.rooms, h.parking_cars, h.generator_backup,
                   h.own_catering, h.outside_catering, h.veg_only, h.decoration, h.advance_percent, h.balance_due_days,
                   h.balance_online, h.instant_booking
            FROM courts c JOIN hall_profiles h ON h.court_id = c.id
            WHERE c.id = ? AND c.category = 'hall'");
        $stmt->execute([$id]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        return $court && VenuePublicationPolicy::visible($court) ? $court : null;
    }

    private function index(PDO $db, array $q): array
    {
        $where = ["c.category = 'hall'", VenuePublicationPolicy::visibleSql('c')];
        $args = [];
        $guests = isset($q['guests']) && ctype_digit((string)$q['guests']) ? (int)$q['guests'] : 0;
        if ($guests > 0) { $where[] = 'h.seating_capacity >= ?'; $args[] = $guests; }
        if (($q['ac'] ?? '') === '1') $where[] = "h.ac <> 'none'";
        if (($q['veg_only'] ?? '') === '1') $where[] = 'h.veg_only = 1';
        $sql = "SELECT c.id, c.name, c.location, c.landmark, c.lat, c.lng, c.image_url, c.accepting_bookings,
                       h.seating_capacity, h.dining_capacity, h.ac, h.rooms, h.veg_only, h.instant_booking,
                       (SELECT MIN(s.price) FROM hall_sessions s WHERE s.court_id = c.id AND s.active = 1) AS from_price
                FROM courts c JOIN hall_profiles h ON h.court_id = c.id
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
            $r['distance_km'] = ($lat !== null && $lng !== null && $r['lat'] !== null && $r['lng'] !== null)
                ? round(self::km($lat, $lng, (float)$r['lat'], (float)$r['lng']), 1) : null;
            $r['from_price'] = $r['from_price'] !== null ? (float)$r['from_price'] : null;
            if ($date !== null) {
                // Free on that date in any hall of the venue.
                $r['free_sessions'] = $this->freeOn($db, (int)$r['id'], $date, $now);
                if ($r['free_sessions'] === 0) continue;
            }
            $out[] = $r;
        }
        usort($out, fn($a, $b) => ($a['distance_km'] ?? INF) <=> ($b['distance_km'] ?? INF) ?: strcmp($a['name'], $b['name']));
        return ['halls' => array_slice($out, 0, self::MAX_LIST)];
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
        $halls = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $stmt = $db->prepare('SELECT id, sub_court_id, name, start_time, end_time, ends_next_day, price FROM hall_sessions WHERE court_id = ? AND active = 1 ORDER BY sort_order, start_time, id');
        $stmt->execute([(int)$c['id']]);
        $sessions = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $stmt = $db->prepare('SELECT url FROM court_photos WHERE court_id = ? ORDER BY sort_order, id');
        $stmt->execute([(int)$c['id']]);
        $photos = $stmt->fetchAll(PDO::FETCH_COLUMN);
        return [
            'hall' => [
                'id' => (int)$c['id'], 'name' => $c['name'], 'description' => $c['description'], 'location' => $c['location'],
                'landmark' => $c['landmark'], 'lat' => $c['lat'], 'lng' => $c['lng'], 'image_url' => $c['image_url'],
                'contact_phone' => $c['contact_phone'], 'accepting_bookings' => (int)($c['accepting_bookings'] ?? 1) === 1,
                'photos' => $photos,
            ],
            'profile' => [
                'seating_capacity' => (int)$c['seating_capacity'],
                'dining_capacity' => $c['dining_capacity'] !== null ? (int)$c['dining_capacity'] : null,
                'ac' => $c['ac'], 'rooms' => (int)$c['rooms'],
                'parking_cars' => $c['parking_cars'] !== null ? (int)$c['parking_cars'] : null,
                'generator_backup' => (bool)$c['generator_backup'], 'own_catering' => $c['own_catering'],
                'outside_catering' => (bool)$c['outside_catering'], 'veg_only' => (bool)$c['veg_only'],
                'decoration' => $c['decoration'], 'advance_percent' => (float)$c['advance_percent'],
                'balance_due_days' => (int)$c['balance_due_days'], 'balance_online' => (bool)$c['balance_online'],
                'instant_booking' => (bool)$c['instant_booking'],
            ],
            'halls' => $halls,
            'sessions' => array_map(fn($s) => [
                'id' => (int)$s['id'], 'sub_court_id' => $s['sub_court_id'] !== null ? (int)$s['sub_court_id'] : null,
                'name' => $s['name'], 'start_time' => $s['start_time'], 'end_time' => $s['end_time'],
                'ends_next_day' => (bool)$s['ends_next_day'], 'price' => (float)$s['price'],
            ], $sessions),
        ];
    }

    private function calendar(PDO $db, array $c, array $q): void
    {
        $now = DayBooking::now();
        $month = (string)($q['month'] ?? substr($now, 0, 7));
        $range = DayBooking::monthRange($month);
        if (!$range) { $this->fail(400, 'month must be YYYY-MM'); return; }
        $requested = isset($q['sub_court_id']) && ctype_digit((string)$q['sub_court_id']) ? (int)$q['sub_court_id'] : null;
        [$space, $error] = DayBooking::space($db, (int)$c['id'], $requested);
        if ($error !== null) { $this->fail(400, $error); return; }
        $data = DayBooking::load($db, (int)$c['id'], $space, $range[0], $range[1], $now);
        $this->json(['month' => $month, 'sub_court_id' => $space, 'days' => DayBooking::days($range[0], $range[1], $data, $now)]);
    }

    /** The order's sessions and money, for the person who booked or the venue's team. */
    private function order(PDO $db, array $user, int $paymentId): void
    {
        $stmt = $db->prepare("SELECT b.id, b.user_id, b.court_id, b.sub_court_id, b.start_time, b.end_time, b.status, b.total_price, b.event_type, b.guests, c.name AS venue
            FROM bookings b JOIN courts c ON c.id = b.court_id WHERE b.payment_id = ? AND b.type = 'day' ORDER BY b.start_time");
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
        $stmt = $db->prepare('SELECT balance_online FROM hall_profiles WHERE court_id = ?');
        $stmt->execute([(int)$rows[0]['court_id']]);
        $this->json([
            'payment_id' => $paymentId, 'venue' => $rows[0]['venue'], 'court_id' => (int)$rows[0]['court_id'],
            'event_type' => $rows[0]['event_type'], 'guests' => $rows[0]['guests'] !== null ? (int)$rows[0]['guests'] : null,
            'status' => count(array_filter($rows, fn($r) => $r['status'] === 'confirmed')) ? 'confirmed' : 'cancelled',
            'total' => array_sum(array_map(fn($r) => (float)$r['total_price'], $rows)),
            'balance_online' => (int)$stmt->fetchColumn() === 1,
            'sessions' => array_map(fn($r) => ['booking_id' => (int)$r['id'], 'start' => $r['start_time'], 'end' => $r['end_time'], 'status' => $r['status'], 'price' => (float)$r['total_price']], $rows),
            'installments' => $parts,
        ]);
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
            $paymentId = $installment ? DayBookingMoney::paymentOf((string)$installment['booking_group']) : null;
            $stmt = $db->prepare("SELECT court_id FROM bookings WHERE payment_id = ? AND status = 'confirmed' LIMIT 1");
            $stmt->execute([(int)$paymentId]);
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
