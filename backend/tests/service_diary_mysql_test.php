<?php

// Jobs a service business took by phone (diary entries) against a real MySQL server: room by
// overlap, blocked dates, open quotes, the venue, money, the family's calendar and removal.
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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the service diary tests on MySQL\n";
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
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$today = date('Y-m-d');
$date = date('Y-m-d', strtotime('+90 days'));


$owner = $user('Caterer');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Test Caterers', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'caterer',
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$insert('booking_profiles', ['court_id' => $id, 'capacity' => 1500, 'balance_due_days' => 7]);
ServiceBooking::saveTeam($db, $id, 2);
$court = (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();
$job = fn(array $over = []) => array_merge(['customer_name' => 'Murugan', 'customer_phone' => '9876543210', 'event_type' => 'Wedding', 'guests' => 800,
    'total' => 120000, 'advance_paid' => 20000, 'method' => 'cash', 'venue_text' => 'Lakshmi Mahal, Sattur Rd', 'dates' => [['date' => $date, 'from' => '06:00', 'to' => '14:00']]], $over);
$add = fn(array $over = []) => PlaceSetup::diary($db, $court, $owner, $job($over));
$next = date('Y-m-d', strtotime("$date +1 day"));

$first = $add(['dates' => [['date' => $date, 'from' => '06:00', 'to' => '14:00'], ['date' => $next]]]);
check(count($first['booking_ids']) === 2 && str_starts_with($first['group'], 'd'), 'a two-date job is one diary entry');
$rows = $db->query('SELECT start_time, end_time, total_price, venue_text, sub_court_id FROM bookings WHERE booking_group = ' . $db->quote($first['group']) . ' ORDER BY start_time')->fetchAll(PDO::FETCH_ASSOC);
check($rows[0]['start_time'] === "$date 06:00:00" && $rows[1]['start_time'] === "$next 06:00:00" && $rows[1]['end_time'] === "$next 22:00:00", 'hours as given, 6 AM to 10 PM by default');
check(abs((float)$rows[0]['total_price'] + (float)$rows[1]['total_price'] - 120000) < 0.01 && (float)$rows[1]['total_price'] > (float)$rows[0]['total_price'], 'the total is split by hours');
check($rows[0]['venue_text'] === 'Lakshmi Mahal, Sattur Rd' && (int)$rows[0]['sub_court_id'] === (int)ServiceBooking::team($db, $id)['id'], 'the venue is kept, in the shared space');
$money = $db->query('SELECT kind, amount_paise, status FROM booking_installments WHERE booking_group = ' . $db->quote($first['group']) . ' ORDER BY kind')->fetchAll(PDO::FETCH_ASSOC);
check(array_column($money, 'kind') === ['advance', 'balance'] && (int)$money[1]['amount_paise'] === 10000000 && $money[1]['status'] === 'due', 'the cash advance is recorded and ₹1,00,000 is due');

check($add(['customer_name' => 'Selvi', 'dates' => [['date' => $date, 'from' => '10:00', 'to' => '16:00']]])['group'] !== '', 'a second event overlaps: it covers 2 at once');
check(str_contains((string)refusal(fn() => $add(['customer_name' => 'Ravi', 'dates' => [['date' => $date, 'from' => '12:00', 'to' => '13:00']]])), 'fully booked'), 'a third at the same time is refused');
check($add(['customer_name' => 'Kavi', 'dates' => [['date' => $date, 'from' => '17:00', 'to' => '22:00']]])['group'] !== '', 'an evening after both end is taken');

$days = ServiceBooking::days($db, $id, $next, $next, DayBooking::now());
check($days[0]['left'] === 1, 'the family sees room for one more on the second date');
$month = PlaceSetup::month($db, $court, substr($date, 0, 7), null);
$events = array_merge(...array_map(fn($d) => $d['events'], array_filter($month['days'], fn($d) => $d['date'] === $date)));
check(count($events) === 3 && $events[0]['source'] === 'diary' && $events[0]['venue'] === 'Lakshmi Mahal, Sattur Rd' && $events[0]['notes'] === null, "the owner's month lists the jobs with their venue");

$later = date('Y-m-d', strtotime("$date +10 days"));
$insert('blocked_slots', ['court_id' => $id, 'start_time' => "$later 00:00:00", 'end_time' => date('Y-m-d', strtotime("$later +1 day")) . ' 00:00:00', 'reason' => 'Holiday', 'blocked_by' => $owner['id']]);
check(str_contains((string)refusal(fn() => $add(['dates' => [['date' => $later]]])), 'stopped taking work'), 'a blocked date is refused');
check(str_contains((string)refusal(fn() => $add(['venue_text' => ' '])), 'where the event is'), 'the venue is required');
check(str_contains((string)refusal(fn() => $add(['dates' => [['date' => $date, 'from' => '06:00', 'to' => '10:00'], ['date' => $date, 'from' => '09:00', 'to' => '12:00']]])), 'overlap'), 'two overlapping dates in one job are refused');
check(str_contains((string)refusal(fn() => $add(['dates' => [['date' => '2020-01-01']]])), 'already passed'), 'a past date is refused');
check(str_contains((string)refusal(fn() => $add(['advance_paid' => 200000])), 'more than the total'), 'the advance cannot be more than the total');

check(PlaceSetup::cancelDiary($db, $court, $first['group']) === 2, 'removing the job removes both dates');
check(ServiceBooking::days($db, $id, $next, $next, DayBooking::now())[0]['left'] === 2, '… and frees the second date');
check((int)$db->query("SELECT COUNT(*) FROM booking_installments WHERE booking_group = " . $db->quote($first['group']) . " AND status = 'due'")->fetchColumn() === 0, '… and its balance is no longer due');


echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
