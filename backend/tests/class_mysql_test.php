<?php

// Classes against a real MySQL server: setup and batches, joining, seats and limits, phone students,
// fees and reminders, leaving and removing, Upcoming, the places list and page, and the upgrade.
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
$owner = $user('Tuition owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Bright Minds Tuition', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports', 'lat' => 9.46, 'lng' => 77.80,
    'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = fn() => ClassBatch::place($db, $id) ?? (function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); })();
$notes = fn(int $uid) => (int)$db->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = $uid")->fetchColumn();

// ── Setup and batches ──────────────────────────────────────────────────────
$setup = PlaceSetup::save($db, $court(), $owner, ['category' => 'tuition']);
check($setup['category'] === 'tuition' && $setup['ready'] === ['batches'] && $setup['classes']['batches'] === [] && (bool)$setup['profile']['instant_booking'], 'a tuition centre is not ready without a batch');
// Every day, so the next class is today or tomorrow whatever day the test runs.
$daily = ClassBatch::save($db, $court(), null, ['name' => 'Class 10 Maths', 'weekdays' => range(1, 7), 'start_time' => '23:00', 'end_time' => '23:30', 'seats' => 2, 'fee' => 1200, 'for_whom' => 'Class 10, state board']);
$later = ClassBatch::save($db, $court(), null, ['name' => 'Spoken English', 'weekdays' => [6], 'start_time' => '10:00', 'end_time' => '11:00', 'seats' => 20, 'fee' => 800, 'mode' => 'online',
    'starts_on' => date('Y-m-d', strtotime("$today +20 days"))]);
check($daily['left'] === 2 && $daily['when'] === 'Every day, 11–11:30 PM' && $daily['fee'] === 1200 && $later['mode'] === 'online', 'two batches added');
check(PlaceSetup::get($db, $court())['ready'] === [], 'ready with an open batch');
check(count(ClassBatch::batches($db, $id, false)) === 2, 'customers see both open batches');

// ── Joining ────────────────────────────────────────────────────────────────
$ravi = $user('Ravi');
$priya = $user('Priya');
$s1 = ClassBatch::join($db, $daily['id'], $ravi, ['student_name' => 'Arun', 'student_age' => 15], false);
check($s1['student'] === 'Arun' && $s1['age'] === 15 && $s1['fee_state'] === 'due' && $s1['due_on'] === $today && $s1['paid_until'] === null && !isset($s1['parent']), 'joined: the first fee is due today');
check($notes($owner['id']) === 1, 'the owner is told');
check(refusal(fn() => ClassBatch::join($db, $daily['id'], $ravi, ['student_name' => 'arun'], false)) === 'Arun is already in this batch' || refusal(fn() => ClassBatch::join($db, $daily['id'], $ravi, ['student_name' => 'arun'], false)) === 'arun is already in this batch', 'the same student only once');
check(refusal(fn() => ClassBatch::join($db, $daily['id'], $ravi, ['student_name' => 'K'], false)) === "Enter the student's name", "a student's name");
check(refusal(fn() => ClassBatch::join($db, $daily['id'], $owner, ['student_name' => 'Kid'], false)) === 'This is your own business', 'not into your own class');
$s2 = ClassBatch::join($db, $daily['id'], $priya, ['student_name' => 'Divya'], false);
check(refusal(fn() => ClassBatch::join($db, $daily['id'], $priya, ['student_name' => 'Kavin'], false)) === 'This batch just filled up', 'a full batch takes no more');
check(refusal(fn() => ClassBatch::join($db, $daily['id'], $owner, ['student_name' => 'Walk in'], true)) === 'This batch is full. Add seats first.', 'nor from the desk');
check(str_contains((string)refusal(fn() => ClassBatch::save($db, $court(), $daily['id'], ['seats' => 1])), "Seats can't be fewer"), 'seats not below the students');
$s3 = ClassBatch::join($db, $later['id'], $ravi, ['student_name' => 'Arun'], false);
check($s3['fee_state'] === 'first' && $s3['due_on'] === $later['starts_on'] && $s3['next']['start'] >= $later['starts_on'], 'a batch starting later: the first fee and class on its start');

// ── The team ───────────────────────────────────────────────────────────────
$big = ClassBatch::save($db, $court(), $daily['id'], ['seats' => 4, 'fee' => 1300]);
check($big['left'] === 2 && $big['fee'] === 1300, 'more seats and a new fee');
check($notes($ravi['id']) === 1 && $notes($priya['id']) === 1, 'the students are told of the new fee');
$phone = ClassBatch::join($db, $daily['id'], $owner, ['student_name' => 'Meena', 'parent_name' => 'Lakshmi', 'phone' => '98765 43210', 'first_month_paid' => true], true);
check($phone['source'] === 'business' && $phone['parent'] === ['name' => 'Lakshmi', 'phone' => '9876543210'] && $phone['fee_state'] === 'paid'
    && $phone['paid_until'] === ClassBatch::monthAfter($today, ClassBatch::feeDay($today)), 'a phone student with the first month paid');
check(refusal(fn() => ClassBatch::join($db, $daily['id'], $owner, ['student_name' => 'Gopi', 'phone' => '123'], true)) === 'The mobile number has 10 digits', 'a 10-digit number');
$list = ClassBatch::students($db, $daily['id']);
check(array_column($list, 'student') === ['Arun', 'Divya', 'Meena'] && $list[0]['parent']['name'] === 'Ravi', 'the students by name, with who to call');
$fees = ClassBatch::fees($db, $id);
check(array_column($fees, 'student') === ['Arun', 'Divya'], 'fees due: the two who have not paid');
check(refusal(fn() => ClassBatch::paid($db, $s1['id'], $ravi)) === 'Student not found', 'only the team marks a fee');
$paid = ClassBatch::paid($db, $s1['id'], $owner);
check($paid['fee_state'] === 'paid' && $paid['paid_until'] === ClassBatch::monthAfter($today, ClassBatch::feeDay($today)), 'marked paid: one month on');
check($notes($ravi['id']) === 2, 'the parent is told the fee was received');
check(array_column(ClassBatch::fees($db, $id), 'student') === ['Divya'], 'and it leaves the fees due');

// ── Upcoming, reminders ────────────────────────────────────────────────────
$up = array_values(array_filter(ExploreController::upcoming($db, $priya['id'], $now), fn($x) => $x['kind'] === 'class'));
check(count($up) === 1 && $up[0]['student'] === 'Divya' && $up[0]['due_on'] === $today && $up[0]['batch'] === 'Class 10 Maths', "Upcoming: the class with today's fee");
$upRavi = array_values(array_filter(ExploreController::upcoming($db, $ravi['id'], $now), fn($x) => $x['kind'] === 'class'));
check(count($upRavi) === 1 && $upRavi[0]['due_on'] === null, 'a paid student: the class only, not the batch starting in 20 days');
// A fee due tomorrow is reminded once.
$db->prepare('UPDATE class_students SET paid_until = ? WHERE id = ?')->execute([date('Y-m-d', strtotime("$today +1 day")), $s1['id']]);
$sent = ClassBatch::reminders($db, $now);
check($sent === 1 && ClassBatch::reminders($db, $now) === 0, 'one fee reminder, sent once');

// ── Mine, leaving, removing ────────────────────────────────────────────────
$mine = ClassBatch::mine($db, $ravi);
check(count($mine['active']) === 2 && $mine['active'][0]['batch'] === 'Class 10 Maths' && $mine['past'] === [], "the customer's students, by the next class");
check(ClassBatch::mine($db, $owner)['active'] === [], "phone students are not the owner's own");
check(ClassBatch::role($db, ClassBatch::student($db, $s1['id']), $priya) === null, "others can't see a seat");
$left = ClassBatch::leave($db, $s3['id'], $ravi);
check($left['state'] === 'left' && $left['fee_state'] === null && !$left['can_leave'], 'leaving a batch');
check(str_contains((string)refusal(fn() => ClassBatch::leave($db, $s3['id'], $ravi)), 'already left'), 'only once');
$removed = ClassBatch::leave($db, $s2['id'], $owner, 'Fees not paid for two months');
check($removed['state'] === 'removed' && $removed['reason'] === 'Fees not paid for two months', 'the team removes with a reason');
check((int)$db->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = {$priya['id']} AND body = 'Fees not paid for two months'")->fetchColumn() === 1, 'the parent is told why');
check(array_column(ClassBatch::batches($db, $id, false), 'left', 'id')[$daily['id']] === 2, 'the seat is free again');
ClassBatch::save($db, $court(), $later['id'], ['status' => 'closed']);
check(count(ClassBatch::batches($db, $id, false)) === 1 && count(ClassBatch::batches($db, $id, true)) === 2, 'a closed batch is hidden from customers');
check(refusal(fn() => ClassBatch::join($db, $later['id'], $priya, ['student_name' => 'Divya'], false)) === 'This batch is not taking students', 'and takes no students');

// ── The places list and page ───────────────────────────────────────────────
$ctrl = new PlaceController();
ob_start();
$_GET = ['category' => 'tuition', 'lat' => '9.45', 'lng' => '77.80'];
call($ctrl, 'index', $db, $_GET);
$rows = json_decode((string)ob_get_clean(), true)['places'] ?? [];
$row = array_values(array_filter($rows, fn($r) => (int)$r['id'] === $id))[0] ?? null;
check($row !== null && (float)$row['from_price'] === 1300.0 && $row['batches'] === 1 && $row['with_seats'] === 1, 'listed with the fee and batches with seats');
$page = json_decode(json_encode(call($ctrl, 'show', $db, call($ctrl, 'place', $db, $id))), true);
check(count($page['class']['batches'] ?? []) === 1 && $page['class']['from_fee'] === 1300 && $page['spaces'] === [] && $page['appointment'] === null, 'the page has its batches');

// ── Upgrade ────────────────────────────────────────────────────────────────
DayBookingSchema::ensure($db);
check((int)$db->query("SELECT COUNT(*) FROM class_students WHERE batch_id = {$daily['id']}")->fetchColumn() === 3, 'running the upgrade again keeps the students');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
