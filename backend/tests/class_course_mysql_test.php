<?php

// Courses of a set number of classes against a real MySQL server (ClassCourse).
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
$owner = $user('Driving school owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Sangam Driving', 'location' => 'Madurai', 'hourly_rate' => 0, 'category' => 'sports', 'lat' => 9.92, 'lng' => 78.12,
    'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = fn() => ClassBatch::place($db, $id) ?? (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();
PlaceSetup::save($db, $court(), $owner, ['category' => 'driving_school']);
$batch = ClassBatch::save($db, $court(), null, ['name' => 'Car, 3 classes', 'weekdays' => range(1, 7), 'start_time' => '07:00', 'end_time' => '07:30', 'seats' => 2, 'fee' => 4500,
    'course' => ['sessions' => 3, 'note' => 'LLR included'], 'freeze_days' => 10]);
check($batch['course'] === ['sessions' => 3, 'note' => 'LLR included'] && $batch['freeze_days'] === 0 && $batch['plans'] === [], 'a course of 3 classes, LLR included, no freezing');
$bid = $batch['id'];
$learner = $user('Priya');
$s = ClassBatch::join($db, $bid, $learner, ['student_name' => 'Priya'], false);
check($s['course'] === ['sessions' => 3, 'done' => 0, 'left' => 3, 'note' => 'LLR included', 'finished_on' => null] && $s['fee_state'] === 'due' && !$s['can_freeze'], 'joined: 0 of 3 done, the fee due today, no freeze');
check(refusal(fn() => ClassCourse::markClass($db, $s['id'], $learner, false)) === 'Student not found', 'only the team marks classes');
$paid = ClassBatch::paid($db, $s['id'], $owner);
check($paid['fee_state'] === 'paid' && $paid['due_on'] === null, 'paid once: paid, nothing more due');
check(refusal(fn() => ClassBatch::paid($db, $s['id'], $owner)) === 'The course fee is already paid', 'not paid twice');
$one = ClassCourse::markClass($db, $s['id'], $owner, false);
check($one['course']['done'] === 1 && $one['course']['left'] === 2 && $one['state'] === 'active', 'class 1 of 3 done');
$back = ClassCourse::markClass($db, $s['id'], $owner, true);
check($back['course']['done'] === 0, 'taken back');
check(refusal(fn() => ClassCourse::markClass($db, $s['id'], $owner, true)) === 'No class is marked done yet', 'not below none');
ClassCourse::markClass($db, $s['id'], $owner, false);
ClassCourse::markClass($db, $s['id'], $owner, false);
$done = ClassCourse::markClass($db, $s['id'], $owner, false);
check($done['state'] === 'finished' && $done['course']['done'] === 3 && $done['course']['finished_on'] === $today && !$done['can_leave'], 'at the last class: finished');
check(refusal(fn() => ClassCourse::markClass($db, $s['id'], $owner, false)) === 'This student has left the batch', 'no more classes after');
$mine = ClassBatch::mine($db, $learner);
check($mine['active'] === [] && $mine['past'][0]['state'] === 'finished', 'a finished course is in the past');
$stmt = $db->prepare("SELECT body FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1");
$stmt->execute([$learner['id']]);
check(str_contains((string)$stmt->fetchColumn(), 'all 3 classes'), 'the learner is told the course is finished');
// The seat is free again; a finished course can be reopened while a seat is free.
$two = ClassBatch::join($db, $bid, $user('Arun'), ['student_name' => 'Arun'], false);
ClassBatch::join($db, $bid, $owner, ['student_name' => 'Desk learner', 'phone' => '9876543210', 'first_month_paid' => true], true);
check(refusal(fn() => ClassCourse::markClass($db, $s['id'], $owner, true)) === 'The batch is full now. Add a seat first.', 'reopening needs a free seat');
ClassBatch::save($db, $court(), $bid, ['seats' => 3]);
$re = ClassCourse::markClass($db, $s['id'], $owner, true);
check($re['state'] === 'active' && $re['course']['done'] === 2, 'reopened at 2 of 3');
check(refusal(fn() => ClassBatch::save($db, $court(), $bid, ['course' => null])) !== null, 'with learners it stays a course');
$desk = array_values(array_filter(ClassBatch::students($db, $bid), fn($x) => $x['student'] === 'Desk learner'))[0];
check($desk['fee_state'] === 'paid', 'a learner at the desk can pay the course at once');
check(refusal(fn() => ClassCourse::markClass($db, $two['id'], $owner, false)) === null, 'a class done for Arun before paying is fine');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
