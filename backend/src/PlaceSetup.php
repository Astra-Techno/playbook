<?php

require_once __DIR__ . '/ChangeRequests.php';

require_once __DIR__ . '/AdminAccess.php';

require_once __DIR__ . '/ServiceBooking.php';
require_once __DIR__ . '/BusinessCategory.php';
require_once __DIR__ . '/DayBooking.php';
require_once __DIR__ . '/DayBookingMoney.php';
require_once __DIR__ . '/CommerceSettings.php';
require_once __DIR__ . '/StaffAccess.php';
require_once __DIR__ . '/Appointment.php';
require_once __DIR__ . '/Visit.php';
require_once __DIR__ . '/ClassBatch.php';
require_once __DIR__ . '/LicenceCheck.php';

/**
 * The owner's side of a place booked by the session (day booking PR 5a): what kind of place
 * it is, its sessions and special-date rates, its terms, and bookings the venue already has
 * in its own diary. Owner only, except the diary, which managers may also keep.
 */
final class PlaceSetup
{
    public const MAX_SESSIONS = 8;
    public const MAX_RATE_DAYS = 366;

    // ── Checks that need no database ───────────────────────────────────────

    /** A session's times: 'HH:MM' each, at most a day long; overnight ends the next day. */
    public static function cleanSession(array $b): array
    {
        $name = trim((string)($b['name'] ?? ''));
        if (mb_strlen($name) < 2 || mb_strlen($name) > 40) throw new InvalidArgumentException('Give the session a name (2 to 40 characters)');
        $start = self::clock($b['start_time'] ?? null, 'Start time');
        $end = self::clock($b['end_time'] ?? null, 'End time');
        $before = !empty($b['starts_day_before']);
        $next = !$before && !empty($b['ends_next_day']);
        if ($before && $end > $start) throw new InvalidArgumentException('A session can be at most 24 hours long');
        if (!$before && !$next && $end <= $start) throw new InvalidArgumentException('The session ends before it starts. Turn on "ends next day" for an overnight session.');
        if ($next && $end > $start) throw new InvalidArgumentException('A session can be at most 24 hours long');
        $price = $b['price'] ?? null;
        if (!is_numeric($price) || (float)$price <= 0 || (float)$price > 10000000) throw new InvalidArgumentException('Enter the price for this session');
        return ['name' => $name, 'start_time' => "$start:00", 'end_time' => "$end:00", 'ends_next_day' => $next ? 1 : 0,
            'starts_day_before' => $before ? 1 : 0, 'price' => round((float)$price, 2), 'sort_order' => (int)($b['sort_order'] ?? 0)];
    }

    /** A special-date rate: dates, optionally one session, and a fixed price or a percentage. */
    public static function cleanRate(array $b): array
    {
        $from = self::date($b['date_from'] ?? null, 'From date');
        $to = isset($b['date_to']) && $b['date_to'] !== '' ? self::date($b['date_to'], 'To date') : $from;
        if ($to < $from) throw new InvalidArgumentException('The rate ends before it starts');
        if ((strtotime($to) - strtotime($from)) / 86400 >= self::MAX_RATE_DAYS) throw new InvalidArgumentException('A rate can cover at most a year');
        $fixed = isset($b['price']) && $b['price'] !== '' && $b['price'] !== null;
        $pct = isset($b['percent']) && $b['percent'] !== '' && $b['percent'] !== null;
        if ($fixed === $pct) throw new InvalidArgumentException('Give either a price or a percentage');
        if ($fixed && (!is_numeric($b['price']) || (float)$b['price'] <= 0 || (float)$b['price'] > 10000000)) throw new InvalidArgumentException('Enter a price');
        if ($pct && (!is_numeric($b['percent']) || (float)$b['percent'] < -90 || (float)$b['percent'] > 500 || (float)$b['percent'] == 0)) throw new InvalidArgumentException('A percentage between -90 and 500');
        $label = trim((string)($b['label'] ?? ''));
        if (mb_strlen($label) > 40) throw new InvalidArgumentException('Keep the label under 40 characters');
        return ['date_from' => $from, 'date_to' => $to, 'session_id' => !empty($b['session_id']) ? (int)$b['session_id'] : null,
            'price' => $fixed ? round((float)$b['price'], 2) : null, 'percent' => $pct ? round((float)$b['percent'], 2) : null,
            'label' => $label !== '' ? $label : null];
    }

    /** Terms on the profile. */
    public static function cleanTerms(array $b, array $current): array
    {
        $out = [];
        if (array_key_exists('advance_percent', $b)) {
            if (!is_numeric($b['advance_percent']) || (float)$b['advance_percent'] < 10 || (float)$b['advance_percent'] > 100) throw new InvalidArgumentException('Advance: between 10% and 100%');
            $out['advance_percent'] = round((float)$b['advance_percent'], 2);
        }
        if (array_key_exists('balance_due_days', $b)) {
            if (!is_numeric($b['balance_due_days']) || (int)$b['balance_due_days'] < 0 || (int)$b['balance_due_days'] > 90 || floor((float)$b['balance_due_days']) != (float)$b['balance_due_days']) throw new InvalidArgumentException('Balance due: 0 to 90 days before');
            $out['balance_due_days'] = (int)$b['balance_due_days'];
        }
        foreach (['balance_online', 'instant_booking'] as $k) {
            if (array_key_exists($k, $b)) {
                if (!is_bool($b[$k])) throw new InvalidArgumentException("$k: yes or no");
                $out[$k] = $b[$k] ? 1 : 0;
            }
        }
        if (array_key_exists('capacity', $b)) {
            $c = $b['capacity'];
            if ($c !== null && $c !== '' && (!is_numeric($c) || (int)$c < 1 || (int)$c > 100000 || floor((float)$c) != (float)$c)) throw new InvalidArgumentException('Capacity: a whole number');
            $out['capacity'] = $c === null || $c === '' ? null : (int)$c;
        }
        return $out + $current;
    }

    /**
     * Split a total over the sessions by their listed prices (whole rupees, the rest on the
     * last one), so each booking row carries its own share.
     * @return int[] paise
     */
    public static function shares(int $totalPaise, array $weights): array
    {
        $n = count($weights);
        if ($n === 0) return [];
        $sum = array_sum($weights);
        if ($sum <= 0) { $weights = array_fill(0, $n, 1); $sum = $n; }
        $out = [];
        $left = $totalPaise;
        foreach ($weights as $i => $w) {
            if ($i === $n - 1) { $out[] = $left; break; }
            $share = (int)(floor($totalPaise * $w / $sum / 100) * 100);
            $out[] = $share;
            $left -= $share;
        }
        return $out;
    }

    private static function clock($v, string $label): string
    {
        if (!is_string($v) || !preg_match('/^([01]\d|2[0-3]):([0-5]\d)(:00)?$/', $v, $m)) throw new InvalidArgumentException("$label: a time such as 06:00");
        return $m[1] . ':' . $m[2];
    }

    private static function date($v, string $label): string
    {
        if (!is_string($v) || !preg_match('/^\d{4}-\d{2}-\d{2}$/', $v) || date('Y-m-d', strtotime($v)) !== $v) throw new InvalidArgumentException("$label: a date such as 2027-02-14");
        return $v;
    }

    // ── Database ───────────────────────────────────────────────────────────

    /** The court, if this user owns it (or is admin). Staff and others read as not found. */
    public static function owned(PDO $db, int $courtId, array $user): array
    {
        $stmt = $db->prepare('SELECT * FROM courts WHERE id = ?');
        $stmt->execute([$courtId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$court || ((int)$court['owner_id'] !== (int)$user['id'] && !AdminAccess::allowed($user, 'businesses'))) throw new DomainException('Place not found', 404);
        return $court;
    }

    /** Owner, or staff allowed $action. */
    public static function team(PDO $db, int $courtId, array $user, string $action): array
    {
        $stmt = $db->prepare('SELECT * FROM courts WHERE id = ?');
        $stmt->execute([$courtId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$court || !StaffAccess::canAtVenue($db, $courtId, $user, $action)) throw new DomainException('Place not found', 404);
        return $court;
    }

    public static function get(PDO $db, array $court): array
    {
        $id = (int)$court['id'];
        $category = (string)($court['category'] ?? 'sports');
        $stmt = $db->prepare('SELECT * FROM booking_profiles WHERE court_id = ?');
        $stmt->execute([$id]);
        $p = $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
        $stmt = $db->prepare('SELECT id, sub_court_id, name, start_time, end_time, ends_next_day, starts_day_before, price, sort_order, active FROM hall_sessions WHERE court_id = ? ORDER BY active DESC, sort_order, start_time, id');
        $stmt->execute([$id]);
        $sessions = array_map(fn($s) => ['id' => (int)$s['id'], 'sub_court_id' => $s['sub_court_id'] !== null ? (int)$s['sub_court_id'] : null,
            'name' => $s['name'], 'start_time' => substr($s['start_time'], 0, 5), 'end_time' => substr($s['end_time'], 0, 5),
            'ends_next_day' => (bool)$s['ends_next_day'], 'starts_day_before' => (bool)$s['starts_day_before'], 'price' => (float)$s['price'], 'sort_order' => (int)$s['sort_order'], 'active' => (bool)$s['active']],
            $stmt->fetchAll(PDO::FETCH_ASSOC));
        $stmt = $db->prepare('SELECT id, session_id, date_from, date_to, price, percent, label FROM hall_date_rates WHERE court_id = ? AND date_to >= ? ORDER BY date_from, id');
        $stmt->execute([$id, substr(DayBooking::now(), 0, 10)]);
        $rates = array_map(fn($r) => ['id' => (int)$r['id'], 'session_id' => $r['session_id'] !== null ? (int)$r['session_id'] : null,
            'date_from' => $r['date_from'], 'date_to' => $r['date_to'], 'price' => $r['price'] !== null ? (float)$r['price'] : null,
            'percent' => $r['percent'] !== null ? (float)$r['percent'] : null, 'label' => $r['label']], $stmt->fetchAll(PDO::FETCH_ASSOC));
        $stmt = $db->prepare('SELECT id, name FROM sub_courts WHERE court_id = ? ORDER BY sort_order, id');
        $stmt->execute([$id]);
        $policy = CommerceSettings::load($db, $id);
        $service = null;
        if (ServiceBooking::isService($category)) {
            $team = ServiceBooking::team($db, $id);
            $service = [
                'events_at_once' => $team ? (int)$team['capacity'] : null,
                'price_from' => $p && $p['price_from_paise'] !== null ? (int)$p['price_from_paise'] / 100 : null,
                'area_km' => $p && $p['service_area_km'] !== null ? (int)$p['service_area_km'] : null,
            ];
        }
        $appointment = Appointment::isAppointment($category) ? Appointment::setup($db, $court, true) : null;
        $visit = Visit::isVisit($category) ? Visit::setup($db, $court, true) : null;
        $classes = ClassBatch::isClass($category) ? ['batches' => ClassBatch::batches($db, $id, true)] : null;
        $licence = null;
        if (LicenceCheck::needed($category)) {
            $stmt = $db->prepare('SELECT licence_until FROM courts WHERE id = ?');
            $stmt->execute([$id]);
            $licence = LicenceCheck::forOwner($db, ['id' => $id, 'category' => $category]) + ['cleared' => LicenceCheck::cleared(['category' => $category, 'licence_until' => $stmt->fetchColumn() ?: null])];
        }
        return [
            'place' => ['id' => $id, 'name' => $court['name']],
            'category' => $category,
            'categories' => BusinessCategory::catalogue(),
            // Once sent for review or listed, the business type is fixed: only the KoCourt team changes it.
            'type_locked' => ChangeRequests::typeLocked($db, $court, ''),
            // What waits for the KoCourt team (GST, name, photos…), for the owner to see.
            'pending_changes' => ChangeRequests::pending($db, $id),
            'profile' => $p ? [
                'capacity' => $p['capacity'] !== null ? (int)$p['capacity'] : null,
                'details' => json_decode((string)($p['details'] ?? ''), true) ?: (object)[],
                'advance_percent' => (float)$p['advance_percent'], 'balance_due_days' => (int)$p['balance_due_days'],
                'balance_online' => (bool)$p['balance_online'], 'instant_booking' => (bool)$p['instant_booking'],
            ] : null,
            'gst' => ['registered' => (bool)$policy['venue.gst_registered'], 'gstin' => (string)$policy['venue.gstin'], 'rate' => (float)$policy['venue.gst_rate']],
            'spaces' => array_map(fn($s) => ['id' => (int)$s['id'], 'name' => $s['name']], $stmt->fetchAll(PDO::FETCH_ASSOC)),
            'sessions' => $sessions,
            'rates' => $rates,
            'service' => $service,
            'appointment' => $appointment,
            'visit' => $visit,
            'classes' => $classes,
            'licence' => $licence,
            'ready' => self::missing($category, $p, $sessions, $service, $appointment, $visit, $classes, $licence),
        ];
    }

    /** What still stops players booking: an empty list means the place is ready. */
    public static function missing(string $category, $profile, array $sessions, ?array $service = null, ?array $appointment = null, ?array $visit = null, ?array $classes = null, ?array $licence = null): array
    {
        $out = [];
        // Electricians and health care: hidden until a KoCourt admin has checked the licence.
        if (LicenceCheck::needed($category) && empty($licence['cleared'])) $out[] = 'licence';
        $model = BusinessCategory::model($category);
        if (!in_array($model, self::MODELS, true)) $out[] = 'kind';
        if (!$profile) $out[] = 'profile';
        if ($model === BusinessCategory::QUOTE) {
            // A business priced per job needs no sessions, only how many events it covers at once.
            if (empty($service['events_at_once'])) $out[] = 'events_at_once';
        } elseif ($model === BusinessCategory::APPOINTMENT) {
            // Appointments need how many customers at once and at least one service shown on the menu.
            if (empty($appointment['at_once'])) $out[] = 'at_once';
            if (!array_filter($appointment['menu'] ?? [], fn($m) => $m['active'])) $out[] = 'menu';
        } elseif ($model === BusinessCategory::VISIT) {
            // Visits need how many per window, a base on the map to measure travel from, and a menu.
            if (empty($visit['per_window'])) $out[] = 'per_window';
            if (empty($visit['has_location'])) $out[] = 'location';
            if (!array_filter($visit['menu'] ?? [], fn($m) => $m['active'])) $out[] = 'menu';
        } elseif ($model === BusinessCategory::CLASSES) {
            // Classes need one open batch; each batch has its own days, time, seats and fee.
            if (!array_filter($classes['batches'] ?? [], fn($b) => $b['status'] === 'open')) $out[] = 'batches';
        } elseif (!array_filter($sessions, fn($s) => $s['active'])) {
            $out[] = 'sessions';
        }
        return $out;
    }

    /** Booking models this setup serves: places by the session, and businesses priced per job. */
    public const MODELS = [BusinessCategory::SESSION, BusinessCategory::QUOTE, BusinessCategory::APPOINTMENT, BusinessCategory::VISIT, BusinessCategory::CLASSES];

    /** PUT /places/:id/setup: kind of place, capacity, details, terms, GST. */
    public static function save(PDO $db, array $court, array $user, array $b): array
    {
        $id = (int)$court['id'];
        $category = (string)($b['category'] ?? $court['category'] ?? '');
        // The business type is chosen once: a new business picks it while it is a draft, and
        // after that only the KoCourt team can change it.
        if ($category !== '' && !AdminAccess::allowed($user, 'businesses') && ChangeRequests::typeLocked($db, $court, $category)) {
            throw new DomainException('Your business type is set. To change it, contact the KoCourt team.', 409);
        }
        if (BusinessCategory::exists($category) && BusinessCategory::model($category) === BusinessCategory::SLOT) return self::backToHourly($db, $court, $category);
        if (!BusinessCategory::exists($category) || !in_array(BusinessCategory::model($category), self::MODELS, true)) throw new InvalidArgumentException('Choose a kind of place or service');
        $model = BusinessCategory::model($category);
        $was = (string)($court['category'] ?? 'sports');
        if ($was !== $category && BusinessCategory::model($was) !== BusinessCategory::SESSION && $model === BusinessCategory::SESSION) {
            $stmt = $db->prepare("SELECT COUNT(*) FROM bookings WHERE court_id = ? AND status = 'confirmed' AND type <> 'day' AND end_time > ?");
            $stmt->execute([$id, DayBooking::now()]);
            if ((int)$stmt->fetchColumn() > 0) throw new DomainException('This venue has hourly bookings still to come. Finish or cancel them before it is booked by the session.', 409);
        }
        // Members paid for hours that no other kind of business offers.
        if ($was !== $category && (BusinessCategory::byTheHour($was) || $model === BusinessCategory::SESSION && BusinessCategory::model($was) !== $model)) {
            $stmt = $db->prepare("SELECT COUNT(DISTINCT user_id) FROM user_subscriptions WHERE court_id = ? AND status = 'active' AND end_date >= ?");
            $stmt->execute([$id, substr(DayBooking::now(), 0, 10)]);
            $members = (int)$stmt->fetchColumn();
            if ($members > 0) throw new DomainException('This venue has ' . ($members === 1 ? '1 active member' : "$members active members") . '. Memberships must end before '
                . ($model === BusinessCategory::SESSION ? 'it is booked by the session.' : 'you change what it is.'), 409);
        }
        // Moving between a place, a service and appointments (or from courts) mixes two kinds of calendar: only with nothing ahead.
        $own = [BusinessCategory::QUOTE, BusinessCategory::APPOINTMENT, BusinessCategory::VISIT, BusinessCategory::CLASSES];
        if (BusinessCategory::model($was) !== $model && (in_array($model, $own, true) || in_array(BusinessCategory::model($was), $own, true))) {
            $stmt = $db->prepare("SELECT COUNT(*) FROM bookings WHERE court_id = ? AND status = 'confirmed' AND end_time > ?");
            $stmt->execute([$id, DayBooking::now()]);
            if ((int)$stmt->fetchColumn() > 0) throw new DomainException('This business has bookings still to come. Finish or cancel them before changing what it is.', 409);
            if (in_array($model, $own, true) && !in_array(BusinessCategory::model($was), $own, true)) {
                $stmt = $db->prepare('SELECT COUNT(*) FROM sub_courts WHERE court_id = ?');
                $stmt->execute([$id]);
                if ((int)$stmt->fetchColumn() > 0) throw new DomainException('This venue has courts or halls set up. Use a new listing for a service business.', 409);
            }
        }
        $stmt = $db->prepare('SELECT * FROM booking_profiles WHERE court_id = ?');
        $stmt->execute([$id]);
        $current = $stmt->fetch(PDO::FETCH_ASSOC) ?: ['capacity' => null, 'advance_percent' => 25, 'balance_due_days' => 7, 'balance_online' => 0, 'instant_booking' => 0, 'details' => null,
            'price_from_paise' => null, 'service_area_km' => null];
        $terms = self::cleanTerms($b, $current);
        $service = null;
        $appointment = null;
        $visit = null;
        if ($model === BusinessCategory::VISIT) {
            // Booked straight away at the listed price and paid after the work, like appointments.
            $terms['instant_booking'] = 1;
            $team = ServiceBooking::team($db, $id);
            $visit = Visit::cleanSetup(array_key_exists('per_window', $b) ? $b + ['at_once' => $b['per_window']] : $b,
                ['at_once' => $team ? (int)$team['capacity'] : null, 'open_time' => $court['open_time'] ?? null, 'close_time' => $court['close_time'] ?? null,
                 'closed_days' => $current['closed_days'] ?? '', 'area_km' => $current['service_area_km'] ?? null]);
        }
        // A seat in a batch is held at once and the fee paid at the class.
        if ($model === BusinessCategory::CLASSES) $terms['instant_booking'] = 1;
        if ($model === BusinessCategory::APPOINTMENT) {
            // Booked straight away at the listed price; no advance or balance: paid at the shop.
            $terms['instant_booking'] = 1;
            $team = ServiceBooking::team($db, $id);
            $appointment = Appointment::cleanSetup($b, ['at_once' => $team ? (int)$team['capacity'] : null,
                'open_time' => $court['open_time'] ?? null, 'close_time' => $court['close_time'] ?? null, 'closed_days' => $current['closed_days'] ?? '',
                'token_setup' => $was === $category ? ($current['token_setup'] ?? null) : null]);
            if (!empty($appointment['tokens']) && !ClinicToken::isTokenKind($category)) throw new InvalidArgumentException('Tokens are for clinics');
        }
        if ($model === BusinessCategory::QUOTE) {
            // A job is priced by quote: never booked straight away.
            $terms['instant_booking'] = 0;
            $team = ServiceBooking::team($db, $id);
            $service = ServiceBooking::cleanSetup($b, ['events_at_once' => $team ? (int)$team['capacity'] : 1,
                'price_from_paise' => $current['price_from_paise'] ?? null, 'service_area_km' => $current['service_area_km'] ?? null]);
        }
        $details = array_key_exists('details', $b)
            ? BusinessCategory::cleanDetails($category, is_array($b['details']) ? $b['details'] : [])
            : ($was === $category ? (json_decode((string)($current['details'] ?? ''), true) ?: []) : []);
        $gst = null;
        if (array_key_exists('gst_registered', $b) || array_key_exists('gstin', $b)) {
            if (array_key_exists('gst_registered', $b) && !is_bool($b['gst_registered'])) throw new InvalidArgumentException('GST registered: yes or no');
            $policy = CommerceSettings::load($db, $id);
            $gst = [
                'venue.gst_registered' => array_key_exists('gst_registered', $b) ? $b['gst_registered'] : (bool)$policy['venue.gst_registered'],
                'venue.gstin' => strtoupper(trim((string)($b['gstin'] ?? $policy['venue.gstin']))),
            ];
            CommerceSettings::normalize(array_replace($policy, $gst)); // GSTIN format, and required when registered
            // Once listed, GST changes wait for the KoCourt team, like the name and photos.
            if (ChangeRequests::needed($court) && !AdminAccess::allowed($user, 'businesses')) {
                $now = ['gst_registered' => (bool)$policy['venue.gst_registered'], 'gstin' => (string)$policy['venue.gstin']];
                $asked = ['gst_registered' => (bool)$gst['venue.gst_registered'], 'gstin' => (string)$gst['venue.gstin']];
                ChangeRequests::holdFields($db, $court, (int)$user['id'], $now, $asked);
                $gst = null;
            }
        }
        $db->beginTransaction();
        try {
            $db->prepare('UPDATE courts SET category = ? WHERE id = ?')->execute([$category, $id]);
            // A licence checked for one kind doesn't cover another.
            if ($was !== $category) LicenceCheck::sync($db, $id, $category);
            $db->prepare('INSERT INTO booking_profiles (court_id, capacity, details, advance_percent, balance_due_days, balance_online, instant_booking)
                VALUES (?, ?, ?, ?, ?, ?, ?) ON DUPLICATE KEY UPDATE capacity = VALUES(capacity), details = VALUES(details), advance_percent = VALUES(advance_percent),
                balance_due_days = VALUES(balance_due_days), balance_online = VALUES(balance_online), instant_booking = VALUES(instant_booking)')
                ->execute([$id, $terms['capacity'], $details ? json_encode($details) : null, $terms['advance_percent'], $terms['balance_due_days'], (int)$terms['balance_online'], (int)$terms['instant_booking']]);
            if ($service !== null) {
                $db->prepare('UPDATE booking_profiles SET price_from_paise = ?, service_area_km = ? WHERE court_id = ?')
                    ->execute([$service['price_from_paise'], $service['service_area_km'], $id]);
                ServiceBooking::saveTeam($db, $id, $service['events_at_once']);
            }
            if ($appointment !== null) Appointment::saveSetup($db, $id, $appointment);
            if ($visit !== null) Visit::saveSetup($db, $id, $visit);
            if ($gst !== null) self::saveGst($db, $id, $gst, (int)$user['id']);
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        }
        $court['category'] = $category;
        foreach ([$appointment, $visit] as $hours) {
            if ($hours === null) continue;
            $court['open_time'] = $hours['open_time'];
            $court['close_time'] = $hours['close_time'];
        }
        return self::get($db, $court);
    }

    /**
     * Back to a venue booked by the hour, for an owner who chose hall, farm house or studio by
     * mistake. Refused while customers still count on a session booking or an enquiry. The
     * sessions, rates and terms are kept, so choosing the kind again brings them back.
     */
    /** Writes a business's GST registration and GSTIN, with an audit row. Call inside a transaction. */
    public static function saveGst(PDO $db, int $id, array $gst, int $actorId): void
    {
        $key = CommerceSettings::KEY . '.venue.' . $id;
        $stmt = $db->prepare('SELECT `value` FROM config WHERE `key` = ?');
        $stmt->execute([$key]);
        $old = $stmt->fetchColumn() ?: null;
        $stored = json_decode($old ?: '{}', true) ?: [];
        $json = json_encode(array_replace($stored, $gst), JSON_THROW_ON_ERROR);
        if ($json === $old) return;
        $db->prepare('INSERT INTO config (`key`, `value`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)')->execute([$key, $json]);
        $db->prepare('INSERT INTO config_audit (config_key, old_value, new_value, actor_id) VALUES (?, ?, ?, ?)')->execute([$key, $old, $json, $actorId]);
    }

    private static function backToHourly(PDO $db, array $court, string $category): array
    {
        $id = (int)$court['id'];
        if (!BusinessCategory::bySession($court['category'] ?? null)) throw new InvalidArgumentException('Choose a kind of place booked by the session');
        $now = DayBooking::now();
        $stmt = $db->prepare("SELECT COUNT(*) FROM bookings WHERE court_id = ? AND status = 'confirmed' AND type = 'day' AND end_time > ?");
        $stmt->execute([$id, $now]);
        if ((int)$stmt->fetchColumn() > 0) throw new DomainException('This place has bookings still to come. Finish or cancel them before it goes back to hourly bookings.', 409);
        $stmt = $db->prepare("SELECT COUNT(*) FROM hall_enquiries WHERE court_id = ? AND status IN ('new', 'quoted')");
        $stmt->execute([$id]);
        if ((int)$stmt->fetchColumn() > 0) throw new DomainException('This place has open enquiries. Decline them before it goes back to hourly bookings.', 409);
        // Someone paying right now would otherwise get a session booking at an hourly venue.
        $stmt = $db->prepare('SELECT COUNT(*) FROM booking_holds WHERE court_id = ? AND released_at IS NULL AND expires_at > ?');
        $stmt->execute([$id, $now]);
        if ((int)$stmt->fetchColumn() > 0) throw new DomainException('A customer is paying for a booking here now. Try again in a few minutes.', 409);
        if ((float)($court['hourly_rate'] ?? 0) <= 0) throw new DomainException('Set an hourly price for this venue first, so nobody can book it for free.', 409);
        $db->prepare('UPDATE courts SET category = ? WHERE id = ?')->execute([$category, $id]);
        LicenceCheck::sync($db, $id, $category);
        $court['category'] = $category;
        return self::get($db, $court);
    }

    /** Sessions and date rates belong to places booked by the session; a service prices each job. */
    private static function sessionsOnly(array $court): void
    {
        if (BusinessCategory::model((string)($court['category'] ?? '')) !== BusinessCategory::SESSION) throw new InvalidArgumentException('Sessions and date prices are for halls, farm houses and studios. A service sends a price for each enquiry.');
    }

    public static function saveSession(PDO $db, array $court, array $b, ?int $sessionId): array
    {
        self::sessionsOnly($court);
        $id = (int)$court['id'];
        $s = self::cleanSession($b);
        $space = isset($b['sub_court_id']) && $b['sub_court_id'] !== null && $b['sub_court_id'] !== '' ? (int)$b['sub_court_id'] : null;
        if ($space !== null) {
            $stmt = $db->prepare('SELECT 1 FROM sub_courts WHERE id = ? AND court_id = ?');
            $stmt->execute([$space, $id]);
            if (!$stmt->fetchColumn()) throw new InvalidArgumentException('That space is not part of this place');
        }
        if ($sessionId === null) {
            $stmt = $db->prepare('SELECT COUNT(*) FROM hall_sessions WHERE court_id = ? AND active = 1');
            $stmt->execute([$id]);
            if ((int)$stmt->fetchColumn() >= self::MAX_SESSIONS) throw new InvalidArgumentException('A place can offer at most ' . self::MAX_SESSIONS . ' sessions');
            $db->prepare('INSERT INTO hall_sessions (court_id, sub_court_id, name, start_time, end_time, ends_next_day, starts_day_before, price, sort_order, active) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1)')
                ->execute([$id, $space, $s['name'], $s['start_time'], $s['end_time'], $s['ends_next_day'], $s['starts_day_before'], $s['price'], $s['sort_order']]);
            return ['id' => (int)$db->lastInsertId()];
        }
        $active = array_key_exists('active', $b) ? (!empty($b['active']) ? 1 : 0) : 1;
        $upd = $db->prepare('UPDATE hall_sessions SET sub_court_id = ?, name = ?, start_time = ?, end_time = ?, ends_next_day = ?, starts_day_before = ?, price = ?, sort_order = ?, active = ? WHERE id = ? AND court_id = ?');
        $upd->execute([$space, $s['name'], $s['start_time'], $s['end_time'], $s['ends_next_day'], $s['starts_day_before'], $s['price'], $s['sort_order'], $active, $sessionId, $id]);
        $stmt = $db->prepare('SELECT 1 FROM hall_sessions WHERE id = ? AND court_id = ?');
        $stmt->execute([$sessionId, $id]);
        if (!$stmt->fetchColumn()) throw new DomainException('Session not found', 404);
        return ['id' => $sessionId];
    }

    /** Sessions are switched off, not deleted: enquiries and bookings still name them. */
    public static function removeSession(PDO $db, array $court, int $sessionId): void
    {
        $upd = $db->prepare('UPDATE hall_sessions SET active = 0 WHERE id = ? AND court_id = ?');
        $upd->execute([$sessionId, (int)$court['id']]);
        $stmt = $db->prepare('SELECT 1 FROM hall_sessions WHERE id = ? AND court_id = ?');
        $stmt->execute([$sessionId, (int)$court['id']]);
        if (!$stmt->fetchColumn()) throw new DomainException('Session not found', 404);
    }

    public static function addRate(PDO $db, array $court, array $b): array
    {
        self::sessionsOnly($court);
        $r = self::cleanRate($b);
        if ($r['session_id'] !== null) {
            $stmt = $db->prepare('SELECT 1 FROM hall_sessions WHERE id = ? AND court_id = ?');
            $stmt->execute([$r['session_id'], (int)$court['id']]);
            if (!$stmt->fetchColumn()) throw new InvalidArgumentException('That session is not part of this place');
        }
        $db->prepare('INSERT INTO hall_date_rates (court_id, session_id, date_from, date_to, price, percent, label) VALUES (?, ?, ?, ?, ?, ?, ?)')
            ->execute([(int)$court['id'], $r['session_id'], $r['date_from'], $r['date_to'], $r['price'], $r['percent'], $r['label']]);
        return ['id' => (int)$db->lastInsertId()];
    }

    public static function removeRate(PDO $db, array $court, int $rateId): void
    {
        $del = $db->prepare('DELETE FROM hall_date_rates WHERE id = ? AND court_id = ?');
        $del->execute([$rateId, (int)$court['id']]);
        if ($del->rowCount() !== 1) throw new DomainException('Rate not found', 404);
    }

    /**
     * GET /places/:id/diary?month=YYYY-MM: the owner's month, every session's status, and
     * who has it (bookings from the app and from the diary, quotes holding dates).
     */
    /** A service business's month: each date's status and room left, its events, open quotes and blocks. */
    private static function serviceMonth(PDO $db, int $id, string $month, string $from, string $to, string $now): array
    {
        $days = ServiceBooking::days($db, $id, $from, $to, $now);
        $end = date('Y-m-d', strtotime($to . ' +1 day')) . ' 00:00:00';
        $stmt = $db->prepare("SELECT b.id, b.start_time, b.end_time, b.booking_group, b.payment_id, b.event_type, b.guests, b.enquiry_id, b.notes, b.total_price,
                e.venue_court_id, COALESCE(e.venue_text, b.venue_text) AS venue_text,
                COALESCE(NULLIF(TRIM(b.guest_name), ''), u.name) AS customer, COALESCE(NULLIF(TRIM(b.guest_phone), ''), u.phone) AS phone
            FROM bookings b LEFT JOIN users u ON u.id = b.user_id LEFT JOIN hall_enquiries e ON e.id = b.enquiry_id
            WHERE b.court_id = ? AND b.status = 'confirmed' AND b.start_time < ? AND b.end_time > ? ORDER BY b.start_time");
        $stmt->execute([$id, $end, "$from 00:00:00"]);
        $bookings = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $stmt = $db->prepare("SELECT DISTINCT h.start_time, h.end_time, e.id AS enquiry_id, e.event_type, e.quote_expires_at, u.name AS customer
            FROM booking_holds h JOIN hall_enquiries e ON e.hold_key = h.hold_key JOIN users u ON u.id = e.user_id
            WHERE h.court_id = ? AND h.released_at IS NULL AND h.expires_at > ? AND h.start_time < ? AND h.end_time > ?");
        $stmt->execute([$id, $now, $end, "$from 00:00:00"]);
        $holds = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $stmt = $db->prepare('SELECT id, start_time, end_time, reason FROM blocked_slots WHERE court_id = ? AND COALESCE(repeat_annually, 0) = 0 AND start_time < ? AND end_time > ?');
        $stmt->execute([$id, $end, "$from 00:00:00"]);
        $blocks = $stmt->fetchAll(PDO::FETCH_ASSOC);
        foreach ($days as &$day) {
            $a = $day['date'] . ' 00:00:00';
            $b = date('Y-m-d', strtotime($day['date'] . ' +1 day')) . ' 00:00:00';
            $on = fn($r) => $r['start_time'] < $b && $r['end_time'] > $a;
            $day['events'] = array_values(array_map(fn($r) => [
                'id' => (int)$r['id'], 'start' => $r['start_time'], 'end' => $r['end_time'],
                'group' => $r['booking_group'] ?: ($r['payment_id'] ? DayBookingMoney::group((int)$r['payment_id']) : null),
                'source' => str_starts_with((string)$r['booking_group'], 'd') ? 'diary' : 'app', 'customer' => $r['customer'], 'phone' => $r['phone'],
                'event_type' => $r['event_type'], 'guests' => $r['guests'] !== null ? (int)$r['guests'] : null,
                'enquiry_id' => $r['enquiry_id'] !== null ? (int)$r['enquiry_id'] : null, 'venue' => ServiceBooking::venueLine($db, $r),
                'notes' => $r['notes'], 'total' => (float)$r['total_price'],
            ], array_filter($bookings, $on)));
            $day['quotes'] = array_values(array_map(fn($h) => ['enquiry_id' => (int)$h['enquiry_id'], 'customer' => $h['customer'], 'event_type' => $h['event_type'],
                'start' => $h['start_time'], 'end' => $h['end_time'], 'expires_at' => $h['quote_expires_at']], array_filter($holds, $on)));
            $block = array_values(array_filter($blocks, $on))[0] ?? null;
            $day['block'] = $block ? ['id' => (int)$block['id'], 'reason' => $block['reason']] : null;
        }
        unset($day);
        return ['month' => $month, 'days' => $days];
    }

    public static function month(PDO $db, array $court, string $month, ?int $space): array
    {
        $range = DayBooking::monthRange($month);
        if ($range === null) throw new InvalidArgumentException('Month: such as 2027-02');
        [$from, $to] = $range;
        $id = (int)$court['id'];
        $now = DayBooking::now();
        if (ServiceBooking::isService($court['category'] ?? null)) return self::serviceMonth($db, $id, $month, $from, $to, $now);
        $data = DayBooking::load($db, $id, $space, $from, $to, $now);
        $days = DayBooking::days($from, $to, $data, $now);
        $end = date('Y-m-d', strtotime($to . ' +2 days'));
        $stmt = $db->prepare("SELECT b.id, b.start_time, b.end_time, b.booking_group, b.payment_id, b.event_type, b.guests, b.total_price, b.enquiry_id,
                COALESCE(NULLIF(TRIM(b.guest_name), ''), u.name) AS customer, COALESCE(NULLIF(TRIM(b.guest_phone), ''), u.phone) AS phone
            FROM bookings b LEFT JOIN users u ON u.id = b.user_id
            WHERE b.court_id = ? AND b.status = 'confirmed' AND b.start_time < ? AND b.end_time > ?" . ($space !== null ? ' AND (b.sub_court_id = ? OR b.sub_court_id IS NULL)' : ''));
        $stmt->execute(array_merge([$id, "$end 00:00:00", "$from 00:00:00"], $space !== null ? [$space] : []));
        $bookings = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $stmt = $db->prepare("SELECT h.start_time, h.end_time, e.id AS enquiry_id, e.event_type, e.quote_expires_at, u.name AS customer
            FROM booking_holds h JOIN hall_enquiries e ON e.hold_key = h.hold_key JOIN users u ON u.id = e.user_id
            WHERE h.court_id = ? AND h.released_at IS NULL AND h.expires_at > ? AND h.start_time < ? AND h.end_time > ?");
        $stmt->execute([$id, $now, "$end 00:00:00", "$from 00:00:00"]);
        $holds = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $stmt = $db->prepare('SELECT id, start_time, end_time, reason FROM blocked_slots WHERE court_id = ? AND COALESCE(repeat_annually, 0) = 0 AND start_time < ? AND end_time > ?'
            . ($space !== null ? ' AND (sub_court_id = ? OR sub_court_id IS NULL)' : ''));
        $stmt->execute(array_merge([$id, "$end 00:00:00", "$from 00:00:00"], $space !== null ? [$space] : []));
        $blocks = $stmt->fetchAll(PDO::FETCH_ASSOC);
        foreach ($days as &$day) {
            foreach ($day['sessions'] as &$s) {
                foreach ($bookings as $b) {
                    if ($b['start_time'] < $s['end'] && $b['end_time'] > $s['start']) {
                        $s['booking'] = ['id' => (int)$b['id'], 'group' => $b['booking_group'] ?: ($b['payment_id'] ? DayBookingMoney::group((int)$b['payment_id']) : null),
                            'source' => str_starts_with((string)$b['booking_group'], 'd') ? 'diary' : 'app', 'customer' => $b['customer'], 'phone' => $b['phone'],
                            'event_type' => $b['event_type'], 'guests' => $b['guests'] !== null ? (int)$b['guests'] : null, 'enquiry_id' => $b['enquiry_id'] !== null ? (int)$b['enquiry_id'] : null];
                        break;
                    }
                }
                foreach ($blocks as $k) {
                    if ($k['start_time'] < $s['end'] && $k['end_time'] > $s['start']) {
                        $s['block'] = ['id' => (int)$k['id'], 'reason' => $k['reason']];
                        break;
                    }
                }
                foreach ($holds as $h) {
                    if (!isset($s['booking']) && $h['start_time'] < $s['end'] && $h['end_time'] > $s['start']) {
                        $s['quote'] = ['enquiry_id' => (int)$h['enquiry_id'], 'customer' => $h['customer'], 'event_type' => $h['event_type'], 'expires_at' => $h['quote_expires_at']];
                        break;
                    }
                }
            }
            unset($s);
        }
        unset($day);
        return ['month' => $month, 'days' => $days];
    }

    /**
     * POST /places/:id/diary: a booking the venue took itself (phone, walk-in, its paper diary).
     * Body: {date, session_ids, sub_court_id, customer_name, customer_phone, event_type, guests,
     *        total, advance_paid, method: cash|external_upi, notes}
     */
    public static function diary(PDO $db, array $court, array $user, array $b): array
    {
        require_once __DIR__ . '/SlotLock.php';
        $id = (int)$court['id'];
        $service = ServiceBooking::isService($court['category'] ?? null);
        if (!$service && BusinessCategory::model((string)($court['category'] ?? '')) !== BusinessCategory::SESSION) throw new InvalidArgumentException('Set this place up as a hall, farm house or studio first');
        $name = trim((string)($b['customer_name'] ?? ''));
        if (mb_strlen($name) < 2 || mb_strlen($name) > 100) throw new InvalidArgumentException('Enter the customer\'s name');
        $phone = preg_replace('/\D/', '', (string)($b['customer_phone'] ?? ''));
        if ($phone !== '' && !preg_match('/^(91)?[6-9]\d{9}$/', $phone)) throw new InvalidArgumentException('Enter a 10-digit mobile number, or leave it blank');
        if (strlen($phone) === 12) $phone = substr($phone, 2);
        $event = trim((string)($b['event_type'] ?? ''));
        if (mb_strlen($event) < 2 || mb_strlen($event) > 30) throw new InvalidArgumentException('Say what the event is (2 to 30 characters)');
        $guests = isset($b['guests']) && $b['guests'] !== '' && $b['guests'] !== null ? (int)$b['guests'] : null;
        if ($guests !== null && ($guests < 1 || $guests > 100000)) throw new InvalidArgumentException('Guests: a whole number');
        if (!is_numeric($b['total'] ?? null) || (float)$b['total'] < 0 || (float)$b['total'] > 10000000) throw new InvalidArgumentException('Enter the total agreed for the booking');
        $total = (int)round((float)$b['total'] * 100);
        $advance = (int)round((float)($b['advance_paid'] ?? 0) * 100);
        if ($advance < 0 || $advance > $total) throw new InvalidArgumentException('The advance cannot be more than the total');
        $method = (string)($b['method'] ?? '');
        if ($advance > 0 && !in_array($method, ['cash', 'external_upi'], true)) throw new InvalidArgumentException('Say how the advance was paid: cash or UPI');
        $notes = trim((string)($b['notes'] ?? ''));
        if (mb_strlen($notes) > 300) throw new InvalidArgumentException('Keep the notes under 300 characters');
        if ($service) return self::serviceDiary($db, $court, $user, $b, $name, $phone, $event, $guests, $total, $advance, $method, $notes);
        $date = self::date($b['date'] ?? null, 'Date');
        $ids = array_values(array_unique(array_map('intval', is_array($b['session_ids'] ?? null) ? $b['session_ids'] : [])));
        if (!$ids || count($ids) > self::MAX_SESSIONS) throw new InvalidArgumentException('Choose the sessions booked');
        $spaceIn = isset($b['sub_court_id']) && $b['sub_court_id'] !== '' && $b['sub_court_id'] !== null ? (int)$b['sub_court_id'] : null;
        [$space, $spaceError] = DayBooking::space($db, $id, $spaceIn);
        if ($spaceError !== null) throw new InvalidArgumentException($spaceError);

        if (!SlotLock::hold($db, $id)) throw new DomainException('The calendar is busy. Try again.', 409);
        try {
            $now = DayBooking::now();
            $in = implode(',', array_fill(0, count($ids), '?'));
            $stmt = $db->prepare("SELECT * FROM hall_sessions WHERE court_id = ? AND id IN ($in) AND active = 1 ORDER BY start_time");
            $stmt->execute(array_merge([$id], $ids));
            $sessions = $stmt->fetchAll(PDO::FETCH_ASSOC);
            if (count($sessions) !== count($ids)) throw new InvalidArgumentException('One of those sessions is not offered here');
            $data = DayBooking::load($db, $id, $space, $date, date('Y-m-d', strtotime("$date +1 day")), $now);
            $slots = [];
            foreach ($sessions as $s) {
                if ($s['sub_court_id'] !== null && (int)$s['sub_court_id'] !== (int)$space) throw new InvalidArgumentException($s['name'] . ' is not offered in that space');
                [$start, $end] = DayBooking::window($s, $date);
                $status = DayBooking::status($start, $end, $data['busy'], $data['annual'], $now);
                if ($status === DayBooking::PAST) throw new InvalidArgumentException($s['name'] . ' on that date has already started');
                if ($status === DayBooking::HELD) throw new DomainException($s['name'] . ' is held for a customer\'s quote. Decline that enquiry first.', 409);
                if ($status !== DayBooking::FREE) throw new DomainException($s['name'] . ' is already ' . $status, 409);
                $slots[] = ['session' => $s, 'start' => $start, 'end' => $end, 'weight' => DayBooking::price($s, $date, $data['rates'])['paise']];
            }
            for ($i = 1; $i < count($slots); $i++) {
                if ($slots[$i]['start'] < $slots[$i - 1]['end']) throw new InvalidArgumentException($slots[$i - 1]['session']['name'] . ' and ' . $slots[$i]['session']['name'] . ' overlap: choose one');
            }
            $shares = self::shares($total, array_column($slots, 'weight'));
            $db->beginTransaction();
            $insert = $db->prepare("INSERT INTO bookings (user_id, court_id, sub_court_id, start_time, end_time, type, total_price, status, payment_status,
                    guest_name, guest_phone, notes, collection_method, event_type, guests)
                VALUES (?, ?, ?, ?, ?, 'day', ?, 'confirmed', ?, ?, ?, ?, ?, ?, ?)");
            $bookingIds = [];
            foreach ($slots as $i => $slot) {
                $insert->execute([(int)$user['id'], $id, $space, $slot['start'], $slot['end'], $shares[$i] / 100, $advance >= $total ? 'paid' : 'pending',
                    $name, $phone !== '' ? $phone : null, $notes !== '' ? $notes : null, $advance > 0 ? $method : 'pay_at_venue', $event, $guests]);
                $bookingIds[] = (int)$db->lastInsertId();
            }
            // The group is named after the first booking, so it is known only now.
            $group = self::diaryMoney($db, $id, $user, $bookingIds, $slots[0]['start'], $total, $advance, $method, $now);
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        } finally {
            SlotLock::release($db, $id);
        }
        return ['group' => $group, 'booking_ids' => $bookingIds];
    }

    /**
     * A job a service business took by phone: dates with hours (up to ServiceBooking::MAX_DATES,
     * 6 AM to 10 PM unless given) and where the event is, in the business's one shared space.
     * Refused where the business is full or has stopped work on a date; open quotes count as taken.
     */
    private static function serviceDiary(PDO $db, array $court, array $user, array $b, string $name, string $phone, string $event, ?int $guests,
        int $total, int $advance, string $method, string $notes): array
    {
        require_once __DIR__ . '/SlotLock.php';
        $id = (int)$court['id'];
        $venue = trim((string)($b['venue_text'] ?? ''));
        if (mb_strlen($venue) < 3 || mb_strlen($venue) > 200) throw new InvalidArgumentException('Say where the event is: the hall or the address');
        $team = ServiceBooking::team($db, $id);
        if (!$team) throw new InvalidArgumentException('Finish the business setup first');
        $now = DayBooking::now();
        $picks = is_array($b['dates'] ?? null) && array_is_list($b['dates']) ? $b['dates'] : [];
        if (!$picks || count($picks) > ServiceBooking::MAX_DATES) throw new InvalidArgumentException('Choose between 1 and ' . ServiceBooking::MAX_DATES . ' dates');
        $slots = [];
        foreach ($picks as $pick) {
            $date = self::date(is_array($pick) ? ($pick['date'] ?? null) : null, 'Date');
            [$start, $end] = ServiceBooking::window($date, isset($pick['from']) ? (string)$pick['from'] : null, isset($pick['to']) ? (string)$pick['to'] : null);
            if ($end <= $now) throw new InvalidArgumentException(date('D j M', strtotime($start)) . ' has already passed');
            foreach ($slots as $other) {
                if ($start < $other['end_time'] && $end > $other['start_time']) throw new InvalidArgumentException('Two of the dates overlap');
            }
            $slots[] = ['start_time' => $start, 'end_time' => $end];
        }
        usort($slots, fn($x, $y) => strcmp($x['start_time'], $y['start_time']));

        if (!SlotLock::hold($db, $id)) throw new DomainException('The calendar is busy. Try again.', 409);
        try {
            foreach (ServiceBooking::statuses($db, $id, $slots, $now) as $i => $status) {
                $day = date('D j M', strtotime($slots[$i]['start_time']));
                if ($status === DayBooking::BLOCKED) throw new DomainException("You stopped taking work on $day. Take work on that date again first.", 409);
                if ($status === DayBooking::HELD) throw new DomainException("$day is held for a customer's quote. Decline that enquiry first.", 409);
                if ($status !== DayBooking::FREE && $status !== DayBooking::PAST) throw new DomainException("$day is fully booked: you already have as many events as you cover at once", 409);
            }
            $shares = self::shares($total, array_map(fn($s) => max(1, strtotime($s['end_time']) - strtotime($s['start_time'])), $slots));
            $db->beginTransaction();
            $insert = $db->prepare("INSERT INTO bookings (user_id, court_id, sub_court_id, start_time, end_time, type, total_price, status, payment_status,
                    guest_name, guest_phone, notes, collection_method, event_type, guests, venue_text)
                VALUES (?, ?, ?, ?, ?, 'day', ?, 'confirmed', ?, ?, ?, ?, ?, ?, ?, ?)");
            $bookingIds = [];
            foreach ($slots as $i => $slot) {
                $insert->execute([(int)$user['id'], $id, (int)$team['id'], $slot['start_time'], $slot['end_time'], $shares[$i] / 100, $advance >= $total ? 'paid' : 'pending',
                    $name, $phone !== '' ? $phone : null, $notes !== '' ? $notes : null, $advance > 0 ? $method : 'pay_at_venue', $event, $guests, $venue]);
                $bookingIds[] = (int)$db->lastInsertId();
            }
            $group = self::diaryMoney($db, $id, $user, $bookingIds, $slots[0]['start_time'], $total, $advance, $method, $now);
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        } finally {
            SlotLock::release($db, $id);
        }
        return ['group' => $group, 'booking_ids' => $bookingIds];
    }

    /** Names a diary entry's group after its first booking and records the advance and the balance due. */
    private static function diaryMoney(PDO $db, int $id, array $user, array $bookingIds, string $firstStart, int $total, int $advance, string $method, string $now): string
    {
        $group = 'd' . $bookingIds[0];
        $inIds = implode(',', array_fill(0, count($bookingIds), '?'));
        $db->prepare("UPDATE bookings SET booking_group = ? WHERE id IN ($inIds)")->execute(array_merge([$group], $bookingIds));
        $add = $db->prepare('INSERT INTO booking_installments (booking_group, kind, amount_paise, due_at, status, collection_method, paid_at, recorded_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?)');
        if ($advance > 0) $add->execute([$group, 'advance', $advance, null, 'paid', $method, $now, (int)$user['id']]);
        if ($total > $advance) {
            $stmt = $db->prepare('SELECT balance_due_days FROM booking_profiles WHERE court_id = ?');
            $stmt->execute([$id]);
            $dueDays = (int)($stmt->fetchColumn() ?: 7);
            $due = date('Y-m-d H:i:s', strtotime($firstStart . " -$dueDays days"));
            $add->execute([$group, 'balance', $total - $advance, max($due, $now), 'due', null, null, (int)$user['id']]);
        }
        return $group;
    }

    /**
     * GET /places/:id/balances?status=due|paid: balances of this place's bookings, from the app
     * and from the diary, soonest first; 'overdue' once the due time has passed.
     */
    public static function balances(PDO $db, array $court, string $status): array
    {
        if (!in_array($status, ['due', 'paid'], true)) throw new InvalidArgumentException('Status: due or paid');
        $now = DayBooking::now();
        $stmt = $db->prepare("SELECT i.id, i.booking_group, i.amount_paise, i.due_at, i.status, i.collection_method, i.paid_at,
                MIN(b.start_time) AS first_start, MAX(b.event_type) AS event_type, COUNT(b.id) AS sessions,
                MAX(COALESCE(NULLIF(TRIM(b.guest_name), ''), u.name)) AS customer, MAX(COALESCE(NULLIF(TRIM(b.guest_phone), ''), u.phone)) AS phone,
                SUM(b.total_price) AS total
            FROM booking_installments i
            JOIN bookings b ON b.booking_group = i.booking_group AND b.court_id = ? AND b.status = 'confirmed'
            LEFT JOIN users u ON u.id = b.user_id
            WHERE i.kind = 'balance' AND i.status = ?
            GROUP BY i.id, i.booking_group, i.amount_paise, i.due_at, i.status, i.collection_method, i.paid_at
            ORDER BY " . ($status === 'due' ? 'i.due_at ASC' : 'i.paid_at DESC') . ' LIMIT 200');
        $stmt->execute([(int)$court['id'], $status]);
        $rows = array_map(fn($r) => [
            'installment_id' => (int)$r['id'], 'group' => $r['booking_group'], 'source' => str_starts_with((string)$r['booking_group'], 'd') ? 'diary' : 'app',
            'amount' => (int)$r['amount_paise'] / 100, 'total' => (float)$r['total'], 'due_at' => $r['due_at'], 'status' => $r['status'],
            'overdue' => $r['status'] === 'due' && $r['due_at'] !== null && (string)$r['due_at'] <= $now,
            'method' => $r['collection_method'], 'paid_at' => $r['paid_at'],
            'first_start' => $r['first_start'], 'sessions' => (int)$r['sessions'],
            'event_type' => $r['event_type'], 'customer' => $r['customer'], 'phone' => $r['phone'],
        ], $stmt->fetchAll(PDO::FETCH_ASSOC));
        $due = array_filter($rows, fn($r) => $r['status'] === 'due');
        return ['balances' => $rows, 'summary' => [
            'count' => count($rows),
            'amount' => array_sum(array_column($rows, 'amount')),
            'overdue' => count(array_filter($due, fn($r) => $r['overdue'])),
        ]];
    }

    /** POST /places/:id/diary/:group/cancel: a diary entry is removed as a whole (no money moves in the app). */
    public static function cancelDiary(PDO $db, array $court, string $group): int
    {
        if (!preg_match('/^d[1-9]\d*$/', $group)) throw new DomainException('Booking not found', 404);
        $db->beginTransaction();
        try {
            $upd = $db->prepare("UPDATE bookings SET status = 'cancelled' WHERE court_id = ? AND booking_group = ? AND status <> 'cancelled'");
            $upd->execute([(int)$court['id'], $group]);
            $n = $upd->rowCount();
            if ($n === 0) throw new DomainException('Booking not found, or already cancelled', 404);
            $db->prepare("UPDATE booking_installments SET status = 'cancelled' WHERE booking_group = ? AND status = 'due'")->execute([$group]);
            $db->commit();
            return $n;
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        }
    }
}
