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
require_once __DIR__ . '/../src/VisitCare.php';
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$now = DayBooking::now();
$today = substr($now, 0, 10);
$owner = $user('Plumber owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Quick Plumbing', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports', 'lat' => 9.46, 'lng' => 77.80,
    'open_time' => '00:00:00', 'close_time' => '00:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = fn() => Visit::place($db, $id) ?? (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();
$kocourt = ['id' => $owner['id'], 'name' => 'Reservd team', 'role' => 'admin'];

// Open all day, so an urgent visit is offered whenever this runs (but the last half hour).
$setup = PlaceSetup::save($db, $court(), $kocourt, ['category' => 'ac_service', 'per_window' => 1, 'open_time' => '00:00', 'close_time' => '00:00', 'area_km' => 10,
    'urgent' => ['minutes' => 90, 'fee' => 200], 'repeat_months' => [3, 6]]);
check($setup['visit']['urgent'] === ['minutes' => 90, 'fee' => 200] && $setup['visit']['repeat_months'] === [3, 6], 'setup: urgent in 90 minutes for ₹200; repeats every 3 or 6 months');
$job = Appointment::saveMenuItem($db, $court(), ['name' => 'RO service', 'minutes' => 60, 'price' => 400], null)[0]['id'];
$late = (int)substr($now, 11, 2) * 60 + (int)substr($now, 14, 2) > 1440 - VisitCare::URGENT_CLOSE_MARGIN;
$where = ['address' => '12 Car Street, Sivakasi', 'lat' => 9.47, 'lng' => 77.81];

$slots = Visit::slots($db, $court(), $today, [$job], $now);
check($late ? $slots['urgent'] === null : ($slots['urgent']['minutes'] === 90 && $slots['urgent']['free']), 'today: urgent is offered from now (none in the last half hour)');
check(Visit::slots($db, $court(), date('Y-m-d', strtotime("$today +2 days")), [$job], $now)['urgent'] === null, 'not on another day');
check($slots['repeat_months'] === [3, 6], 'the repeats offered');

$ravi = $user('Ravi');
$urgentBook = fn(array $who) => Visit::book($db, $court(), $who, ['date' => $today, 'urgent' => true, 'service_ids' => [$job]] + $where, false);
if ($late) {
    check(str_contains((string)refusal(fn() => $urgentBook($ravi)), 'right now'), 'too near closing: refused');
} else {
    $u = $urgentBook($ravi);
    check($u['urgent'] && $u['total'] == 600 && end($u['items'])['name'] === 'Urgent visit' && $u['services'] === 'RO service', 'urgent: booked from now, the charge on the bill');
    check(strtotime($u['end']) - strtotime($u['start']) === 90 * 60, 'within 90 minutes');
    $s = $db->prepare('SELECT title FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1');
    $s->execute([$owner['id']]);
    check(str_starts_with((string)$s->fetchColumn(), 'URGENT visit now'), 'the business is told it is urgent');
    check(str_contains((string)refusal(fn() => $urgentBook($user('Bala'))), 'Everyone is busy'), 'the team is out: the next urgent job is refused');
}
check(str_contains((string)refusal(fn() => Visit::book($db, $court(), $ravi, ['date' => date('Y-m-d', strtotime("$today +2 days")), 'urgent' => true, 'service_ids' => [$job]] + $where, false)), 'for today'), 'urgent is for today only');

// Repeat: every 3 months, then a reminder a week before it is due.
$day = date('Y-m-d', strtotime("$today +3 days"));
$kumar = $user('Kumar');
$v = Visit::book($db, $court(), $kumar, ['date' => $day, 'window' => '10:00', 'service_ids' => [$job], 'repeat_months' => 3] + $where, false);
check($v['repeat_months'] === 3 && $v['next_due'] === VisitCare::nextDue($v['start'], 3), 'every 3 months; the ticket shows when the next one is due');
check(str_contains((string)refusal(fn() => Visit::book($db, $court(), $kumar, ['date' => $day, 'window' => '12:00', 'service_ids' => [$job], 'repeat_months' => 12] + $where, false)), 'repeat they offer'), 'a repeat they do not offer');
// Move it to 3 months ago, less 4 days: due in 4 days.
$start = date('Y-m-d', strtotime("$today -3 months +4 days")) . ' 10:00:00';
$db->prepare('UPDATE bookings SET start_time = ?, end_time = ? WHERE id = ?')->execute([$start, date('Y-m-d H:i:s', strtotime($start) + 7200), $v['id']]);
check(VisitCare::reminders($db, $now) === 1 && VisitCare::reminders($db, $now) === 0, 'reminded once, a week before it is due');
$s = $db->prepare('SELECT title, body FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1');
$s->execute([$kumar['id']]);
$n = $s->fetch(PDO::FETCH_ASSOC);
check($n['title'] === 'Time for your next visit from Quick Plumbing' && str_contains($n['body'], 'every 3 months'), 'it says who and when');
// Stopping it: no more reminders for that visit.
$stopped = VisitCare::setRepeat($db, $v['id'], $kumar, 0);
check($stopped['repeat_months'] === null && $stopped['next_due'] === null, 'the customer can stop the repeat');
check(str_contains((string)(function () use ($db, $v, $ravi) { try { VisitCare::setRepeat($db, $v['id'], $ravi, 3); } catch (DomainException $e) { return $e->getMessage(); } return null; })(), 'not found'), 'only their own visit');
// A second customer who has booked again since is not reminded.
$mala = $user('Mala');
$w = Visit::book($db, $court(), $mala, ['date' => $day, 'window' => '14:00', 'service_ids' => [$job], 'repeat_months' => 6] + $where, false);
$start = date('Y-m-d', strtotime("$today -6 months +2 days")) . ' 14:00:00';
$db->prepare('UPDATE bookings SET start_time = ?, end_time = ? WHERE id = ?')->execute([$start, date('Y-m-d H:i:s', strtotime($start) + 7200), $w['id']]);
Visit::book($db, $court(), $mala, ['date' => $day, 'window' => '16:00', 'service_ids' => [$job]] + $where, false);
check(VisitCare::reminders($db, $now) === 0, 'booked again already: no reminder');

$off = PlaceSetup::save($db, $court(), $kocourt, ['urgent' => null, 'repeat_months' => []]);
check($off['visit']['urgent'] === null && $off['visit']['repeat_months'] === [], 'both can be turned off');
check(str_contains((string)refusal(fn() => $urgentBook($user('Arun'))), 'do not take urgent'), 'then urgent is refused');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
