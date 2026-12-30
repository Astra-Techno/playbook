<?php

// Longer date holds and a token advance on a quote (Enquiry, CommerceCheckout) against a real MySQL server.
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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the hall tests on MySQL\n";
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

$date = date('Y-m-d', strtotime('+120 days'));
$hall = function () use ($db, $insert, $user): array {
    $owner = $user('Owner');
    $id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Sri Murugan Mahal', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'hall',
        'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
    $insert('booking_profiles', ['court_id' => $id, 'capacity' => 600, 'advance_percent' => 25]);
    $session = $insert('hall_sessions', ['court_id' => $id, 'name' => 'Muhurtham', 'start_time' => '06:00:00', 'end_time' => '15:00:00', 'price' => 90000]);
    return ['id' => $id, 'owner' => $owner, 'session' => $session];
};
$ask = fn(array $h, array $customer, string $on) => Enquiry::create($db, $h['id'], $customer, ['sessions' => [['date' => $on, 'session_id' => $h['session']]], 'event_type' => 'Wedding', 'guests' => 300]);

check(Enquiry::advanceWith(200000, 2000000) === 200000 && Enquiry::advanceWith(null, 2000000) === 2000000 && Enquiry::advanceWith(3000000, 2000000) === 2000000, 'the token is paid instead of the advance, never more');

$h = $hall();
$family = $user('Kumar');
$e = $ask($h, $family, $date);
check(refusal(fn() => Enquiry::quote($db, (int)$e['id'], $h['owner'], ['price' => 80000, 'valid_hours' => 100])) === 'A quote is valid for 24, 48 or 72 hours, or 7 or 14 days', 'holds of 24, 48 or 72 hours, or 7 or 14 days');
check(str_contains((string)refusal(fn() => Enquiry::quote($db, (int)$e['id'], $h['owner'], ['price' => 80000, 'valid_hours' => 336, 'token' => 400])), 'The token: ₹500 to less than the usual advance of ₹20,000'), 'a token of at least ₹500');
check(refusal(fn() => Enquiry::quote($db, (int)$e['id'], $h['owner'], ['price' => 80000, 'valid_hours' => 336, 'token' => 20000])) !== null, 'and less than the usual advance');
check(refusal(fn() => Enquiry::quote($db, (int)$e['id'], $h['owner'], ['price' => 80000, 'valid_hours' => 336, 'token' => 'abc'])) === 'The token in whole rupees', 'in whole rupees');
$q = Enquiry::quote($db, (int)$e['id'], $h['owner'], ['price' => 80000, 'valid_hours' => 336, 'token' => 2000]);
$view = Enquiry::view($db, Enquiry::find($db, (int)$e['id']), 'player');
check($view['quote']['token'] === 2000.0 || $view['quote']['token'] === 2000, 'the quote shows the ₹2,000 token');
check(substr($view['quote']['expires_at'], 0, 10) === date('Y-m-d', strtotime(DayBooking::now() . ' +14 days')), 'the dates are held for 14 days');
$held = $db->prepare('SELECT MIN(expires_at) FROM booking_holds WHERE hold_key = (SELECT hold_key FROM hall_enquiries WHERE id = ?) AND released_at IS NULL');
$held->execute([(int)$e['id']]);
check(substr((string)$held->fetchColumn(), 0, 10) === substr($view['quote']['expires_at'], 0, 10), 'and the calendar hold runs as long');
$stmt = $db->prepare('SELECT body FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1');
$stmt->execute([$family['id']]);
check(str_contains((string)$stmt->fetchColumn(), 'Pay a token of ₹2,000 to book the date'), 'the family is told about the token');

$pay = CommerceCheckout::quote($db, 'day', ['court_id' => $h['id'], 'enquiry_id' => (int)$e['id']], $family['id']);
$day = $pay['snapshot']['day'];
check($day['advance'] === 200000 && $day['balance'] === $day['full']['venue']['total'] - 200000 && $day['balance_due_at'] !== null, 'checkout: ₹2,000 now, the rest as the balance');
check(abs($pay['amount'] - (2000 + $day['full']['fee']['total'] / 100)) < 0.01, 'the order charges the token and the fee');

// Without a token: the usual 25% advance.
$h2 = $hall();
$f2 = $user('Selvi');
$e2 = $ask($h2, $f2, $date);
Enquiry::quote($db, (int)$e2['id'], $h2['owner'], ['price' => 80000, 'valid_hours' => 48]);
$pay2 = CommerceCheckout::quote($db, 'day', ['court_id' => $h2['id'], 'enquiry_id' => (int)$e2['id']], $f2['id']);
check($pay2['snapshot']['day']['advance'] === (int)round($pay2['snapshot']['day']['full']['venue']['total'] * 0.25 / 100) * 100 || $pay2['snapshot']['day']['advance'] > 200000, 'no token: the usual advance');
check(Enquiry::view($db, Enquiry::find($db, (int)$e2['id']), 'player')['quote']['token'] === null, 'and no token shown');

// A hold cannot outlast the start of the event.
$h3 = $hall();
$soon = date('Y-m-d', strtotime(DayBooking::now() . ' +5 days'));
$e3 = $ask($h3, $user('Arun'), $soon);
check(refusal(fn() => Enquiry::quote($db, (int)$e3['id'], $h3['owner'], ['price' => 50000, 'valid_hours' => 168])) === 'The hold would end after the event starts. Choose a shorter one.', 'no 7-day hold for an event in 5 days');
check(refusal(fn() => Enquiry::quote($db, (int)$e3['id'], $h3['owner'], ['price' => 50000, 'valid_hours' => 72])) === null, 'a 72-hour hold is fine');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
