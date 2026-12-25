<?php

require_once __DIR__ . '/../AccountLookup.php';

require_once __DIR__ . '/../Models/Court.php';
require_once __DIR__ . '/../Models/Booking.php';

class CourtController {

    // GET /api/courts?lat=12.9&lng=80.2          ← GPS proximity (25 km radius)
    // GET /api/courts?location=Chennai&type=turf  ← text search fallback
    // GET /api/courts?owner_id=3                  ← owner's own courts
    public function index() {
        $location = isset($_GET['location']) ? trim($_GET['location']) : null;
        $type     = isset($_GET['type'])     ? trim($_GET['type'])     : null;
        $owner_id = isset($_GET['owner_id']) ? (int)$_GET['owner_id'] : null;
        if ($owner_id !== null) {
            // Owner listings are private — require a valid token (query id is ignored below for non-admin).
            $authUser = Auth::require();
            if (($authUser['role'] ?? '') !== 'admin') {
                $owner_id = (int)$authUser['id'];
            }
        }
        $lat      = isset($_GET['lat'])      ? (float)$_GET['lat']    : null;
        $lng      = isset($_GET['lng'])      ? (float)$_GET['lng']    : null;
        $radius    = isset($_GET['radius'])    ? (int)$_GET['radius']    : 25;
        $adminList = !empty($_GET['admin_list']);
        $featured  = !empty($_GET['featured']);
        if ($adminList) {
            Auth::requireAdmin();
        }

        $court = new Court();
        $stmt  = $court->read($location, $type, $owner_id, $lat, $lng, $radius, $adminList, $featured);

        $courts_arr = ["records" => []];
        while ($row = $stmt->fetch(PDO::FETCH_ASSOC)) {
            $item = [
                "id"                  => $row["id"],
                "owner_id"            => $row["owner_id"],
                "name"                => $row["name"],
                "type"                => $row["type"],
                "description"         => $row["description"],
                "location"            => $row["location"],
                "hourly_rate"         => $row["hourly_rate"],
                "image_url"           => self::normalizeImageUrl($row["image_url"]),
                "lat"                 => $row["lat"],
                "lng"                 => $row["lng"],
                "open_time"           => $row["open_time"]           ?? "06:00:00",
                "close_time"          => $row["close_time"]          ?? "22:00:00",
                "morning_peak_start"  => $row["morning_peak_start"]  ?? "05:00:00",
                "morning_peak_end"    => $row["morning_peak_end"]    ?? "09:00:00",
                "evening_peak_start"  => $row["evening_peak_start"]  ?? "17:00:00",
                "evening_peak_end"    => $row["evening_peak_end"]    ?? "21:00:00",
                "peak_members_only"   => (bool)($row["peak_members_only"] ?? false),
                "amenities"           => $row["amenities"] ? json_decode($row["amenities"], true) : [],
                "is_verified"         => (bool)($row["is_verified"] ?? false),
                "avg_rating"          => isset($row["avg_rating"]) && $row["avg_rating"] !== null ? round((float)$row["avg_rating"], 1) : null,
                "review_count"        => (int)($row["review_count"] ?? 0),
                "is_featured"         => (bool)($row["is_featured"] ?? false),
            ];
            // Include distance (km) when GPS search was used
            if (isset($row["distance"])) {
                $item["distance_km"] = round((float)$row["distance"], 1);
            }
            if ($adminList) {
                $item["claim_status"] = $row["claim_status"] ?? null;
            }
            if ($owner_id !== null || $adminList) {
                // The owner's own list shows which venues are switched off and which are still private.
                $item["accepting_bookings"] = (int)($row["accepting_bookings"] ?? 1);
                $item["publication_state"]  = VenuePublicationPolicy::state($row);
                $item["is_public"]          = VenuePublicationPolicy::visible($row);
            }
            $courts_arr["records"][] = $item;
        }
        self::addFromRates($courts_arr["records"]);
        http_response_code(200);
        echo json_encode($courts_arr);
    }

    // GET /api/courts/:id
    /**
     * Lists show the cheapest bookable rate: a venue whose spaces have their own
     * rates is never advertised at a base rate nobody can book.
     * from_rate is that cheapest rate; rate_varies says the spaces differ from it.
     */
    private static function addFromRates(array &$records): void {
        $ids = array_values(array_unique(array_map(fn($r) => (int)$r['id'], $records)));
        if (!$ids) return;
        $marks = implode(',', array_fill(0, count($ids), '?'));
        $db = Database::getConnection();
        $stmt = $db->prepare(
            "SELECT sc.court_id,
                    MIN(COALESCE(sc.hourly_rate, c.hourly_rate)) AS low,
                    MAX(COALESCE(sc.hourly_rate, c.hourly_rate)) AS high
             FROM sub_courts sc JOIN courts c ON c.id = sc.court_id
             WHERE sc.court_id IN ($marks)
             GROUP BY sc.court_id"
        );
        $stmt->execute($ids);
        $spaces = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $row) $spaces[(int)$row['court_id']] = $row;
        foreach ($records as &$r) {
            $s = $spaces[(int)$r['id']] ?? null;
            $r['from_rate']   = $s ? $s['low'] : $r['hourly_rate'];
            $r['rate_varies'] = $s ? ((float)$s['low'] !== (float)$s['high']) : false;
        }
        unset($r);
    }

    public function show($id) {
        $db   = Database::getConnection();
        Court::ensureListing($db);
        $stmt = $db->prepare("
            SELECT c.*,
                   AVG(r.rating) AS avg_rating,
                   COUNT(r.id)   AS review_count
            FROM courts c
            LEFT JOIN reviews r ON r.court_id = c.id
            WHERE c.id = ?
            GROUP BY c.id
            LIMIT 1
        ");
        $stmt->execute([$id]);
        $row  = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$row) { http_response_code(404); echo json_encode(['message' => 'Not found']); return; }
        // A private venue (draft, under review, pending claim, suspended) is "not found" to the
        // public. Its owner, staff and admins get a read-only preview of the same page.
        $preview = false;
        if (!VenuePublicationPolicy::visible($row)) {
            if (!VenuePublicationPolicy::canPreview($db, (int)$id, Auth::user())) {
                http_response_code(404); echo json_encode(['message' => 'Not found']); return;
            }
            $preview = true;
        }
        $row['publication_state'] = VenuePublicationPolicy::state($row);
        $row['bookable']     = VenuePublicationPolicy::bookable($row);
        $row['preview']      = $preview;
        $row['amenities']    = $row['amenities'] ? json_decode($row['amenities'], true) : [];
        $row['avg_rating']   = $row['avg_rating']   !== null ? round((float)$row['avg_rating'], 1) : null;
        $row['review_count'] = (int)$row['review_count'];
        $row['image_url']    = self::normalizeImageUrl($row['image_url']);
        http_response_code(200);
        echo json_encode(['court' => $row]);
    }

    // POST /courts/:id/availability { available: true|false }
    public function setAvailability(int $id): void {
        $user = Auth::require();
        $db = Database::getConnection();
        Court::ensureListing($db);
        $body = json_decode(file_get_contents('php://input'), true);
        if (!is_array($body) || !array_key_exists('available', $body)) {
            http_response_code(400);
            echo json_encode(['message' => 'available is required']);
            return;
        }
        $open = !empty($body['available']) ? 1 : 0;
        $stmt = $db->prepare('SELECT owner_id FROM courts WHERE id = ?');
        $stmt->execute([$id]);
        $ownerId = $stmt->fetchColumn();
        if ($ownerId === false) {
            http_response_code(404);
            echo json_encode(['message' => 'Venue not found']);
            return;
        }
        if ((int)$ownerId !== (int)$user['id'] && ($user['role'] ?? '') !== 'admin') {
            http_response_code(403);
            echo json_encode(['message' => 'Forbidden']);
            return;
        }
        // Only the pause switch changes here. It never publishes a draft: a private venue
        // stays private whatever this is set to (VenuePublicationPolicy::bookable).
        $db->prepare('UPDATE courts SET accepting_bookings = ? WHERE id = ?')->execute([$open, $id]);
        $row = VenuePublicationPolicy::load($db, $id) ?? [];
        echo json_encode([
            'accepting_bookings' => $open,
            'publication_state'  => VenuePublicationPolicy::state($row),
            'is_public'          => VenuePublicationPolicy::visible($row),
        ]);
    }

    /**
     * GET /courts/available-at?date=YYYY-MM-DD&start=HH:MM&duration_minutes=60&lat=&lng=&radius=25
     * Public — courts near lat/lng with at least one bookable unit free for the window.
     */
    public function availableAt() {
        $date     = $_GET['date'] ?? '';
        $startT   = trim($_GET['start'] ?? '');
        $duration = max(15, min(24 * 60, (int)($_GET['duration_minutes'] ?? 60)));
        $lat      = isset($_GET['lat']) ? (float)$_GET['lat'] : null;
        $lng      = isset($_GET['lng']) ? (float)$_GET['lng'] : null;
        $radius   = isset($_GET['radius']) ? (int)$_GET['radius'] : 25;

        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date)) {
            http_response_code(400);
            echo json_encode(['message' => 'Invalid date — use YYYY-MM-DD']);
            return;
        }
        if ($startT === '' || !preg_match('/^\d{1,2}:\d{2}(:\d{2})?$/', $startT)) {
            http_response_code(400);
            echo json_encode(['message' => 'start is required — use HH:MM']);
            return;
        }
        if ($lat === null || $lng === null) {
            http_response_code(400);
            echo json_encode(['message' => 'lat and lng are required']);
            return;
        }

        if (strlen($startT) <= 5) {
            $startT .= ':00';
        }

        $start_dt = $date . ' ' . $startT;
        if (strtotime($start_dt) === false) {
            http_response_code(400);
            echo json_encode(['message' => 'Invalid datetime']);
            return;
        }
        $end_dt = date('Y-m-d H:i:s', strtotime($start_dt) + $duration * 60);

        $booking = new Booking();
        $court   = new Court();
        // One sport only: ?type=shuttle, as in GET /courts, so a venue with several sports counts for each.
        $type    = trim((string)($_GET['type'] ?? '')) ?: 'All';
        $stmt    = $court->read(null, $type, null, $lat, $lng, $radius, false);
        $playerId = (int)(Auth::user()['id'] ?? 0);

        $records = [];
        while ($row = $stmt->fetch(PDO::FETCH_ASSOC)) {
            if (!$this->courtOpenForWindow($row, $start_dt, $end_dt)) {
                continue;
            }
            if (!$this->courtHasSlotFor($booking, $row, $start_dt, $end_dt, $playerId)) {
                continue;
            }
            $records[] = [
                'id'             => (int)$row['id'],
                'name'           => $row['name'],
                'type'           => $row['type'],
                'location'       => $row['location'],
                'hourly_rate'    => $row['hourly_rate'],
                'image_url'      => self::normalizeImageUrl($row['image_url']),
                'lat'            => $row['lat'],
                'lng'            => $row['lng'],
                'distance_km'    => isset($row['distance']) ? round((float)$row['distance'], 1) : null,
                'avg_rating'     => isset($row['avg_rating']) && $row['avg_rating'] !== null ? round((float)$row['avg_rating'], 1) : null,
                'review_count'   => (int)($row['review_count'] ?? 0),
            ];
        }

        http_response_code(200);
        echo json_encode([
            'window'  => ['start' => $start_dt, 'end' => $end_dt, 'duration_minutes' => $duration],
            'records' => $records,
        ]);
    }

    // GET /courts/free-soon?ids=1,2&from=YYYY-MM-DD HH:MM:SS&hours=3
    // `from` is the player's local next full hour, so the server clock's zone doesn't matter.
    public function freeSoon() {
        require_once __DIR__ . '/../FreeSoon.php';
        $ids = FreeSoon::ids((string)($_GET['ids'] ?? ''));
        $windows = FreeSoon::windows((string)($_GET['from'] ?? ''), (int)($_GET['hours'] ?? 3));
        if (!$ids || !$windows) {
            http_response_code(400);
            echo json_encode(['message' => 'ids and from (YYYY-MM-DD HH:MM:SS) are required']);
            return;
        }
        $booking = new Booking();
        $ids = VenuePublicationPolicy::filterIds($booking->conn, $ids);
        if (!$ids) { echo json_encode(['free_from' => (object)[]]); return; }
        $marks = implode(',', array_fill(0, count($ids), '?'));
        $stmt = $booking->conn->prepare("SELECT id, open_time, close_time FROM courts WHERE id IN ($marks)");
        $stmt->execute($ids);
        $free = [];
        while ($row = $stmt->fetch(PDO::FETCH_ASSOC)) {
            foreach ($windows as [$start, $end]) {
                if ($this->courtOpenForWindow($row, $start, $end) && $this->courtHasFreeSlot($booking, (int)$row['id'], $start, $end)) {
                    $free[(string)$row['id']] = $start;
                    break;
                }
            }
        }
        http_response_code(200);
        echo json_encode(['free_from' => (object)$free]);
    }

    // GET /courts/day-strip?ids=1,2&date=YYYY-MM-DD
    // Each venue's day as 17 letters (6 AM..10 PM slots): c closed, t taken, p free at peak, f free.
    // Uses the same opening-hours and availability checks as booking. Past hours are greyed by the client.
    public function dayStrip() {
        require_once __DIR__ . '/../FreeSoon.php';
        require_once __DIR__ . '/../PeakAccess.php';
        // shortcut: ~4 queries per venue-hour (stops at the first free space); capped at 8 venues. Add a per-day cache if list pages get slow.
        $ids = array_slice(FreeSoon::ids((string)($_GET['ids'] ?? '')), 0, 8);
        $date = (string)($_GET['date'] ?? '');
        $windows = FreeSoon::dayWindows($date);
        if (!$ids || !$windows) {
            http_response_code(400);
            echo json_encode(['message' => 'ids and date (YYYY-MM-DD) are required']);
            return;
        }
        $booking = new Booking();
        $ids = VenuePublicationPolicy::filterIds($booking->conn, $ids);
        if (!$ids) {
            $empty = ['date' => $date, 'first_hour' => FreeSoon::STRIP_FIRST_HOUR, 'strips' => (object)[]];
            if (($_GET['from'] ?? '') === 'auto') $empty['first_hours'] = (object)[];
            echo json_encode($empty);
            return;
        }
        $marks = implode(',', array_fill(0, count($ids), '?'));
        $stmt = $booking->conn->prepare("SELECT * FROM courts WHERE id IN ($marks)");
        $stmt->execute($ids);
        // ?from=auto: each strip starts at its venue's opening hour if before 6 AM,
        // listed in first_hours. Without it every strip starts at 6 AM, as older apps expect.
        $auto = ($_GET['from'] ?? '') === 'auto';
        $strips = [];
        $firstHours = [];
        while ($row = $stmt->fetch(PDO::FETCH_ASSOC)) {
            $strip = '';
            $first = $auto ? FreeSoon::venueFirstHour($row['open_time'] ?? null) : FreeSoon::STRIP_FIRST_HOUR;
            $firstHours[(string)$row['id']] = $first;
            foreach (FreeSoon::dayWindows($date, $first) as [$start, $end]) {
                $open = $this->courtOpenForWindow($row, $start, $end);
                $free = $open && $this->courtHasFreeSlot($booking, (int)$row['id'], $start, $end);
                $strip .= FreeSoon::stateChar($open, $free, PeakAccess::getPeakType($start, $row) !== null);
            }
            $strips[(string)$row['id']] = $strip;
        }
        http_response_code(200);
        $out = ['date' => $date, 'first_hour' => FreeSoon::STRIP_FIRST_HOUR, 'strips' => (object)$strips];
        if ($auto) $out['first_hours'] = (object)$firstHours;
        echo json_encode($out);
    }

    // GET /courts/day-board?court_id=2&date=YYYY-MM-DD
    // Every bookable hour of every space with its price, for "pick the time, then the court".
    // Past hours are left in; the client greys them by the player's own clock.
    public function dayBoard() {
        require_once __DIR__ . '/../DayBoard.php';
        $courtId = (int)($_GET['court_id'] ?? 0);
        $date = (string)($_GET['date'] ?? '');
        $day = DateTime::createFromFormat('!Y-m-d', $date);
        if ($courtId <= 0 || !$day || $day->format('Y-m-d') !== $date) {
            http_response_code(400);
            echo json_encode(['message' => 'court_id and date (YYYY-MM-DD) are required']);
            return;
        }
        $booking = new Booking();
        $db = $booking->conn;
        $stmt = $db->prepare('SELECT * FROM courts WHERE id = ?');
        $stmt->execute([$courtId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        // Same people who can open the venue page: anyone for a public venue, its team for a private one.
        if (!$court || (!VenuePublicationPolicy::visible($court) && !VenuePublicationPolicy::canPreview($db, $courtId, Auth::user()))) {
            http_response_code(404);
            echo json_encode(['message' => 'Venue not found']);
            return;
        }
        $stmt = $db->prepare('SELECT * FROM sub_courts WHERE court_id = ? ORDER BY sort_order, id');
        $stmt->execute([$courtId]);
        $spaces = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $stmt = $db->prepare('SELECT * FROM pricing_rules WHERE court_id = ?');
        $stmt->execute([$courtId]);
        $rules = $stmt->fetchAll(PDO::FETCH_ASSOC);
        // shortcut: ~4 queries per space-hour, like day-strip. Load the day once if a venue has many spaces.
        $booked = $db->prepare("SELECT COUNT(*) FROM bookings WHERE court_id = ? AND (sub_court_id = ? OR sub_court_id IS NULL) AND start_time < ? AND end_time > ? AND status = 'confirmed'");
        $board = DayBoard::build($court, $spaces, $rules, $date,
            fn(string $start, string $end, ?int $space) => $booking->isSlotAvailable($courtId, $start, $end, $space),
            function (string $start, string $end, int $space) use ($booked, $courtId): int {
                $booked->execute([$courtId, $space, $end, $start]);
                return (int)$booked->fetchColumn();
            });
        echo json_encode(['date' => $date] + $board);
    }

    private function courtOpenForWindow(array $court, string $start_dt, string $end_dt): bool {
        return ScheduleRules::windowInsideHours(
            substr($court['open_time'] ?? '06:00:00', 0, 8),
            substr($court['close_time'] ?? '22:00:00', 0, 8),
            $start_dt,
            $end_dt
        );
    }

    /**
     * Is a space free that this player may book? The venue page's rule: an hour kept for
     * members does not count for anyone without the membership that opens it.
     */
    private function courtHasSlotFor(Booking $booking, array $court, string $start_dt, string $end_dt, int $playerId): bool {
        require_once __DIR__ . '/../Models/Subscription.php';
        $stmt = $booking->conn->prepare('SELECT * FROM sub_courts WHERE court_id = ? ORDER BY id');
        $stmt->execute([$court['id']]);
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) ?: [null] as $space) {
            $spaceId = $space === null ? null : (int)$space['id'];
            if (!$booking->isSlotAvailable((int)$court['id'], $start_dt, $end_dt, $spaceId)) continue;
            $locked = false;
            for ($at = strtotime($start_dt); $at < strtotime($end_dt) && !$locked; $at += 3600) {
                $locked = Subscription::peakBlocked($court, $space, date('Y-m-d H:i:s', $at), $playerId) !== null;
            }
            if (!$locked) return true;
        }
        return false;
    }

    private function courtHasFreeSlot(Booking $booking, int $court_id, string $start_dt, string $end_dt): bool {
        $stmt = $booking->conn->prepare('SELECT id FROM sub_courts WHERE court_id = ? ORDER BY id');
        $stmt->execute([$court_id]);
        $ids = $stmt->fetchAll(PDO::FETCH_COLUMN);
        if (empty($ids)) {
            return $booking->isSlotAvailable($court_id, $start_dt, $end_dt, null);
        }
        foreach ($ids as $sid) {
            if ($booking->isSlotAvailable($court_id, $start_dt, $end_dt, (int)$sid)) {
                return true;
            }
        }
        return false;
    }

    // POST /api/courts
    /**
     * Saves the landmark, the phone players may call and pay-at-venue, when the request sends them.
     * Separate from the main save so an older app that does not send them never clears them.
     * @return string|null an error message, or null when saved or nothing to save
     */
    private function saveContact(PDO $db, int $courtId, $data): ?string
    {
        $sets = [];
        $vals = [];
        if (is_object($data) && property_exists($data, 'landmark')) {
            $landmark = trim((string)$data->landmark);
            if (strlen($landmark) > 160) return 'The landmark is too long.';
            $sets[] = 'landmark = ?';
            $vals[] = $landmark === '' ? null : $landmark;
        }
        if (is_object($data) && property_exists($data, 'contact_phone')) {
            $raw = trim((string)$data->contact_phone);
            $phone = $raw === '' ? '' : AccountLookup::normalize($raw);
            if ($raw !== '' && $phone === '') return 'Enter a 10-digit mobile number for the venue phone.';
            $sets[] = 'contact_phone = ?';
            $vals[] = $phone === '' ? null : $phone;
        }
        if (is_object($data) && property_exists($data, 'pay_at_venue')) {
            $sets[] = 'pay_at_venue = ?';
            $vals[] = !empty($data->pay_at_venue) ? 1 : 0;
        }
        if ($sets) {
            $vals[] = $courtId;
            $db->prepare('UPDATE courts SET ' . implode(', ', $sets) . ' WHERE id = ?')->execute($vals);
        }
        return null;
    }

    public function create() {
        $authUser = Auth::require();
        $data     = json_decode(file_get_contents("php://input"));

        if (isset($data->hourly_rate) && (!is_numeric($data->hourly_rate) || (float)$data->hourly_rate <= 0)) {
            http_response_code(422);
            echo json_encode(['message' => 'The hourly rate must be a number above zero.']);
            return;
        }
        if (!empty($data->name) && !empty($data->hourly_rate)) {
            $court = new Court();
            $court->owner_id    = (int)$authUser['id']; // always from token
            $court->name        = $data->name;
            $court->type        = $data->type        ?? 'other';
            $court->description = $data->description ?? '';
            $court->location    = $data->location    ?? '';
            $court->hourly_rate = $data->hourly_rate;
            $court->image_url   = $data->image_url   ?? '';
            $court->lat                 = isset($data->lat)  ? (float)$data->lat : null;
            $court->lng                 = isset($data->lng)  ? (float)$data->lng : null;
            $court->open_time           = $data->open_time          ?? '06:00:00';
            $court->close_time          = $data->close_time         ?? '22:00:00';
            $court->morning_peak_start  = $data->morning_peak_start ?? '05:00:00';
            $court->morning_peak_end    = $data->morning_peak_end   ?? '09:00:00';
            $court->evening_peak_start  = $data->evening_peak_start ?? '17:00:00';
            $court->evening_peak_end    = $data->evening_peak_end   ?? '21:00:00';
            $court->peak_members_only   = !empty($data->peak_members_only) ? 1 : 0;
            $court->amenities           = isset($data->amenities) ? json_encode($data->amenities) : null;

            if ($court->create()) {
                $db    = Database::getConnection();
                $newId = (int)$db->lastInsertId();
                $isLive = $court->publication_state === VenuePublicationPolicy::LIVE;
                if ($newId && $court->lat && $court->lng) {
                    // A private venue links its place but tells nobody it is live yet;
                    // players who asked for it hear when the owner starts taking bookings.
                    $this->autoLinkPlace($newId, (float)$court->lat, (float)$court->lng, (string)$court->name, $db, $isLive);
                }
                if ($newId) {
                    $this->saveContact($db, $newId, $data); // a bad phone here is dropped; the edit form says why
                }
                http_response_code(201);
                echo json_encode([
                    "message"           => $isLive ? "Court was created." : "Venue saved. It stays private until you start taking bookings.",
                    "id"                => $newId,
                    "publication_state" => $court->publication_state,
                ]);
            } else {
                http_response_code(503);
                echo json_encode(["message" => "Unable to create court."]);
            }
        } else {
            http_response_code(400);
            echo json_encode(["message" => "Data is incomplete."]);
        }
    }

    // POST /courts/claim  { place_id, hourly_rate, description?, proof_url? }
    public function claim() {
        $authUser    = Auth::require();
        $owner_id    = (int)$authUser['id'];
        $data        = json_decode(file_get_contents("php://input"));
        $place_id    = (int)($data->place_id    ?? 0);
        $hourly_rate = (float)($data->hourly_rate ?? 0);
        $proof_url   = trim($data->proof_url ?? '');

        if (!$place_id || !$hourly_rate) {
            http_response_code(400);
            echo json_encode(['message' => 'place_id and hourly_rate are required']);
            return;
        }

        $db = Database::getConnection();

        // Ensure claim columns exist
        try { $db->exec("ALTER TABLE courts ADD COLUMN claim_status ENUM('pending','approved','rejected') NULL DEFAULT NULL"); } catch (Exception $e) {}
        try { $db->exec("ALTER TABLE courts ADD COLUMN claim_proof_url TEXT NULL"); } catch (Exception $e) {}
        try { $db->exec("ALTER TABLE courts ADD COLUMN claim_rejection_reason TEXT NULL"); } catch (Exception $e) {}

        // Fetch the ghost place (allow re-claim only if previous court was rejected)
        $stmt = $db->prepare(
            "SELECT p.*, c.id as existing_court_id, c.claim_status as existing_status
             FROM places p
             LEFT JOIN courts c ON c.id = p.court_id
             WHERE p.id = ?"
        );
        $stmt->execute([$place_id]);
        $place = $stmt->fetch(PDO::FETCH_ASSOC);

        if (!$place) {
            http_response_code(404);
            echo json_encode(['message' => 'Venue not found']);
            return;
        }

        // Block if already claimed (pending or approved)
        if ($place['existing_court_id'] && in_array($place['existing_status'], ['pending', 'approved'])) {
            http_response_code(409);
            $msg = $place['existing_status'] === 'approved'
                ? 'This venue has already been claimed and approved.'
                : 'A claim for this venue is already under review.';
            echo json_encode(['message' => $msg]);
            return;
        }

        // Create court — starts as pending (hidden from public listings)
        $court              = new Court();
        $court->owner_id    = $owner_id;
        // The claim sheet lets the owner correct the scraped place name.
        $court->name        = trim((string)($data->place_name ?? '')) ?: $place['name'];
        $court->type        = $place['type']    ?? 'other';
        $court->location    = $place['address'] ?? '';
        $court->lat         = $place['lat']     ?? null;
        $court->lng         = $place['lng']     ?? null;
        $court->image_url   = $place['photo_reference'] ?? '';
        $court->hourly_rate = $hourly_rate;
        $court->description = trim($data->description ?? '');
        $court->open_time         = '06:00:00';
        $court->close_time        = '22:00:00';
        $court->morning_peak_start = '05:00:00';
        $court->morning_peak_end   = '09:00:00';
        $court->evening_peak_start = '17:00:00';
        $court->evening_peak_end   = '21:00:00';
        $court->peak_members_only  = 0;
        $court->amenities          = null;

        if (!$court->create()) {
            http_response_code(503);
            echo json_encode(['message' => 'Failed to create court']);
            return;
        }

        $newId = (int)$db->lastInsertId();

        // Set claim_status = pending + proof url
        $db->prepare("UPDATE courts SET claim_status = 'pending', claim_proof_url = ? WHERE id = ?")
           ->execute([$proof_url ?: null, $newId]);

        // Link place to this court (but NOT mark as 'onboarded' yet — wait for approval)
        $db->prepare("UPDATE places SET status = 'contacted', court_id = ? WHERE id = ?")
           ->execute([$newId, $place_id]);

        // Fetch user (role not yet upgraded — happens on approval)
        $uStmt = $db->prepare("SELECT id, name, phone, role, avatar_url, bio, skill_level, sport_preferences FROM users WHERE id = ?");
        $uStmt->execute([$owner_id]);
        $user = $uStmt->fetch(PDO::FETCH_ASSOC);

        http_response_code(201);
        echo json_encode([
            'message'   => 'Claim submitted! Our team will verify and approve within 24–48 hours.',
            'court_id'  => $newId,
            'status'    => 'pending',
            'user'      => $user,
        ]);
    }

    // GET  /courts/claims?admin_id=X
    // PUT  /courts/claims/:id/approve { admin_id }
    // PUT  /courts/claims/:id/reject  { admin_id, reason }
    public function listClaims() {
        $db = Database::getConnection();
        $stmt = $db->query(
            "SELECT c.id, c.name, c.type, c.location, c.hourly_rate,
                    c.claim_status, c.claim_proof_url, c.claim_rejection_reason,
                    c.created_at, c.owner_id,
                    u.name AS owner_name, u.phone AS owner_phone, u.avatar_url AS owner_avatar
             FROM courts c
             JOIN users u ON u.id = c.owner_id
             WHERE c.claim_status IS NOT NULL
             ORDER BY FIELD(c.claim_status,'pending','rejected','approved'), c.created_at DESC"
        );
        echo json_encode(['claims' => $stmt->fetchAll(PDO::FETCH_ASSOC)]);
    }

    public function approveClaim($court_id) {
        $authUser = Auth::requireAdmin();
        $db = Database::getConnection();

        // Get court + owner
        $cStmt = $db->prepare("SELECT owner_id, claim_status FROM courts WHERE id = ?");
        $cStmt->execute([$court_id]);
        $court = $cStmt->fetch(PDO::FETCH_ASSOC);
        if (!$court) { http_response_code(404); echo json_encode(['message' => 'Court not found']); return; }

        // Approve: update court status, mark place onboarded
        $db->prepare("UPDATE courts SET claim_status = 'approved' WHERE id = ?")
           ->execute([$court_id]);
        $db->prepare("UPDATE places SET status = 'onboarded' WHERE court_id = ?")
           ->execute([$court_id]);

        $row = VenuePublicationPolicy::load($db, (int)$court_id) ?? [];
        http_response_code(200);
        echo json_encode([
            'message' => VenuePublicationPolicy::visible($row)
                ? 'Claim approved. Court is now live.'
                : 'Claim approved. The venue stays private until the owner starts taking bookings.',
            'publication_state' => VenuePublicationPolicy::state($row),
        ]);
    }

    public function rejectClaim($court_id) {
        $authUser = Auth::requireAdmin();
        $data     = json_decode(file_get_contents("php://input"));
        $reason   = trim($data->reason ?? 'Claim rejected by admin.');
        $db = Database::getConnection();

        $db->prepare("UPDATE courts SET claim_status = 'rejected', claim_rejection_reason = ? WHERE id = ?")
           ->execute([$reason, $court_id]);
        // Free up the place for re-claiming
        $db->prepare("UPDATE places SET status = 'pending', court_id = NULL WHERE court_id = ?")
           ->execute([$court_id]);

        http_response_code(200);
        echo json_encode(['message' => 'Claim rejected.']);
    }

    // Rewrite localhost/dev image URLs to the current server's URL
    private static function normalizeImageUrl(?string $url): string {
        if (!$url) return '';
        if (strpos($url, 'localhost') !== false || strpos($url, '127.0.0.1') !== false) {
            if (preg_match('|/uploads/([^?#\s]+)$|', $url, $m)) {
                $protocol  = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off') ? 'https' : 'http';
                $host      = $_SERVER['HTTP_HOST'];
                $scriptDir = rtrim(dirname($_SERVER['SCRIPT_NAME']), '/\\');
                return $protocol . '://' . $host . $scriptDir . '/uploads/' . $m[1];
            }
        }
        return $url;
    }

    // Auto-link newly created court to a nearby ghost place (within ~200 m)
    private function autoLinkPlace(int $courtId, float $lat, float $lng, string $courtName, PDO $db, bool $notify = true): void
    {
        // 0.002 deg ≈ 200 m
        $delta = 0.002;
        $stmt  = $db->prepare(
            "SELECT id FROM places
             WHERE status IN ('unregistered','contacted')
               AND court_id IS NULL
               AND lat BETWEEN ? AND ?
               AND lng BETWEEN ? AND ?
             ORDER BY request_count DESC
             LIMIT 1"
        );
        $stmt->execute([$lat - $delta, $lat + $delta, $lng - $delta, $lng + $delta]);
        $place = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$place) return;

        $placeId = (int)$place['id'];

        if (!$notify) {
            // Private venue: link it so the place is not offered for claiming, but it is not onboarded yet.
            $db->prepare(
                "UPDATE places SET court_id = ?, status = 'contacted', updated_at = NOW() WHERE id = ?"
            )->execute([$courtId, $placeId]);
            return;
        }

        // Link and mark onboarded
        $db->prepare(
            "UPDATE places SET court_id = ?, status = 'onboarded', updated_at = NOW() WHERE id = ?"
        )->execute([$courtId, $placeId]);

        // Get all interested user IDs
        $uStmt = $db->prepare("SELECT user_id FROM service_requests WHERE place_id = ?");
        $uStmt->execute([$placeId]);
        $userIds = $uStmt->fetchAll(PDO::FETCH_COLUMN);

        if (empty($userIds)) return;

        // Ensure user_notifications table exists
        $db->exec("
            CREATE TABLE IF NOT EXISTS user_notifications (
                id         INT AUTO_INCREMENT PRIMARY KEY,
                user_id    INT          NOT NULL,
                type       VARCHAR(50)  NOT NULL,
                title      VARCHAR(255) NOT NULL,
                body       TEXT,
                court_id   INT          DEFAULT NULL,
                read_at    DATETIME     DEFAULT NULL,
                created_at DATETIME     DEFAULT CURRENT_TIMESTAMP
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
        ");

        $nStmt = $db->prepare(
            "INSERT INTO user_notifications (user_id, type, title, body, court_id)
             VALUES (?, 'venue_live', ?, ?, ?)"
        );
        foreach ($userIds as $uid) {
            $nStmt->execute([
                (int)$uid,
                'A venue you requested is now on KoCourt!',
                "{$courtName} is now available for booking.",
                $courtId,
            ]);
        }
    }

    // PUT /api/courts/:id
    public function update($id) {
        $authUser = Auth::require();
        $owner_id = (int)$authUser['id'];
        $data     = json_decode(file_get_contents("php://input"));
        $db   = Database::getConnection();
        $chk  = $db->prepare("SELECT * FROM courts WHERE id=? AND owner_id=?");
        $chk->execute([$id, $owner_id]);
        $old = $chk->fetch(PDO::FETCH_ASSOC);
        if (!$old) { http_response_code(403); echo json_encode(['message' => 'Not authorised']); return; }
        if (trim((string)($data->name ?? '')) === '') {
            http_response_code(422); echo json_encode(['message' => 'Enter the venue name.']); return;
        }
        if (!is_numeric($data->hourly_rate ?? null) || (float)$data->hourly_rate <= 0) {
            http_response_code(422); echo json_encode(['message' => 'The hourly rate must be a number above zero.']); return;
        }
        $contactError = $this->saveContact($db, (int)$id, $data);
        if ($contactError !== null) { http_response_code(422); echo json_encode(['message' => $contactError]); return; }
        $db->prepare("UPDATE courts SET
            name=?, type=?, description=?, location=?, hourly_rate=?, image_url=?,
            lat=?, lng=?, open_time=?, close_time=?,
            morning_peak_start=?, morning_peak_end=?,
            evening_peak_start=?, evening_peak_end=?, peak_members_only=?,
            amenities=?
            WHERE id=? AND owner_id=?")->execute([
            // A field the client leaves out keeps its saved value: the owner app's edit form
            // has no peak settings, and saving it must not reset peak hours or members-only.
            $data->name        ?? '', $data->type        ?? $old['type'],
            $data->description ?? $old['description'], $data->location ?? $old['location'],
            $data->hourly_rate ?? 0,  $data->image_url   ?? $old['image_url'],
            isset($data->lat)  ? (float)$data->lat  : $old['lat'],
            isset($data->lng)  ? (float)$data->lng  : $old['lng'],
            $data->open_time          ?? $old['open_time'],
            $data->close_time         ?? $old['close_time'],
            $data->morning_peak_start ?? $old['morning_peak_start'],
            $data->morning_peak_end   ?? $old['morning_peak_end'],
            $data->evening_peak_start ?? $old['evening_peak_start'],
            $data->evening_peak_end   ?? $old['evening_peak_end'],
            property_exists($data, 'peak_members_only') ? (!empty($data->peak_members_only) ? 1 : 0) : (int)$old['peak_members_only'],
            isset($data->amenities) ? json_encode($data->amenities) : $old['amenities'],
            $id, $owner_id
        ]);
        http_response_code(200);
        echo json_encode(['message' => 'Court updated.']);
    }

    // PUT /api/courts/:id/verify
    public function verify($id) {
        Auth::requireAdmin();
        $data     = json_decode(file_get_contents("php://input"));
        $verified = isset($data->is_verified) ? (int)$data->is_verified : 1;
        $db = Database::getConnection();
        $db->prepare("UPDATE courts SET is_verified=? WHERE id=?")->execute([$verified, $id]);
        http_response_code(200);
        echo json_encode(['message' => 'Court verification updated.', 'is_verified' => (bool)$verified]);
    }

    // PUT /api/courts/:id/featured
    public function toggleFeatured($id) {
        Auth::requireAdmin();
        $data     = json_decode(file_get_contents("php://input"));
        $featured = isset($data->is_featured) ? (int)$data->is_featured : 1;
        $db = Database::getConnection();
        $db->prepare("UPDATE courts SET is_featured=? WHERE id=?")->execute([$featured, $id]);
        http_response_code(200);
        echo json_encode(['message' => 'Court featured status updated.', 'is_featured' => (bool)$featured]);
    }

    // DELETE /api/courts/:id
    public function delete($id) {
        $authUser = Auth::require();
        $owner_id = (int)$authUser['id'];
        $db  = Database::getConnection();
        $chk = $db->prepare("SELECT id FROM courts WHERE id=? AND owner_id=?");
        $chk->execute([$id, $owner_id]);
        if (!$chk->fetch()) { http_response_code(403); echo json_encode(['message' => 'Not authorised']); return; }
        $now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
        $upcoming = $db->prepare(
            "SELECT COUNT(*) FROM bookings WHERE court_id = ? AND status <> 'cancelled' AND end_time > ?"
        );
        $upcoming->execute([$id, $now]);
        if ((int)$upcoming->fetchColumn() > 0) {
            http_response_code(409);
            echo json_encode(['message' => 'This venue still has an upcoming booking. Cancel those bookings or wait until they end before deleting it.']);
            return;
        }
        $db->prepare("DELETE FROM courts WHERE id=? AND owner_id=?")->execute([$id, $owner_id]);
        http_response_code(200);
        echo json_encode(['message' => 'Court deleted.']);
    }
}
