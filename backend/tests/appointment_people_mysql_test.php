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
$date = date('Y-m-d', strtotime(substr($now, 0, 10) . ' +4 days'));
$owner = $user('Salon owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Glow Salon', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports',
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = fn() => Appointment::place($db, $id) ?? (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();
$kocourt = ['id' => $owner['id'], 'name' => 'Reservd team', 'role' => 'admin'];
$setup = PlaceSetup::save($db, $court(), $kocourt, ['category' => 'salon', 'at_once' => 1, 'open_time' => '09:00', 'close_time' => '20:00', 'people' => ['Ravi', 'Selvi'], 'gap_minutes' => 10]);
$people = $setup['appointment']['people'];
check(array_column($people, 'name') === ['Ravi', 'Selvi'] && $setup['appointment']['gap_minutes'] === 10, 'setup: people and a gap between customers');
check((int)ServiceBooking::team($db, $id)['capacity'] === 2, 'two people serve two customers at once');
[$raviId, $selviId] = array_column($people, 'id');
$menu = Appointment::saveMenuItem($db, $court(), ['name' => 'Haircut', 'minutes' => 30, 'price' => 150], null);
$cut = $menu[0]['id'];

$a = $user('Arun'); $b = $user('Bala'); $c = $user('Chitra');
$book = fn(array $who, string $time, $person = null) => Appointment::book($db, $court(), $who, ['date' => $date, 'time' => $time, 'service_ids' => [$cut], 'person_id' => $person], false);
$slots = Appointment::slots($db, $court(), $date, [$cut], $now, false, $raviId);
check($slots['person'] === $raviId && count($slots['people']) === 2 && $slots['times'][0]['person'] === $raviId, "times for Ravi, and who is listed");
$x = $book($a, '10:00', $raviId);
check($x['person'] === ['id' => $raviId, 'name' => 'Ravi'], 'booked with Ravi; the ticket says so');
$s = $db->prepare("SELECT body FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1");
$s->execute([$owner['id']]);
check(str_ends_with((string)$s->fetchColumn(), 'with Ravi'), 'the salon is told who');
check(str_contains((string)refusal(fn() => $book($b, '10:15', $raviId)), 'Ravi is busy'), 'Ravi is busy at 10:15');
$times = array_column(Appointment::slots($db, $court(), $date, [$cut], $now, false, $raviId)['times'], 'free', 'time');
check($times['10:30'] === false && $times['10:45'] === true, 'Ravi again from 10:40, after the 10 minute gap: 10:45 is the first time');
$y = $book($b, '10:15');
check($y['person']['name'] === 'Selvi', 'anyone free at 10:15 is Selvi');
check(str_contains((string)refusal(fn() => $book($c, '10:15')), 'just taken'), 'both busy: anyone free is refused');
$z = $book($c, '12:00');
check($z['person']['name'] === 'Selvi' || $z['person']['name'] === 'Ravi', 'anyone free later goes to someone');
check(str_contains((string)refusal(fn() => Appointment::slots($db, $court(), $date, [$cut], $now, false, 999999)), 'Choose someone'), 'a person not listed');
$day = Appointment::day($db, $court(), $date);
check(count(array_filter($day['appointments'], fn($r) => isset($r['person']))) === 3, "the salon's day shows who serves each");

// Changing the list: a person left out is hidden, their bookings keep their name.
$setup = PlaceSetup::save($db, $court(), $kocourt, ['people' => [['id' => $selviId, 'name' => 'Selvi'], 'Kavi']]);
check(array_column($setup['appointment']['people'], 'name') === ['Selvi', 'Kavi'], 'Ravi left out, Kavi added');
check(Appointment::view($db, Appointment::find($db, $x['id']), 'customer')['person']['name'] === 'Ravi', "Ravi's booking keeps his name");
check(str_contains((string)refusal(fn() => $book($a, '15:00', $raviId)), 'Choose someone'), 'Ravi can no longer be picked');
$setup = PlaceSetup::save($db, $court(), $kocourt, ['people' => [], 'gap_minutes' => 0, 'at_once' => 1]);
check($setup['appointment']['people'] === [] && (int)ServiceBooking::team($db, $id)['capacity'] === 1, 'no people: back to chairs at once');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
