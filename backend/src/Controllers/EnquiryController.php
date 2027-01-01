<?php

require_once __DIR__ . '/../Enquiry.php';

/**
 * Enquiries and quotes (day booking PR 4). The user always comes from the token.
 *
 *   POST /places/:id/enquiries            player sends an enquiry {sub_court_id, sessions, event_type, guests, message}
 *   GET  /places/:id/enquiries?status=    the venue's inbox (owner, staff)
 *   GET  /enquiries/mine                  the player's enquiries and quotes
 *   GET  /enquiries/:id                   one enquiry (player or venue)
 *   POST /enquiries/:id/quote             venue {price, note, valid_hours: 24|48|72|168|336, token?}; holds the dates
 *   POST /enquiries/:id/visit             venue {at: 'Y-m-d H:i'}; when it comes to see the site (home work)
 *   POST /enquiries/:id/decline           venue {reason}
 *   POST /enquiries/:id/withdraw          player
 */
class EnquiryController
{
    public function forPlace(int $placeId): void
    {
        $this->run(function (PDO $db, array $user) use ($placeId) {
            if ($_SERVER['REQUEST_METHOD'] === 'POST') {
                $enquiry = Enquiry::create($db, $placeId, $user, $this->body());
                http_response_code(201);
                return ['message' => 'Enquiry sent. The place will reply here.', 'enquiry' => Enquiry::view($db, $enquiry, 'player')];
            }
            if ($_SERVER['REQUEST_METHOD'] !== 'GET') throw new DomainException('Method not allowed', 405);
            if (!StaffAccess::canAtVenue($db, $placeId, $user, 'bookings')) throw new DomainException('Place not found', 404);
            $status = (string)($_GET['status'] ?? 'open');
            $where = $status === 'open' ? "e.status IN ('new', 'quoted')" : ($status === 'all' ? '1 = 1' : 'e.status = ?');
            $args = $status === 'open' || $status === 'all' ? [$placeId] : [$placeId, $status];
            $stmt = $db->prepare("SELECT e.*, c.name AS place, c.owner_id, c.category FROM hall_enquiries e JOIN courts c ON c.id = e.court_id
                WHERE e.court_id = ? AND $where ORDER BY FIELD(e.status, 'new', 'quoted') DESC, e.updated_at DESC LIMIT 100");
            $stmt->execute($args);
            return ['enquiries' => array_map(fn($e) => Enquiry::view($db, $e, 'venue'), $stmt->fetchAll(PDO::FETCH_ASSOC))];
        });
    }

    public function handle(array $seg): void
    {
        $this->run(function (PDO $db, array $user) use ($seg) {
            $method = $_SERVER['REQUEST_METHOD'];
            if (($seg[1] ?? '') === 'mine' && $method === 'GET') {
                $stmt = $db->prepare('SELECT e.*, c.name AS place, c.owner_id, c.category FROM hall_enquiries e JOIN courts c ON c.id = e.court_id WHERE e.user_id = ? ORDER BY e.updated_at DESC LIMIT 100');
                $stmt->execute([(int)$user['id']]);
                return ['enquiries' => array_map(fn($e) => Enquiry::view($db, $e, 'player'), $stmt->fetchAll(PDO::FETCH_ASSOC))];
            }
            if (($seg[1] ?? '') === 'several' && !isset($seg[2]) && $method === 'POST') {
                $r = Enquiry::createSeveral($db, $user, $this->body());
                http_response_code(201);
                $n = count($r['sent']);
                return ['message' => $r['refused'] ? "Sent to $n of " . ($n + count($r['refused'])) . '. They will reply with a price.' : "Sent to all $n. They will reply with a price.",
                    'request_key' => $r['request_key'], 'enquiries' => array_map(fn($e) => Enquiry::view($db, $e, 'player'), $r['sent']), 'refused' => $r['refused']];
            }
            $id = isset($seg[1]) && ctype_digit((string)$seg[1]) ? (int)$seg[1] : 0;
            $action = $seg[2] ?? null;
            if ($action === null && $method === 'GET') {
                $enquiry = Enquiry::find($db, $id);
                $role = $enquiry ? Enquiry::role($db, $enquiry, $user) : null;
                if ($role === null) throw new DomainException('Enquiry not found', 404);
                return ['enquiry' => Enquiry::view($db, $enquiry, $role)];
            }
            if ($method !== 'POST') throw new DomainException('Method not allowed', 405);
            $body = $this->body();
            if ($action === 'quote') {
                return ['message' => 'Quote sent. The dates are held for the customer until it runs out.', 'enquiry' => Enquiry::view($db, Enquiry::quote($db, $id, $user, $body), 'venue')];
            }
            if ($action === 'visit') {
                return ['message' => 'Visit time sent. The customer is told.', 'enquiry' => Enquiry::view($db, Enquiry::visit($db, $id, $user, $body), 'venue')];
            }
            if ($action === 'decline' || $action === 'withdraw') {
                $role = $action === 'decline' ? 'venue' : 'player';
                return ['message' => $action === 'decline' ? 'Enquiry declined.' : 'Enquiry withdrawn.', 'enquiry' => Enquiry::view($db, Enquiry::close($db, $id, $user, $action, (string)($body['reason'] ?? '')), $role)];
            }
            throw new DomainException('Not found', 404);
        });
    }

    private function run(callable $fn): void
    {
        header('Content-Type: application/json');
        $user = Auth::require();
        $db = Database::getConnection();
        try {
            echo json_encode($fn($db, $user));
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
        $body = json_decode(file_get_contents('php://input') ?: '{}', true);
        return is_array($body) ? $body : [];
    }
}
