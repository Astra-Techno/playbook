<?php

// One enquiry sent to several service businesses of one kind, against a real MySQL server:
// who gets it, who cannot and why, and paying one closing the others and freeing their dates.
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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the several-enquiries tests on MySQL\n";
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
$date = date('Y-m-d', strtotime('+100 days'));
$business = function (string $n, string $kind = 'caterer', int $atOnce = 1) use ($insert, $user, $db): array {
    $owner = $user("Owner of $n");
    $id = $insert('courts', ['owner_id' => $owner['id'], 'name' => $n, 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => $kind,
        'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
    $insert('booking_profiles', ['court_id' => $id, 'capacity' => 1000, 'balance_due_days' => 7]);
    ServiceBooking::saveTeam($db, $id, $atOnce);
    return ['id' => $id, 'owner' => $owner];
};
$a = $business('Annapoorna');
$b = $business('Kavitha');
$c = $business('Lakshmi');
$photo = $business('Studio Ravi', 'photographer');
$family = $user('Priya');
$ask = fn(array $ids, array $over = []) => Enquiry::createSeveral($db, $family, array_merge(['place_ids' => $ids, 'event_type' => 'Wedding', 'guests' => 500,
    'venue_text' => 'Balaji Mandapam, Sattur Rd', 'dates' => [['date' => $date, 'from' => '06:00', 'to' => '15:00']]], $over));
$status = function (int $id) use ($db): string { $s = $db->prepare('SELECT status FROM hall_enquiries WHERE id = ?'); $s->execute([$id]); return (string)$s->fetchColumn(); };
$held = function (int $id) use ($db): int {
    $s = $db->prepare('SELECT COUNT(*) FROM booking_holds h JOIN hall_enquiries e ON e.hold_key = h.hold_key WHERE e.id = ? AND h.released_at IS NULL');
    $s->execute([$id]);
    return (int)$s->fetchColumn();
};

check(refusal(fn() => $ask([$a['id']])) === 'Choose 2 to 3 businesses', 'one business is an ordinary enquiry');
check(refusal(fn() => $ask([$a['id'], $b['id'], $c['id'], $photo['id']])) === 'Choose 2 to 3 businesses', 'no more than three');
check(str_contains((string)refusal(fn() => $ask([$a['id'], $photo['id']])), 'same kind'), 'a caterer and a photographer are not compared');
check(refusal(fn() => $ask([$a['id'], $b['id']], ['venue_text' => ''])) === 'Say where the event is: a hall in the app, or its address', 'a form mistake is said once');
check(refusal(fn() => $ask([$a['id'], 999999])) === 'Place not found', 'an unknown business');

// Lakshmi is full that day: the enquiry goes to the other two, and the family is told why not Lakshmi.
PlaceSetup::diary($db, (function () use ($db, $c) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$c['id']]); return $s->fetch(PDO::FETCH_ASSOC); })(), $c['owner'],
    ['customer_name' => 'Selvi', 'event_type' => 'Wedding', 'total' => 50000, 'venue_text' => 'Somewhere', 'dates' => [['date' => $date, 'from' => '06:00', 'to' => '22:00']]]);
$r = $ask([$a['id'], $b['id'], $c['id']]);
check(count($r['sent']) === 2 && count($r['refused']) === 1 && $r['refused'][0]['place'] === 'Lakshmi' && str_contains($r['refused'][0]['message'], 'fully booked'),
    'a full business is left out and named');
check(!array_key_exists('form', $r['refused'][0]), 'the refusal carries only what the app shows');
[$ea, $eb] = [(int)$r['sent'][0]['id'], (int)$r['sent'][1]['id']];
check($r['sent'][0]['request_key'] === $r['request_key'] && $r['sent'][1]['request_key'] === $r['request_key'] && strlen($r['request_key']) === 24, 'both share one request');
check(str_contains((string)refusal(fn() => $ask([$a['id'], $b['id']])), 'already have an open enquiry'), 'asking the same two again is refused');
$view = Enquiry::view($db, Enquiry::find($db, $ea), 'venue');
check(!array_key_exists('request_key', $view), 'a business does not see who else was asked');
check(Enquiry::view($db, Enquiry::find($db, $ea), 'player')['request_key'] === $r['request_key'], 'the family does');

// Both quote; the family pays Kavitha: Annapoorna is withdrawn, its hold freed, its owner told.
Enquiry::quote($db, $ea, $a['owner'], ['price' => 150000, 'valid_hours' => 48]);
Enquiry::quote($db, $eb, $b['owner'], ['price' => 135000, 'valid_hours' => 48]);
check($held($ea) === 1 && $held($eb) === 1, 'each quote holds its dates');
Enquiry::booked($db, $eb, 'p999999', []);
check($status($eb) === 'booked' && $status($ea) === 'withdrawn', 'paying one withdraws the other');
check($held($ea) === 0, 'and frees its dates');
$s = $db->prepare("SELECT title FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1");
$s->execute([$a['owner']['id']]);
check($s->fetchColumn() === 'The customer chose another business', 'the business not chosen is told');
check(!Enquiry::honoursPayment($status($ea)), 'a payment arriving for the withdrawn one is refunded');
check(Enquiry::closeOthers($db, $eb) === 0, 'closing twice changes nothing');

// An enquiry sent alone closes nothing; another family's request is not touched.
$other = $user('Kumar');
$solo = Enquiry::create($db, $a['id'], $other, ['event_type' => 'Puja', 'venue_text' => 'Home, Sivakasi', 'dates' => [['date' => $date, 'from' => '16:00', 'to' => '20:00']]]);
$r2 = Enquiry::createSeveral($db, $other, ['place_ids' => [$b['id'], $c['id']], 'event_type' => 'Puja', 'venue_text' => 'Home, Sivakasi',
    'dates' => [['date' => date('Y-m-d', strtotime("$date +3 days")), 'from' => '16:00', 'to' => '20:00']]]);
check(count($r2['sent']) === 2, 'another family can ask the same businesses');
Enquiry::booked($db, (int)$solo['id'], 'p999998', []);
check($status((int)$r2['sent'][0]['id']) === 'new' && $status((int)$r2['sent'][1]['id']) === 'new', 'booking an enquiry sent alone closes nothing else');

// Booked and paid for a date: the same family cannot send the same business another enquiry for
// that date, even when the business can take more jobs that day. Another date, or another family, can.
$big = $business('Sri Vignesh', 'caterer', 3);
$meena = $user('Meena');
$insert('bookings', ['user_id' => $meena['id'], 'court_id' => $big['id'], 'start_time' => "$date 10:00:00", 'end_time' => "$date 14:00:00",
    'type' => 'day', 'total_price' => 90000, 'status' => 'confirmed', 'payment_status' => 'paid']);
$again = fn(array $who, string $day) => Enquiry::create($db, $big['id'], $who, ['event_type' => 'Wedding', 'venue_text' => 'Home, Sivakasi', 'dates' => [['date' => $day, 'from' => '18:00', 'to' => '21:00']]]);
$why = (string)refusal(fn() => $again($meena, $date));
check(str_starts_with($why, 'You already booked Sri Vignesh for ') && str_ends_with($why, 'See it in My bookings.'), 'already booked that date: a second enquiry is refused, and says where the booking is');
check(!empty($again($meena, date('Y-m-d', strtotime("$date +5 days")))['id']), 'another date for another event is fine');
check(!empty($again($user('Ravi'), $date)['id']), 'another family can still ask for that date while the business has room');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
