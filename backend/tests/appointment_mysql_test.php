<?php

// Appointments against a real MySQL server: setup and menu, start times, booking by chairs,
// limits, walk-ins, cancelling, marking, the day list, Upcoming and reminders.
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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the appointment tests on MySQL\n";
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
require_once __DIR__ . '/../src/Appointment.php';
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
$owner = $user('Salon owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Style Zone', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports',
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = fn() => Appointment::place($db, $id) ?? (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();

$setup = PlaceSetup::save($db, $court(), $owner, ['category' => 'salon', 'at_once' => 2, 'open_time' => '09:00', 'close_time' => '20:00', 'closed_days' => [$closedDay]]);
check($setup['appointment']['at_once'] === 2 && $setup['appointment']['open_time'] === '09:00' && $setup['appointment']['closed_days'] === [$closedDay], 'setup: chairs, hours, closed day');
check($setup['ready'] === ['menu'], 'not ready without a menu');
// A dentist sets up like any appointment business, but stays hidden until its registration is checked.
// The business type is fixed once listed; the KoCourt team changes it.
$kocourt = ['id' => $owner['id'], 'name' => 'KoCourt team', 'role' => 'admin'];
$dentist = PlaceSetup::save($db, $court(), $kocourt, ['category' => 'dentist', 'at_once' => 1]);
check(in_array('licence', $dentist['ready'], true) && $dentist['licence']['state'] === 'none' && !$dentist['licence']['cleared'], 'a dentist waits for the registration check');
check(!VenuePublicationPolicy::visible($court()), 'and customers cannot find it meanwhile');
PlaceSetup::save($db, $court(), $kocourt, ['category' => 'salon', 'at_once' => 2]);
Appointment::saveMenuItem($db, $court(), ['name' => 'Haircut', 'minutes' => 30, 'price' => 150], null);
Appointment::saveMenuItem($db, $court(), ['name' => 'Shave', 'minutes' => 15, 'price' => 60], null);
$menu = Appointment::saveMenuItem($db, $court(), ['name' => 'Old style', 'minutes' => 20, 'price' => 90], null);
[$cut, $shave, $old] = array_column($menu, 'id');
Appointment::saveMenuItem($db, $court(), ['name' => 'Old style', 'minutes' => 20, 'price' => 90, 'active' => false], $old);
check(PlaceSetup::get($db, $court())['ready'] === [], 'ready with a service shown');
check(count(Appointment::menu($db, $id)) === 2 && count(Appointment::menu($db, $id, true)) === 3, 'a hidden service stays on the full menu only');
check(refusal(fn() => Appointment::saveMenuItem($db, $court(), ['name' => 'X1', 'minutes' => 30, 'price' => 1], 999999)) === 'Service not found', 'a service of another business');

$slots = Appointment::slots($db, $court(), $date, [$cut, $shave], $now);
check($slots['minutes'] === 45 && $slots['total'] == 210 && $slots['times'][0]['time'] === '09:00' && end($slots['times'])['time'] === '19:15', 'start times for 45 minutes, 9 AM to 7:15 PM');
check(Appointment::slots($db, $court(), date('Y-m-d', strtotime("$date +1 day")), [$cut], $now)['closed'] === 'closed', 'none on the closed day');

$ravi = $user('Ravi');
$priya = $user('Priya');
$kumar = $user('Kumar');
$book = fn(array $who, string $time, array $ids, string $d = null) => Appointment::book($db, $court(), $who, ['date' => $d ?? $date, 'time' => $time, 'service_ids' => $ids, 'note' => 'Short'], false);
$a1 = $book($ravi, '10:00', [$cut, $shave]);
check($a1['start'] === "$date 10:00:00" && $a1['end'] === "$date 10:45:00" && $a1['total'] == 210 && $a1['services'] === 'Haircut, Shave' && $a1['pay'] === 'at_place', 'booked: times, total, services, pay at the shop');
$row = $db->query("SELECT type, collection_method, payment_status, sub_court_id FROM bookings WHERE id = {$a1['id']}")->fetch(PDO::FETCH_ASSOC);
check($row['type'] === 'appointment' && $row['collection_method'] === 'pay_at_venue' && $row['payment_status'] === 'pending' && (int)$row['sub_court_id'] === (int)ServiceBooking::team($db, $id)['id'], 'stored as an appointment in the team space, paid at the shop');
$s = $db->prepare("SELECT title FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1");
$s->execute([$owner['id']]);
check($s->fetchColumn() === 'New appointment: Haircut, Shave', 'the business is told');
$a2 = $book($priya, '10:15', [$cut]);
check(str_contains((string)refusal(fn() => $book($kumar, '10:15', [$shave])), 'just taken'), 'a third customer while both chairs are busy is refused');
$k = $book($kumar, '10:45', [$shave]);
check($k['start'] === "$date 10:45:00", 'a visit can start as another ends');
$free = array_column(array_filter(Appointment::slots($db, $court(), $date, [$cut], $now)['times'], fn($t) => $t['free']), 'time');
check(!in_array('10:00', $free, true) && !in_array('10:30', $free, true) && in_array('11:00', $free, true) && in_array('09:30', $free, true), 'times reflect the chairs taken');
check(refusal(fn() => $book($kumar, '10:05', [$cut])) === 'Choose one of the times shown', 'only times on the grid');
check(refusal(fn() => $book($kumar, '19:45', [$cut])) === 'That time is outside opening hours', 'must end by closing');
check(refusal(fn() => $book($kumar, '12:00', [$old])) === 'That service is not on the menu now', 'a hidden service cannot be booked');
check(refusal(fn() => $book($owner, '12:00', [$cut])) === 'This is your own business', 'the owner does not book their own business');
check(refusal(fn() => $book($kumar, '12:00', [$cut], date('Y-m-d', strtotime(substr($now, 0, 10) . ' +31 days')))) === 'Book up to 30 days ahead', 'up to 30 days ahead');
$book($ravi, '15:00', [$cut]);
check(str_contains((string)refusal(fn() => $book($ravi, '17:00', [$cut])), 'coming up here'), 'two coming up at one business at most');

// The business adds a phone booking: it takes a chair, and the customer is only a name.
$walk = Appointment::book($db, $court(), $owner, ['date' => $date, 'time' => '10:50', 'service_ids' => [$shave], 'customer_name' => 'Murugan', 'customer_phone' => '98765 43210'], true);
check($walk['source'] === 'business' && $walk['customer']['name'] === 'Murugan' && $walk['customer']['phone'] === '9876543210', 'a phone booking off the grid, with a name and number');
check(str_contains((string)refusal(fn() => Appointment::book($db, $court(), $owner, ['date' => $date, 'time' => '10:45', 'service_ids' => [$shave], 'customer_name' => 'Selvi'], true)), 'Every chair'), 'the business is refused when every chair is taken too');
check(str_contains((string)refusal(fn() => Appointment::book($db, $court(), $owner, ['date' => $date, 'time' => '12:00', 'service_ids' => [$cut]], true)), "customer's name"), 'a phone booking needs a name');

$day = Appointment::day($db, $court(), $date);
check($day['count'] === 5 && array_column($day['appointments'], 'services')[0] === 'Haircut, Shave' && $day['appointments'][0]['customer']['name'] === 'Ravi', 'the day list, in time order, with who booked');
check(Appointment::role($db, Appointment::find($db, $walk['id']), $owner) === 'team' && Appointment::role($db, Appointment::find($db, $a1['id']), $priya) === null, 'only the booker and the team see an appointment');
$mine = Appointment::mine($db, $ravi);
check(count($mine['upcoming']) === 2 && $mine['upcoming'][0]['id'] === $a1['id'] && !isset($mine['upcoming'][0]['customer']), "the customer's own, soonest first, without the team's details");
check(Appointment::mine($db, $owner)['upcoming'] === [], "phone bookings are not the owner's own appointments");
$up = array_values(array_filter(ExploreController::upcoming($db, $ravi['id'], $now), fn($x) => $x['kind'] === 'appointment'));
check(count($up) === 2 && $up[0]['services'] === 'Haircut, Shave' && $up[0]['total'] == 210, 'Home Upcoming shows appointments');
check(!array_filter(ExploreController::upcoming($db, $owner['id'], $now), fn($x) => $x['kind'] === 'appointment'), "nor on the owner's Home");

// Cancelling: the customer frees the chair; the business gives a reason the customer is told.
Appointment::cancel($db, $a2['id'], $priya);
check(Appointment::find($db, $a2['id'])['status'] === 'cancelled', 'the customer cancels');
check(str_contains((string)refusal(fn() => Appointment::cancel($db, $a2['id'], $priya)), 'already cancelled'), 'once');
Appointment::cancel($db, $a1['id'], $owner, 'Power cut');
$s->execute([$ravi['id']]);
check($s->fetchColumn() === 'Style Zone cancelled your appointment', 'the business cancels and the customer is told');
check(refusal(fn() => Appointment::cancel($db, $k['id'], $ravi)) === 'Appointment not found', 'nobody else cancels');
check(in_array('10:15', array_column(array_filter(Appointment::slots($db, $court(), $date, [$cut], $now)['times'], fn($t) => $t['free']), 'time'), true), 'cancelled times are free again');

// Marking: done from an hour before; no-show only once started.
check(str_contains((string)refusal(fn() => Appointment::mark($db, $k['id'], $owner, 'done')), 'from an hour before'), 'not done days ahead');
check(str_contains((string)refusal(fn() => Appointment::mark($db, $k['id'], $owner, 'no_show')), 'once the time has started'), 'not a no-show before it starts');
$team = (int)ServiceBooking::team($db, $id)['id'];
$past = $insert('bookings', ['user_id' => $kumar['id'], 'court_id' => $id, 'sub_court_id' => $team, 'start_time' => date('Y-m-d H:i:s', strtotime($now) - 600),
    'end_time' => date('Y-m-d H:i:s', strtotime($now) + 1200), 'type' => 'appointment', 'total_price' => 150, 'status' => 'confirmed', 'payment_status' => 'pending',
    'collection_method' => 'pay_at_venue', 'event_type' => 'Haircut', 'items' => '[]']);
check(Appointment::mark($db, $past, $owner, 'done')['attendance'] === 'done', 'done once it is on');
check(Appointment::mark($db, $past, $owner, 'no_show')['attendance'] === 'no_show', 'or a no-show');
check(refusal(fn() => Appointment::mark($db, $past, $kumar, 'done')) === 'Appointment not found', 'only the team marks');
check(str_contains((string)refusal(fn() => Appointment::cancel($db, $past, $kumar)), 'has started'), 'a started appointment is not cancelled');

// The reminder: once, about two hours before.
$soon = $insert('bookings', ['user_id' => $kumar['id'], 'court_id' => $id, 'sub_court_id' => $team, 'start_time' => date('Y-m-d H:i:s', strtotime($now) + 5400),
    'end_time' => date('Y-m-d H:i:s', strtotime($now) + 7200), 'type' => 'appointment', 'total_price' => 150, 'status' => 'confirmed', 'payment_status' => 'pending',
    'collection_method' => 'pay_at_venue', 'event_type' => 'Haircut', 'items' => '[]']);
check(Appointment::reminders($db, $now) >= 1, 'an appointment in 90 minutes is reminded');
$s->execute([$kumar['id']]);
check(str_starts_with((string)$s->fetchColumn(), 'Appointment at '), 'the reminder says when');
check(Appointment::reminders($db, $now) === 0, 'and only once');

// ── A garage: drop-off times every half hour, pickup, ready-by and "ready" ──
$gOwner = $user('Garage owner');
$gid = $insert('courts', ['owner_id' => $gOwner['id'], 'name' => 'Speed Motors', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports',
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$garage = fn() => Appointment::place($db, $gid) ?? (function () use ($db, $gid) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$gid]); return $s->fetch(PDO::FETCH_ASSOC); })();
$gSetup = PlaceSetup::save($db, $garage(), $gOwner, ['category' => 'bike_service', 'at_once' => 3, 'open_time' => '09:00', 'close_time' => '19:00', 'details' => ['pickup' => true]]);
check($gSetup['appointment']['dropoff'] === true && $gSetup['appointment']['pickup'] === true, 'a bike service is a drop-off and offers pickup');
$gMenu = Appointment::saveMenuItem($db, $garage(), ['name' => 'General service', 'minutes' => 180, 'price' => 900], null);
$general = $gMenu[0]['id'];
$gTimes = array_column(Appointment::slots($db, $garage(), $date, [$general], $now)['times'], 'time');
check($gTimes[0] === '09:00' && $gTimes[1] === '09:30' && !in_array('09:15', $gTimes, true) && end($gTimes) === '16:00', 'drop-off times every half hour, the work done by closing');
$dropBook = fn(array $who, string $time, ?array $pickup = null) => Appointment::book($db, $garage(), $who, ['date' => $date, 'time' => $time, 'service_ids' => [$general]] + ($pickup ? ['pickup' => $pickup] : []), false);
check(refusal(fn() => $dropBook($ravi, '09:15')) === 'Choose one of the times shown', 'not at a quarter past');
$d1 = $dropBook($ravi, '09:30', ['address' => '12, Gandhi Road, Sivakasi', 'drop' => true]);
check($d1['dropoff'] === true && $d1['ready_by'] === "$date 12:30:00" && $d1['ready_set'] === false, 'ready by about the end of the work until the garage says');
check($d1['pickup'] === ['address' => '12, Gandhi Road, Sivakasi', 'drop' => true], 'pickup from an address, brought back');
$s->execute([$gOwner['id']]);
check($s->fetchColumn() === 'New drop-off: General service', 'the garage is told of the drop-off');
$r = Appointment::setReadyBy($db, $d1['id'], $gOwner, '17:30');
check($r['ready_by'] === "$date 17:30:00" && $r['ready_set'] === true, 'the garage sets ready-by');
$s->execute([$ravi['id']]);
check($s->fetchColumn() === 'Speed Motors: ready by 5:30 PM', 'and the customer is told');
check(refusal(fn() => Appointment::setReadyBy($db, $d1['id'], $ravi, '18:00')) === 'Appointment not found', 'only the garage sets it');
check(refusal(fn() => Appointment::setReadyBy($db, $k['id'], $owner, '18:00')) === 'Only vehicle drop-offs have a ready-by time', 'a haircut has no ready-by');
check(refusal(fn() => Appointment::mark($db, $k['id'], $owner, 'ready')) === 'Mark it arrived, done or no-show', 'nor a ready mark');
$gPast = $insert('bookings', ['user_id' => $priya['id'], 'court_id' => $gid, 'sub_court_id' => (int)ServiceBooking::team($db, $gid)['id'], 'start_time' => date('Y-m-d H:i:s', strtotime($now) - 3600),
    'end_time' => date('Y-m-d H:i:s', strtotime($now) + 3600), 'type' => 'appointment', 'total_price' => 900, 'status' => 'confirmed', 'payment_status' => 'pending',
    'collection_method' => 'pay_at_venue', 'event_type' => 'General service', 'items' => '[]']);
check(Appointment::mark($db, $gPast, $gOwner, 'ready')['attendance'] === 'ready', 'the garage marks it ready');
$s->execute([$priya['id']]);
check($s->fetchColumn() === 'Speed Motors: your vehicle is ready', 'the customer is told to collect it');
PlaceSetup::save($db, $garage(), $gOwner, ['details' => ['pickup' => false]]);
check(refusal(fn() => $dropBook($kumar, '10:00', ['address' => '4, Bazaar Street, Sivakasi'])) === 'This business does not offer pickup', 'no pickup when the garage does not offer it');
check($dropBook($kumar, '10:00')['pickup'] === null, 'a plain drop-off still books');

// The kind cannot change while appointments are ahead.
check(str_contains((string)refusal(fn() => PlaceSetup::save($db, $court(), $kocourt, ['category' => 'caterer', 'events_at_once' => 1])), 'bookings still to come'), 'no switching kind with appointments ahead');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
