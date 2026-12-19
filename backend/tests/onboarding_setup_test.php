<?php

// Onboarding plan PR 3: six questions, courts by number, two prices turned into ordinary
// pricing rules, plans, defaults on one summary card. Synthetic data only.
date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../src/OnboardingSetup.php';
require_once __DIR__ . '/../src/ScheduleRules.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
function failsWith(callable $fn): ?string
{
    try { $fn(); return null; } catch (OnboardingError $e) { return $e->errorCode; }
}

// ── The six questions ────────────────────────────────────────────────────────
$schedule = OnboardingSetup::validate('schedule', ['sport' => 'badminton', 'courts' => '3', 'open' => '5:00', 'close' => '22:00', 'price_normal' => '500', 'price_peak' => '₹600']);
check($schedule['courts'] === 3 && $schedule['open'] === '05:00' && $schedule['close'] === '22:00', 'courts and hours are read as typed');
check($schedule['price_normal'] === 500.0 && $schedule['price_peak'] === 600.0, 'prices accept a rupee sign');
check($schedule['evening_start'] === '17:00' && $schedule['evening_end'] === '21:00' && $schedule['collection'] === 'desk', 'evening hours and paying at the desk default');
$same = OnboardingSetup::validate('schedule', ['sport' => 'turf', 'courts' => 1, 'open' => '06:00', 'close' => '24:00', 'price_normal' => 800]);
check($same['price_peak'] === 800.0 && $same['close'] === '24:00', 'a blank evening price uses the normal price; closing at midnight is allowed');
check(failsWith(fn() => OnboardingSetup::validate('schedule', ['sport' => 'badminton', 'courts' => 0, 'open' => '06:00', 'close' => '22:00', 'price_normal' => 500])) === 'COURTS_INVALID', 'zero courts is refused');
check(failsWith(fn() => OnboardingSetup::validate('schedule', ['sport' => 'badminton', 'courts' => 2, 'open' => '22:00', 'close' => '06:00', 'price_normal' => 500])) === 'HOURS_INVALID', 'closing before opening is refused');
check(failsWith(fn() => OnboardingSetup::validate('schedule', ['sport' => 'badminton', 'courts' => 2, 'open' => '06:30', 'close' => '22:00', 'price_normal' => 500])) === 'HOURS_INVALID', 'hours must be on the hour');
check(failsWith(fn() => OnboardingSetup::validate('schedule', ['sport' => 'badminton', 'courts' => 2, 'open' => '06:00', 'close' => '22:00', 'price_normal' => 0])) === 'PRICE_INVALID', 'a zero price is refused');
check(failsWith(fn() => OnboardingSetup::validate('schedule', ['sport' => 'darts', 'courts' => 2, 'open' => '06:00', 'close' => '22:00', 'price_normal' => 500])) === 'SPORT_REQUIRED', 'the sport must be one the apps know');

$venue = OnboardingSetup::validate('venue', ['name' => ' Shuttle Club ', 'contact_phone' => '+91 98765 43210', 'lat' => '9.45', 'lng' => '77.8']);
check($venue['name'] === 'Shuttle Club' && $venue['contact_phone'] === '9876543210' && $venue['lat'] === 9.45, 'venue details are trimmed and normalized');
check(failsWith(fn() => OnboardingSetup::validate('venue', ['name' => ''])) === 'NAME_REQUIRED', 'the venue needs a name');
check(failsWith(fn() => OnboardingSetup::validate('venue', ['name' => 'X', 'contact_phone' => '12345'])) === 'PHONE_INVALID', 'a short venue phone is refused');
check(!isset(OnboardingSetup::validate('venue', ['name' => 'X', 'lat' => 0, 'lng' => 0])['lat']), 'a 0,0 pin is treated as no pin');

$plans = OnboardingSetup::validate('plans', [
    ['client_id' => 'm', 'name' => 'Morning', 'duration_days' => 30, 'price' => 1200],
    ['client_id' => 'e', 'name' => 'Evening', 'duration_days' => '30', 'price' => '1,500'],
]);
check(count($plans) === 2 && $plans[1]['price'] === 1500.0, 'plans are saved with length and price');
check(OnboardingSetup::validate('plans', []) === [], 'a venue with no members can skip plans');
check(failsWith(fn() => OnboardingSetup::validate('plans', [['name' => 'Morning', 'duration_days' => 30, 'price' => 1], ['name' => 'morning ', 'duration_days' => 30, 'price' => 1]])) === 'PLAN_DUPLICATE', 'two plans with the same name are refused');
check(failsWith(fn() => OnboardingSetup::validate('plans', [['name' => 'Year', 'duration_days' => 400, 'price' => 1]])) === 'PLAN_LENGTH_INVALID', 'a plan longer than a year is refused');

// ── Two prices quote the same totals as equivalent hand-made rules ───────────
$rules = OnboardingSetup::pricingRules(500, 600, '17:00', '21:00');
check(count($rules) === 2, 'two prices become two rules');
check(OnboardingSetup::pricingRules(500, 500, '17:00', '21:00') === [], 'one price needs no rules');
$generated = array_map(fn($r, $i) => $r + ['id' => $i + 1, 'sub_court_id' => null, 'valid_from' => null, 'valid_to' => null], $rules, array_keys($rules));
// What an owner would build by hand on the Pricing Rules screen.
$handMade = [
    ['id' => 11, 'name' => 'Weekday evenings', 'day_type' => 'weekday', 'start_hour' => 17, 'end_hour' => 21, 'price' => 600, 'priority' => 0],
    ['id' => 12, 'name' => 'Weekends', 'day_type' => 'weekend', 'start_hour' => 0, 'end_hour' => 24, 'price' => 600, 'priority' => 0],
];
$slots = [
    ['2027-01-04 06:00:00', '2027-01-04 07:00:00'], // Monday morning
    ['2027-01-04 16:30:00', '2027-01-04 18:00:00'], // across the start of the evening
    ['2027-01-04 20:00:00', '2027-01-04 22:00:00'], // across the end of the evening
    ['2027-01-09 06:00:00', '2027-01-09 08:00:00'], // Saturday morning
    ['2027-01-10 20:30:00', '2027-01-10 21:30:00'], // Sunday evening
    ['2027-01-08 21:00:00', '2027-01-08 22:00:00'], // Friday after the evening
];
foreach ($slots as [$a, $b]) {
    $mine = ScheduleRules::quote($a, $b, 500, [], $generated);
    $theirs = ScheduleRules::quote($a, $b, 500, [], $handMade);
    check(abs($mine - $theirs) < 0.001, "same total for $a to " . substr($b, 11, 5) . " (₹$mine)");
}
check(ScheduleRules::quote('2027-01-04 18:00:00', '2027-01-04 19:00:00', 500, [], $generated) === 600.0, 'a weekday evening hour costs the evening price');
check(ScheduleRules::quote('2027-01-05 10:00:00', '2027-01-05 11:00:00', 500, [], $generated) === 500.0, 'a weekday morning hour costs the normal price');
check(ScheduleRules::quote('2027-01-09 10:00:00', '2027-01-09 11:00:00', 500, [], $generated) === 600.0, 'a weekend hour costs the weekend price');

// ── Summary card ─────────────────────────────────────────────────────────────
$card = OnboardingSetup::summary(['venue' => $venue, 'schedule' => $schedule, 'plans' => $plans]);
check($card['courts'] === ['Court 1', 'Court 2', 'Court 3'], 'courts by number');
check($card['can_confirm'] && $card['missing'] === [], 'a finished setup can be confirmed');
check(str_contains($card['defaults']['visibility'], 'Private') && str_contains($card['defaults']['reminders'], 'No messages'), 'every default shows on the card');
$half = OnboardingSetup::summary(['venue' => ['name' => 'X']]);
check(!$half['can_confirm'] && in_array('SCHEDULE', $half['missing'], true), 'a setup without courts and prices cannot be confirmed');
$blocked = OnboardingSetup::summary(['venue' => $venue, 'schedule' => $schedule], ['needs_fix' => 2, 'unmapped_plans' => []]);
check(!$blocked['can_confirm'] && in_array('MEMBERS_NEED_FIX', $blocked['missing'], true), 'member rows that need a fix block the confirm');

if (!in_array('sqlite', PDO::getAvailableDrivers(), true)) {
    echo "skip database checks: pdo_sqlite not installed\n";
    exit($failed ? 1 : 0);
}

// ── Resume after restart, then confirm creates the real records ──────────────
$db = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
$db->exec('CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT, phone TEXT, role TEXT)');
$db->exec("CREATE TABLE courts (id INTEGER PRIMARY KEY, owner_id INT, name TEXT, type TEXT, description TEXT, location TEXT, hourly_rate REAL,
    image_url TEXT, lat REAL, lng REAL, open_time TEXT, close_time TEXT, morning_peak_start TEXT, morning_peak_end TEXT,
    evening_peak_start TEXT, evening_peak_end TEXT, peak_members_only INT, amenities TEXT, landmark TEXT, contact_phone TEXT,
    pay_at_venue INT, publication_state TEXT)");
$db->exec('CREATE TABLE sub_courts (id INTEGER PRIMARY KEY, court_id INT, name TEXT, hourly_rate REAL, sort_order INT, sport TEXT)');
$db->exec('CREATE TABLE pricing_rules (id INTEGER PRIMARY KEY, court_id INT, sub_court_id INT, name TEXT, day_type TEXT, start_hour INT, end_hour INT, price REAL, valid_from TEXT, valid_to TEXT, priority INT)');
$db->exec('CREATE TABLE plans (id INTEGER PRIMARY KEY, court_id INT, sub_court_id INT, name TEXT, description TEXT, slot_type TEXT, duration_days INT, price REAL, benefits TEXT, is_active INT)');
$db->exec('CREATE TABLE places (id INTEGER PRIMARY KEY, court_id INT, status TEXT)');
$db->exec('CREATE TABLE onboarding_agents (user_id INTEGER PRIMARY KEY, active INT, added_by INT, created_at TEXT)');
$db->exec("CREATE TABLE onboarding_cases (id INTEGER PRIMARY KEY AUTOINCREMENT, source TEXT, place_id INT, assigned_user_id INT, intended_owner_phone TEXT,
    owner_id INT, court_id INT, lead_stage TEXT, draft_json TEXT, revision INT DEFAULT 1, next_follow_up_at TEXT, accepted_at TEXT,
    cancelled_at TEXT, created_by INT, created_at TEXT, updated_at TEXT)");
$db->exec('CREATE TABLE onboarding_grants (id INTEGER PRIMARY KEY AUTOINCREMENT, case_id INT, user_id INT, permissions TEXT, granted_by INT, expires_at TEXT, revoked_at TEXT, created_at TEXT)');
$db->exec('CREATE TABLE onboarding_events (id INTEGER PRIMARY KEY AUTOINCREMENT, case_id INT, actor_id INT, event TEXT, revision INT, changes TEXT, occurred_at TEXT)');
$db->exec("INSERT INTO onboarding_agents VALUES (2, 1, 1, '2026-12-01')");
$exec = ['id' => 2, 'role' => 'user', 'phone' => '9000000002'];
$owner = ['id' => 4, 'role' => 'user', 'phone' => '9876543210'];

$case = OnboardingCase::create($db, $exec, ['owner_phone' => '9876543210', 'name' => 'Shuttle Club']);
$save = function (string $step, $value) use ($db, $exec, &$case) {
    return $case = OnboardingCase::saveStep($db, $exec, (int)$case['id'], (int)$case['revision'], $step, $value, fn($v) => OnboardingSetup::validate($step, $v));
};
$case = $save('venue', ['name' => 'Shuttle Club', 'lat' => 9.45, 'lng' => 77.8]);
$case = $save('schedule', ['sport' => 'badminton', 'courts' => 3, 'open' => '05:00', 'close' => '22:00', 'price_normal' => 500, 'price_peak' => 600]);
// The app is closed and opened again: everything is read back from the server.
$reloaded = OnboardingCase::load($db, (int)$case['id']);
check(OnboardingCase::draft($reloaded)['schedule']['courts'] === 3, 'the setup resumes after a restart with the saved answers');
$case = $save('plans', $plans);
$result = OnboardingCase::accept($db, $owner, (int)$case['id'], (int)$case['revision'], fn($pdo, $c, $o, $court) => OnboardingSetup::materialize($pdo, $c, $o, $court));
$courtId = (int)$result['court_id'];
$court = $db->query("SELECT * FROM courts WHERE id = $courtId")->fetch();
check($court['type'] === 'badminton' && (float)$court['hourly_rate'] === 500.0 && $court['open_time'] === '05:00:00', 'the venue gets its sport, normal price and hours');
check(array_column($db->query("SELECT name FROM sub_courts WHERE court_id = $courtId ORDER BY sort_order")->fetchAll(), 'name') === ['Court 1', 'Court 2', 'Court 3'], 'three courts become Court 1 to Court 3');
check((int)$db->query("SELECT COUNT(*) FROM pricing_rules WHERE court_id = $courtId")->fetchColumn() === 2, 'the two prices become two ordinary pricing rules');
$planMap = $result['results']['plans'];
check(count($planMap) === 2 && isset($planMap['m'], $planMap['e']), 'plans are created and mapped from their draft ids');
check($court['publication_state'] === 'draft', 'the venue is still private');

// One court: the venue itself is the bookable unit, with no extra space.
$case2 = OnboardingCase::create($db, $exec, ['owner_phone' => '9876543210', 'name' => 'Solo Turf']);
$case2 = OnboardingCase::saveStep($db, $exec, (int)$case2['id'], (int)$case2['revision'], 'schedule', OnboardingSetup::validate('schedule', ['sport' => 'turf', 'courts' => 1, 'open' => '06:00', 'close' => '24:00', 'price_normal' => 800]));
$r2 = OnboardingCase::accept($db, $owner, (int)$case2['id'], (int)$case2['revision'], fn($pdo, $c, $o, $court) => OnboardingSetup::materialize($pdo, $c, $o, $court));
check((int)$db->query('SELECT COUNT(*) FROM sub_courts WHERE court_id = ' . (int)$r2['court_id'])->fetchColumn() === 0, 'a one-court venue gets no extra space');
check($db->query('SELECT close_time FROM courts WHERE id = ' . (int)$r2['court_id'])->fetchColumn() === '00:00:00', 'closing at midnight is stored as 00:00');

exit($failed ? 1 : 0);
