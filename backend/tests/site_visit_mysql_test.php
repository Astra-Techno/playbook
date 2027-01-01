<?php

// Site visits before the quote for home work (Enquiry::create and Enquiry::visit) against a real MySQL server.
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

$today = substr(DayBooking::now(), 0, 10);
$day = fn(int $n) => date('Y-m-d', strtotime(sprintf("%s %+d days", $today, $n)));
$business = function (string $kind) use ($db, $insert, $user): array {
    $owner = $user('Owner');
    $id = $insert('courts', ['owner_id' => $owner['id'], 'name' => "Test $kind", 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => $kind,
        'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
    $insert('booking_profiles', ['court_id' => $id, 'capacity' => 10]);
    ServiceBooking::saveTeam($db, $id, 2);
    return ['id' => $id, 'owner' => $owner];
};
$ask = fn(array $b, array $who, array $extra = []) => Enquiry::create($db, $b['id'], $who, [
    'dates' => [['date' => $day(10), 'from' => '09:00', 'to' => '18:00']], 'event_type' => 'Paint a 2BHK house', 'venue_text' => '12 Gandhi Road, Sivakasi'] + $extra);

check(ServiceBooking::asksSiteVisit('painter') && ServiceBooking::asksSiteVisit('solar') && !ServiceBooking::asksSiteVisit('caterer'), 'painters and solar visit the site; caterers do not');
check(ServiceBooking::windowLabel('morning') === '9 AM – 12 PM' && ServiceBooking::windowLabel('x') === null, 'the morning is 9 AM – 12 PM');

$painter = $business('painter');
$family = $user('Meena');
check(refusal(fn() => $ask($painter, $family, ['site_visit' => ['date' => $day(2), 'window' => 'night']])) === 'Choose morning, afternoon or evening for the site visit', 'a part of the day is needed');
check(refusal(fn() => $ask($painter, $family, ['site_visit' => ['date' => $day(11), 'window' => 'morning']])) === 'The site visit must be before the work starts', 'the visit comes before the work');
check(str_contains((string)refusal(fn() => $ask($painter, $family, ['site_visit' => ['date' => $day(-1), 'window' => 'morning']])), 'from today to 14 days ahead'), 'not in the past');
$e = $ask($painter, $family, ['site_visit' => ['date' => $day(2), 'window' => 'morning']]);
$v = Enquiry::view($db, $e, 'player');
check($v['site_visit'] === ['wanted_on' => $day(2), 'window' => 'morning', 'window_label' => '9 AM – 12 PM', 'at' => null] && $v['can_set_visit'] === true, 'the enquiry carries the visit asked for');
$said = $db->prepare('SELECT body FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1');
$said->execute([$painter['owner']['id']]);
check(str_contains((string)$said->fetchColumn(), 'They ask for a site visit first: ' . date('D j M', strtotime($day(2))) . ', 9 AM – 12 PM.'), 'the business is told');

check(refusal(fn() => Enquiry::visit($db, (int)$e['id'], $family, ['at' => $day(2) . ' 10:00'])) === 'Enquiry not found', 'only the business sets the visit');
check(refusal(fn() => Enquiry::visit($db, (int)$e['id'], $painter['owner'], ['at' => $day(2) . ' 22:30'])) === 'Choose a visit time between 7 AM and 9 PM', 'a visit in working hours');
check(refusal(fn() => Enquiry::visit($db, (int)$e['id'], $painter['owner'], ['at' => $day(10) . ' 10:00'])) === 'The visit must be before the work starts', 'and before the work');
check(refusal(fn() => Enquiry::visit($db, (int)$e['id'], $painter['owner'], ['at' => $day(-1) . ' 10:00'])) === 'Choose a visit time in the future', 'and in the future');
Enquiry::visit($db, (int)$e['id'], $painter['owner'], ['at' => $day(2) . ' 10:30']);
$v = Enquiry::view($db, Enquiry::find($db, (int)$e['id']), 'player');
check($v['site_visit']['at'] === $day(2) . ' 10:30:00' && $v['status'] === 'new', 'the visit time is set; the enquiry waits for the price');
$said->execute([$family['id']]);
check(str_contains((string)$said->fetchColumn(), 'will come to see the site at 12 Gandhi Road, Sivakasi on'), 'the family is told when and where');
Enquiry::quote($db, (int)$e['id'], $painter['owner'], ['price' => 45000, 'valid_hours' => 72]);
check(Enquiry::view($db, Enquiry::find($db, (int)$e['id']), 'player')['status'] === 'quoted', 'then the price follows as a quote');

// Without asking, and kinds that do not visit.
$plain = $ask($business('painter'), $user('Ravi'));
check(Enquiry::view($db, $plain, 'player')['site_visit'] === null, 'a visit is only when asked');
$caterer = $business('caterer');
check(refusal(fn() => $ask($caterer, $user('Anu'), ['site_visit' => ['date' => $day(2), 'window' => 'morning']])) === 'This business does not do site visits', 'caterers do not take site visits');
$ce = $ask($caterer, $user('Anu'));
check(refusal(fn() => Enquiry::visit($db, (int)$ce['id'], $caterer['owner'], ['at' => $day(2) . ' 10:00'])) === 'This business does not do site visits', 'nor set one');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
