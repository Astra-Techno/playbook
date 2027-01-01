<?php

require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../VenuePublicationPolicy.php';
require_once __DIR__ . '/../BusinessCategory.php';

class Court {
    private $conn;
    private $table_name = "courts";

    public $id;
    public $owner_id;
    public $name;
    public $type;
    public $description;
    public $location;
    public $hourly_rate;
    public $image_url;
    public $lat;
    public $lng;
    public $open_time;
    public $close_time;
    public $morning_peak_start;
    public $morning_peak_end;
    public $evening_peak_start;
    public $evening_peak_end;
    public $peak_members_only;
    public $amenities;
    /** Null means VenuePublicationPolicy::initialState() (private by default). */
    public $publication_state;
    public $created_at;

    public function __construct() {
        $this->conn = Database::getConnection();
        self::ensureListing($this->conn);
    }

    public static function ensureListing(PDO $conn): void {
        try {
            $conn->exec('ALTER TABLE courts ADD COLUMN accepting_bookings TINYINT(1) NOT NULL DEFAULT 1');
        } catch (Throwable $e) {
        }
    }

    /**
     * Read courts with optional filters.
     * - If $lat + $lng provided (and no $owner_id): GPS Haversine search within $radius km.
     * - Otherwise: text LIKE search on location, optional type/owner filters.
     * - If $for_admin: include courts with pending/rejected claims (public API hides pending).
     */
    /**
     * Public court searches list places booked by the hour. Every other kind (halls, caterers,
     * salons…) is found through its own list. Unknown or empty categories read as courts.
     */
    /**
     * The photo a card shows, as SQL: the cover the business chose, else the first photo of its
     * gallery, else the Google Maps photo of the place it was claimed from (a "places/…" reference).
     * Pass the value through photoUrl().
     */
    public static function photoSql(string $alias): string
    {
        $a = preg_replace('/[^a-z_]/', '', $alias);
        // The business's own photos first: its cover, then its gallery. A Google Maps photo
        // (stored as "places/…", or its proxy link) only when the business has added none.
        return "COALESCE(
            CASE WHEN $a.image_url <> '' AND $a.image_url NOT LIKE 'places/%' AND $a.image_url NOT LIKE '%place-photo?ref=%' THEN $a.image_url END,
            (SELECT cp.url FROM court_photos cp WHERE cp.court_id = $a.id AND cp.pending = 0 ORDER BY cp.sort_order, cp.id LIMIT 1),
            NULLIF($a.image_url, ''),
            (SELECT pl.photo_reference FROM places pl WHERE pl.court_id = $a.id AND pl.photo_reference IS NOT NULL AND pl.photo_reference <> '' ORDER BY pl.id LIMIT 1))";
    }

    /**
     * The cover on a place's page, by the same rule as the cards (photoSql): the business's own
     * cover, else the first of its gallery, else the stored Google Maps photo. A Google Maps photo
     * never comes before the business's own: it can be of another place with a similar name.
     *
     * @param list<string> $gallery the business's own photos, as links
     */
    public static function coverOf(?string $stored, array $gallery): ?string
    {
        $stored = trim((string)$stored);
        $google = $stored !== '' && (str_starts_with($stored, 'places/') || str_contains($stored, 'place-photo?ref='));
        if ($stored !== '' && !$google) return self::photoUrl($stored);
        if ($gallery) return $gallery[0];
        return $stored !== '' ? self::photoUrl($stored) : null;
    }

    /**
     * A stored photo as a URL the apps can load: a Google Maps reference ("places/…/photos/…") goes
     * through the server's photo proxy, an upload saved with a local host gets this server's host,
     * anything else stays as it is. Empty means no photo (null).
     */
    public static function photoUrl(?string $stored): ?string
    {
        return self::photoUrlOf($stored);
    }

    /** A Google Maps photo, stored ("places/…") or as the proxy link the apps were given. */
    public static function isMapsPhoto(?string $stored): bool
    {
        $v = trim((string)$stored);
        return str_starts_with($v, 'places/') || str_contains($v, 'place-photo?ref=');
    }

    private static function photoUrlOf(?string $stored): ?string
    {
        $v = trim((string)$stored);
        if ($v === '') return null;
        if (str_starts_with($v, 'places/')) return '/api/place-photo?ref=' . rawurlencode($v);
        if ((str_contains($v, 'localhost') || str_contains($v, '127.0.0.1')) && preg_match('|/uploads/([^?#\s]+)$|', $v, $m) && isset($_SERVER['HTTP_HOST'])) {
            $https = !empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off';
            $dir = rtrim(dirname($_SERVER['SCRIPT_NAME'] ?? '/'), '/\\');
            return ($https ? 'https' : 'http') . '://' . $_SERVER['HTTP_HOST'] . $dir . '/uploads/' . $m[1];
        }
        return $v;
    }

    public static function hourlyOnlySql(string $alias): string
    {
        $others = array_keys(array_filter(BusinessCategory::ALL, fn($c) => $c['model'] !== BusinessCategory::SLOT));
        $kinds = implode(', ', array_map(fn($k) => "'" . preg_replace('/[^a-z_]/', '', $k) . "'", $others));
        return $kinds === '' ? '1 = 1' : "COALESCE($alias.category, 'sports') NOT IN ($kinds)";
    }

    public function read($location = null, $type = null, $owner_id = null,
                         $lat = null, $lng = null, $radius = 25, $for_admin = false,
                         $featured = false) {

        // GPS proximity search (player discovering courts)
        if ($lat !== null && $lng !== null && !$owner_id) {
            $conditions = ['c.lat IS NOT NULL', 'c.lng IS NOT NULL'];
            if (!$for_admin) {
                $conditions[] = VenuePublicationPolicy::bookableSql('c');
                $conditions[] = self::hourlyOnlySql('c');
            }
            if ($type && $type !== 'All') $conditions[] = "(c.type = ? OR EXISTS (SELECT 1 FROM sub_courts sc WHERE sc.court_id = c.id AND sc.sport = ?))";
            if ($featured)                $conditions[] = "c.is_featured = 1";

            $where = implode(" AND ", $conditions);

            $query = "SELECT c.*,
                " . self::photoSql('c') . " AS card_photo,
                AVG(r.rating) AS avg_rating,
                COUNT(r.id)   AS review_count,
                (6371 * acos(LEAST(1.0,
                    cos(radians(?)) * cos(radians(c.lat)) * cos(radians(c.lng) - radians(?)) +
                    sin(radians(?)) * sin(radians(c.lat))
                ))) AS distance
                FROM {$this->table_name} c
                LEFT JOIN reviews r ON r.court_id = c.id
                WHERE {$where}
                GROUP BY c.id
                HAVING distance < ?
                ORDER BY distance ASC";

            $stmt = $this->conn->prepare($query);

            // Positional binding: lat, lng, lat (again), [type,] radius
            $params = [(float)$lat, (float)$lng, (float)$lat];
            if ($type && $type !== 'All') { $params[] = $type; $params[] = $type; }
            $params[] = (float)$radius;

            $stmt->execute($params);
            return $stmt;
        }

        // Text / owner filter search
        $conditions = [];
        // Public searches show bookable venues only (not drafts, pending claims, suspended or paused);
        // the owner's own dashboard and the admin list show everything
        if (!$owner_id && !$for_admin) {
            $conditions[] = VenuePublicationPolicy::bookableSql('c');
            $conditions[] = self::hourlyOnlySql('c');
        }
        if ($location && $location !== 'All') $conditions[] = "c.location LIKE ?";
        if ($type     && $type     !== 'All') $conditions[] = "(c.type = ? OR EXISTS (SELECT 1 FROM sub_courts sc WHERE sc.court_id = c.id AND sc.sport = ?))";
        if ($owner_id)                        $conditions[] = "c.owner_id = ?";
        if ($featured)                        $conditions[] = "c.is_featured = 1";

        $query = "SELECT c.*, AVG(r.rating) AS avg_rating, COUNT(r.id) AS review_count
                  FROM {$this->table_name} c
                  LEFT JOIN reviews r ON r.court_id = c.id";
        if ($conditions) $query .= " WHERE " . implode(" AND ", $conditions);
        $query .= " GROUP BY c.id ORDER BY c.created_at DESC";

        $stmt = $this->conn->prepare($query);

        $params = [];
        if ($location && $location !== 'All') $params[] = "%{$location}%";
        if ($type     && $type     !== 'All') { $params[] = $type; $params[] = $type; }
        if ($owner_id)                        $params[] = $owner_id;

        $stmt->execute($params);
        return $stmt;
    }

    public function create() {
        $query = "INSERT INTO {$this->table_name}
                  SET owner_id=:owner_id, name=:name, type=:type, description=:description,
                      location=:location, hourly_rate=:hourly_rate, image_url=:image_url,
                      lat=:lat, lng=:lng,
                      open_time=:open_time, close_time=:close_time,
                      morning_peak_start=:mps, morning_peak_end=:mpe,
                      evening_peak_start=:eps, evening_peak_end=:epe,
                      peak_members_only=:pmo, amenities=:amenities,
                      publication_state=:pstate";

        $stmt = $this->conn->prepare($query);

        $this->name        = htmlspecialchars(strip_tags($this->name));
        $this->type        = htmlspecialchars(strip_tags($this->type));
        $this->description = htmlspecialchars(strip_tags($this->description));
        $this->location    = htmlspecialchars(strip_tags($this->location));
        $this->hourly_rate = htmlspecialchars(strip_tags($this->hourly_rate));
        $this->image_url   = htmlspecialchars(strip_tags($this->image_url));
        $latVal = $this->lat  ? (float)$this->lat  : null;
        $lngVal = $this->lng  ? (float)$this->lng  : null;

        $ot  = $this->open_time          ?? '06:00:00';
        $ct  = $this->close_time         ?? '22:00:00';
        $mps = $this->morning_peak_start ?? '05:00:00';
        $mpe = $this->morning_peak_end   ?? '09:00:00';
        $eps = $this->evening_peak_start ?? '17:00:00';
        $epe = $this->evening_peak_end   ?? '21:00:00';
        $pmo = $this->peak_members_only  ? 1 : 0;

        $stmt->bindParam(":owner_id",    $this->owner_id);
        $stmt->bindParam(":name",        $this->name);
        $stmt->bindParam(":type",        $this->type);
        $stmt->bindParam(":description", $this->description);
        $stmt->bindParam(":location",    $this->location);
        $stmt->bindParam(":hourly_rate", $this->hourly_rate);
        $stmt->bindParam(":image_url",   $this->image_url);
        $stmt->bindParam(":lat",         $latVal);
        $stmt->bindParam(":lng",         $lngVal);
        $stmt->bindParam(":open_time",   $ot);
        $stmt->bindParam(":close_time",  $ct);
        $stmt->bindParam(":mps",         $mps);
        $stmt->bindParam(":mpe",         $mpe);
        $stmt->bindParam(":eps",         $eps);
        $stmt->bindParam(":epe",         $epe);
        $stmt->bindParam(":pmo",         $pmo);
        $amenitiesVal = $this->amenities ?? null;
        $stmt->bindParam(":amenities",   $amenitiesVal);
        $pstate = in_array($this->publication_state, VenuePublicationPolicy::STATES, true)
            ? $this->publication_state : VenuePublicationPolicy::initialState();
        $this->publication_state = $pstate;
        $stmt->bindParam(":pstate",      $pstate);

        return $stmt->execute();
    }
}
