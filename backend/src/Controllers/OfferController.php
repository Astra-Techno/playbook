<?php

require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../Auth.php';
require_once __DIR__ . '/../StaffAccess.php';
require_once __DIR__ . '/../Offers.php';
require_once __DIR__ . '/../Points.php';

/**
 * Offers and loyalty (docs/offers/OFFERS.md).
 *   GET  /places/{id}/offers             the place's offers for customers (with their stamp cards);
 *                                        ?manage=1 every offer, for its owner
 *   POST /places/{id}/offers             the owner starts an offer
 *   POST /places/{id}/offers/estimate    what the last 30 days say a new offer would cost
 *   POST /offers/{id}/end                the owner ends an offer
 *   GET  /offers/near?lat=&lng=          offers near the customer, for Home
 *   GET  /rewards                        points, level, stamp cards, invite code, history
 *   POST /rewards/invite {code}          a new customer enters a friend's code
 * Only the owner (or a Reservd admin) runs offers: they cost the business money, so staff cannot.
 */
class OfferController
{
    private function json(int $code, array $body): void
    {
        http_response_code($code);
        echo json_encode($body);
    }

    private function body(): array
    {
        $b = json_decode(file_get_contents('php://input') ?: '[]', true);
        return is_array($b) ? $b : [];
    }

    private function today(): string
    {
        return date('Y-m-d');
    }

    private function owner(PDO $db, int $courtId): ?array
    {
        $user = Auth::require();
        if (!StaffAccess::canAtVenue($db, $courtId, $user, 'offers')) {
            $this->json(403, ['message' => 'Only the owner can run offers']);
            return null;
        }
        return $user;
    }

    public function forPlace(int $courtId, array $seg): void
    {
        $db = Database::getConnection();
        $method = $_SERVER['REQUEST_METHOD'];
        try {
            if ($method === 'GET' && !isset($seg[3])) {
                if (!empty($_GET['manage'])) {
                    if (!$this->owner($db, $courtId)) return;
                    $this->json(200, ['offers' => Offers::forBusiness($db, $courtId, $this->today())]);
                    return;
                }
                $user = Auth::user();
                $this->json(200, ['offers' => Offers::forPlace($db, $courtId, isset($user['id']) ? (int)$user['id'] : null, $this->today())]);
                return;
            }
            if ($method === 'POST' && !isset($seg[3])) {
                if (!($user = $this->owner($db, $courtId))) return;
                $offer = Offers::create($db, $courtId, $this->body(), (int)$user['id'], $this->today());
                // Customers who saved the place hear about it (once, unless they turned it off).
                if ($offer['starts_on'] <= $this->today()) {
                    try { require_once __DIR__ . '/../Reminders.php'; Reminders::offerStarted($db, $offer); }
                    catch (Throwable $e) { error_log('offer notice: ' . $e->getMessage()); }
                }
                $this->json(201, ['offer' => Offers::view($offer) + ['running' => true, 'code' => $offer['code'], 'used' => 0]]);
                return;
            }
            if ($method === 'POST' && ($seg[3] ?? '') === 'estimate' && !isset($seg[4])) {
                if (!$this->owner($db, $courtId)) return;
                $this->json(200, ['estimate' => Offers::estimate($db, $courtId, $this->body(), $this->today())]);
                return;
            }
            $this->json(404, ['message' => 'Not found']);
        } catch (InvalidArgumentException $e) {
            $this->json(422, ['message' => $e->getMessage()]);
        }
    }

    public function handle(array $seg): void
    {
        $db = Database::getConnection();
        $method = $_SERVER['REQUEST_METHOD'];
        try {
            if (($seg[0] ?? '') === 'offers' && ($seg[1] ?? '') === 'near' && $method === 'GET') {
                $lat = isset($_GET['lat']) && is_numeric($_GET['lat']) ? (float)$_GET['lat'] : null;
                $lng = isset($_GET['lng']) && is_numeric($_GET['lng']) ? (float)$_GET['lng'] : null;
                $this->json(200, ['offers' => self::near($db, $lat, $lng, $this->today())]);
                return;
            }
            if (($seg[0] ?? '') === 'offers' && isset($seg[1]) && ctype_digit((string)$seg[1]) && ($seg[2] ?? '') === 'end' && $method === 'POST') {
                $offer = Offers::find($db, (int)$seg[1]);
                if (!$offer) { $this->json(404, ['message' => 'Offer not found']); return; }
                if (!$this->owner($db, (int)$offer['court_id'])) return;
                Offers::end($db, (int)$offer['id']);
                $this->json(200, ['ok' => true]);
                return;
            }
            if (($seg[0] ?? '') === 'rewards' && !isset($seg[1]) && $method === 'GET') {
                $user = Auth::require();
                $this->json(200, self::rewards($db, $user, $this->today()));
                return;
            }
            if (($seg[0] ?? '') === 'rewards' && ($seg[1] ?? '') === 'invite' && $method === 'POST') {
                $user = Auth::require();
                Points::acceptInvite($db, (int)$user['id'], (string)($this->body()['code'] ?? ''));
                $this->json(200, ['ok' => true, 'message' => 'Done. You both get ' . Points::INVITE . ' points when your first booking is paid.']);
                return;
            }
            $this->json(404, ['message' => 'Not found']);
        } catch (InvalidArgumentException $e) {
            $this->json(422, ['message' => $e->getMessage()]);
        }
    }

    /** Offers for Home: running offers anyone can use at places near the customer, ending soonest first. */
    public static function near(PDO $db, ?float $lat, ?float $lng, string $today, int $max = 12): array
    {
        require_once __DIR__ . '/ExploreController.php';
        $places = [];
        foreach (ExploreController::candidates($db, $lat, $lng) as $p) $places[$p['id']] = $p;
        if (!$places) return [];
        $in = implode(',', array_fill(0, count($places), '?'));
        $s = $db->prepare("SELECT * FROM offers WHERE active = 1 AND audience <> 'code' AND starts_on <= ? AND (ends_on IS NULL OR ends_on >= ?) AND court_id IN ($in)");
        $s->execute(array_merge([$today, $today], array_keys($places)));
        $out = [];
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $o) {
            $p = $places[(int)$o['court_id']];
            unset($p['_row'], $p['free']);
            $out[] = Offers::view($o) + ['place' => $p];
        }
        usort($out, fn($a, $b) => strcmp($a['ends_on'] ?? '9999', $b['ends_on'] ?? '9999')
            ?: ($a['place']['distance_km'] ?? INF) <=> ($b['place']['distance_km'] ?? INF) ?: $a['id'] <=> $b['id']);
        return array_slice($out, 0, $max);
    }

    /** The Rewards page. */
    public static function rewards(PDO $db, array $user, string $today): array
    {
        $userId = (int)$user['id'];
        $balance = max(0, Points::balance($db, $userId));
        // Stamp cards: every "Nth free" offer at a place the customer has paid at.
        $s = $db->prepare("SELECT o.*, c.name AS place_name FROM offers o JOIN courts c ON c.id = o.court_id
            WHERE o.kind = 'nth_free' AND o.active = 1 AND (o.ends_on IS NULL OR o.ends_on >= ?)
              AND o.court_id IN (SELECT court_id FROM bookings WHERE user_id = ? AND payment_status = 'paid' AND status <> 'cancelled')
            ORDER BY o.id");
        $s->execute([$today, $userId]);
        require_once __DIR__ . '/../PlaceLook.php';
        $cards = [];
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $o) {
            $n = (int)$o['value'];
            $cards[] = ['offer_id' => (int)$o['id'], 'court_id' => (int)$o['court_id'], 'place' => $o['place_name'],
                'photo' => PlaceLook::of($db, (int)$o['court_id'])['photo'], 'have' => Offers::stamps($db, $o, $userId) % $n, 'need' => $n - 1,
                'title' => Offers::view($o)['title'], 'title_ta' => Offers::view($o)['title_ta']];
        }
        $invited = $db->prepare('SELECT rewarded_at FROM invites WHERE invitee_id = ?');
        $invited->execute([$userId]);
        $invite = $invited->fetch(PDO::FETCH_ASSOC);
        $paid = $db->prepare("SELECT 1 FROM payments WHERE user_id = ? AND status IN ('paid', 'refund_pending') LIMIT 1");
        $paid->execute([$userId]);
        $friends = $db->prepare('SELECT COUNT(*) FROM invites WHERE inviter_id = ? AND rewarded_at IS NOT NULL');
        $friends->execute([$userId]);
        return [
            'points' => $balance, 'worth' => $balance * Points::PAISE / 100,
            'rate' => ['earn_per_10' => Points::EARN_PER_10, 'point_paise' => Points::PAISE],
            'tier' => Points::tier($db, $userId, $today),
            'stamps' => $cards,
            'invite' => ['code' => Points::inviteCode($userId, $user['name'] ?? null), 'reward' => Points::INVITE, 'reward_rupees' => Points::INVITE * Points::PAISE / 100,
                'friends' => (int)$friends->fetchColumn(),
                // A new customer may still enter a friend's code.
                'can_enter' => !$invite && !$paid->fetchColumn(), 'entered' => (bool)$invite, 'rewarded' => $invite && $invite['rewarded_at'] !== null],
            'history' => Points::history($db, $userId),
        ];
    }
}
