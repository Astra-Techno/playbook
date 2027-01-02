<?php

require_once __DIR__ . '/BookingAssist.php';
require_once __DIR__ . '/BusinessCategory.php';

/**
 * KoCourt for AI assistants (docs: voice and AI booking, step 4). An MCP server over plain HTTP:
 * POST /mcp with JSON-RPC 2.0 (initialize, tools/list, tools/call, ping), answered as JSON.
 *
 * Four tools: find places, a place's menu, its free times on a day, and prepare a booking. Nothing
 * here books or charges: prepare_booking gives a link that opens the place page filled in, where
 * the customer signs in and taps Book themselves. The link stops filling in after 30 minutes.
 * No sign-in, no phone numbers or addresses of customers; each caller is rate-limited.
 */
class McpServer
{
    public const PROTOCOL = '2025-06-18';
    public const LINK_MINUTES = 30;
    public const MAX_PLACES = 10;

    public function __construct(private PDO $db, private string $now, private string $site = 'https://www.kocourt.com') {}

    /** One JSON-RPC message in, the reply out (null for a notification, which gets no reply). */
    public function handle(mixed $msg): ?array
    {
        if (!is_array($msg) || ($msg['jsonrpc'] ?? null) !== '2.0' || !is_string($msg['method'] ?? null)) {
            return self::error($msg['id'] ?? null, -32600, 'Invalid request');
        }
        $id = $msg['id'] ?? null;
        $params = is_array($msg['params'] ?? null) ? $msg['params'] : [];
        if (!array_key_exists('id', $msg)) return null; // notifications/initialized and the like
        return match ($msg['method']) {
            'initialize' => self::result($id, [
                'protocolVersion' => is_string($params['protocolVersion'] ?? null) ? $params['protocolVersion'] : self::PROTOCOL,
                'capabilities' => ['tools' => ['listChanged' => false]],
                'serverInfo' => ['name' => 'kocourt', 'title' => 'KoCourt', 'version' => '1.0.0'],
                'instructions' => 'Find local businesses in Tamil Nadu (salons, clinics, garages, home services, caterers, halls and more), '
                    . 'see their menus and real free times, and prepare a booking. You cannot book or pay: prepare_booking returns a link '
                    . 'the customer opens to check the details and tap Book. Share that link with them.',
            ]),
            'ping' => self::result($id, (object)[]),
            'tools/list' => self::result($id, ['tools' => self::tools()]),
            'tools/call' => $this->call($id, (string)($params['name'] ?? ''), is_array($params['arguments'] ?? null) ? $params['arguments'] : []),
            default => self::error($id, -32601, 'Method not found'),
        };
    }

    public static function tools(): array
    {
        $obj = fn(array $props, array $required = []) => ['type' => 'object', 'properties' => (object)$props, 'required' => $required, 'additionalProperties' => false];
        $ro = ['readOnlyHint' => true, 'openWorldHint' => false];
        return [
            ['name' => 'find_places', 'title' => 'Find places',
                'description' => 'Find bookable local businesses by what the customer needs (e.g. "salon", "haircut", "caterer", "plumber", "wedding hall") and town.',
                'inputSchema' => $obj([
                    'what' => ['type' => 'string', 'description' => 'What they need: a kind of business, a service, or a business name.', 'maxLength' => 80],
                    'town' => ['type' => 'string', 'description' => 'Town or area, e.g. "Sivakasi".', 'maxLength' => 60],
                ], ['what']),
                'annotations' => $ro],
            ['name' => 'place_menu', 'title' => 'Place menu',
                'description' => 'A place\'s services with price and time, opening hours and how it books.',
                'inputSchema' => $obj(['place_id' => ['type' => 'integer', 'minimum' => 1]], ['place_id']),
                'annotations' => $ro],
            ['name' => 'free_times', 'title' => 'Free times',
                'description' => 'Free start times (or arrival windows for home visits) at a place on a date, for the chosen services. From the business\'s real calendar.',
                'inputSchema' => $obj([
                    'place_id' => ['type' => 'integer', 'minimum' => 1],
                    'date' => ['type' => 'string', 'description' => 'YYYY-MM-DD', 'pattern' => '^\\d{4}-\\d{2}-\\d{2}$'],
                    'service_ids' => ['type' => 'array', 'items' => ['type' => 'integer'], 'maxItems' => 5, 'description' => 'From place_menu.'],
                ], ['place_id', 'date', 'service_ids']),
                'annotations' => $ro],
            ['name' => 'prepare_booking', 'title' => 'Prepare a booking',
                'description' => 'Prepare a booking from the customer\'s own words (English or Tamil), e.g. "haircut and shave tomorrow evening" or '
                    . '"wedding catering for 300 on 27 Jan". Returns what was understood and a link, valid 30 minutes, that opens the booking filled in. '
                    . 'Nothing is booked until the customer taps Book on that page. Do not include the customer\'s phone number or address.',
                'inputSchema' => $obj([
                    'place_id' => ['type' => 'integer', 'minimum' => 1],
                    'request' => ['type' => 'string', 'maxLength' => BookingAssist::MAX_TEXT],
                ], ['place_id', 'request']),
                'annotations' => ['readOnlyHint' => true, 'openWorldHint' => false]],
        ];
    }

    private function call(mixed $id, string $name, array $args): array
    {
        try {
            $out = match ($name) {
                'find_places' => $this->findPlaces((string)($args['what'] ?? ''), (string)($args['town'] ?? '')),
                'place_menu' => $this->menu(self::placeId($args)),
                'free_times' => $this->freeTimes(self::placeId($args), (string)($args['date'] ?? ''), array_values(array_filter(array_map('intval', (array)($args['service_ids'] ?? []))))),
                'prepare_booking' => $this->prepare(self::placeId($args), (string)($args['request'] ?? '')),
                default => null,
            };
            if ($out === null) return self::error($id, -32602, 'Unknown tool: ' . mb_substr($name, 0, 40));
            return self::result($id, ['content' => [['type' => 'text', 'text' => json_encode($out, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES)]],
                'structuredContent' => $out, 'isError' => false]);
        } catch (InvalidArgumentException | DomainException $e) {
            // A tool error the assistant can read and recover from.
            return self::result($id, ['content' => [['type' => 'text', 'text' => $e->getMessage()]], 'isError' => true]);
        }
    }

    // ── Tools ────────────────────────────────────────────────────────────

    public function findPlaces(string $what, string $town): array
    {
        $what = trim(mb_strtolower($what));
        $town = trim($town);
        if ($what === '') throw new InvalidArgumentException('Say what they need, e.g. "salon" or "caterer".');
        $kinds = self::kindsFor($what);
        $where = [VenuePublicationPolicy::visibleSql('c')];
        $args = [];
        if ($kinds) {
            $where[] = 'c.category IN (' . implode(',', array_fill(0, count($kinds), '?')) . ')';
            array_push($args, ...$kinds);
        } else {
            // Not a kind: a business name, or a service on a menu.
            $where[] = '(c.name LIKE ? OR EXISTS (SELECT 1 FROM appointment_services a WHERE a.court_id = c.id AND a.active = 1 AND a.name LIKE ?))';
            $like = '%' . addcslashes($what, '%_\\') . '%';
            array_push($args, $like, $like);
        }
        if ($town !== '') {
            $where[] = '(c.location LIKE ? OR c.landmark LIKE ?)';
            $t = '%' . addcslashes($town, '%_\\') . '%';
            array_push($args, $t, $t);
        }
        $stmt = $this->db->prepare('SELECT c.id, c.name, c.category, c.location, c.accepting_bookings,
                (SELECT AVG(r.rating) FROM reviews r WHERE r.court_id = c.id) AS rating,
                (SELECT COUNT(*) FROM reviews r WHERE r.court_id = c.id) AS reviews
            FROM courts c JOIN booking_profiles p ON p.court_id = c.id
            WHERE ' . implode(' AND ', $where) . ' ORDER BY reviews DESC, c.id LIMIT ' . self::MAX_PLACES);
        $stmt->execute($args);
        $labels = array_column(BusinessCategory::catalogue(), 'label', 'key');
        $places = array_map(fn($r) => [
            'place_id' => (int)$r['id'],
            'name' => $r['name'],
            'kind' => $labels[$r['category']] ?? $r['category'],
            'books' => self::books($r['category']),
            'where' => $r['location'],
            'rating' => $r['rating'] !== null ? round((float)$r['rating'], 1) : null,
            'reviews' => (int)$r['reviews'],
            'taking_bookings' => (int)$r['accepting_bookings'] === 1,
            'page' => $this->site . '/places/' . (int)$r['id'],
        ], $stmt->fetchAll(PDO::FETCH_ASSOC));
        return ['places' => $places, 'note' => $places ? null : 'Nothing found. Try another word or leave out the town.'];
    }

    public function menu(int $placeId): array
    {
        $court = $this->court($placeId);
        $books = self::books($court['category']);
        $out = ['place_id' => $placeId, 'name' => $court['name'], 'books' => $books];
        if (in_array($books, ['time', 'home visit'], true)) {
            $out['services'] = array_map(fn($m) => ['service_id' => $m['id'], 'name' => $m['name'], 'minutes' => $m['minutes'], 'price_rupees' => $m['price']],
                Appointment::menu($this->db, $placeId));
            $out['hours'] = Appointment::hhmm($court['open_time'], Appointment::OPEN) . '–' . Appointment::hhmm($court['close_time'], Appointment::CLOSE);
            $days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
            $out['closed_on'] = array_map(fn($d) => $days[$d] ?? $d, Appointment::closedList($court['closed_days'] ?? null));
        } elseif ($books === 'enquiry') {
            $out['note'] = 'They reply with a price. Use prepare_booking with the function, date, meals and guests.';
        } else {
            $out['note'] = 'Book on the place page.';
        }
        $out['page'] = $this->site . '/places/' . $placeId;
        return $out;
    }

    public function freeTimes(int $placeId, string $date, array $serviceIds): array
    {
        $court = $this->court($placeId);
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date)) throw new InvalidArgumentException('date must be YYYY-MM-DD');
        if (!$serviceIds) throw new InvalidArgumentException('Pick at least one service_id from place_menu.');
        if (Visit::isVisit($court['category'])) {
            $reply = Visit::slots($this->db, $court, $date, $serviceIds, $this->now);
            $free = array_values(array_map(fn($w) => $w['from'] . '–' . $w['to'], array_filter($reply['windows'] ?? [], fn($w) => !empty($w['free']))));
            return ['place_id' => $placeId, 'date' => $date, 'arrival_windows' => $free, 'urgent_today' => !empty($reply['urgent'])];
        }
        if (!Appointment::isAppointment($court['category'])) throw new InvalidArgumentException('This place does not book by time. Use prepare_booking.');
        $reply = Appointment::slots($this->db, $court, $date, $serviceIds, $this->now);
        if (($reply['closed'] ?? null) === 'tokens') return ['place_id' => $placeId, 'date' => $date, 'note' => 'This clinic gives tokens by session. Use prepare_booking.'];
        $free = array_values(array_map(fn($t) => $t['time'], array_filter($reply['times'] ?? [], fn($t) => !empty($t['free']))));
        return ['place_id' => $placeId, 'date' => $date, 'free_times' => $free, 'note' => $free ? null : 'No free time that day.'];
    }

    public function prepare(int $placeId, string $request): array
    {
        $this->court($placeId);
        $reply = BookingAssist::forPlace($this->db, $placeId, $request, $this->now);
        $fill = $reply['prefill'];
        $until = strtotime($this->now) + self::LINK_MINUTES * 60;
        $link = $this->site . '/places/' . $placeId . '?' . http_build_query(self::linkQuery($fill) + ['until' => $until]);
        // Services by name too, so the assistant can say what is chosen.
        $names = array_column(Appointment::menu($this->db, $placeId), 'name', 'id');
        $understood = $fill;
        if (!empty($fill['services'])) $understood['services'] = array_map(fn($i) => ['service_id' => $i, 'name' => $names[$i] ?? null], $fill['services']);
        return [
            'place_id' => $placeId,
            'understood' => (object)$understood,
            'still_to_choose' => $reply['missing'],
            'confirm_link' => $link,
            'link_valid_minutes' => self::LINK_MINUTES,
            'booked' => false,
            'next' => 'Send the customer the confirm_link. They check the details and tap Book themselves; nothing is booked or paid until then.',
        ];
    }

    /**
     * The confirm link's query: the exact choices, never the words ("tomorrow" would change at midnight).
     * The app and the website read the same keys: s (service ids), day, at (time, visit window or
     * "urgent"), fn (function), meals, guests; and until (unix time) after which nothing is filled in.
     */
    public static function linkQuery(array $fill): array
    {
        return array_filter([
            's' => !empty($fill['services']) ? implode(',', array_map('intval', $fill['services'])) : null,
            'day' => $fill['date'] ?? null,
            'at' => $fill['time'] ?? $fill['window'] ?? null,
            'fn' => $fill['function'] ?? null,
            'meals' => !empty($fill['meals']) ? implode(',', $fill['meals']) : null,
            'guests' => $fill['guests'] ?? null,
        ], fn($v) => $v !== null && $v !== '');
    }

    // ── Helpers ──────────────────────────────────────────────────────────

    /** The kinds of business a word names: by key or label ("salon", "catering"), or a service they offer. */
    public static function kindsFor(string $what): array
    {
        $what = mb_strtolower(trim($what));
        $words = [
            'haircut' => 'salon', 'hair cut' => 'salon', 'barber' => 'salon', 'shave' => 'salon', 'beauty' => 'salon', 'parlour' => 'salon',
            'food' => 'caterer', 'catering' => 'caterer', 'cook' => 'caterer', 'marriage hall' => 'mahal', 'wedding hall' => 'mahal', 'kalyana mandapam' => 'mahal',
            'doctor' => 'clinic', 'dentist' => 'dental', 'car wash' => 'car_wash', 'bike service' => 'bike_service', 'mechanic' => 'bike_service',
        ];
        $keys = array_column(BusinessCategory::catalogue(), 'key');
        $hit = [];
        foreach ($words as $word => $key) if (str_contains($what, $word) && in_array($key, $keys, true)) $hit[] = $key;
        foreach (BusinessCategory::catalogue() as $c) {
            $label = mb_strtolower((string)$c['label']);
            $key = str_replace('_', ' ', (string)$c['key']);
            if ($what === $key || $what === $label || str_contains($label, $what) || (mb_strlen($what) >= 4 && str_contains($what, $key))
                || (isset($c['label_ta']) && $c['label_ta'] !== '' && str_contains($what, mb_strtolower((string)$c['label_ta'])))) $hit[] = (string)$c['key'];
        }
        return array_values(array_unique($hit));
    }

    private static function books(?string $category): string
    {
        return Appointment::isAppointment($category) ? 'time' : (Visit::isVisit($category) ? 'home visit' : (ServiceBooking::isService($category) ? 'enquiry' : 'on the page'));
    }

    private function court(int $placeId): array
    {
        $stmt = $this->db->prepare('SELECT c.*, p.closed_days, p.details, p.token_setup, p.service_area_km FROM courts c JOIN booking_profiles p ON p.court_id = c.id WHERE c.id = ?');
        $stmt->execute([$placeId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$court || !VenuePublicationPolicy::visible($court)) throw new DomainException('Place not found', 404);
        return $court;
    }

    private static function placeId(array $args): int
    {
        $id = $args['place_id'] ?? null;
        if (!is_numeric($id) || (int)$id < 1) throw new InvalidArgumentException('place_id is needed (from find_places).');
        return (int)$id;
    }

    private static function result(mixed $id, mixed $result): array
    {
        return ['jsonrpc' => '2.0', 'id' => $id, 'result' => $result];
    }

    private static function error(mixed $id, int $code, string $message): array
    {
        return ['jsonrpc' => '2.0', 'id' => $id, 'error' => ['code' => $code, 'message' => $message]];
    }
}
