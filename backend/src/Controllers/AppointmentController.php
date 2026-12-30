<?php

require_once __DIR__ . '/../Appointment.php';
require_once __DIR__ . '/../PlaceSetup.php';
require_once __DIR__ . '/../Visit.php';

/**
 * Appointments with salons, garages and the like (docs/services/APPOINTMENTS.md). The user
 * always comes from the token.
 *
 *   GET    /places/:id/slots?date&services=1,2   start times with room (anyone; the team sees walk-in times too)
 *   POST   /places/:id/appointments              a customer books {date, time, service_ids, note};
 *                                                the team adds a phone or walk-in booking with customer_name, customer_phone
 *   GET    /places/:id/appointments?date         the business's day (owner, staff)
 *   GET    /places/:id/menu                      the whole menu, hidden services too (owner)
 *   POST   /places/:id/menu                      add a service {name, minutes, price, active}
 *   PUT    /places/:id/menu/:mid                 change it {name, minutes, price, active, sort_order}
 *   DELETE /places/:id/menu/:mid                 remove it
 *   GET    /places/:id/tokens?date               a token clinic's sessions: next token, estimate, left (anyone)
 *   POST   /places/:id/tokens                    a patient takes a token {date, session, service_ids?, note};
 *                                                the team gives a walk-in one with customer_name, customer_phone
 *   POST   /places/:id/tokens/next               the team calls the next patient {date, session}
 *   GET    /appointments/mine                    the customer's appointments
 *   POST   /appointments/:id/cancel              the customer, or the business {reason}
 *   POST   /appointments/:id/mark                the business {as: arrived|ready|done|no_show} (ready: vehicles)
 *   POST   /appointments/:id/ready-by            the business, for a vehicle {ready_by: "17:30" or "2027-01-05 11:00"}
 */
class AppointmentController
{
    public function forPlace(int $placeId, array $seg): void
    {
        $method = $_SERVER['REQUEST_METHOD'];
        $section = (string)($seg[2] ?? '');
        if ($section === 'slots' && $method === 'GET') {
            $this->run(function (PDO $db) use ($placeId) {
                $court = Appointment::place($db, $placeId);
                $user = Auth::user();
                $team = $court && $user && StaffAccess::canAtVenue($db, $placeId, $user, 'bookings');
                if (!$court || (!$team && (!VenuePublicationPolicy::visible($court) || !Appointment::bookable($court['category'])))) throw new DomainException('Place not found', 404);
                $ids = array_filter(explode(',', (string)($_GET['services'] ?? '')), 'strlen');
                return Appointment::slots($db, $court, (string)($_GET['date'] ?? ''), array_values($ids), DayBooking::now(), $team, $_GET['person'] ?? null);
            }, false);
            return;
        }
        if ($section === 'tokens' && $method === 'GET') {
            $this->run(function (PDO $db) use ($placeId) {
                $court = Appointment::place($db, $placeId);
                $user = Auth::user();
                $team = $court && $user && StaffAccess::canAtVenue($db, $placeId, $user, 'bookings');
                if (!$court || (!$team && (!VenuePublicationPolicy::visible($court) || !Appointment::bookable($court['category'])))) throw new DomainException('Place not found', 404);
                return ClinicToken::day($db, $court, (string)($_GET['date'] ?? substr(DayBooking::now(), 0, 10)), DayBooking::now(), $team);
            }, false);
            return;
        }
        $this->run(function (PDO $db, array $user) use ($placeId, $seg, $section, $method) {
            if ($section === 'tokens' && $method === 'POST') {
                $team = StaffAccess::canAtVenue($db, $placeId, $user, 'booking_changes');
                $court = Appointment::place($db, $placeId);
                if (!$court) throw new DomainException('Place not found', 404);
                $body = $this->body();
                if (($seg[3] ?? null) === 'next') {
                    if (!$team) throw new DomainException('Place not found', 404);
                    $r = ClinicToken::callNext($db, $court, (string)($body['date'] ?? substr(DayBooking::now(), 0, 10)), $body['session'] ?? null);
                    return ['message' => "Token {$r['serving']} called.", 'serving' => $r['serving'], 'queues' => $r['day']['sessions']];
                }
                $a = ClinicToken::book($db, $court, $user, $body, $team);
                http_response_code(201);
                return ['message' => $team ? 'Token given.' : "Token {$a['token']['no']}. Pay at the clinic.", 'appointment' => $a];
            }
            if ($section === 'appointments') {
                $team = StaffAccess::canAtVenue($db, $placeId, $user, $method === 'POST' ? 'booking_changes' : 'bookings');
                $court = Appointment::place($db, $placeId);
                if (!$court) throw new DomainException('Place not found', 404);
                if ($method === 'POST') {
                    $a = Appointment::book($db, $court, $user, $this->body(), $team);
                    http_response_code(201);
                    return ['message' => $team ? 'Booking added.' : 'Booked. Pay at the shop.', 'appointment' => $a];
                }
                if ($method === 'GET' && $team) return Appointment::day($db, $court, (string)($_GET['date'] ?? substr(DayBooking::now(), 0, 10)));
                throw new DomainException('Place not found', 404);
            }
            if ($section === 'menu') {
                $court = PlaceSetup::owned($db, $placeId, $user);
                // The same menu serves appointments and visits.
                if (!Appointment::isAppointment($court['category'] ?? null) && !Visit::isVisit($court['category'] ?? null)) throw new InvalidArgumentException('Choose a salon, garage, home service or similar kind first');
                $ref = $seg[3] ?? null;
                if ($ref === null && $method === 'GET') return ['menu' => Appointment::menu($db, $placeId, true), 'visit' => Visit::isVisit($court['category'] ?? null)];
                if ($ref === null && $method === 'POST') { http_response_code(201); return ['message' => 'Service added.', 'menu' => Appointment::saveMenuItem($db, $court, $this->body(), null)]; }
                if ($ref !== null && ctype_digit((string)$ref) && $method === 'PUT') return ['message' => 'Saved.', 'menu' => Appointment::saveMenuItem($db, $court, $this->body(), (int)$ref)];
                if ($ref !== null && ctype_digit((string)$ref) && $method === 'DELETE') return ['message' => 'Service removed. Bookings already made keep it.', 'menu' => Appointment::removeMenuItem($db, $court, (int)$ref)];
                throw new DomainException('Not found', 404);
            }
            throw new DomainException('Not found', 404);
        });
    }

    public function handle(array $seg): void
    {
        $this->run(function (PDO $db, array $user) use ($seg) {
            $method = $_SERVER['REQUEST_METHOD'];
            if (($seg[1] ?? '') === 'mine' && $method === 'GET') return Appointment::mine($db, $user);
            $id = isset($seg[1]) && ctype_digit((string)$seg[1]) ? (int)$seg[1] : 0;
            $action = $seg[2] ?? null;
            if ($action === null && $method === 'GET') {
                $a = Appointment::find($db, $id);
                $role = $a ? Appointment::role($db, $a, $user) : null;
                if ($role === null) throw new DomainException('Appointment not found', 404);
                return ['appointment' => Appointment::view($db, $a, $role)];
            }
            if ($method !== 'POST') throw new DomainException('Method not allowed', 405);
            $body = $this->body();
            if ($action === 'cancel') return ['message' => 'Appointment cancelled.', 'appointment' => Appointment::cancel($db, $id, $user, (string)($body['reason'] ?? ''))];
            if ($action === 'mark') {
                $as = (string)($body['as'] ?? '');
                $a = Appointment::mark($db, $id, $user, $as);
                return ['message' => ['arrived' => 'Marked arrived.', 'ready' => 'The customer is told it is ready.', 'done' => 'Marked done.', 'no_show' => 'Marked as a no-show.'][$as] ?? 'Saved.', 'appointment' => $a];
            }
            if ($action === 'ready-by') return ['message' => 'The customer is told.', 'appointment' => Appointment::setReadyBy($db, $id, $user, $body['ready_by'] ?? null)];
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
