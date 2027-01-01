<?php

require_once __DIR__ . '/../Visit.php';
require_once __DIR__ . '/../PlaceSetup.php';

/**
 * Visits from home services (docs/services/VISITS.md). The user always comes from the token.
 * The menu is the appointments' (/places/:id/menu).
 *
 *   GET    /places/:id/windows?date&services=1,2   arrival windows with room (anyone; the team sees the window under way)
 *   POST   /places/:id/visits                      a customer books {date, window, service_ids, address, lat, lng, note};
 *                                                  the team adds a phone booking with customer_name, customer_phone
 *   GET    /places/:id/visits?date                 the business's day (owner, staff)
 *   GET    /visits/mine                            the customer's visits
 *   GET    /visits/:id                             one visit (the customer or the team)
 *   POST   /visits/:id/cancel                      the customer, or the business {reason}
 *   POST   /visits/:id/mark                        the business {as: on_the_way|done|no_access}
 *   POST   /visits/:id/repeat                      the customer changes or stops the repeat {months: 0|3|6}
 */
class VisitController
{
    public function forPlace(int $placeId, array $seg): void
    {
        $method = $_SERVER['REQUEST_METHOD'];
        $section = (string)($seg[2] ?? '');
        if ($section === 'windows' && $method === 'GET') {
            $this->run(function (PDO $db) use ($placeId) {
                $court = Visit::place($db, $placeId);
                $user = Auth::user();
                $team = $court && $user && StaffAccess::canAtVenue($db, $placeId, $user, 'bookings');
                if (!$court || (!$team && (!VenuePublicationPolicy::visible($court) || !Visit::bookable($court['category'])))) throw new DomainException('Place not found', 404);
                $ids = array_filter(explode(',', (string)($_GET['services'] ?? '')), 'strlen');
                return Visit::slots($db, $court, (string)($_GET['date'] ?? ''), array_values($ids), DayBooking::now(), $team);
            }, false);
            return;
        }
        $this->run(function (PDO $db, array $user) use ($placeId, $section, $method) {
            if ($section !== 'visits') throw new DomainException('Not found', 404);
            $team = StaffAccess::canAtVenue($db, $placeId, $user, $method === 'POST' ? 'booking_changes' : 'bookings');
            $court = Visit::place($db, $placeId);
            if (!$court) throw new DomainException('Place not found', 404);
            if ($method === 'POST') {
                $v = Visit::book($db, $court, $user, $this->body(), $team);
                http_response_code(201);
                return ['message' => $team ? 'Visit added.' : 'Booked. Pay after the work.', 'visit' => $v];
            }
            if ($method === 'GET' && $team) return Visit::day($db, $court, (string)($_GET['date'] ?? substr(DayBooking::now(), 0, 10)));
            throw new DomainException('Place not found', 404);
        });
    }

    public function handle(array $seg): void
    {
        $this->run(function (PDO $db, array $user) use ($seg) {
            $method = $_SERVER['REQUEST_METHOD'];
            if (($seg[1] ?? '') === 'mine' && $method === 'GET') return Visit::mine($db, $user);
            $id = isset($seg[1]) && ctype_digit((string)$seg[1]) ? (int)$seg[1] : 0;
            $action = $seg[2] ?? null;
            if ($action === null && $method === 'GET') {
                $v = Visit::find($db, $id);
                $role = $v ? Visit::role($db, $v, $user) : null;
                if ($role === null) throw new DomainException('Visit not found', 404);
                return ['visit' => Visit::view($v, $role)];
            }
            if ($method !== 'POST') throw new DomainException('Method not allowed', 405);
            $body = $this->body();
            if ($action === 'cancel') return ['message' => 'Visit cancelled.', 'visit' => Visit::cancel($db, $id, $user, (string)($body['reason'] ?? ''))];
            if ($action === 'repeat') return ['message' => empty($body['months']) ? 'You will not be reminded.' : 'Saved.', 'visit' => VisitCare::setRepeat($db, $id, $user, $body['months'] ?? null)];
            if ($action === 'mark') {
                $as = (string)($body['as'] ?? '');
                $v = Visit::mark($db, $id, $user, $as);
                return ['message' => ['on_the_way' => 'The customer is told you are on the way.', 'done' => 'Marked done.', 'no_access' => 'Marked: no one home.'][$as] ?? 'Saved.', 'visit' => $v];
            }
            throw new DomainException('Not found', 404);
        });
    }

    private function run(callable $fn, bool $auth = true): void
    {
        header('Content-Type: application/json');
        $user = $auth ? Auth::require() : null;
        $db = Database::getConnection();
        try {
            echo json_encode($auth ? $fn($db, $user) : $fn($db));
        } catch (InvalidArgumentException $e) {
            http_response_code(422);
            echo json_encode(['message' => $e->getMessage()]);
        } catch (DomainException $e) {
            http_response_code(in_array($e->getCode(), [404, 405, 409], true) ? $e->getCode() : 400);
            echo json_encode(['message' => $e->getMessage()]);
        }
    }

    private function body(): array
    {
        $b = json_decode((string)file_get_contents('php://input'), true);
        return is_array($b) ? $b : [];
    }
}
