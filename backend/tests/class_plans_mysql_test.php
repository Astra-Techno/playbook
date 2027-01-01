<?php

// Gym plans, freezing and trials against a real MySQL server (ClassPlans).
//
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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the class tests on MySQL\n";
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
require_once __DIR__ . '/../src/ClassBatch.php';
require_once __DIR__ . '/../src/DayBookingSchema.php';
require_once __DIR__ . '/../src/Controllers/ExploreController.php';
require_once __DIR__ . '/../src/Controllers/PlaceController.php';
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$now = DayBooking::now();
$today = substr($now, 0, 10);
$owner = $user('Gym owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Iron Fitness', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports', 'lat' => 9.46, 'lng' => 77.80,
    'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = fn() => ClassBatch::place($db, $id) ?? (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();
PlaceSetup::save($db, $court(), $owner, ['category' => 'fitness_gym']);
// Every day at 11:30 PM, so a trial day is free today or tomorrow whenever this runs.
$batch = ClassBatch::save($db, $court(), null, ['name' => 'Morning workout', 'weekdays' => range(1, 7), 'start_time' => '23:30', 'end_time' => '23:55', 'seats' => 30, 'fee' => 1200,
    'plans' => [['months' => 3, 'fee' => 3300], ['months' => 12, 'fee' => 11000]], 'freeze_days' => 15, 'trial' => ['fee' => 100]]);
check($batch['plans'][0] === ['months' => 3, 'fee' => 3300, 'per_month' => 1100] && $batch['freeze_days'] === 15 && $batch['trial'] === ['fee' => 100], 'a gym batch sells 3 and 12 months, 15 freeze days, a ₹100 trial');
check(count($batch['trial_days']) >= 14, 'trial days for the next two weeks');
$bid = $batch['id'];
check(ClassBatch::save($db, $court(), $bid, ['seats' => 40])['plans'] === $batch['plans'], 'changing the seats keeps the plans');

// ── Joining on a plan, and paying ─────────────────────────────────────────
$ravi = $user('Ravi');
$s = ClassBatch::join($db, $bid, $ravi, ['student_name' => 'Ravi', 'plan_months' => 3], false);
check($s['plan_months'] === 3 && $s['plan_fee'] == 3300 && $s['fee_state'] === 'due' && !$s['can_freeze'], 'joined on 3 months; ₹3,300 due; nothing to freeze yet');
check(str_contains((string)refusal(fn() => ClassBatch::join($db, $bid, $user('Bala'), ['student_name' => 'Bala', 'plan_months' => 6], false)), 'plan this batch sells'), 'not a plan it does not sell');
$paid = ClassBatch::paid($db, $s['id'], $owner);
check($paid['paid_until'] === ClassPlans::monthsAfter($today, 3), 'paid: three months on');
$n = $db->prepare('SELECT body FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1');
$n->execute([$ravi['id']]);
check(str_contains((string)$n->fetchColumn(), '₹3,300 paid'), 'the member is told the plan price was paid');
$phone = ClassBatch::join($db, $bid, $owner, ['student_name' => 'Kumar', 'phone' => '9876543210', 'first_month_paid' => true, 'plan_months' => 12], true);
check($phone['paid_until'] === ClassPlans::monthsAfter($today, 12) && $phone['plan_months'] === 12, 'a member taken at the desk on 12 months, paid');

// ── Freezing ──────────────────────────────────────────────────────────────
$tomorrow = date('Y-m-d', strtotime("$today +1 day"));
$before = $paid['paid_until'];
check($paid['can_freeze'] && $paid['freeze']['left'] === 15, 'a paid member can freeze 15 days');
check(str_contains((string)refusal(fn() => ClassPlans::freeze($db, $s['id'], $ravi, ['from' => $tomorrow, 'days' => 20])), '1 to 15'), 'not 20 days');
check(refusal(fn() => ClassPlans::freeze($db, $s['id'], $user('Mala'), ['from' => $tomorrow, 'days' => 5])) === 'Student not found', 'only the member or the gym');
$f = ClassPlans::freeze($db, $s['id'], $ravi, ['from' => $tomorrow, 'days' => 10]);
check($f['paid_until'] === date('Y-m-d', strtotime("$before +10 days")) && $f['freeze']['from'] === $tomorrow && $f['freeze']['left'] === 5 && !$f['can_freeze'], 'frozen 10 days from tomorrow: paid until 10 days later, 5 left');
$n = $db->prepare('SELECT title FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1');
$n->execute([$owner['id']]);
check($n->fetchColumn() === 'Membership frozen', 'the gym is told');
check(str_starts_with((string)refusal(fn() => ClassPlans::freeze($db, $s['id'], $ravi, ['from' => $tomorrow, 'days' => 2])), 'Already frozen'), 'not twice at once');
$again = ClassBatch::paid($db, $s['id'], $owner);
check($again['paid_until'] === ClassPlans::monthsAfter($f['paid_until'], 3), 'the next payment counts on from the later day');
$row = $db->query('SELECT freeze_used FROM class_students WHERE id = ' . (int)$s['id'])->fetchColumn();
check((int)$row === 0, 'and the freeze days start again');

// ── Trials ────────────────────────────────────────────────────────────────
$day = $batch['trial_days'][0];
$mala = $user('Mala');
$t = ClassPlans::bookTrial($db, $bid, $mala, ['date' => $day, 'name' => 'Mala']);
check($t['fee'] == 100 && $t['date'] === $day && $t['state'] === 'booked' && $t['can_cancel'], 'a trial booked for ₹100');
check(ClassBatch::mine($db, $mala)['active'] === [] && ClassPlans::mine($db, $mala)[0]['id'] === $t['id'], 'the trial shows for the customer');
$team = ClassPlans::forPlace($db, $id);
check(count($team) === 1 && $team[0]['customer']['name'] === 'Mala', 'the gym sees the trial and who to call');
check(refusal(fn() => ClassPlans::bookTrial($db, $bid, $mala, ['date' => $day])) === 'You have had a trial here already', 'one trial per business');
check(refusal(fn() => ClassPlans::bookTrial($db, $bid, $ravi, ['date' => $day])) === 'You are already a member here', 'not for a member');
check(refusal(fn() => ClassPlans::bookTrial($db, $bid, $user('Arun'), ['date' => date('Y-m-d', strtotime("$today +20 days"))])) === 'Choose a class day in the next two weeks', 'within two weeks');
check(refusal(fn() => ClassPlans::bookTrial($db, $bid, $owner, ['date' => $day])) === 'This is your own business', 'not the owner');
check(refusal(fn() => ClassPlans::cancelTrial($db, $t['id'], $ravi)) === 'Trial not found', 'only the customer or the gym cancels');
$c = ClassPlans::cancelTrial($db, $t['id'], $mala);
check($c['state'] === 'cancelled' && ClassPlans::mine($db, $mala) === [] && ClassPlans::forPlace($db, $id) === [], 'cancelled: gone from both lists');
check(ClassPlans::bookTrial($db, $bid, $mala, ['date' => $day])['state'] === 'booked', 'after cancelling, a trial can be booked again');
for ($i = 0; $i < 4; $i++) ClassPlans::bookTrial($db, $bid, $user("T$i"), ['date' => $day]);
check(refusal(fn() => ClassPlans::bookTrial($db, $bid, $user('Late'), ['date' => $day])) === 'No more trials on that day. Choose another.', 'up to 5 trials a class');
$off = ClassBatch::save($db, $court(), $bid, ['trial' => null, 'freeze_days' => 0, 'plans' => []]);
check($off['trial'] === null && $off['trial_days'] === [] && $off['plans'] === [] && $off['freeze_days'] === 0, 'all three can be turned off');
check(refusal(fn() => ClassPlans::bookTrial($db, $bid, $user('Next'), ['date' => $day])) === 'This batch has no trial', 'then no trials');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
