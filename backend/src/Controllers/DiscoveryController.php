<?php

require_once __DIR__ . '/../Discovery.php';
require_once __DIR__ . '/../SlotWatch.php';
require_once __DIR__ . '/../Reminders.php';
require_once __DIR__ . '/../DayBooking.php';

/**
 * Step 5, discovery and reminders (docs/discovery/DISCOVERY.md):
 *   GET    /search?q&lat&lng&section&open_now&offers&min_price&max_price&min_rating&km&features&sort
 *                                   {total, results: [Home card + offer, open_now, free]}
 *   GET    /search/suggest?q&lat&lng   {kinds, places} as the customer types
 *   GET    /search/trending?lat&lng    {trending: [{label, label_ta, section, q, booked}]}
 *   GET    /watches                    (signed in) {watches}
 *   POST   /places/{id}/watch          (signed in) {day, start_hour, end_hour, sub_court_id?} → {watch}
 *   DELETE /watches/{id}               (signed in) stop one
 *   GET    /me/reminders, POST /me/reminders  (signed in) {reminder_minutes, notify_watch, notify_offers}
 */
class DiscoveryController
{
    public function handle(array $seg): void
    {
        header('Content-Type: application/json');
        $db = Database::getConnection();
        $method = $_SERVER['REQUEST_METHOD'];
        $now = DayBooking::now();
        $coord = fn($k) => isset($_GET[$k]) && is_numeric($_GET[$k]) && abs((float)$_GET[$k]) <= 180 ? (float)$_GET[$k] : null;
        try {
            if ($seg[0] === 'search' && $method === 'GET') {
                $what = $seg[1] ?? '';
                if ($what === '') {
                    $f = Discovery::filters($_GET);
                    $found = Discovery::search($db, $f, $coord('lat'), $coord('lng'), $now);
                    // Places on Google Maps that are not on KoCourt yet, below the KoCourt results.
                    $found['google'] = [];
                    if ($coord('lat') !== null && $coord('lng') !== null && empty($_GET['google_off'])) {
                        try {
                            require_once __DIR__ . '/PlacesController.php';
                            $found['google'] = (new PlacesController())->forSearch($f['q'], $f['section'], $coord('lat'), $coord('lng'));
                        } catch (Throwable $e) {
                            // The KoCourt results still go back.
                        }
                    }
                    $this->out(200, $found); return;
                }
                if ($what === 'suggest') { $this->out(200, Discovery::suggest($db, (string)($_GET['q'] ?? ''), $coord('lat'), $coord('lng'))); return; }
                if ($what === 'trending') { $this->out(200, ['trending' => Discovery::trending($db, $coord('lat'), $coord('lng'))]); return; }
            }
            if ($seg[0] === 'watches') {
                $user = Auth::require();
                if ($method === 'GET' && !isset($seg[1])) { $this->out(200, ['watches' => SlotWatch::forUser($db, (int)$user['id'], $now)]); return; }
                if ($method === 'DELETE' && isset($seg[1]) && ctype_digit((string)$seg[1]) && !isset($seg[2])) {
                    if (!SlotWatch::stop($db, (int)$user['id'], (int)$seg[1])) { $this->out(404, ['message' => 'Watch not found']); return; }
                    $this->out(200, ['stopped' => true]); return;
                }
            }
            if ($seg[0] === 'places' && ($seg[2] ?? '') === 'watch' && $method === 'POST' && !isset($seg[3])) {
                $user = Auth::require();
                $this->out(201, ['watch' => SlotWatch::create($db, (int)$user['id'], (int)$seg[1], $this->body(), $now)]); return;
            }
            if ($seg[0] === 'me' && ($seg[1] ?? '') === 'reminders' && !isset($seg[2])) {
                $user = Auth::require();
                if ($method === 'GET') { $this->out(200, Reminders::settings($db, (int)$user['id'])); return; }
                if ($method === 'POST' || $method === 'PUT') { $this->out(200, Reminders::save($db, (int)$user['id'], $this->body())); return; }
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
