<?php

require_once __DIR__ . '/../AdminAccess.php';
require_once __DIR__ . '/../AdminLog.php';
require_once __DIR__ . '/../HomeCards.php';

/**
 * The customer Home's banners and collections, set from the admin dashboard.
 *
 *   GET    /admin/home-cards        every card, with the choices for the form
 *   POST   /admin/home-cards        add one {place, title, title_ta, line, line_ta, badge, badge_ta,
 *                                   cta, cta_ta, section, kind, art, tone, sort_order, active, starts_on, ends_on}
 *   PUT    /admin/home-cards/:id    change one (same fields)
 *   DELETE /admin/home-cards/:id    remove one
 */
class HomeCardController
{
    public function handle(array $seg): void
    {
        header('Content-Type: application/json');
        $user = Auth::require();
        $method = $_SERVER['REQUEST_METHOD'];
        try {
            if (!AdminAccess::allowed($user, $method === 'GET' ? 'view' : 'businesses')) throw new DomainException('Not found', 404);
            $db = Database::getConnection();
            $id = isset($seg[2]) && ctype_digit((string)$seg[2]) ? (int)$seg[2] : 0;
            if (isset($seg[2]) && !$id || isset($seg[3])) throw new DomainException('Not found', 404);
            $b = json_decode((string)file_get_contents('php://input'), true) ?: [];
            if (!$id && $method === 'GET') {
                echo json_encode(['cards' => HomeCards::all($db), 'tones' => HomeCards::TONES, 'arts' => HomeCards::ARTS, 'sections' => HomeCards::SECTIONS, 'defaults' => HomeCards::DEFAULTS]);
                return;
            }
            if (!$id && $method === 'POST') {
                $card = HomeCards::create($db, $b);
                AdminLog::write($db, $user, 'home_card_add', null, null, ['card' => $card['id'], 'title' => $card['title']]);
                http_response_code(201);
                echo json_encode(['message' => 'Added to Home.', 'card' => $card]);
                return;
            }
            if ($id && $method === 'PUT') {
                $card = HomeCards::update($db, $id, $b);
                AdminLog::write($db, $user, 'home_card_change', null, null, ['card' => $id, 'title' => $card['title']]);
                echo json_encode(['message' => 'Saved.', 'card' => $card]);
                return;
            }
            if ($id && $method === 'DELETE') {
                $card = HomeCards::find($db, $id);
                HomeCards::delete($db, $id);
                AdminLog::write($db, $user, 'home_card_remove', null, null, ['card' => $id, 'title' => $card['title']]);
                echo json_encode(['message' => 'Removed from Home.']);
                return;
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
}
