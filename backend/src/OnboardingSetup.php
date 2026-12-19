<?php

require_once __DIR__ . '/OnboardingCase.php';
require_once __DIR__ . '/AccountLookup.php';

/**
 * The six-question setup (plan section 0, PR 3).
 *
 *   venue     name, map pin, photo (pre-filled from the Places list), landmark, venue phone
 *   schedule  sport, how many courts, opening and closing time, normal price per hour,
 *             evening and weekend price, how players pay (cash or UPI at the desk)
 *   plans     the monthly plans the venue sells: name, length and price (optional)
 *
 * Everything else gets a default that the summary card shows: Court 1..N sharing hours and
 * prices, evening 5 PM to 9 PM, standard cancellation terms, pay at the desk.
 *
 * Two prices, not rules: the server turns the normal and the evening-and-weekend price into
 * ordinary pricing rules (venue rate = normal; weekday evenings and all of the weekend = the
 * second price). The Pricing Rules screen still edits them later.
 */
final class OnboardingSetup
{
    public const MAX_COURTS = 20;
    public const MAX_PLANS = 10;
    public const SPORTS = ['badminton', 'football', 'cricket', 'tennis', 'pickleball', 'basketball', 'volleyball', 'table_tennis', 'squash', 'swimming', 'gym', 'turf', 'other'];

    /** Validates and normalizes one step. Throws OnboardingError(422) with a plain reason. */
    public static function validate(string $step, $value): array
    {
        if (!is_array($value)) OnboardingCase::fail(422, 'STEP_INVALID', 'Nothing to save.');
        return match ($step) {
            'venue'    => self::venue($value),
            'schedule' => self::schedule($value),
            'plans'    => self::plans($value),
            default    => OnboardingCase::fail(422, 'STEP_INVALID', 'Unknown setup step.'),
        };
    }

    private static function venue(array $v): array
    {
        $name = trim((string)($v['name'] ?? ''));
        if ($name === '') OnboardingCase::fail(422, 'NAME_REQUIRED', 'Enter the venue name.');
        $phoneRaw = trim((string)($v['contact_phone'] ?? ''));
        $phone = $phoneRaw === '' ? '' : AccountLookup::normalize($phoneRaw);
        if ($phoneRaw !== '' && $phone === '') OnboardingCase::fail(422, 'PHONE_INVALID', 'Enter a 10-digit mobile number for the venue phone.');
        $lat = $v['lat'] ?? null;
        $lng = $v['lng'] ?? null;
        $hasPin = is_numeric($lat) && is_numeric($lng) && abs((float)$lat) <= 90 && abs((float)$lng) <= 180 && ((float)$lat !== 0.0 || (float)$lng !== 0.0);
        return array_filter([
            'name'          => OnboardingCase::cut($name, 120),
            'location'      => OnboardingCase::cut(trim((string)($v['location'] ?? '')), 255),
            'landmark'      => OnboardingCase::cut(trim((string)($v['landmark'] ?? '')), 160),
            'contact_phone' => $phone,
            'image_url'     => OnboardingCase::cut(trim((string)($v['image_url'] ?? '')), 1000),
            'lat'           => $hasPin ? round((float)$lat, 7) : null,
            'lng'           => $hasPin ? round((float)$lng, 7) : null,
            'description'   => OnboardingCase::cut(trim((string)($v['description'] ?? '')), 1000),
        ], fn($x) => $x !== null && $x !== '');
    }

    private static function schedule(array $v): array
    {
        $sport = strtolower(trim((string)($v['sport'] ?? '')));
        if (!in_array($sport, self::SPORTS, true)) OnboardingCase::fail(422, 'SPORT_REQUIRED', 'Pick the sport.');
        $courts = (int)($v['courts'] ?? 0);
        if ($courts < 1 || $courts > self::MAX_COURTS) OnboardingCase::fail(422, 'COURTS_INVALID', 'How many courts? Enter 1 to 20.');
        $open = self::hour($v['open'] ?? null);
        $close = self::hour($v['close'] ?? null, true);
        if ($open === null || $close === null) OnboardingCase::fail(422, 'HOURS_INVALID', 'Pick the opening and closing time on the hour.');
        if (self::minutes($close) <= self::minutes($open)) OnboardingCase::fail(422, 'HOURS_INVALID', 'Closing time must be after opening time.');
        $normal = self::rupees($v['price_normal'] ?? null);
        if ($normal === null || $normal <= 0) OnboardingCase::fail(422, 'PRICE_INVALID', 'Enter the normal price per hour.');
        $peakRaw = $v['price_peak'] ?? null;
        $peak = ($peakRaw === null || $peakRaw === '') ? $normal : self::rupees($peakRaw);
        if ($peak === null || $peak <= 0) OnboardingCase::fail(422, 'PRICE_INVALID', 'Enter the evening and weekend price per hour, or leave it blank to use the normal price.');
        $eStart = self::hour($v['evening_start'] ?? '17:00') ?? '17:00';
        $eEnd = self::hour($v['evening_end'] ?? '21:00', true) ?? '21:00';
        if (self::minutes($eEnd) <= self::minutes($eStart)) OnboardingCase::fail(422, 'EVENING_INVALID', 'The evening must end after it starts.');
        $collection = ($v['collection'] ?? 'desk') === 'desk_and_online' ? 'desk_and_online' : 'desk';
        return [
            'sport' => $sport, 'courts' => $courts, 'open' => $open, 'close' => $close,
            'price_normal' => $normal, 'price_peak' => $peak,
            'evening_start' => $eStart, 'evening_end' => $eEnd, 'collection' => $collection,
        ];
    }

    private static function plans(array $v): array
    {
        if (!array_is_list($v)) OnboardingCase::fail(422, 'PLANS_INVALID', 'Plans must be a list.');
        if (count($v) > self::MAX_PLANS) OnboardingCase::fail(422, 'PLANS_INVALID', 'Ten plans at most.');
        $out = [];
        $seen = [];
        foreach ($v as $i => $p) {
            if (!is_array($p)) OnboardingCase::fail(422, 'PLANS_INVALID', 'Each plan needs a name, length and price.');
            $name = trim((string)($p['name'] ?? ''));
            if ($name === '') OnboardingCase::fail(422, 'PLAN_NAME_REQUIRED', 'Plan ' . ($i + 1) . ' needs a name.');
            $key = self::fold($name);
            if (isset($seen[$key])) OnboardingCase::fail(422, 'PLAN_DUPLICATE', "There are two plans called $name.");
            $seen[$key] = true;
            $days = (int)($p['duration_days'] ?? 0);
            if ($days < 1 || $days > 366) OnboardingCase::fail(422, 'PLAN_LENGTH_INVALID', "How many days does $name last? 1 to 366.");
            $price = self::rupees($p['price'] ?? null);
            if ($price === null || $price < 0) OnboardingCase::fail(422, 'PLAN_PRICE_INVALID', "Enter the price for $name.");
            $clientId = preg_replace('/[^A-Za-z0-9_-]/', '', (string)($p['client_id'] ?? '')) ?: 'plan-' . ($i + 1);
            $slot = in_array($p['slot_type'] ?? '', ['morning', 'evening', 'full_day', 'unlimited'], true) ? $p['slot_type'] : 'unlimited';
            $out[] = ['client_id' => $clientId, 'name' => OnboardingCase::cut($name, 100), 'duration_days' => $days, 'price' => $price, 'slot_type' => $slot];
        }
        if (count(array_unique(array_column($out, 'client_id'))) !== count($out)) OnboardingCase::fail(422, 'PLANS_INVALID', 'Two plans share an id.');
        return $out;
    }

    // ── Prices ──────────────────────────────────────────────────────────────

    /**
     * The pricing rules equivalent to "normal price, and this price on weekday evenings and all
     * weekend". Empty when both prices are the same: the venue rate alone covers it.
     */
    public static function pricingRules(float $normal, float $peak, string $eveningStart, string $eveningEnd): array
    {
        if (abs($peak - $normal) < 0.005) return [];
        $start = intdiv(self::minutes($eveningStart), 60);
        $end = intdiv(self::minutes($eveningEnd) + 59, 60);
        return [
            ['name' => 'Evening price', 'day_type' => 'weekday', 'start_hour' => $start, 'end_hour' => $end, 'price' => $peak, 'priority' => 0],
            ['name' => 'Weekend price', 'day_type' => 'weekend', 'start_hour' => 0, 'end_hour' => 24, 'price' => $peak, 'priority' => 0],
        ];
    }

    // ── Summary card ────────────────────────────────────────────────────────

    /**
     * One card for the owner: courts, hours, prices, plans, members, and every default.
     * $members is the member import summary (PR 4), or null.
     */
    public static function summary(array $draft, ?array $members = null): array
    {
        $venue = $draft['venue'] ?? [];
        $schedule = $draft['schedule'] ?? null;
        $plans = $draft['plans'] ?? [];
        $missing = [];
        if (trim((string)($venue['name'] ?? '')) === '') $missing[] = 'NAME';
        if (!$schedule) $missing[] = 'SCHEDULE';
        if ($members !== null && ($members['needs_fix'] ?? 0) > 0) $missing[] = 'MEMBERS_NEED_FIX';
        if ($members !== null && !empty($members['unmapped_plans'])) $missing[] = 'MEMBER_PLANS_UNMAPPED';
        $courts = $schedule ? (int)$schedule['courts'] : 0;
        return [
            'venue' => [
                'name' => $venue['name'] ?? '',
                'location' => $venue['location'] ?? '',
                'has_pin' => isset($venue['lat'], $venue['lng']),
                'landmark' => $venue['landmark'] ?? '',
                'contact_phone' => $venue['contact_phone'] ?? '',
                'has_photo' => !empty($venue['image_url']),
            ],
            'courts' => $courts === 1 ? ['Court 1'] : array_map(fn($n) => "Court $n", $courts ? range(1, $courts) : []),
            'sport' => $schedule['sport'] ?? null,
            'hours' => $schedule ? ['open' => $schedule['open'], 'close' => $schedule['close']] : null,
            'prices' => $schedule ? [
                'normal' => $schedule['price_normal'],
                'evening_weekend' => $schedule['price_peak'],
                'evening_start' => $schedule['evening_start'],
                'evening_end' => $schedule['evening_end'],
            ] : null,
            'plans' => array_map(fn($p) => ['name' => $p['name'], 'duration_days' => $p['duration_days'], 'price' => $p['price']], $plans),
            'members' => $members,
            'defaults' => [
                'payment' => ($schedule['collection'] ?? 'desk') === 'desk_and_online' ? 'Cash or UPI at the desk; online later' : 'Cash or UPI at the desk',
                'cancellation' => 'Standard KoCourt cancellation terms',
                'visibility' => 'Private: walk-ins and members only until you start taking bookings',
                'reminders' => 'No messages to members until you turn reminders on',
            ],
            'missing' => $missing,
            'can_confirm' => !$missing,
        ];
    }

    // ── Materialize at acceptance ───────────────────────────────────────────

    /**
     * Turns the confirmed draft into the venue's real records, inside the acceptance
     * transaction: hours and prices on the venue, Court 2..N as spaces, the two prices as
     * pricing rules, and the plans. Returns ['plans' => client_id => plan id, 'spaces' => ids].
     */
    public static function materialize(PDO $db, array $case, int $ownerId, int $courtId): array
    {
        $draft = OnboardingCase::draft($case);
        $s = $draft['schedule'] ?? null;
        if (!$s) OnboardingCase::fail(422, 'SETUP_INCOMPLETE', 'Courts, hours and prices are not set yet.');
        $db->prepare('UPDATE courts SET type = ?, hourly_rate = ?, open_time = ?, close_time = ?, evening_peak_start = ?, evening_peak_end = ?, pay_at_venue = 1 WHERE id = ?')
           ->execute([$s['sport'], $s['price_normal'], $s['open'] . ':00', self::closeTime($s['close']), $s['evening_start'] . ':00', $s['evening_end'] . ':00', $courtId]);

        $spaces = [];
        if ((int)$s['courts'] > 1) {
            $ins = $db->prepare('INSERT INTO sub_courts (court_id, name, hourly_rate, sort_order, sport) VALUES (?, ?, NULL, ?, ?)');
            for ($n = 1; $n <= (int)$s['courts']; $n++) {
                $ins->execute([$courtId, "Court $n", $n, $s['sport']]);
                $spaces[] = (int)$db->lastInsertId();
            }
        }
        $rule = $db->prepare('INSERT INTO pricing_rules (court_id, sub_court_id, name, day_type, start_hour, end_hour, price, priority) VALUES (?, NULL, ?, ?, ?, ?, ?, ?)');
        foreach (self::pricingRules((float)$s['price_normal'], (float)$s['price_peak'], $s['evening_start'], $s['evening_end']) as $r) {
            $rule->execute([$courtId, $r['name'], $r['day_type'], $r['start_hour'], $r['end_hour'], $r['price'], $r['priority']]);
        }
        $planIds = [];
        $plan = $db->prepare("INSERT INTO plans (court_id, sub_court_id, name, description, slot_type, duration_days, price, benefits, is_active) VALUES (?, NULL, ?, '', ?, ?, ?, '', 1)");
        foreach ($draft['plans'] ?? [] as $p) {
            $plan->execute([$courtId, htmlspecialchars(strip_tags($p['name'])), $p['slot_type'] ?? 'unlimited', (int)$p['duration_days'], $p['price']]);
            $planIds[$p['client_id']] = (int)$db->lastInsertId();
        }
        return ['plans' => $planIds, 'spaces' => $spaces];
    }

    // ── Small helpers ───────────────────────────────────────────────────────

    /** "HH:MM" on the hour, or null. $allowMidnight accepts 24:00 / 00:00 as closing at midnight. */
    public static function hour($value, bool $allowMidnight = false): ?string
    {
        $v = trim((string)$value);
        if ($allowMidnight && ($v === '24:00' || $v === '00:00')) return '24:00';
        if (!preg_match('/^([01]?\d|2[0-3]):00(:00)?$/', $v, $m)) return null;
        return sprintf('%02d:00', (int)$m[1]);
    }

    public static function minutes(string $hhmm): int
    {
        [$h, $m] = array_map('intval', explode(':', $hhmm) + [0, 0]);
        return $h * 60 + $m;
    }

    private static function closeTime(string $close): string
    {
        return $close === '24:00' ? '00:00:00' : $close . ':00';
    }

    /** Rupees with at most two decimals, or null. */
    public static function rupees($value): ?float
    {
        if (is_string($value)) $value = str_replace([',', '₹', ' '], '', $value);
        if (!is_numeric($value)) return null;
        $f = round((float)$value, 2);
        return ($f > 1000000) ? null : $f;
    }

    /** Lower-case, no spaces or punctuation: "Mrng" and "mrng." fold together. */
    public static function fold(string $s): string
    {
        $s = function_exists('mb_strtolower') ? mb_strtolower($s, 'UTF-8') : strtolower($s);
        return preg_replace('/[\s\p{P}]+/u', '', $s) ?? $s;
    }
}
