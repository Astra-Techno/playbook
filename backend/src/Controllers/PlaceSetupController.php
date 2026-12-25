<?php

require_once __DIR__ . '/../PlaceSetup.php';

/**
 * The owner's side of a place booked by the session (day booking PR 5a).
 *
 *   GET    /places/:id/setup                    owner: kind, profile, GST, sessions, rates, what is missing
 *   PUT    /places/:id/setup                    owner: {category, capacity, details, advance_percent, balance_due_days,
 *                                               balance_online, instant_booking, gst_registered, gstin}
 *   POST   /places/:id/sessions                 owner: {name, start_time, end_time, ends_next_day, price, sub_court_id, sort_order}
 *   PUT    /places/:id/sessions/:sid            owner: the same, plus active
 *   DELETE /places/:id/sessions/:sid            owner: switch the session off
 *   POST   /places/:id/rates                    owner: {date_from, date_to, session_id, price | percent, label}
 *   DELETE /places/:id/rates/:rid               owner
 *   GET    /places/:id/diary?month=&sub_court_id=  owner, staff: the month with who has each session
 *   POST   /places/:id/diary                    owner, manager: a booking from the venue's own diary
 *   POST   /places/:id/diary/:group/cancel      owner, manager
 *   GET    /places/:id/balances?status=due|paid owner, staff: balances still to collect, or collected
 */
class PlaceSetupController
{
    public const SECTIONS = ['setup', 'sessions', 'rates', 'diary'];

    public function handle(int $placeId, array $seg)
    {
        header('Content-Type: application/json');
        $user = Auth::require();
        $db = Database::getConnection();
        $method = $_SERVER['REQUEST_METHOD'];
        $section = $seg[2];
        $ref = $seg[3] ?? null;
        try {
            $body = json_decode(file_get_contents('php://input') ?: '{}', true);
            if (!is_array($body)) $body = [];
            if ($section === 'setup' && $ref === null) {
                $court = PlaceSetup::owned($db, $placeId, $user);
                if ($method === 'GET') return $this->out(PlaceSetup::get($db, $court));
                if ($method === 'PUT' || $method === 'POST') return $this->out(['message' => 'Saved.'] + PlaceSetup::save($db, $court, $user, $body));
            }
            if ($section === 'sessions') {
                $court = PlaceSetup::owned($db, $placeId, $user);
                if ($ref === null && $method === 'POST') { http_response_code(201); return $this->out(['message' => 'Session added.'] + PlaceSetup::saveSession($db, $court, $body, null)); }
                if ($ref !== null && ctype_digit($ref) && $method === 'PUT') return $this->out(['message' => 'Session saved.'] + PlaceSetup::saveSession($db, $court, $body, (int)$ref));
                if ($ref !== null && ctype_digit($ref) && $method === 'DELETE') { PlaceSetup::removeSession($db, $court, (int)$ref); return $this->out(['message' => 'Session removed. Bookings already made keep their times.']); }
            }
            if ($section === 'rates') {
                $court = PlaceSetup::owned($db, $placeId, $user);
                if ($ref === null && $method === 'POST') { http_response_code(201); return $this->out(['message' => 'Rate added.'] + PlaceSetup::addRate($db, $court, $body)); }
                if ($ref !== null && ctype_digit($ref) && $method === 'DELETE') { PlaceSetup::removeRate($db, $court, (int)$ref); return $this->out(['message' => 'Rate removed.']); }
            }
            if ($section === 'balances' && $ref === null && $method === 'GET') {
                $court = PlaceSetup::team($db, $placeId, $user, 'bookings');
                return $this->out(PlaceSetup::balances($db, $court, (string)($_GET['status'] ?? 'due')));
            }
            if ($section === 'diary') {
                if ($ref === null && $method === 'GET') {
                    $court = PlaceSetup::team($db, $placeId, $user, 'calendar');
                    $space = isset($_GET['sub_court_id']) && ctype_digit((string)$_GET['sub_court_id']) ? (int)$_GET['sub_court_id'] : null;
                    return $this->out(PlaceSetup::month($db, $court, (string)($_GET['month'] ?? substr(DayBooking::now(), 0, 7)), $space));
                }
                $court = PlaceSetup::team($db, $placeId, $user, 'walk_in');
                if ($ref === null && $method === 'POST') { http_response_code(201); return $this->out(['message' => 'Booking added to the calendar.'] + PlaceSetup::diary($db, $court, $user, $body)); }
                if ($ref !== null && ($seg[4] ?? '') === 'cancel' && $method === 'POST') {
                    $n = PlaceSetup::cancelDiary($db, $court, $ref);
                    return $this->out(['message' => $n === 1 ? 'Booking removed.' : "Booking removed ($n " . (ServiceBooking::isService($court['category'] ?? null) ? 'dates' : 'sessions') . ').', 'cancelled' => $n]);
                }
            }
            throw new DomainException('Not found', 404);
        } catch (InvalidArgumentException $e) {
            http_response_code(422);
            echo json_encode(['message' => $e->getMessage()]);
        } catch (DomainException $e) {
            http_response_code(in_array($e->getCode(), [404, 405, 409], true) ? $e->getCode() : 400);
            echo json_encode(['message' => $e->getMessage()]);
        }
    }

    private function out(array $data)
    {
        echo json_encode($data);
    }
}
