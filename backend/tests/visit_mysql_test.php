<?php

// Visits against a real MySQL server: setup and menu, arrival windows, booking by window and
// distance, limits, phone bookings, cancelling, marks, the day list, Upcoming, reminders and the upgrade.
// Runs when KOCOURT_TEST_MYSQL_HOST is set (CI starts MySQL); skips otherwise.
// It creates the whole schema, so it refuses a database whose name does not contain "test".

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
/** The message a call is refused with, or null when it went through. */
function refusal(callable $fn): ?string
{
    try { $fn(); return null; } catch (InvalidArgumentException | DomainException $e) { return $e->getMessage(); }
}
function call(object $target, string $method, mixed ...$args): mixed
{
    return (new ReflectionMethod($target, $method))->invoke($target, ...$args);
}

if (!getenv('KOCOURT_TEST_MYSQL_HOST')) {
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the visit tests on MySQL\n";
    exit(0);
}
$name = getenv('KOCOURT_TEST_MYSQL_DB') ?: 'kocourt_test';
if (stripos($name, 'test') === false) { fwrite(STDERR, "FAIL refusing a database not named *test*: $name\n"); exit(1); }
foreach (['HOST' => getenv('KOCOURT_TEST_MYSQL_HOST'), 'PORT' => getenv('KOCOURT_TEST_MYSQL_PORT') ?: '3306', 'NAME' => $name,
    'USER' => getenv('KOCOURT_TEST_MYSQL_USER') ?: 'root', 'PASS' => (string)getenv('KOCOURT_TEST_MYSQL_PASS')] as $key => $value) {
    putenv("DB_$key=$value");
}

ob_start(); // the controllers set response codes, which must come before any output
date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../config/database.php';
require_once __DIR__ . '/../src/Auth.php';
require_once __DIR__ . '/../src/Controllers/PaymentController.php';
require_once __DIR__ . '/../src/Controllers/BookingController.php';
require_once __DIR__ . '/../src/Controllers/EarningsController.php';
require_once __DIR__ . '/../src/PaymentReconcile.php';
require_once __DIR__ . '/../src/PlaceSetup.php';
require_once __DIR__ . '/../src/Enquiry.php';

// Database answers a failed connection with a message and exit code 0; connect once here so it fails the test.
new PDO('mysql:host=' . getenv('DB_HOST') . ';port=' . getenv('DB_PORT') . ";dbname=$name", getenv('DB_USER'), getenv('DB_PASS'));
$db = Database::getConnection();
// The SQL files deploy.php applies on the live server; some columns exist only there.
$files = glob(__DIR__ . '/../migrations/*.sql');
sort($files);
foreach ($files as $file) {
    foreach (array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', file_get_contents($file))))) as $statement) {
        try { $db->exec($statement); } catch (PDOException $e) { /* already applied by the API's own migration */ }
    }
}
require_once __DIR__ . '/../src/Visit.php';
require_once __DIR__ . '/../src/DayBookingSchema.php';
require_once __DIR__ . '/../src/Controllers/ExploreController.php';
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$now = DayBooking::now();
// A day 10 days ahead; the business closes the day after it each week.
$date = date('Y-m-d', strtotime(substr($now, 0, 10) . ' +10 days'));
$closedDay = (int)date('w', strtotime("$date +1 day"));
$owner = $user('AC owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Cool Air', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports', 'lat' => 9.46, 'lng' => 77.80,
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = fn() => Visit::place($db, $id) ?? (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();

// ── Setup ──────────────────────────────────────────────────────────────────
// An electrician sets up like any visit business, but stays hidden until its licence is checked.
$electrician = PlaceSetup::save($db, $court(), $owner, ['category' => 'electrician', 'per_window' => 1]);
check(in_array('licence', $electrician['ready'], true) && !VenuePublicationPolicy::visible($court()), 'an electrician waits for the licence check, hidden');
// The business type is fixed once listed; the Reservd team changes it.
$kocourt = ['id' => $owner['id'], 'name' => 'Reservd team', 'role' => 'admin'];
$setup = PlaceSetup::save($db, $court(), $kocourt, ['category' => 'ac_service', 'per_window' => 1, 'open_time' => '09:00', 'close_time' => '19:00', 'closed_days' => [$closedDay], 'area_km' => 8]);
check($setup['visit']['per_window'] === 1 && $setup['visit']['area_km'] === 8 && $setup['visit']['closed_days'] === [$closedDay] && $setup['visit']['has_location'], 'setup: visits per window, distance, closed day');
check($setup['ready'] === ['menu'] && (bool)$setup['profile']['instant_booking'], 'not ready without a menu; booked at once');
Appointment::saveMenuItem($db, $court(), ['name' => 'AC service', 'minutes' => 60, 'price' => 599], null);
$menu = Appointment::saveMenuItem($db, $court(), ['name' => 'Gas refill', 'minutes' => 90, 'price' => 2500], null);
[$svc, $gas] = array_column($menu, 'id');
check(PlaceSetup::get($db, $court())['ready'] === [], 'ready with a menu');
$db->prepare('UPDATE courts SET lat = NULL, lng = NULL WHERE id = ?')->execute([$id]);
check(PlaceSetup::get($db, $court())['ready'] === ['location'], 'not ready without a location to measure from');
$db->prepare('UPDATE courts SET lat = 9.46, lng = 77.80 WHERE id = ?')->execute([$id]);
// Sunday closed is '0', which is not empty.
PlaceSetup::save($db, $court(), $owner, ['category' => 'ac_service', 'closed_days' => [0]]);
check(PlaceSetup::get($db, $court())['visit']['closed_days'] === [0], 'closed on Sundays only is kept');
PlaceSetup::save($db, $court(), $owner, ['category' => 'ac_service', 'closed_days' => [$closedDay]]);

// ── Windows and booking ────────────────────────────────────────────────────
$w = Visit::slots($db, $court(), $date, [$svc, $gas], $now);
check($w['total'] == 3099 && $w['minutes'] === 150 && array_column($w['windows'], 'from') === ['09:00', '11:00', '13:00', '15:00', '17:00'], 'five windows and the total');
check(Visit::slots($db, $court(), date('Y-m-d', strtotime("$date +1 day")), [$svc], $now)['closed'] === 'closed', 'none on the closed day');
$ravi = $user('Ravi');
$priya = $user('Priya');
$home = ['address' => '12, Gandhi Street, Anna Nagar', 'lat' => 9.4545, 'lng' => 77.8031];
$book = fn(array $who, string $window, array $ids, array $extra = []) => Visit::book($db, $court(), $who, ['date' => $date, 'window' => $window, 'service_ids' => $ids] + $extra + $home, false);
$v1 = $book($ravi, '11:00', [$svc, $gas], ['note' => '2nd floor']);
check($v1['start'] === "$date 11:00:00" && $v1['end'] === "$date 13:00:00" && $v1['total'] == 3099 && $v1['pay'] === 'after_work' && $v1['address'] === '12, Gandhi Street, Anna Nagar', 'booked: the window, total, address, pay after the work');
$row = $db->query("SELECT type, collection_method, payment_status, visit_lat, sub_court_id FROM bookings WHERE id = {$v1['id']}")->fetch(PDO::FETCH_ASSOC);
check($row['type'] === 'visit' && $row['collection_method'] === 'pay_at_venue' && $row['payment_status'] === 'pending' && (float)$row['visit_lat'] === 9.4545, 'stored as a visit with the spot');
$s = $db->prepare("SELECT title, body FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1");
$s->execute([$owner['id']]);
$told = $s->fetch(PDO::FETCH_ASSOC);
check($told['title'] === 'New visit: AC service, Gas refill' && str_contains($told['body'], '0.7 km'), 'the business is told, with how far');
check(str_contains((string)refusal(fn() => $book($priya, '11:00', [$svc])), 'just filled up'), 'one visit a window: the next customer is refused');
check(!Visit::slots($db, $court(), $date, [$svc], $now)['windows'][1]['free'], 'and the window shows full');
check(refusal(fn() => $book($priya, '10:00', [$svc])) === 'Choose one of the windows shown', 'only windows on the grid');
check(str_contains((string)refusal(fn() => $book($priya, '13:00', [$svc], ['lat' => 9.60, 'lng' => 77.80])), 'They travel up to 8 km'), 'too far away');
check(refusal(fn() => $book($priya, '13:00', [$svc], ['lat' => null, 'lng' => null])) === 'Mark the spot on the map', 'the spot is needed');
check(refusal(fn() => $book($owner, '13:00', [$svc])) === 'This is your own business', 'the owner does not book their own business');
// Three or more jobs make a long summary: it must fit (it once broke at 30 characters).
$long = Appointment::saveMenuItem($db, $court(), ['name' => 'Not cooling: check and report', 'minutes' => 30, 'price' => 299], null);
$check = end($long)['id'];
$v2 = $book($ravi, '13:00', [$svc, $gas, $check]);
check($v2['services'] === 'AC service, Gas refill, Not cooling: check and report', 'a long list of jobs is kept whole');
check(str_contains((string)refusal(fn() => $book($ravi, '15:00', [$svc])), 'coming up from them'), 'two coming up from one business at most');
$db->prepare('UPDATE courts SET lat = NULL, lng = NULL WHERE id = ?')->execute([$id]);
check(refusal(fn() => $book($priya, '15:00', [$svc])) === 'This business has not set its location yet', 'no visits without a base');
$db->prepare('UPDATE courts SET lat = 9.46, lng = 77.80 WHERE id = ?')->execute([$id]);

// The business adds a phone booking, maybe far away and without a spot.
$phone = Visit::book($db, $court(), $owner, ['date' => $date, 'window' => '15:00', 'service_ids' => [$svc], 'address' => '4, Market Road, Virudhunagar', 'customer_name' => 'Murugan', 'customer_phone' => '98765 43210'], true);
check($phone['source'] === 'business' && $phone['customer']['phone'] === '9876543210' && $phone['lat'] === null, 'a phone booking with a name, number and address');
check(str_contains((string)refusal(fn() => Visit::book($db, $court(), $owner, ['date' => $date, 'window' => '15:00', 'service_ids' => [$svc], 'address' => '5, Market Road, Virudhunagar', 'customer_name' => 'Selvi'], true)), 'This window is full'), 'the business is refused a full window too');

// ── Lists ──────────────────────────────────────────────────────────────────
$day = Visit::day($db, $court(), $date);
check($day['count'] === 3 && $day['total'] == 7096 && $day['visits'][0]['customer']['name'] === 'Ravi' && $day['visits'][0]['note'] === '2nd floor', 'the day list, by window, with who and where');
check(Visit::role($db, Visit::find($db, $v1['id']), $priya) === null && Visit::role($db, Visit::find($db, $v1['id']), $owner) === 'team', 'only the booker and the team see a visit');
$mine = Visit::mine($db, $ravi);
check(count($mine['upcoming']) === 2 && $mine['upcoming'][0]['id'] === $v1['id'] && !isset($mine['upcoming'][0]['customer']), "the customer's own, soonest first");
check(Visit::mine($db, $owner)['upcoming'] === [], "phone bookings are not the owner's own visits");
$up = array_values(array_filter(ExploreController::upcoming($db, $ravi['id'], $now), fn($x) => $x['kind'] === 'visit'));
check(count($up) === 2 && $up[0]['services'] === 'AC service, Gas refill', 'Home Upcoming shows visits');

// ── Cancel and marks ───────────────────────────────────────────────────────
Visit::cancel($db, $v2['id'], $owner, 'Technician unwell');
$s->execute([$ravi['id']]);
$told = $s->fetch(PDO::FETCH_ASSOC);
check($told['title'] === 'Cool Air cancelled your visit' && str_contains($told['body'], 'Technician unwell'), 'the business cancels with a reason the customer is told');
check(str_contains((string)refusal(fn() => Visit::cancel($db, $v2['id'], $ravi)), 'already cancelled'), 'once');
check(refusal(fn() => Visit::cancel($db, $v1['id'], $priya)) === 'Visit not found', 'nobody else cancels');
check(str_contains((string)refusal(fn() => Visit::mark($db, $v1['id'], $owner, 'on_the_way')), 'from two hours before'), 'not on the way days ahead');
$team = (int)ServiceBooking::team($db, $id)['id'];
$soon = $insert('bookings', ['user_id' => $priya['id'], 'court_id' => $id, 'sub_court_id' => $team, 'start_time' => date('Y-m-d H:i:s', strtotime($now) + 5400),
    'end_time' => date('Y-m-d H:i:s', strtotime($now) + 5400 + 7200), 'type' => 'visit', 'total_price' => 599, 'status' => 'confirmed', 'payment_status' => 'pending',
    'collection_method' => 'pay_at_venue', 'event_type' => 'AC service', 'items' => '[]', 'venue_text' => '7, Lake Road']);
check(Visit::reminders($db, $now) === 1, 'a visit in 90 minutes is reminded');
$s->execute([$priya['id']]);
check(str_starts_with((string)$s->fetch(PDO::FETCH_ASSOC)['title'], 'Cool Air comes '), 'the reminder says when they come');
check(Visit::reminders($db, $now) === 0, 'and only once');
check(str_contains((string)refusal(fn() => Visit::mark($db, $soon, $owner, 'no_access')), 'once the window has started'), 'not no one home before the window');
check(Visit::mark($db, $soon, $owner, 'on_the_way')['attendance'] === 'on_the_way', 'on the way');
$s->execute([$priya['id']]);
check($s->fetch(PDO::FETCH_ASSOC)['title'] === 'Cool Air is on the way', 'the customer is told');
check(Visit::mark($db, $soon, $owner, 'done')['attendance'] === 'done', 'then done');
check(!array_filter(ExploreController::upcoming($db, $priya['id'], $now), fn($x) => $x['kind'] === 'visit'), 'a finished visit leaves Upcoming');
check(str_contains((string)refusal(fn() => Visit::mark($db, $soon, $owner, 'on_the_way')), 'already finished'), 'not on the way after done');
check(refusal(fn() => Visit::mark($db, $soon, $priya, 'done')) === 'Visit not found', 'only the team marks');

// ── Kind and upgrade ───────────────────────────────────────────────────────
check(str_contains((string)refusal(fn() => PlaceSetup::save($db, $court(), $kocourt, ['category' => 'salon', 'at_once' => 1])), 'bookings still to come'), 'no switching kind with visits ahead');
// The upgrade runs the files again over every type of booking without losing one.
DayBookingSchema::ensure($db);
check($db->query("SELECT type FROM bookings WHERE id = {$v1['id']}")->fetchColumn() === 'visit', 'running the upgrade again keeps visits');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
