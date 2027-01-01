<?php

// Halls, farm houses and studios against a real MySQL server: no hourly booking, what the
// owner sees as collected, balance payments, switching kind, and a quote declined mid-payment.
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

/** A live venue with its owner; a hall gets a profile and a Morning session. */
$venue = function (string $category, float $rate = 500) use ($db, $insert, $user): array {
    $owner = $user('Owner');
    $id = $insert('courts', ['owner_id' => $owner['id'], 'name' => "Test $category", 'location' => 'Sivakasi', 'hourly_rate' => $rate, 'category' => $category,
        'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
    $session = null;
    if ($category !== 'sports') {
        $insert('booking_profiles', ['court_id' => $id, 'capacity' => 600]);
        $session = $insert('hall_sessions', ['court_id' => $id, 'name' => 'Morning', 'start_time' => '06:00:00', 'end_time' => '15:00:00', 'price' => 90000]);
    }
    $load = function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); };
    return ['id' => $id, 'owner' => $owner, 'session' => $session, 'court' => $load];
};
$earnings = new EarningsController();
$payments = new PaymentController();

// ── 1. No hourly booking at a hall ─────────────────────────────────────────
$hall = $venue('hall');
$turf = $venue('sports');
$hour = fn(int $court) => ['court_id' => $court, 'slots' => [['start_time' => "$date 07:00:00", 'end_time' => "$date 08:00:00"]]];
check(str_contains((string)refusal(fn() => CommerceCheckout::quote($db, 'booking', $hour($hall['id']), 1)), 'by the session'), 'checkout refuses an hour at a hall');
check(refusal(fn() => CommerceCheckout::quote($db, 'booking', $hour($turf['id']), 1)) === null, 'an hour at a sports venue still checks out');
$plan = $insert('plans', ['court_id' => $hall['id'], 'name' => 'Old plan', 'price' => 1000, 'duration_days' => 30, 'slot_type' => 'morning_peak']);
check(refusal(fn() => CommerceCheckout::quote($db, 'subscription', ['court_id' => $hall['id'], 'plan_id' => $plan], 1)) !== null, 'nor sells a membership left from before it was a hall');
$bookings = new BookingController();
$said = function (array $court, bool $walkIn) use ($bookings): array {
    if (!method_exists($bookings, 'refusedByTheHour')) return [false, ''];
    ob_start();
    $refused = call($bookings, 'refusedByTheHour', $court, $walkIn);
    return [$refused, (string)ob_get_clean()];
};
check($said($hall['court'](), false)[0] && str_contains($said($hall['court'](), true)[1], 'month calendar'), 'booking without checkout is refused, and the desk is sent to the month calendar');
check($said($turf['court'](), false) === [false, ''], 'a sports venue is not affected');

// ── 2. The owner's cash and UPI total ──────────────────────────────────────
$desk = fn(string $from) => call($earnings, 'sumDesk', $db, $hall['owner']['id'], $from);
$entry = PlaceSetup::diary($db, $hall['court'](), $hall['owner'], ['date' => $date, 'session_ids' => [$hall['session']], 'customer_name' => 'Selvi', 'event_type' => 'Wedding',
    'total' => 90000, 'advance_paid' => 20000, 'method' => 'cash']);
check($desk($today) === 20000.0, 'a ₹20,000 advance on a ₹90,000 booking counts ₹20,000 today (got ' . $desk($today) . ')');
check($desk(date('Y-m-d', strtotime('+1 day'))) === 0.0, 'and nothing tomorrow, though the event is still to come');
$db->prepare("UPDATE booking_installments SET status = 'paid', collection_method = 'external_upi', paid_at = NOW() WHERE booking_group = ? AND kind = 'balance'")->execute([$entry['group']]);
check($desk($today) === 90000.0, 'the balance counts on the day it is received');
PlaceSetup::cancelDiary($db, $hall['court'](), $entry['group']);
check($desk($today) === 0.0, 'a removed booking no longer counts, like a cancelled walk-in');
$insert('bookings', ['user_id' => $turf['owner']['id'], 'court_id' => $turf['id'], 'start_time' => "$today 07:00:00", 'end_time' => "$today 08:00:00", 'type' => 'hourly', 'total_price' => 500,
    'status' => 'confirmed', 'payment_status' => 'paid', 'collection_method' => 'cash', 'collected_at' => date('Y-m-d H:i:s')]);
check(call($earnings, 'sumDesk', $db, $turf['owner']['id'], $today) === 500.0, 'a cash walk-in at a sports venue counts as before');

// ── A quote, its order and what settling it does ───────────────────────────
$quoted = function (array $venue, string $on) use ($db, $user, $payments, $insert): array {
    $customer = $user('Kumar');
    $e = Enquiry::create($db, $venue['id'], $customer, ['sessions' => [['date' => $on, 'session_id' => $venue['session']]], 'event_type' => 'Wedding', 'guests' => 300]);
    Enquiry::quote($db, (int)$e['id'], $venue['owner'], ['price' => 80000, 'valid_hours' => 48]);
    $q = CommerceCheckout::quote($db, 'day', ['court_id' => $venue['id'], 'enquiry_id' => (int)$e['id']], $customer['id']);
    $q['snapshot']['gateway'] = ['mode' => 'demo', 'environment' => 'sandbox', 'splits' => []];
    $order = 'demo_' . bin2hex(random_bytes(8));
    $payment = $insert('payments', ['user_id' => $customer['id'], 'cf_order_id' => $order, 'amount' => $q['amount'], 'type' => 'booking', 'payload' => json_encode($q['payload']),
        'commerce_snapshot' => json_encode($q['snapshot']), 'status' => 'demo']);
    // What create-order does with the quote's hold.
    $db->prepare('UPDATE booking_holds SET payment_id = ? WHERE hold_key = (SELECT hold_key FROM hall_enquiries WHERE id = ?)')->execute([$payment, $e['id']]);
    return ['customer' => $customer, 'enquiry' => (int)$e['id'], 'order' => $order, 'payment' => $payment, 'amount' => (float)$q['amount']];
};
$value = function (string $sql, array $args) use ($db): mixed { $s = $db->prepare($sql); $s->execute($args); return $s->fetchColumn(); };

// ── 5. Declined, or withdrawn, while the customer is paying ────────────────
$hall5 = $venue('hall');
foreach (['decline' => 'owner', 'withdraw' => 'customer'] as $action => $who) {
    $o = $quoted($hall5, date('Y-m-d', strtotime($date . ($action === 'decline' ? ' +1 day' : ' +2 days'))));
    Enquiry::close($db, $o['enquiry'], $who === 'owner' ? $hall5['owner'] : $o['customer'], $action);
    $r = $payments->settle($o['order'], $o['customer']);
    check($r['http'] === 409 && isset($r['json']['refund']), "$action while paying: the payment is not turned into a booking (http {$r['http']})");
    check((int)$value("SELECT COUNT(*) FROM bookings WHERE payment_id = ?", [$o['payment']]) === 0, "$action: nothing is booked");
    check((int)$value('SELECT amount_paise FROM refund_requests WHERE payment_id = ?', [$o['payment']]) === (int)round($o['amount'] * 100), "$action: everything paid is recorded for refund");
    check($value('SELECT status FROM hall_enquiries WHERE id = ?', [$o['enquiry']]) === ($action === 'decline' ? 'declined' : 'withdrawn'), "$action: the enquiry stays closed");
    if ($action === 'decline') check(str_contains($r['json']['message'], 'declined'), 'the customer is told the place declined');
    check($payments->settle($o['order'], $o['customer'])['http'] === 409 && (int)$value('SELECT COUNT(*) FROM refund_requests WHERE payment_id = ?', [$o['payment']]) === 1, "$action: asking again does not refund twice");
}
$o = $quoted($hall5, $date);
$db->prepare("UPDATE hall_enquiries SET status = 'expired' WHERE id = ?")->execute([$o['enquiry']]);
check($payments->settle($o['order'], $o['customer'])['http'] === 200, 'a quote that ran out while its customer was paying is still booked when the dates are free');

// ── 3. A balance paid online ───────────────────────────────────────────────
$hall3 = $venue('hall');
$db->prepare('UPDATE booking_profiles SET balance_online = 1 WHERE court_id = ?')->execute([$hall3['id']]);
$o = $quoted($hall3, $date);
check($payments->settle($o['order'], $o['customer'])['http'] === 200, 'an open quote is booked as before');
$total = fn() => call($earnings, 'sumEarnings', $db, $hall3['owner']['id'], null, null);
check($total() === $o['amount'], 'the advance is in the owner\'s online total');
$installment = (int)$value("SELECT id FROM booking_installments WHERE booking_group = ? AND kind = 'balance'", ['p' . $o['payment']]);
$q = CommerceCheckout::quote($db, 'balance', ['installment_id' => $installment], $o['customer']['id']);
$q['snapshot']['gateway'] = ['mode' => 'demo', 'environment' => 'sandbox', 'splits' => []];
$row = ['user_id' => $o['customer']['id'], 'amount' => $q['amount'], 'type' => 'balance', 'payload' => json_encode($q['payload']), 'commerce_snapshot' => json_encode($q['snapshot'])];
$stuck = 'pb_' . bin2hex(random_bytes(8));
$insert('payments', $row + ['cf_order_id' => $stuck, 'status' => 'created', 'created_at' => date('Y-m-d H:i:s', strtotime('-1 hour'))]);
check(in_array($stuck, PaymentReconcile::candidates($db), true), 'the recovery job picks up a balance the app never confirmed');
$db->prepare("UPDATE payments SET status = 'failed' WHERE cf_order_id = ?")->execute([$stuck]);
$order = 'demo_' . bin2hex(random_bytes(8));
$insert('payments', $row + ['cf_order_id' => $order, 'status' => 'demo']);
check($payments->settle($order, null)['http'] === 200, 'the balance is settled with no app, as the recovery job does it');
check($total() === round($o['amount'] + $q['amount'], 2), 'the balance is in the owner\'s online total, once (got ' . $total() . ')');
$rows = call($earnings, 'getTransactions', $db, $hall3['owner']['id'], 30);
check(count($rows) === 2 && in_array((float)$q['amount'], array_map(fn($r) => (float)$r['amount'], $rows), true), 'and in the recent payments');

// ── 4. Changing the kind of place ──────────────────────────────────────────
$club = $venue('sports');
// The business type is fixed once listed; the KoCourt team changes it.
$save = fn(array $v, string $kind) => PlaceSetup::save($db, $v['court'](), ['role' => 'admin'] + $v['owner'], ['category' => $kind]);
$plan = $insert('plans', ['court_id' => $club['id'], 'name' => 'Monthly', 'price' => 1000, 'duration_days' => 30, 'slot_type' => 'morning_peak']);
$member = $insert('user_subscriptions', ['user_id' => $user('Member')['id'], 'plan_id' => $plan, 'court_id' => $club['id'], 'slot_type' => 'morning_peak', 'start_date' => $today, 'end_date' => $date, 'status' => 'active']);
check(str_contains((string)refusal(fn() => $save($club, 'hall')), '1 active member'), 'a sports venue with an active member cannot become a hall');
$db->prepare('UPDATE user_subscriptions SET end_date = ? WHERE id = ?')->execute([date('Y-m-d', strtotime('-1 day')), $member]);
check(refusal(fn() => $save($club, 'hall')) === null && $club['court']()['category'] === 'hall', 'once the membership has ended, it can');
check(refusal(fn() => $save($club, 'sports')) === null && $club['court']()['category'] === 'sports', 'and the owner can take it back to hourly bookings');
check(refusal(fn() => $save($club, 'sports')) !== null, 'a sports venue has nothing to go back from');
check(str_contains((string)refusal(fn() => $save($hall3, 'sports')), 'bookings still to come'), 'a hall with a booking to come stays a hall');
$hall4 = $venue('hall');
$e = Enquiry::create($db, $hall4['id'], $user('Asker'), ['sessions' => [['date' => $date, 'session_id' => $hall4['session']]], 'event_type' => 'Reception']);
check(str_contains((string)refusal(fn() => $save($hall4, 'sports')), 'open enquiries'), 'so does one with an open enquiry');
Enquiry::close($db, (int)$e['id'], $hall4['owner'], 'decline');
$db->prepare('UPDATE courts SET hourly_rate = 0 WHERE id = ?')->execute([$hall4['id']]);
check(str_contains((string)refusal(fn() => $save($hall4, 'sports')), 'hourly price'), 'and one with no hourly price, which would be free to book');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
