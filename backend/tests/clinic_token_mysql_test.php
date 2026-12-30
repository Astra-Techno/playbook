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
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$now = DayBooking::now();
$date = date('Y-m-d', strtotime(substr($now, 0, 10) . ' +3 days'));
$owner = $user('Dr Meena');
$kocourt = ['id' => $owner['id'], 'name' => 'KoCourt team', 'role' => 'admin'];
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Meena Clinic', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports',
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = fn() => Appointment::place($db, $id) ?? (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();
$tokens = ['minutes' => 10, 'sessions' => [['name' => 'Evening', 'start' => '17:00', 'end' => '21:00', 'limit' => 3], ['name' => 'Morning', 'start' => '09:00', 'end' => '13:00', 'limit' => 30]]];
check(str_contains((string)refusal(fn() => PlaceSetup::save($db, $court(), $kocourt, ['category' => 'salon', 'at_once' => 1, 'tokens' => $tokens])), 'for clinics'), 'a salon cannot give tokens');
$setup = PlaceSetup::save($db, $court(), $kocourt, ['category' => 'clinic', 'at_once' => 1, 'open_time' => '09:00', 'close_time' => '21:00', 'tokens' => $tokens]);
check($setup['appointment']['tokens']['sessions'][0]['name'] === 'Morning' && $setup['appointment']['tokens']['minutes'] === 10, 'a clinic sets tokens: sessions sorted, minutes per patient');
Appointment::saveMenuItem($db, $court(), ['name' => 'Consultation', 'minutes' => 10, 'price' => 300], null);
// A clinic waits for its registration check before patients find it.
$db->prepare("UPDATE courts SET licence_until = ? WHERE id = ?")->execute([date('Y-m-d', strtotime('+1 year')), $id]);

$day = ClinicToken::day($db, $court(), $date, $now);
check(count($day['sessions']) === 2 && $day['sessions'][0]['next_token'] === 1 && $day['sessions'][0]['next_time'] === "$date 09:00:00" && $day['sessions'][1]['left'] === 3, 'each session: token 1 at its start, tokens left');
check(Appointment::slots($db, $court(), $date, [], $now)['closed'] === 'tokens', 'no exact times at a token clinic');

$ravi = $user('Ravi'); $priya = $user('Priya'); $kumar = $user('Kumar'); $selvi = $user('Selvi');
$take = fn(array $who, int $session, array $extra = []) => ClinicToken::book($db, $court(), $who, ['date' => $date, 'session' => $session] + $extra, false);
check(str_contains((string)refusal(fn() => Appointment::book($db, $court(), $ravi, ['date' => $date, 'time' => '10:00', 'service_ids' => []], false)), 'gives tokens'), 'booking a time is refused');
$t1 = $take($ravi, 1, ['note' => 'Fever']);
check($t1['token']['no'] === 1 && $t1['token']['session'] === 'Evening' && $t1['start'] === "$date 17:00:00" && $t1['token']['ahead'] === 0, 'token 1 in the evening, about 5 PM');
$s = $db->prepare("SELECT title FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1");
$s->execute([$owner['id']]);
check($s->fetchColumn() === 'Token 1 booked: Evening', 'the clinic is told');
check(str_contains((string)refusal(fn() => $take($ravi, 1)), 'already have a token'), 'one token a session for a patient');
$t2 = $take($priya, 1);
check($t2['token']['no'] === 2 && $t2['start'] === "$date 17:10:00" && $t2['token']['ahead'] === 1, 'token 2, ten minutes later');
$walk = ClinicToken::book($db, $court(), $owner, ['date' => $date, 'session' => 1, 'customer_name' => 'Murugan'], true);
check($walk['token']['no'] === 3 && $walk['source'] === 'business', 'a walk-in gets the next token');
check(str_contains((string)refusal(fn() => $take($kumar, 1)), 'are taken'), 'a full session is refused');
check(ClinicToken::day($db, $court(), $date, $now)['sessions'][1]['state'] === 'full', 'and shows as full');
Appointment::cancel($db, $t2['id'], $priya);
$t4 = $take($kumar, 1);
check($t4['token']['no'] === 4, 'a cancelled token is not given again');
$m1 = $take($selvi, 0, ['service_ids' => [Appointment::menu($db, $id)[0]['id']]]);
check($m1['token']['no'] === 1 && $m1['total'] == 300 && $m1['token']['session'] === 'Morning', 'the morning counts its own tokens, with the fee');
check(str_contains((string)refusal(fn() => ClinicToken::book($db, $court(), $ravi, ['date' => date('Y-m-d', strtotime(substr($now, 0, 10) . ' +8 days')), 'session' => 0], false)), '7 days ahead'), 'up to 7 days ahead');

// Calling patients in.
$r = ClinicToken::callNext($db, $court(), $date, 1);
check($r['serving'] === 1, 'Call next calls token 1');
$s->execute([$ravi['id']]);
check($s->fetchColumn() === 'Meena Clinic: your turn, token 1', 'and tells Ravi it is their turn');
$r = ClinicToken::callNext($db, $court(), $date, 1);
check($r['serving'] === 3, 'a cancelled token is skipped');
$view = Appointment::view($db, Appointment::find($db, $t4['id']), 'customer');
check($view['token']['serving'] === 3 && $view['token']['ahead'] === 0, "Kumar's ticket shows token 3 is in and no one ahead");
ClinicToken::callNext($db, $court(), $date, 1);
check(refusal(fn() => ClinicToken::callNext($db, $court(), $date, 1)) === 'No one else is waiting', 'the end of the queue');
$dayList = Appointment::day($db, $court(), $date);
check(count(Appointment::day($db, $court(), date('Y-m-d', strtotime(substr($now, 0, 10) . ' -2 days')))['queues']) === 2, 'the team can look back at a past day');
check(refusal(fn() => ClinicToken::day($db, $court(), date('Y-m-d', strtotime(substr($now, 0, 10) . ' -2 days')), $now)) === 'That date has passed', 'patients cannot');
check(count($dayList['queues']) === 2 && $dayList['queues'][1]['serving'] === 4, "the clinic's day shows each queue");

// Five ahead: the one three behind the patient called is told to start coming.
$heads = [];
foreach (range(1, 5) as $i) $heads[] = $take($user("Patient $i"), 0);
ClinicToken::callNext($db, $court(), $date, 0);
$s->execute([$heads[2]['user_id'] ?? 0]);
$third = Appointment::find($db, $heads[2]['id']);
$s->execute([(int)$third['user_id']]);
check($s->fetchColumn() === 'Meena Clinic: token 4 soon', 'three ahead: told to start coming');

check(str_contains((string)refusal(fn() => PlaceSetup::save($db, $court(), $kocourt, ['tokens' => ['minutes' => 10, 'sessions' => [['name' => 'A', 'start' => '09:00', 'end' => '13:00', 'limit' => 5]]]])), 'Name each session'), 'a session needs a name');
$off = PlaceSetup::save($db, $court(), $kocourt, ['tokens' => null]);
check($off['appointment']['tokens'] === null, 'tokens can be turned off for exact times again');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
