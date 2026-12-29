<?php

require_once __DIR__ . '/../Trust.php';
require_once __DIR__ . '/../HelpChat.php';
require_once __DIR__ . '/../SampleOffers.php';
require_once __DIR__ . '/../DayBooking.php';

/**
 * Step 6, trust and help (docs/trust/TRUST.md):
 *   GET    /places/{id}/trust          why a customer can trust this place
 *   GET    /help                       (signed in) my help chats
 *   POST   /help                       (signed in) {topic, message, booking_id?, court_id?} → chat
 *   GET    /help/inbox?court_id&status (KoCourt team or business) chats to answer
 *   GET    /help/{id}                  the chat with its messages, booking and refund
 *   POST   /help/{id}/messages         {message}
 *   POST   /help/{id}/solved           {solved} (the customer)
 *   GET|POST|DELETE /admin/sample-offers  (admin 'businesses') sample offers at chosen places
 */
class TrustController
{
    public function handle(array $seg): void
    {
        header('Content-Type: application/json');
        $db = Database::getConnection();
        $method = $_SERVER['REQUEST_METHOD'];
        $now = DayBooking::now();
        try {
            if ($seg[0] === 'places' && ($seg[2] ?? '') === 'trust' && $method === 'GET' && !isset($seg[3])) {
                $t = Trust::of($db, (int)$seg[1], $now);
                if ($t === null) { $this->out(404, ['message' => 'Place not found']); return; }
                $this->out(200, ['trust' => $t]); return;
            }
            if ($seg[0] === 'help') {
                $user = Auth::require();
                $one = $seg[1] ?? null;
                if ($one === null) {
                    if ($method === 'GET') { $this->out(200, ['chats' => HelpChat::mine($db, (int)$user['id'])]); return; }
                    if ($method === 'POST') { $this->out(201, ['chat' => HelpChat::start($db, $user, $this->body(), $now)]); return; }
                }
                if ($one === 'inbox' && $method === 'GET' && !isset($seg[2])) {
                    $court = isset($_GET['court_id']) && ctype_digit((string)$_GET['court_id']) ? (int)$_GET['court_id'] : null;
                    $this->out(200, ['chats' => HelpChat::inbox($db, $user, $court, isset($_GET['status']) ? (string)$_GET['status'] : null),
                        'kocourt' => HelpChat::isKoCourt($user)]); return;
                }
                if ($one !== null && ctype_digit((string)$one)) {
                    $id = (int)$one;
                    $what = $seg[2] ?? null;
                    if ($what === null && $method === 'GET') { $this->out(200, ['chat' => HelpChat::one($db, $user, $id, $now)]); return; }
                    if ($what === 'messages' && $method === 'POST' && !isset($seg[3])) { $this->out(200, ['chat' => HelpChat::reply($db, $user, $id, $this->body()['message'] ?? '', $now)]); return; }
                    if ($what === 'solved' && $method === 'POST' && !isset($seg[3])) { $this->out(200, ['chat' => HelpChat::solved($db, $user, $id, !empty($this->body()['solved']), $now)]); return; }
                }
            }
            if ($seg[0] === 'admin' && ($seg[1] ?? '') === 'sample-offers' && !isset($seg[2])) {
                $admin = AdminAccess::require('businesses');
                $today = substr($now, 0, 10);
                if ($method === 'GET') { $this->out(200, ['places' => SampleOffers::running($db, $today), 'days' => SampleOffers::SAMPLE_DAYS]); return; }
                if ($method === 'POST') { $this->out(200, SampleOffers::add($db, (array)($this->body()['court_ids'] ?? []), $admin, $today)); return; }
                if ($method === 'DELETE') { $this->out(200, SampleOffers::removeAll($db, $admin)); return; }
            }
        } catch (InvalidArgumentException $e) {
            $this->out(422, ['message' => $e->getMessage()]); return;
        } catch (DomainException $e) {
            $this->out($e->getCode() ?: 400, ['message' => $e->getMessage()]); return;
        }
        $this->out(404, ['message' => 'Not found']);
    }

    private function body(): array
    {
        $b = json_decode((string)file_get_contents('php://input'), true);
        return is_array($b) ? $b : [];
    }

    private function out(int $code, array $body): void
    {
        http_response_code($code);
        echo json_encode($body);
    }
}
