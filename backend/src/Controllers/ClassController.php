<?php

require_once __DIR__ . '/../ClassBatch.php';
require_once __DIR__ . '/../ClassPlans.php';

/**
 * Classes (docs/services/CLASSES.md): batches, seats and monthly fees. The user always comes from the token.
 *
 *   GET  /places/:id/batches            the open batches with seats left (anyone; the team sees closed ones too)
 *   POST /places/:id/batches            the team adds a batch
 *   GET  /places/:id/fees               the fees due and overdue (the team)
 *   POST /batches/:id                   the team changes a batch
 *   POST /batches/:id/join              a customer joins {student_name, student_age}
 *   GET  /batches/:id/students          the students of a batch (the team)
 *   POST /batches/:id/students          the team adds a student {student_name, student_age, parent_name, phone, first_month_paid}
 *   GET  /classes/mine                  the customer's students
 *   GET  /students/:id                  one seat (the customer or the team)
 *   POST /students/:id/paid             the team marks the month due paid
 *   POST /students/:id/leave            the customer leaves, or the team removes {reason}
 *   POST /students/:id/class-done       the team marks a course class done {undo?}
 *   POST /students/:id/freeze           the member or the team freezes a paid membership {from, days}
 *   POST /batches/:id/trial             a customer books a trial {date, name}
 *   GET  /places/:id/trials             the coming trials (the team)
 *   POST /trials/:id/cancel             the customer or the team cancels a trial
 */
class ClassController
{
    public function forPlace(int $placeId, array $seg): void
    {
        $method = $_SERVER['REQUEST_METHOD'];
        $section = (string)($seg[2] ?? '');
        if ($section === 'batches' && $method === 'GET') {
            $this->run(function (PDO $db) use ($placeId) {
                $court = ClassBatch::place($db, $placeId);
                $user = Auth::user();
                $team = $court && $user && StaffAccess::canAtVenue($db, $placeId, $user, 'bookings');
                if (!$court || (!$team && (!VenuePublicationPolicy::visible($court) || !ClassBatch::bookable($court['category'])))) throw new DomainException('Place not found', 404);
                return ['batches' => ClassBatch::batches($db, $placeId, $team)];
            }, false);
            return;
        }
        $this->run(function (PDO $db, array $user) use ($placeId, $section, $method) {
            $court = ClassBatch::place($db, $placeId);
            if (!$court || !StaffAccess::canAtVenue($db, $placeId, $user, $method === 'POST' ? 'booking_changes' : 'bookings')) throw new DomainException('Place not found', 404);
            if ($section === 'batches' && $method === 'POST') {
                $b = ClassBatch::save($db, $court, null, $this->body());
                http_response_code(201);
                return ['message' => 'Batch added.', 'batch' => $b];
            }
            if ($section === 'fees' && $method === 'GET') return ['students' => ClassBatch::fees($db, $placeId)];
            if ($section === 'trials' && $method === 'GET') return ['trials' => ClassPlans::forPlace($db, $placeId)];
            throw new DomainException('Not found', 404);
        });
    }

    public function batches(array $seg): void
    {
        $this->run(function (PDO $db, array $user) use ($seg) {
            $method = $_SERVER['REQUEST_METHOD'];
            $id = isset($seg[1]) && ctype_digit((string)$seg[1]) ? (int)$seg[1] : 0;
            $action = $seg[2] ?? null;
            $batch = ClassBatch::batch($db, $id);
            if (!$batch) throw new DomainException('Batch not found', 404);
            $team = StaffAccess::canAtVenue($db, (int)$batch['court_id'], $user, $method === 'POST' ? 'booking_changes' : 'bookings');
            if ($action === 'join' && $method === 'POST') {
                $s = ClassBatch::join($db, $id, $user, $this->body(), false);
                http_response_code(201);
                return ['message' => 'Joined. Pay the fee at the class.', 'student' => $s];
            }
            if ($action === 'trial' && $method === 'POST') {
                $t = ClassPlans::bookTrial($db, $id, $user, $this->body());
                http_response_code(201);
                return ['message' => $t['fee'] > 0 ? 'Trial booked. Pay at the class.' : 'Free trial booked.', 'trial' => $t];
            }
            if (!$team) throw new DomainException('Batch not found', 404);
            if ($action === null && $method === 'POST') {
                $court = ClassBatch::place($db, (int)$batch['court_id']);
                if (!$court) throw new DomainException('Batch not found', 404);
                return ['message' => 'Batch saved.', 'batch' => ClassBatch::save($db, $court, $id, $this->body())];
            }
            if ($action === 'students' && $method === 'GET') return ['students' => ClassBatch::students($db, $id)];
            if ($action === 'students' && $method === 'POST') {
                $s = ClassBatch::join($db, $id, $user, $this->body(), true);
                http_response_code(201);
                return ['message' => 'Student added.', 'student' => $s];
            }
            throw new DomainException('Not found', 404);
        });
    }

    public function students(array $seg): void
    {
        $this->run(function (PDO $db, array $user) use ($seg) {
            $method = $_SERVER['REQUEST_METHOD'];
            if ($seg[0] === 'classes') {
                if (($seg[1] ?? '') === 'mine' && $method === 'GET') return ClassBatch::mine($db, $user) + ['trials' => ClassPlans::mine($db, $user)];
                throw new DomainException('Not found', 404);
            }
            $id = isset($seg[1]) && ctype_digit((string)$seg[1]) ? (int)$seg[1] : 0;
            $action = $seg[2] ?? null;
            if ($seg[0] === 'trials') {
                if ($action === 'cancel' && $method === 'POST') return ['message' => 'Trial cancelled.', 'trial' => ClassPlans::cancelTrial($db, $id, $user)];
                throw new DomainException('Not found', 404);
            }
            if ($action === null && $method === 'GET') {
                $s = ClassBatch::student($db, $id);
                $role = $s ? ClassBatch::role($db, $s, $user) : null;
                if ($role === null) throw new DomainException('Student not found', 404);
                return ['student' => ClassBatch::view($s, $role, DayBooking::now())];
            }
            if ($method !== 'POST') throw new DomainException('Method not allowed', 405);
            if ($action === 'paid') return ['message' => 'Marked paid.', 'student' => ClassBatch::paid($db, $id, $user)];
            if ($action === 'class-done') return ['message' => 'Saved.', 'student' => ClassCourse::markClass($db, $id, $user, ($this->body()['undo'] ?? false) === true)];
            if ($action === 'freeze') return ['message' => 'Frozen.', 'student' => ClassPlans::freeze($db, $id, $user, $this->body())];
            if ($action === 'leave') {
                $s = ClassBatch::leave($db, $id, $user, (string)($this->body()['reason'] ?? ''));
                return ['message' => $s['state'] === 'removed' ? 'Student removed.' : 'You have left the batch.', 'student' => $s];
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
