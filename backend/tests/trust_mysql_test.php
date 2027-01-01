<?php

// Step 6, trust and help (docs/trust/TRUST.md) against a real MySQL server: why trust a place,
// help chats that Reservd and the business both answer, and sample offers.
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
function refusal(callable $fn): ?string
{
    try { $fn(); return null; } catch (InvalidArgumentException | DomainException $e) { return $e->getMessage(); }
}

if (!getenv('KOCOURT_TEST_MYSQL_HOST')) {
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the trust and help tests on MySQL\n";
    exit(0);
}
$name = getenv('KOCOURT_TEST_MYSQL_DB') ?: 'kocourt_test';
if (stripos($name, 'test') === false) { fwrite(STDERR, "FAIL refusing a database not named *test*: $name\n"); exit(1); }
foreach (['HOST' => getenv('KOCOURT_TEST_MYSQL_HOST'), 'PORT' => getenv('KOCOURT_TEST_MYSQL_PORT') ?: '3306', 'NAME' => $name,
    'USER' => getenv('KOCOURT_TEST_MYSQL_USER') ?: 'root', 'PASS' => (string)getenv('KOCOURT_TEST_MYSQL_PASS')] as $key => $value) {
    putenv("DB_$key=$value");
}

ob_start();
date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../config/database.php';
require_once __DIR__ . '/../src/Auth.php';
require_once __DIR__ . '/../src/Trust.php';
require_once __DIR__ . '/../src/HelpChat.php';
require_once __DIR__ . '/../src/SampleOffers.php';
new PDO('mysql:host=' . getenv('DB_HOST') . ';port=' . getenv('DB_PORT') . ";dbname=$name", getenv('DB_USER'), getenv('DB_PASS'));
$db = Database::getConnection();
$files = glob(__DIR__ . '/../migrations/*.sql');
sort($files);
foreach ($files as $file) {
    foreach (array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', file_get_contents($file))))) as $statement) {
        try { $db->exec($statement); } catch (PDOException $e) { /* already applied */ }
    }
}
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$person = function (string $n, string $role = 'player') use ($insert, $db): array {
    $id = $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999), 'role' => $role]);
    return ['id' => $id, 'name' => $n, 'role' => $role];
};
$now = date('Y-m-d H:i:s');
$today = date('Y-m-d');
$owner = $person('Owner Kumar');
$ravi = $person('Ravi Kumar');
$meena = $person('Meena Sundaram');
$admin = $person('Admin', 'admin');
$stranger = $person('Someone Else');
$place = fn(string $n) => $insert('courts', ['owner_id' => $owner['id'], 'name' => $n, 'location' => 'Anna Nagar', 'hourly_rate' => 400,
    'category' => 'badminton', 'open_time' => '06:00:00', 'close_time' => '23:00:00']);
$smash = $place('Trust Smash');
$other = $place('Trust Other');

// Why trust this place
$t = Trust::of($db, $smash, $now);
check($t['verified'] === false && $t['verified_on'] === null, 'not checked yet');
$db->prepare("UPDATE courts SET is_verified = 1, verified_at = '2026-11-03 10:00:00' WHERE id = ?")->execute([$smash]);
$t = Trust::of($db, $smash, $now);
check($t['verified'] && $t['verified_on'] === '2026-11-03', 'verified, with the day Reservd checked it');
check($t['cancellation']['full_hours'] > 0 && isset($t['cancellation']['partial_percent']), 'with the cancellation rules');
check(Trust::of($db, 99999999, $now) === null, 'no such place');

// Help: a customer writes about their booking
$booking = $insert('bookings', ['court_id' => $smash, 'user_id' => $ravi['id'], 'start_time' => date('Y-m-d 18:00:00'), 'end_time' => date('Y-m-d 19:00:00'),
    'total_price' => 400, 'status' => 'cancelled']);
check(refusal(fn() => HelpChat::start($db, $ravi, ['topic' => 'nope', 'message' => 'x'], $now)) === 'Pick what it is about', 'a topic is needed');
check(refusal(fn() => HelpChat::start($db, $ravi, ['topic' => 'refund', 'message' => '  '], $now)) === 'Write a message', 'a message is needed');
check(refusal(fn() => HelpChat::start($db, $meena, ['topic' => 'refund', 'message' => 'Mine?', 'booking_id' => $booking], $now)) === 'Booking not found', "not someone else's booking");
$c = HelpChat::start($db, $ravi, ['topic' => 'refund', 'message' => 'My refund has not come', 'booking_id' => $booking, 'court_id' => $other], $now);
check($c['court_id'] === $smash && $c['booking_id'] === $booking, "the place is the booking's, not what was sent");
check($c['status'] === 'open' && count($c['messages']) === 1 && $c['you'] === 'customer', 'open, with the first message');
check($c['booking']['id'] === $booking && $c['refund'] === null, 'with the booking; no refund asked yet');
$n = $db->prepare("SELECT COUNT(*) FROM user_notifications WHERE user_id = ? AND type = 'help'");
$n->execute([$owner['id']]);
check((int)$n->fetchColumn() === 1, 'the business is told');

$payment = $insert('payments', ['user_id' => $ravi['id'], 'cf_order_id' => 'help-test-' . $booking, 'amount' => 400, 'status' => 'paid']);
$db->prepare("INSERT INTO refund_requests (request_key, payment_id, booking_id, reason, amount_paise, venue_paise, fee_paise, vendor_paise, refund_id, idempotency_key, request_body, environment, status, requested_by, created_at, updated_at)
    VALUES (?, ?, ?, 'cancellation', 40000, 40000, 0, 0, ?, ?, '{}', 'sandbox', 'pending', ?, ?, ?)")
    ->execute(['help-test-' . $booking, $payment, $booking, 'r' . $booking, 'k' . $booking, $ravi['id'], $now, $now]);
$c = HelpChat::one($db, $ravi, $c['id'], $now);
check($c['refund']['amount'] == 400 && $c['refund']['stage'] === 'asked', 'the refund card: ₹400, asked');

// Who may see and answer it
check(refusal(fn() => HelpChat::one($db, $stranger, $c['id'], $now)) === 'Help chat not found', 'nobody else sees it');
check(HelpChat::one($db, $owner, $c['id'], $now)['you'] === 'business', 'the business sees it');
check(HelpChat::one($db, $admin, $c['id'], $now)['you'] === 'kocourt', 'Reservd help sees it');
$c = HelpChat::reply($db, $owner, $c['id'], 'We sent it on Monday', $now);
check($c['status'] === 'answered' && end($c['messages'])['side'] === 'business' && end($c['messages'])['name'] === null, 'the business answers; no staff name is shown');
$n = $db->prepare("SELECT COUNT(*) FROM user_notifications WHERE user_id = ? AND type = 'help'");
$n->execute([$ravi['id']]);
check((int)$n->fetchColumn() === 1, 'the customer is told');
$c = HelpChat::reply($db, $admin, $c['id'], 'It reaches your bank in 5 to 7 days', $now);
check(end($c['messages'])['side'] === 'kocourt', 'Reservd answers too');
check(refusal(fn() => HelpChat::reply($db, $stranger, $c['id'], 'hi', $now)) === 'Help chat not found', 'nobody else can write');

// Inboxes
check(count(array_filter(HelpChat::inbox($db, $owner, null, null), fn($r) => $r['id'] === $c['id'])) === 1, "in the business's inbox");
check(HelpChat::inbox($db, $meena, null, null) === [], 'a customer has no inbox');
check(refusal(fn() => HelpChat::inbox($db, $meena, $smash, null)) === 'Forbidden', "not another business's place");
check(count(array_filter(HelpChat::inbox($db, $admin, $smash, 'answered'), fn($r) => $r['id'] === $c['id'])) === 1, 'Reservd sees it by place and status');
$general = HelpChat::start($db, $meena, ['topic' => 'other', 'message' => 'How do points work?'], $now);
check($general['court_id'] === null, 'help about nothing booked');
check(count(array_filter(HelpChat::inbox($db, $admin, null, null), fn($r) => $r['id'] === $general['id'])) === 1, 'only Reservd answers that one');
check(count(array_filter(HelpChat::inbox($db, $owner, null, null), fn($r) => $r['id'] === $general['id'])) === 0, 'no business sees it');

// Solved, and opened again by writing
check(refusal(fn() => HelpChat::solved($db, $owner, $c['id'], true, $now)) === 'Help chat not found', 'only the customer says it is solved');
check(HelpChat::solved($db, $ravi, $c['id'], true, $now)['status'] === 'solved', 'solved');
check(HelpChat::reply($db, $ravi, $c['id'], 'Still not here', $now)['status'] === 'open', 'writing again opens it');
check(count(HelpChat::mine($db, $ravi['id'])) === 1, 'my chats');

// Sample offers
check(refusal(fn() => SampleOffers::add($db, [], $admin, $today)) === 'Pick at least one place', 'pick a place');
$r = SampleOffers::add($db, [$smash, '99999999'], $admin, $today);
check($r['added'] === 3 && count($r['places']) === 1, 'three sample offers at the place picked; an unknown place is skipped');
$live = Offers::live($db, $smash, $today);
check(count($live) === 3 && Offers::view($live[0])['sample'] === true, 'running, marked sample');
check(max(array_column($live, 'ends_on')) === date('Y-m-d', strtotime($today) + SampleOffers::SAMPLE_DAYS * 86400), 'they end by themselves');
check(SampleOffers::add($db, [$smash], $admin, $today)['added'] === 0, 'not added twice');
check(count(array_filter(SampleOffers::running($db, $today), fn($p) => $p['id'] === $smash)) === 1, 'listed for the admin');
$mine = Offers::create($db, $smash, ['kind' => 'flat', 'value' => 30], $owner['id'], $today);
check(SampleOffers::removeAll($db, $admin)['ended'] >= 3, 'removed all at once');
check(array_column(Offers::live($db, $smash, $today), 'id') === [(int)$mine['id']], "the business's own offer stays");

// Leave the shared test database as it was.
foreach ([$smash, $other] as $id) {
    foreach (['offers', 'bookings', 'user_notifications', 'help_chats'] as $tb) $db->prepare("DELETE FROM $tb WHERE court_id = ?")->execute([$id]);
    $db->prepare('DELETE FROM courts WHERE id = ?')->execute([$id]);
}
$db->prepare('DELETE FROM refund_requests WHERE booking_id = ?')->execute([$booking]);
$db->prepare('DELETE FROM payments WHERE id = ?')->execute([$payment]);
$db->prepare('DELETE FROM help_chats WHERE id = ?')->execute([$general['id']]);
$db->exec('DELETE FROM help_messages WHERE chat_id NOT IN (SELECT id FROM help_chats)');

ob_end_flush();
echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
