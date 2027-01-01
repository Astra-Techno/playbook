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
require_once __DIR__ . '/../src/Reminders.php';
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$now = DayBooking::now();
$date = date('Y-m-d', strtotime(substr($now, 0, 10) . ' +3 days'));
$owner = $user('Lab owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Sri Lab', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports',
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = fn() => Appointment::place($db, $id) ?? (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();
$kocourt = ['id' => $owner['id'], 'name' => 'KoCourt team', 'role' => 'admin'];
$setup = PlaceSetup::save($db, $court(), $kocourt, ['category' => 'salon', 'at_once' => 2, 'open_time' => '06:30', 'close_time' => '18:00']);
check($setup['appointment']['open_time'] === '06:30', 'opens at 6:30 AM');
$menu = Appointment::saveMenuItem($db, $court(), ['name' => 'Fasting sugar', 'minutes' => 15, 'price' => 100, 'prep' => ' 12 hours  fasting. Water is fine. ', 'latest_start' => '10:30'], null);
$menu = Appointment::saveMenuItem($db, $court(), ['name' => 'Thyroid', 'minutes' => 15, 'price' => 300], null);
[$sugar, $thyroid] = array_column($menu, 'id');
check($menu[0]['prep'] === '12 hours fasting. Water is fine.' && $menu[0]['latest_start'] === '10:30' && $menu[1]['prep'] === null && $menu[1]['latest_start'] === null, 'a preparation note and a book-before time, tidied');
check(str_contains((string)refusal(fn() => Appointment::cleanMenuItem(['name' => 'X1', 'minutes' => 15, 'price' => 1, 'prep' => str_repeat('a', 201)])), '200'), 'a short note');
// An older app saving without the new fields keeps them.
$menu = Appointment::saveMenuItem($db, $court(), ['name' => 'Fasting sugar', 'minutes' => 15, 'price' => 120], $sugar);
check($menu[0]['prep'] === '12 hours fasting. Water is fine.' && $menu[0]['latest_start'] === '10:30' && $menu[0]['price'] == 120, 'kept when left out');

$slots = Appointment::slots($db, $court(), $date, [$sugar, $thyroid], $now);
check($slots['latest_start'] === '10:30' && $slots['times'][0]['time'] === '06:30' && end($slots['times'])['time'] === '10:30', 'with the fasting test: 6:30 to 10:30 only');
check(end(Appointment::slots($db, $court(), $date, [$thyroid], $now)['times'])['time'] === '17:45' && Appointment::slots($db, $court(), $date, [$thyroid], $now)['latest_start'] === null, 'without it: all day');
check(count(Appointment::slots($db, $court(), $date, [$sugar], $now, true)['times']) > 30, 'the lab itself can book any time');
$ravi = $user('Ravi');
check(str_contains((string)refusal(fn() => Appointment::book($db, $court(), $ravi, ['date' => $date, 'time' => '11:00', 'service_ids' => [$sugar]], false)), 'by 10:30 AM'), 'a customer cannot book it later');
$a = Appointment::book($db, $court(), $ravi, ['date' => $date, 'time' => '07:00', 'service_ids' => [$thyroid, $sugar]], false);
check(($a['items'][1]['prep'] ?? null) === '12 hours fasting. Water is fine.' && !isset($a['items'][0]['prep']), 'the ticket shows how to get ready');

// The reminder: from 6 PM the evening before, once.
$eve = date('Y-m-d', strtotime("$date -1 day"));
check(Reminders::prep($db, "$eve 17:00:00") === 0, 'not before 6 PM the evening before');
check(Reminders::prep($db, "$eve 18:05:00") === 1 && Reminders::prep($db, "$eve 19:05:00") === 0, 'at 6 PM, once');
$s = $db->prepare("SELECT title, body FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1");
$s->execute([$ravi['id']]);
$n = $s->fetch(PDO::FETCH_ASSOC);
check($n['title'] === 'Tomorrow 7:00 AM: how to get ready' && $n['body'] === 'Sri Lab. 12 hours fasting. Water is fine.', 'it says when and how');
$b = Appointment::book($db, $court(), $user('Bala'), ['date' => $date, 'time' => '09:00', 'service_ids' => [$thyroid]], false);
check(Reminders::prep($db, "$eve 20:05:00") === 0, 'no reminder for a booking with no preparation');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
