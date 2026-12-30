<?php

require_once __DIR__ . '/Controllers/ExploreController.php';
require_once __DIR__ . '/Models/Booking.php';
require_once __DIR__ . '/ScheduleRules.php';
require_once __DIR__ . '/Offers.php';

/**
 * Step 5, discovery (docs/discovery/DISCOVERY.md): one search across every section, what is
 * trending near the customer, saved places, and "Book again".
 *
 * Search works on the same list of places as Home (ExploreController::candidates): what is
 * near, listed and bookable, with its price, rating and distance. Nothing a customer types
 * is stored: "trending" comes from what was booked this week.
 */
final class Discovery
{
    public const SORTS = ['near', 'cheap', 'rating', 'soon'];
    /** Places a page of results holds, and how many of them get their next free time worked out. */
    public const PAGE = 30;
    /** Extras a sports place can be filtered on: the words its amenities list uses. */
    public const FEATURES = ['indoor' => 'indoor', 'parking' => 'parking', 'floodlights' => 'floodlight', 'coaching' => 'coach'];

    /** The filters from a request, cleaned. Unknown values are dropped, never an error. */
    public static function filters(array $q): array
    {
        $num = fn($k) => isset($q[$k]) && is_numeric($q[$k]) ? (float)$q[$k] : null;
        $features = array_values(array_intersect(array_keys(self::FEATURES), array_map('trim', explode(',', (string)($q['features'] ?? '')))));
        return [
            'q' => mb_substr(trim((string)($q['q'] ?? '')), 0, 60),
            'section' => in_array($q['section'] ?? '', ExploreController::ORDER, true) ? (string)$q['section'] : null,
            'open_now' => !empty($q['open_now']) && $q['open_now'] !== '0',
            'offers' => !empty($q['offers']) && $q['offers'] !== '0',
            'min_price' => $num('min_price'), 'max_price' => $num('max_price'),
            'min_rating' => $num('min_rating'),
            'km' => ($k = $num('km')) !== null && $k > 0 ? min($k, ExploreController::NEAR_KM) : null,
            'features' => $features,
            'sort' => in_array($q['sort'] ?? '', self::SORTS, true) ? (string)$q['sort'] : 'near',
        ];
    }

    /** Lower case, accents and extra spaces removed, so "  Badminton " finds "badminton". */
    public static function norm(string $s): string
    {
        return trim(preg_replace('/\s+/u', ' ', mb_strtolower($s)));
    }

    /** Words that say nothing about which place: "badminton courts near me" looks for badminton. */
    public const FILLER = ['court', 'courts', 'ground', 'grounds', 'place', 'places', 'near', 'me', 'nearby', 'in', 'at', 'the', 'a', 'an', 'for', 'and',
        'book', 'booking', 'best', 'top', 'cheap', 'good', 'shop', 'shops', 'service', 'services', 'today', 'tonight', 'now'];

    /**
     * Everyday words people search with that a kind's name does not hold: "haircut" finds salons and
     * barbers, "wedding hall" finds marriage halls. English and Tamil.
     */
    public const WORDS = [
        'salon' => 'haircut hair cut shave beard trim facial hair colour colour unisex முடி வெட்டு சலூன்',
        'barber' => 'haircut hair cut shave beard trim salon முடி வெட்டு சவரம் சலூன்',
        'beauty_parlour' => 'facial threading waxing makeup hair cut haircut bridal பியூட்டி பார்லர் அழகு நிலையம்',
        'spa' => 'massage body massage relax ஸ்பா மசாஜ்',
        'bridal_makeup' => 'makeup bride wedding makeup மேக்கப் மணப்பெண்',
        'hall' => 'wedding hall marriage hall mandapam mahal kalyana mandapam reception party function hall திருமண மண்டபம் கல்யாண மண்டபம் மஹால்',
        'community_hall' => 'function hall party hall meeting hall மண்டபம்',
        'temple_hall' => 'wedding hall marriage temple kalyana mandapam திருமண மண்டபம் கோவில்',
        'farmhouse' => 'farm stay party farm resort பண்ணை வீடு',
        'caterer' => 'catering food cooking wedding food samayal சமையல் கேட்டரிங்',
        'photographer' => 'photography photos video wedding photos camera புகைப்படம் வீடியோ',
        'bike_service' => 'bike repair two wheeler scooter repair mechanic பைக் சர்வீஸ் மெக்கானிக்',
        'car_service' => 'car repair mechanic garage workshop கார் சர்வீஸ் மெக்கானிக்',
        'vehicle_wash' => 'bike wash car wash water wash வாட்டர் வாஷ்',
        'tyres' => 'puncture tyre tube பஞ்சர் டயர்',
        'ac_service' => 'ac repair ac cleaning ac gas ஏசி சர்வீஸ்',
        'electrician' => 'wiring fan light switch எலக்ட்ரீசியன்',
        'plumber' => 'pipe leak tap motor பிளம்பர்',
        'clinic' => 'doctor hospital fever checkup டாக்டர் மருத்துவர்',
        'dentist' => 'teeth tooth dental பல் மருத்துவர்',
        'tuition' => 'tutor coaching classes home tuition டியூஷன்',
        'fitness_gym' => 'workout fitness weight training ஜிம்',
        'tailor' => 'stitching blouse alteration தையல்',
        'mobile_repair' => 'phone repair screen battery மொபைல் சர்வீஸ்',
        'pet_grooming' => 'dog grooming pet bath நாய்',
        'vet_clinic' => 'dog doctor pet doctor animal hospital கால்நடை மருத்துவர்',
    ];

    /**
     * The kinds of business a search means: "haircut" → salon and barber, "wedding hall" → hall.
     * Every word must be in the kind's name (English or Tamil) or its everyday words.
     * @return list<string> keys of BusinessCategory::ALL
     */
    public static function kindsFor(string $q): array
    {
        if (trim($q) === '') return [];
        $out = [];
        foreach (BusinessCategory::ALL as $key => $kind) {
            if ($key === 'sports') continue;
            $card = ['name' => '', 'kind' => BusinessCategory::label($key), 'kind_ta' => BusinessCategory::label($key, 'ta'),
                'category' => $key, 'section' => (string)($kind['sector'] ?? ''), 'location' => ''];
            if (self::matches($card, $q, [])) $out[] = $key;
        }
        return $out;
    }

    /** Whether every word the customer typed is in the place's name, kind, sport, area or the services it lists. */
    public static function matches(array $card, string $q, array $extra): bool
    {
        if ($q === '') return true;
        $hay = self::norm(implode(' ', [self::kindLabel($card, $extra)[1], self::kindLabel($card, $extra)[2], $card['name'], $card['kind'], $card['kind_ta'] ?? '', $card['category'], $card['location'] ?? '', $extra['type'] ?? '',
            self::WORDS[$card['category']] ?? '', $extra['services'] ?? '',
            BusinessCategory::label($card['section'], 'en', 'sector'), BusinessCategory::label($card['section'], 'ta', 'sector')]));
        foreach (explode(' ', self::norm($q)) as $word) {
            if ($word === '' || in_array($word, self::FILLER, true)) continue;
            // "courts" finds "court": a trailing s is optional.
            $stem = strlen($word) > 3 ? rtrim($word, 's') : $word;
            // At the start of a word: "ac" finds "AC repair", not "courts".
            if (!preg_match('/(?:^|[^\p{L}\p{N}])' . preg_quote($stem, '/') . '/u', $hay)) return false;
        }
        return true;
    }

    /** Sports type and amenities of every place, which Home's cards do not carry. */
    public static function extras(PDO $db, array $ids): array
    {
        if (!$ids) return [];
        $in = implode(',', array_fill(0, count($ids), '?'));
        $s = $db->prepare("SELECT id, type, amenities, open_time, close_time FROM courts WHERE id IN ($in)");
        $s->execute(array_values($ids));
        $out = [];
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) $out[(int)$r['id']] = $r;
        // The services on a menu ("Haircut", "Facial"), so a search finds the places that offer them.
        try {
            $m = $db->prepare("SELECT court_id, GROUP_CONCAT(name SEPARATOR ' ') AS names FROM appointment_services WHERE active = 1 AND court_id IN ($in) GROUP BY court_id");
            $m->execute(array_values($ids));
            foreach ($m->fetchAll(PDO::FETCH_ASSOC) as $r) {
                if (isset($out[(int)$r['court_id']])) $out[(int)$r['court_id']]['services'] = (string)$r['names'];
            }
        } catch (PDOException $e) {
            // No menus yet on this database: search by name and kind alone.
        }
        return $out;
    }

    /** Places with an offer running today that every customer can get (not only with a code): id => the first offer's badge. */
    public static function offerBadges(PDO $db, string $today): array
    {
        $s = $db->prepare("SELECT * FROM offers WHERE active = 1 AND starts_on <= ? AND (ends_on IS NULL OR ends_on >= ?) AND audience <> 'code' ORDER BY id");
        $s->execute([$today, $today]);
        $out = [];
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $o) {
            $out[(int)$o['court_id']] ??= ['badge' => Offers::view($o)['badge'], 'badge_ta' => Offers::view($o)['badge_ta']];
        }
        return $out;
    }

    /** Open at $now: inside today's hours (a place's closed days count too). */
    public static function openNow(array $extra, array $card, string $now): bool
    {
        $closed = (string)($card['_row']['closed_days'] ?? '');
        if ($closed !== '' && in_array((string)date('N', strtotime($now)), array_map('trim', explode(',', $closed)), true)) return false;
        $t = substr($now, 11, 8);
        $open = substr((string)($extra['open_time'] ?? '06:00:00'), 0, 8);
        $close = substr((string)($extra['close_time'] ?? '22:00:00'), 0, 8);
        if ($close === '00:00:00') $close = '24:00:00';
        return $open <= $close ? ($t >= $open && $t < $close) : ($t >= $open || $t < $close);
    }

    /**
     * The next free hour at a sports place today, from the next full hour to closing:
     * 'HH:00', or null when it is full or closed for the rest of the day.
     */
    public static function nextFreeHour(Booking $booking, array $extra, int $courtId, string $now, array $spaces): ?string
    {
        $day = substr($now, 0, 10);
        $first = (int)substr($now, 11, 2) + ((int)substr($now, 14, 2) > 0 ? 1 : 0);
        for ($h = $first; $h < 24; $h++) {
            $start = sprintf('%s %02d:00:00', $day, $h);
            $end = date('Y-m-d H:i:s', strtotime($start) + 3600);
            if (!ScheduleRules::windowInsideHours(substr((string)($extra['open_time'] ?? '06:00:00'), 0, 8), substr((string)($extra['close_time'] ?? '22:00:00'), 0, 8), $start, $end)) continue;
            foreach ($spaces ?: [null] as $space) {
                if ($booking->isSlotAvailable($courtId, $start, $end, $space)) return sprintf('%02d:00', $h);
            }
        }
        return null;
    }

    /** Spaces (courts A, B…) of each sports place: id => [sub_court ids]. */
    public static function spaces(PDO $db, array $ids): array
    {
        if (!$ids) return [];
        $in = implode(',', array_fill(0, count($ids), '?'));
        $s = $db->prepare("SELECT court_id, id FROM sub_courts WHERE court_id IN ($in) ORDER BY sort_order, id");
        $s->execute(array_values($ids));
        $out = [];
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) $out[(int)$r['court_id']][] = (int)$r['id'];
        return $out;
    }

    /**
     * GET /search: places matching the words and filters, sorted. Each is a Home card plus
     * offer {badge, badge_ta} or null, open_now, and free {day, at} (the next free time today:
     * a sports place's next free hour, or a salon's first free time) for the first page.
     * @return array{total:int, results:array}
     */
    public static function search(PDO $db, array $f, ?float $lat, ?float $lng, string $now): array
    {
        $all = ExploreController::candidates($db, $lat, $lng);
        $extras = self::extras($db, array_column($all, 'id'));
        $badges = self::offerBadges($db, substr($now, 0, 10));
        $rows = [];
        foreach ($all as $c) {
            $x = $extras[$c['id']] ?? [];
            if ($f['section'] !== null && $c['section'] !== $f['section']) continue;
            if (!self::matches($c, $f['q'], $x)) continue;
            [, $c['kind'], $c['kind_ta']] = self::kindLabel($c, $x);
            if ($f['km'] !== null && ($c['distance_km'] === null || $c['distance_km'] > $f['km'])) continue;
            if ($f['min_price'] !== null && ($c['from_price'] === null || $c['from_price'] < $f['min_price'])) continue;
            if ($f['max_price'] !== null && ($c['from_price'] === null || $c['from_price'] > $f['max_price'])) continue;
            if ($f['min_rating'] !== null && ($c['rating'] === null || $c['rating'] < $f['min_rating'])) continue;
            $c['offer'] = $badges[$c['id']] ?? null;
            if ($f['offers'] && $c['offer'] === null) continue;
            $c['open_now'] = self::openNow($x, $c, $now);
            if ($f['open_now'] && !$c['open_now']) continue;
            if ($f['features']) {
                $am = self::norm((string)($x['amenities'] ?? ''));
                foreach ($f['features'] as $feat) if (mb_strpos($am, self::FEATURES[$feat]) === false) continue 2;
            }
            $rows[] = $c;
        }
        // "Free soonest" needs every place's next free time; other sorts only the first page's.
        $sortFirst = fn(array $rows) => self::sorted($rows, $f['sort']);
        if ($f['sort'] !== 'soon') $rows = $sortFirst($rows);
        $check = $f['sort'] === 'soon' ? array_slice($rows, 0, self::PAGE * 2) : array_slice($rows, 0, self::PAGE);
        $spaces = self::spaces($db, array_column(array_filter($check, fn($r) => $r['page'] === 'court'), 'id'));
        $booking = new Booking();
        foreach ($check as $i => $r) {
            if ($r['page'] === 'court') {
                $at = self::nextFreeHour($booking, $extras[$r['id']] ?? [], (int)$r['id'], $now, $spaces[$r['id']] ?? []);
                $check[$i]['free'] = $at !== null ? ['day' => 0, 'at' => $at] : null;
            } else {
                $check[$i]['free'] = ExploreController::freeToday($db, $r, $now);
            }
        }
        if ($f['sort'] === 'soon') {
            $rows = self::sorted($check, 'soon');
        } else {
            $rows = array_merge($check, array_slice($rows, self::PAGE));
        }
        $page = array_map(function ($r) { unset($r['_row']); return $r; }, array_slice($rows, 0, self::PAGE));
        return ['total' => count($rows), 'results' => array_values($page)];
    }

    public static function sorted(array $rows, string $sort): array
    {
        $near = fn($a, $b) => ($a['distance_km'] ?? INF) <=> ($b['distance_km'] ?? INF) ?: $a['id'] <=> $b['id'];
        usort($rows, match ($sort) {
            'cheap' => fn($a, $b) => ($a['from_price'] ?? INF) <=> ($b['from_price'] ?? INF) ?: $near($a, $b),
            'rating' => fn($a, $b) => ExploreController::score($b) <=> ExploreController::score($a) ?: $near($a, $b),
            // Free soonest: today's free places by time, then places with no room today.
            'soon' => fn($a, $b) => self::freeKey($a) <=> self::freeKey($b) ?: $near($a, $b),
            default => $near,
        });
        return $rows;
    }

    private static function freeKey(array $r): string
    {
        $f = $r['free'] ?? null;
        if ($f === null) return '9';
        return $f['day'] . ($f['at'] ?? '00:00');
    }

    /** Sport names, English and Tamil, by the code a sports place stores. */
    public const SPORTS = [
        'badminton' => ['Badminton', 'பேட்மிண்டன்'], 'football' => ['Football', 'கால்பந்து'], 'tennis' => ['Tennis', 'டென்னிஸ்'],
        'cricket' => ['Cricket', 'கிரிக்கெட்'], 'gym' => ['Gym', 'உடற்பயிற்சிக் கூடம்'], 'swimming' => ['Swimming', 'நீச்சல்'],
        'boxing' => ['Boxing', 'குத்துச்சண்டை'], 'basketball' => ['Basketball', 'கூடைப்பந்து'], 'pickleball' => ['Pickleball', 'பிக்கிள்பால்'],
    ];
    public const SPORT_ALIASES = ['shuttle' => 'badminton', 'turf' => 'football', 'basket' => 'basketball'];

    /** The kind a customer would call a place: its sport ("Badminton") at a sports place, else its kind of business. */
    public static function kindLabel(array $card, array $extra): array
    {
        if ($card['section'] !== 'sports') return [$card['category'], $card['kind'], $card['kind_ta'] ?? $card['kind']];
        $k = $card['category'] !== 'sports' && $card['category'] !== '' ? $card['category'] : (string)($extra['type'] ?? '');
        $k = strtolower(trim($k));
        if ($k === '' || $k === 'other' || $k === 'sports') return ['sports', 'Sports', BusinessCategory::label('sports', 'ta', 'sector')];
        // The apps' sport codes (kocourt_shared constants.dart): one key and name for each sport.
        $k = self::SPORT_ALIASES[$k] ?? $k;
        [$label, $ta] = self::SPORTS[$k] ?? [ucwords(str_replace(['_', '-'], ' ', $k)), null];
        return ['sport:' . $k, $label, $ta ?? $label];
    }

    /**
     * GET /search/suggest: as the customer types. kinds: matching kinds of business with how
     * many are near ({key, label, label_ta, section, count}); places: the five nearest whose
     * name matches ({id, name, location, distance_km, page, kind}).
     */
    public static function suggest(PDO $db, string $q, ?float $lat, ?float $lng): array
    {
        $q = self::norm(mb_substr($q, 0, 60));
        if (mb_strlen($q) < 2) return ['kinds' => [], 'places' => []];
        $all = ExploreController::candidates($db, $lat, $lng);
        $extras = self::extras($db, array_column($all, 'id'));
        $kinds = [];
        $places = [];
        foreach ($all as $c) {
            // A sports place counts under its sport (Badminton, Turf…); every other place under its kind.
            [$key, $label, $labelTa] = self::kindLabel($c, $extras[$c['id']] ?? []);
            if (mb_strpos(self::norm($label . ' ' . $labelTa), $q) !== false) {
                $kinds[$key] ??= ['key' => $key, 'label' => $label, 'label_ta' => $labelTa, 'section' => $c['section'], 'count' => 0];
                $kinds[$key]['count']++;
            }
            if (count($places) < 5 && mb_strpos(self::norm($c['name']), $q) !== false) {
                $places[] = ['id' => $c['id'], 'name' => $c['name'], 'location' => $c['location'], 'distance_km' => $c['distance_km'], 'page' => $c['page'], 'kind' => $label, 'kind_ta' => $labelTa];
            }
        }
        $kinds = array_values($kinds);
        usort($kinds, fn($a, $b) => $b['count'] <=> $a['count']);
        return ['kinds' => array_slice($kinds, 0, 4), 'places' => $places];
    }

    /**
     * GET /search/trending: the kinds of business booked most this week near the customer
     * ({label, label_ta, section, q, booked}), at most five. When nothing was booked, the
     * kinds with the most places near them.
     */
    public static function trending(PDO $db, ?float $lat, ?float $lng): array
    {
        $all = ExploreController::candidates($db, $lat, $lng);
        $extras = self::extras($db, array_column($all, 'id'));
        $by = [];
        foreach ($all as $c) {
            [$key, $label, $labelTa] = self::kindLabel($c, $extras[$c['id']] ?? []);
            $by[$key] ??= ['label' => $label, 'label_ta' => $labelTa, 'section' => $c['section'], 'q' => $label, 'booked' => 0, 'places' => 0];
            $by[$key]['booked'] += (int)$c['booked_week'];
            $by[$key]['places']++;
        }
        $rows = array_values($by);
        usort($rows, fn($a, $b) => $b['booked'] <=> $a['booked'] ?: $b['places'] <=> $a['places'] ?: strcmp($a['label'], $b['label']));
        return array_map(function ($r) { unset($r['places']); return $r; }, array_slice($rows, 0, 5));
    }

    /** GET /favorites?full=1: the customer's saved places as Home cards, with offer and free time today. */
    public static function saved(PDO $db, int $userId, ?float $lat, ?float $lng, string $now): array
    {
        $s = $db->prepare('SELECT court_id FROM favorites WHERE user_id = ? ORDER BY created_at DESC, id DESC');
        $s->execute([$userId]);
        $ids = array_map('intval', $s->fetchAll(PDO::FETCH_COLUMN));
        if (!$ids) return [];
        $cards = [];
        // Saved places count wherever they are: the distance is shown, never a reason to drop one.
        foreach (ExploreController::candidates($db, null, null) as $c) if (in_array($c['id'], $ids, true)) $cards[$c['id']] = $c;
        $badges = self::offerBadges($db, substr($now, 0, 10));
        $extras = self::extras($db, array_keys($cards));
        $spaces = self::spaces($db, array_keys($cards));
        $booking = new Booking();
        $out = [];
        foreach ($ids as $id) {
            if (!isset($cards[$id])) continue;
            $c = $cards[$id];
            if ($lat !== null && $lng !== null && is_numeric($c['_row']['lat'] ?? null) && is_numeric($c['_row']['lng'] ?? null)) {
                $c['distance_km'] = round(ExploreController::km($lat, $lng, (float)$c['_row']['lat'], (float)$c['_row']['lng']), 1);
            }
            $c['offer'] = $badges[$id] ?? null;
            [, $c['kind'], $c['kind_ta']] = self::kindLabel($c, $extras[$id] ?? []);
            if ($c['page'] === 'court') {
                $at = self::nextFreeHour($booking, $extras[$id] ?? [], $id, $now, $spaces[$id] ?? []);
                $c['free'] = $at !== null ? ['day' => 0, 'at' => $at] : null;
            } else {
                $c['free'] = ExploreController::freeToday($db, $c, $now);
            }
            unset($c['_row']);
            $out[] = $c;
        }
        return $out;
    }

    /** Weeks a habit must have been kept, in the last BOOK_AGAIN_WEEKS, to suggest it again. */
    public const BOOK_AGAIN_MIN = 2;
    public const BOOK_AGAIN_WEEKS = 5;

    /**
     * GET /explore/again: "Book again". The customer's habit at a sports place: the same place,
     * weekday and start hour in at least BOOK_AGAIN_MIN of the last BOOK_AGAIN_WEEKS weeks.
     * Suggested for its next date when that hour is free and the customer has not booked it
     * yet: {court_id, venue, image_url, weekday, date, start, end, hours, sub_court_id,
     * sub_court, weeks, price}, or null.
     */
    public static function again(PDO $db, int $userId, string $now): ?array
    {
        $from = date('Y-m-d 00:00:00', strtotime($now) - self::BOOK_AGAIN_WEEKS * 7 * 86400);
        $s = $db->prepare("SELECT b.id, b.court_id, b.sub_court_id, b.start_time, b.end_time FROM bookings b
            WHERE b.user_id = ? AND b.type = 'hourly' AND b.status = 'confirmed' AND b.start_time >= ? AND b.start_time < ?
            ORDER BY b.start_time");
        $s->execute([$userId, $from, $now]);
        $habits = [];
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $b) {
            $start = strtotime($b['start_time']);
            $key = $b['court_id'] . '|' . date('N', $start) . '|' . date('H', $start);
            $week = date('o-W', $start);
            $h = &$habits[$key];
            $h ??= ['court_id' => (int)$b['court_id'], 'weekday' => (int)date('N', $start), 'hour' => (int)date('H', $start), 'weeks' => [], 'last' => $b];
            $h['weeks'][$week] = true;
            $h['last'] = $b;
            unset($h);
        }
        $habits = array_values(array_filter($habits, fn($h) => count($h['weeks']) >= self::BOOK_AGAIN_MIN));
        usort($habits, fn($a, $b) => count($b['weeks']) <=> count($a['weeks']) ?: strcmp($b['last']['start_time'], $a['last']['start_time']));
        $booking = new Booking();
        foreach ($habits as $h) {
            $court = $db->prepare('SELECT c.*, ' . Court::photoSql('c') . ' AS photo FROM courts c WHERE c.id = ?');
            $court->execute([$h['court_id']]);
            $c = $court->fetch(PDO::FETCH_ASSOC);
            if (!$c || !VenuePublicationPolicy::visible($c)) continue;
            $hours = max(1, (int)round((strtotime($h['last']['end_time']) - strtotime($h['last']['start_time'])) / 3600));
            // The next date on that weekday whose hour has not started yet.
            $date = date('Y-m-d', strtotime($now));
            while ((int)date('N', strtotime($date)) !== $h['weekday'] || sprintf('%s %02d:00:00', $date, $h['hour']) <= $now) {
                $date = date('Y-m-d', strtotime("$date +1 day"));
            }
            $start = sprintf('%s %02d:00:00', $date, $h['hour']);
            $end = date('Y-m-d H:i:s', strtotime($start) + $hours * 3600);
            // Booked already for that date: nothing to suggest.
            $mine = $db->prepare("SELECT 1 FROM bookings WHERE user_id = ? AND court_id = ? AND status <> 'cancelled' AND start_time < ? AND end_time > ? LIMIT 1");
            $mine->execute([$userId, $h['court_id'], $end, $start]);
            if ($mine->fetchColumn()) continue;
            if (!ScheduleRules::windowInsideHours(substr((string)$c['open_time'], 0, 8) ?: '06:00:00', substr((string)$c['close_time'], 0, 8) ?: '22:00:00', $start, $end)) continue;
            // The same court as last time when it is free, else any free court.
            $last = $h['last']['sub_court_id'] !== null ? (int)$h['last']['sub_court_id'] : null;
            $spaces = self::spaces($db, [$h['court_id']])[$h['court_id']] ?? [];
            $pick = false;
            foreach (array_values(array_unique(array_merge($last !== null ? [$last] : [], $spaces ?: [null]), SORT_REGULAR)) as $space) {
                if ($booking->isSlotAvailable($h['court_id'], $start, $end, $space)) { $pick = $space; break; }
            }
            if ($pick === false) continue;
            $name = null;
            $rate = (float)$c['hourly_rate'];
            if ($pick !== null) {
                $sc = $db->prepare('SELECT name, hourly_rate FROM sub_courts WHERE id = ?');
                $sc->execute([$pick]);
                $row = $sc->fetch(PDO::FETCH_ASSOC);
                $name = $row['name'] ?? null;
                if (!empty($row['hourly_rate'])) $rate = (float)$row['hourly_rate'];
            }
            $price = $rate * $hours;
            $offer = Offers::slotPrice(Offers::live($db, $h['court_id'], $date), $start, $rate);
            return ['court_id' => $h['court_id'], 'venue' => $c['name'], 'image_url' => Court::photoUrl($c['photo'] ?? null),
                'weekday' => $h['weekday'], 'date' => $date, 'start' => $start, 'end' => $end, 'hours' => $hours,
                'sub_court_id' => $pick, 'sub_court' => $name, 'weeks' => count($h['weeks']),
                'price' => $price, 'offer_price' => $offer !== null ? $offer * $hours : null];
        }
        return null;
    }
}
