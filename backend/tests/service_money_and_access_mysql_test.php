<?php

// Salons, home services and classes against a real MySQL server: no hourly booking or membership,
// members end before a sports venue changes kind, what the owner sees as collected at the desk,
// and admin staff who manage bookings.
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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the service tests on MySQL\n";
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
require_once __DIR__ . '/../src/Visit.php';
require_once __DIR__ . '/../src/ClassBatch.php';
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$now = DayBooking::now();
$today = substr($now, 0, 10);
$date = date('Y-m-d', strtotime("$today +10 days"));

/** A live venue with an hourly rate, as every new business is saved, turned into $category. */
$business = function (string $category, array $setup = []) use ($db, $insert, $user): array {
    $owner = $user('Owner');
    $id = $insert('courts', ['owner_id' => $owner['id'], 'name' => "Test $category", 'location' => 'Sivakasi', 'hourly_rate' => 500, 'category' => 'sports',
        'lat' => 9.45, 'lng' => 77.80, 'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
    $load = function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); };
    if ($category !== 'sports') PlaceSetup::save($db, $load(), $owner, ['category' => $category] + $setup);
    return ['id' => $id, 'owner' => $owner, 'court' => $load];
};
$salon = $business('salon', ['at_once' => 3]);
$plumber = $business('plumber', ['per_window' => 3]);
$tuition = $business('tuition');
$caterer = $business('caterer', ['events_at_once' => 2]);
$turf = $business('sports');
$earnings = new EarningsController();
$bookings = new BookingController();
$desk = fn(array $v, ?string $from = null): float => call($earnings, 'sumDesk', $db, $v['owner']['id'], $from ?? "$today 00:00:00");
$row = function (string $sql, array $args) use ($db) { $s = $db->prepare($sql); $s->execute($args); return $s->fetch(PDO::FETCH_ASSOC); };

// ── 1. Nothing by the hour except at a sports venue ────────────────────────
$hour = fn(int $court) => ['court_id' => $court, 'slots' => [['start_time' => "$date 10:00:00", 'end_time' => "$date 11:00:00"]]];
$plan = fn(int $court) => ['court_id' => $court, 'plan_id' => $insert('plans', ['court_id' => $court, 'name' => 'Monthly', 'price' => 1000, 'duration_days' => 30, 'slot_type' => 'unlimited'])];
$said = function (array $court, bool $walkIn) use ($bookings): array {
    ob_start();
    $refused = call($bookings, 'refusedByTheHour', $court, $walkIn);
    return [$refused, (string)ob_get_clean()];
};
foreach (['salon' => $salon, 'plumber' => $plumber, 'tuition' => $tuition, 'caterer' => $caterer] as $kind => $v) {
    check(refusal(fn() => CommerceCheckout::quote($db, 'booking', $hour($v['id']), 1)) !== null, "$kind: checkout refuses an hour");
    check(refusal(fn() => CommerceCheckout::quote($db, 'subscription', $plan($v['id']), 1)) !== null, "$kind: checkout refuses a membership");
    check($said($v['court'](), false)[0] === true, "$kind: a booking without checkout is refused");
    check($said($v['court'](), true)[0] === true, "$kind: so is an hourly walk-in");
}
check(str_contains($said($salon['court'](), true)[1], 'Appointments') && str_contains($said($plumber['court'](), true)[1], 'Visits') && str_contains($said($tuition['court'](), true)[1], 'Batches'),
    'the desk is told where to add it');
check(refusal(fn() => CommerceCheckout::quote($db, 'booking', $hour($turf['id']), 1)) === null, 'an hour at a sports venue still checks out');
check(refusal(fn() => CommerceCheckout::quote($db, 'subscription', $plan($turf['id']), 1)) === null, 'and so does a membership');
check($said($turf['court'](), false)[0] === false && $said($turf['court'](), true)[0] === false, 'a sports venue takes bookings and walk-ins as before');
check($said(['category' => null], false)[0] === false, 'a venue from before the kinds counts as sports');

// ── 2. Members end before a sports venue becomes anything else ─────────────
foreach (['salon' => ['at_once' => 1], 'plumber' => ['per_window' => 1], 'tuition' => [], 'caterer' => ['events_at_once' => 1], 'hall' => []] as $kind => $setup) {
    $club = $business('sports');
    $member = $insert('user_subscriptions', ['user_id' => $user('Member')['id'], 'plan_id' => $plan($club['id'])['plan_id'], 'court_id' => $club['id'], 'slot_type' => 'unlimited',
        'start_date' => $today, 'end_date' => $date, 'status' => 'active']);
    $change = fn() => refusal(fn() => PlaceSetup::save($db, $club['court'](), $club['owner'], ['category' => $kind] + $setup));
    check(str_contains((string)$change(), '1 active member') && $club['court']()['category'] === 'sports', "a sports venue with an active member cannot become a $kind");
    $db->prepare('UPDATE user_subscriptions SET end_date = ? WHERE id = ?')->execute([date('Y-m-d', strtotime("$today -1 day")), $member]);
    check($change() === null && $club['court']()['category'] === $kind, 'once the membership has ended, it can');
}

// ── 3. Money taken at the shop, after a visit and at the class ─────────────
$start = date('Y-m-d H:i:s', strtotime($now) - 600);
$end = date('Y-m-d H:i:s', strtotime($now) + 1200);
$customer = $user('Customer');
$booked = fn(array $v, string $type, float $price) => $insert('bookings', ['user_id' => $customer['id'], 'court_id' => $v['id'], 'start_time' => $start, 'end_time' => $end, 'type' => $type,
    'total_price' => $price, 'status' => 'confirmed', 'payment_status' => 'pending', 'collection_method' => 'pay_at_venue', 'event_type' => 'Haircut', 'items' => '[]']);
$a = $booked($salon, 'appointment', 200);
$booked($salon, 'appointment', 999); // never marked
check($desk($salon) === 0.0, 'an appointment is not money until it is done');
Appointment::mark($db, $a, $salon['owner'], 'arrived');
check($desk($salon) === 0.0, 'nor when the customer has only arrived');
Appointment::mark($db, $a, $salon['owner'], 'done');
check($desk($salon) === 200.0, 'done: its price is in the desk total (got ' . $desk($salon) . ')');
check($desk($salon, date('Y-m-d 00:00:00', strtotime("$today +1 day"))) === 0.0, 'on the day it was done, not later');
Appointment::mark($db, $a, $salon['owner'], 'no_show');
check($desk($salon) === 0.0, 'marked a no-show instead: taken out again');
Appointment::mark($db, $a, $salon['owner'], 'done');
$db->prepare("UPDATE bookings SET collection_method = 'cash', collected_at = ? WHERE id = ?")->execute([$now, $a]);
check($desk($salon) === 200.0, 'also recorded as cash: still counted once');
Appointment::mark($db, $a, $salon['owner'], 'done');
check($desk($salon) === 200.0 && $row('SELECT collected_at FROM bookings WHERE id = ?', [$a])['collected_at'] !== null, 'marking it again changes nothing');
$b = $booked($salon, 'appointment', 300);
$db->prepare("UPDATE bookings SET collection_method = 'cash', collected_at = ? WHERE id = ?")->execute(["$today 00:00:01", $b]);
Appointment::mark($db, $b, $salon['owner'], 'arrived');
check($row('SELECT collected_at FROM bookings WHERE id = ?', [$b])['collected_at'] === "$today 00:00:01", 'a payment already recorded keeps its time');
$v = $booked($plumber, 'visit', 450);
Visit::mark($db, $v, $plumber['owner'], 'on_the_way');
check($desk($plumber) === 0.0, 'a visit on the way is not money yet');
Visit::mark($db, $v, $plumber['owner'], 'done');
check($desk($plumber) === 450.0, 'a finished visit is in the desk total (got ' . $desk($plumber) . ')');
check($desk($turf) === 0.0, "nobody else's total moves");

$batch = ClassBatch::save($db, $tuition['court'](), null, ['name' => 'Maths', 'weekdays' => range(1, 7), 'start_time' => '18:00', 'end_time' => '19:00', 'seats' => 9, 'fee' => 1200]);
$s = ClassBatch::join($db, $batch['id'], $customer, ['student_name' => 'Arun'], false);
check($desk($tuition) === 0.0, 'joining a class is not money yet');
ClassBatch::paid($db, $s['id'], $tuition['owner']);
check($desk($tuition) === 1200.0, 'a month marked paid is in the desk total (got ' . $desk($tuition) . ')');
ClassBatch::save($db, $tuition['court'](), $batch['id'], ['fee' => 1500]);
check($desk($tuition) === 1200.0, 'a new fee does not change what was paid');
ClassBatch::paid($db, $s['id'], $tuition['owner']);
check($desk($tuition) === 2700.0, 'the next month counts at the new fee');
ClassBatch::join($db, $batch['id'], $tuition['owner'], ['student_name' => 'Meena', 'parent_name' => 'Lakshmi', 'first_month_paid' => true], true);
ClassBatch::join($db, $batch['id'], $tuition['owner'], ['student_name' => 'Gopi', 'parent_name' => 'Selvi'], true);
check($desk($tuition) === 4200.0, 'a student added with the first month paid counts, one without does not');
ClassBatch::leave($db, $s['id'], $customer);
check($desk($tuition) === 4200.0, 'a student leaving does not take back what was paid');
// A plan of months counts at the plan's price, and a course once at its full fee.
$gym = ClassBatch::save($db, $tuition['court'](), null, ['name' => 'Yoga', 'weekdays' => range(1, 7), 'start_time' => '07:00', 'end_time' => '08:00', 'seats' => 9, 'fee' => 1000,
    'plans' => [['months' => 3, 'fee' => 2700]]]);
$p = ClassBatch::join($db, $gym['id'], $customer, ['student_name' => 'Kavi', 'plan_months' => 3], false);
ClassBatch::paid($db, $p['id'], $tuition['owner']);
check($desk($tuition) === 6900.0, 'a 3-month plan counts at its own price (got ' . $desk($tuition) . ')');
ClassBatch::join($db, $gym['id'], $tuition['owner'], ['student_name' => 'Ravi', 'parent_name' => 'Ravi', 'plan_months' => 3, 'first_month_paid' => true], true);
check($desk($tuition) === 9600.0, 'so does one paid at the desk on joining');
$course = ClassBatch::save($db, $tuition['court'](), null, ['name' => 'Driving', 'weekdays' => range(1, 7), 'start_time' => '10:00', 'end_time' => '11:00', 'seats' => 9, 'fee' => 5000, 'course' => ['sessions' => 15]]);
$c = ClassBatch::join($db, $course['id'], $customer, ['student_name' => 'Mani'], false);
ClassBatch::paid($db, $c['id'], $tuition['owner']);
check($desk($tuition) === 14600.0, 'a course counts once, at its full fee');
check(refusal(fn() => ClassBatch::paid($db, $c['id'], $tuition['owner'])) !== null && $desk($tuition) === 14600.0, 'and is not paid twice');

// ── 4. Admin staff who manage bookings ─────────────────────────────────────
$staff = function (string $permissions) use ($insert): array {
    $phone = '8' . random_int(100000000, 999999999);
    return ['id' => $insert('users', ['name' => 'Staff', 'phone' => $phone, 'role' => 'admin_staff', 'admin_permissions' => $permissions]), 'name' => 'Staff', 'role' => 'admin_staff'];
};
$soon = fn(array $v, string $type) => $insert('bookings', ['user_id' => $customer['id'], 'court_id' => $v['id'], 'start_time' => "$date 10:00:00", 'end_time' => "$date 11:00:00", 'type' => $type,
    'total_price' => 200, 'status' => 'confirmed', 'payment_status' => 'pending', 'collection_method' => 'pay_at_venue', 'event_type' => 'Haircut', 'items' => '[]']);
$status = fn(int $id) => $row('SELECT status FROM bookings WHERE id = ?', [$id])['status'];
foreach ([[Appointment::class, $salon, 'appointment'], [Visit::class, $plumber, 'visit']] as [$class, $v, $type]) {
    $id = $soon($v, $type);
    foreach (['view', 'view,refunds', 'view,users'] as $p) check(refusal(fn() => $class::cancel($db, $id, $staff($p), 'Test')) !== null && $status($id) === 'confirmed', "$type: staff with only $p cannot cancel");
    check(refusal(fn() => $class::cancel($db, $id, $user('Stranger'), 'Test')) !== null && $status($id) === 'confirmed', "$type: nor can another customer");
    check(refusal(fn() => $class::cancel($db, $id, $staff('view,bookings'), 'Shop closed')) === null && $status($id) === 'cancelled', "$type: staff who manage bookings can");
    $note = $row('SELECT body FROM user_notifications WHERE user_id = ? ORDER BY id DESC LIMIT 1', [$customer['id']]);
    check(str_contains((string)($note['body'] ?? ''), 'Shop closed'), "$type: the customer is told why");
    check(refusal(fn() => $class::cancel($db, $soon($v, $type), $staff('view,businesses'), 'Test')) === null, "$type: staff who manage businesses still can");
    $own = $soon($v, $type);
    check(refusal(fn() => $class::cancel($db, $own, $customer)) === null && $status($own) === 'cancelled', "$type: and the customer their own");
}

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
