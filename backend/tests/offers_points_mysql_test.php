<?php

// Offers and loyalty (docs/offers/OFFERS.md) against a real MySQL server: a business's offers in
// checkout (the business gives the discount, KoCourt's fee stays the same), stamp cards, KoCourt
// points (pay only toward KoCourt's fee), points on payment and refund, invites, Rewards and Home.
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
    try { $fn(); return null; } catch (InvalidArgumentException $e) { return $e->getMessage(); }
}

if (!getenv('KOCOURT_TEST_MYSQL_HOST')) {
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the offer tests on MySQL\n";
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
require_once __DIR__ . '/../src/CommerceCheckout.php';
require_once __DIR__ . '/../src/RefundService.php';
require_once __DIR__ . '/../src/Controllers/OfferController.php';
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
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$today = date('Y-m-d');
// A Tuesday about three months away, and the Saturday after it.
$tue = date('Y-m-d', strtotime('next tuesday', strtotime('+90 days')));
$sat = date('Y-m-d', strtotime("$tue +4 days"));
$owner = $user('Owner');
$court = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Smash Arena', 'location' => 'Anna Nagar', 'hourly_rate' => 400, 'category' => 'badminton',
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1, 'lat' => 13.08, 'lng' => 80.21]);
// KoCourt's fee here: 3% with GST, as on the live site's sports courts.
$db->prepare('REPLACE INTO config (`key`, `value`) VALUES (?, ?)')->execute(['commerce_policy.venue.' . $court, json_encode(['fee.enabled' => true, 'fee.mode' => 'percentage', 'fee.amount' => 3, 'company.gst_registered' => true, 'company.gstin' => '33AAACK1234A1Z5', 'fee.tax_inclusive' => false])]);
$hour = fn(string $day, string $h, array $extra = []) => ['court_id' => $court, 'slots' => [['start_time' => "$day $h:00:00", 'end_time' => "$day " . sprintf('%02d', (int)$h + 1) . ':00:00']]] + $extra;
$ravi = $user('Ravi Kumar');

// ── 1. Starting an offer ──────────────────────────────────────────────────
check(str_contains((string)refusal(fn() => Offers::clean(['kind' => 'percent', 'value' => 95], $today)), '1 to 90'), 'more than 90% off is refused');
check(refusal(fn() => Offers::clean(['kind' => 'percent', 'value' => 20, 'days' => '0000000'], $today)) !== null, 'an offer on no day is refused');
check(refusal(fn() => Offers::clean(['kind' => 'flat', 'value' => 80, 'start_minute' => 1200, 'end_minute' => 1020], $today)) !== null, 'an end time before the start is refused');
check(refusal(fn() => Offers::clean(['kind' => 'flat', 'value' => 80, 'audience' => 'code', 'code' => 'x'], $today)) !== null, 'a one-letter code is refused');
check(Offers::clean(['kind' => 'first_visit', 'value' => 100], $today)['audience'] === 'new', 'a first-visit offer is for new customers');
check(!StaffAccess::canAtVenue($db, $court, $ravi, 'offers'), 'a customer cannot run offers at the place');
check(StaffAccess::canAtVenue($db, $court, $owner, 'offers'), 'its owner can');
$staff = $user('Staff');
$insert('court_staff', ['court_id' => $court, 'user_id' => $staff['id'], 'role' => 'manager', 'added_by' => $owner['id']]);
check(!StaffAccess::canAtVenue($db, $court, $staff, 'offers'), 'a manager cannot: offers cost the owner money');

$evening = Offers::create($db, $court, ['kind' => 'percent', 'value' => 20, 'max_off' => 100, 'days' => '1111100', 'start_minute' => 17 * 60, 'end_minute' => 20 * 60], $owner['id'], $today);
$view = Offers::view($evening);
check($view['title'] === '20% off' && $view['line'] === 'Mon–Fri, 5–8 PM · Up to ₹100', 'it reads "20% off" and "Mon–Fri, 5–8 PM · Up to ₹100"');
check(Offers::clock(390, 480) === '6:30–8 AM' && Offers::clock(660, 840) === '11 AM–2 PM', 'times read "6:30–8 AM" and "11 AM–2 PM"');

// ── 2. Checkout: the business gives the discount, KoCourt's fee stays the same ──
$plain = CommerceCheckout::quote($db, 'booking', $hour($tue, '18', ['offer' => 'none']), $ravi['id']);
$q = CommerceCheckout::quote($db, 'booking', $hour($tue, '18'), $ravi['id']);
check($q['offers']['applied'] === (int)$evening['id'] && $q['offers']['saving'] == 80, 'a Tuesday 6 PM hour gets 20% off by itself: ₹80');
check($q['snapshot']['price']['fee'] === $plain['snapshot']['price']['fee'], "KoCourt's fee is the same as without the offer");
check($plain['snapshot']['price']['venue']['total'] - $q['snapshot']['price']['venue']['total'] === 8000, "the ₹80 comes off the business's share");
check(abs($plain['amount'] - $q['amount'] - 80) < 0.001, 'and off what the customer pays');
check(($q['snapshot']['offer']['funded_by'] ?? '') === 'place' && $q['snapshot']['offer']['paise'] === 8000, 'the order keeps the offer, paid by the place');
check($q['payload']['slots'][0]['total_price'] == $q['snapshot']['price']['venue']['total'] / 100, "the booking's price is the business's share after the offer");
$s = CommerceCheckout::quote($db, 'booking', $hour($sat, '18'), $ravi['id']);
check(!isset($s['snapshot']['offer']) && $s['offers']['list'][0]['eligible'] === false && str_contains($s['offers']['list'][0]['reason'], 'Mon–Fri'), 'a Saturday hour does not get it, and says "Only Mon–Fri, 5–8 PM"');
$m = CommerceCheckout::quote($db, 'booking', $hour($tue, '10'), $ravi['id']);
check(!isset($m['snapshot']['offer']), 'nor does a Tuesday morning');

$code = Offers::create($db, $court, ['kind' => 'flat', 'value' => 150, 'audience' => 'code', 'code' => 'smash150'], $owner['id'], $today);
$noCode = CommerceCheckout::quote($db, 'booking', $hour($tue, '18'), $ravi['id']);
check(!in_array((int)$code['id'], array_column($noCode['offers']['list'], 'id'), true), 'a code offer is hidden until its code is typed');
$withCode = CommerceCheckout::quote($db, 'booking', $hour($tue, '18', ['offer_code' => 'Smash150']), $ravi['id']);
check($withCode['offers']['applied'] === (int)$code['id'] && $withCode['offers']['code'] === 'applied' && $withCode['offers']['saving'] == 150, 'typing SMASH150 applies ₹150 off');
$wrong = CommerceCheckout::quote($db, 'booking', $hour($tue, '18', ['offer_code' => 'NOPE1']), $ravi['id']);
check($wrong['offers']['code'] === 'not_found' && $wrong['offers']['applied'] === (int)$evening['id'], 'a wrong code says not found and keeps the best offer');
$pick = CommerceCheckout::quote($db, 'booking', $hour($tue, '18', ['offer' => (int)$evening['id'], 'offer_code' => 'SMASH150']), $ravi['id']);
check($pick['offers']['applied'] === (int)$evening['id'], 'the customer can pick a smaller offer');

// ── 3. A stamp card: every 3rd game free ────────────────────────────────────
$stamp = Offers::create($db, $court, ['kind' => 'nth_free', 'value' => 3], $owner['id'], $today);
$db->prepare('UPDATE offers SET created_at = ? WHERE id = ?')->execute([date('Y-m-d H:i:s', strtotime('-1 day')), $stamp['id']]);
$stamp = Offers::find($db, (int)$stamp['id']);
$paidGame = function (int $userId, string $start) use ($insert, $court) {
    $pay = $insert('payments', ['user_id' => $userId, 'cf_order_id' => 'demo_t_' . bin2hex(random_bytes(6)), 'amount' => 400, 'type' => 'booking', 'payload' => '{}', 'status' => 'paid']);
    $insert('bookings', ['user_id' => $userId, 'court_id' => $court, 'start_time' => $start, 'end_time' => date('Y-m-d H:i:s', strtotime($start) + 3600),
        'type' => 'hourly', 'total_price' => 400, 'status' => 'confirmed', 'payment_status' => 'paid', 'payment_id' => $pay]);
    return $pay;
};
$asha = $user('Asha');
$paidGame($asha['id'], "$sat 07:00:00");
$one = CommerceCheckout::quote($db, 'booking', $hour($sat, '09'), $asha['id']);
$card = array_values(array_filter($one['offers']['list'], fn($x) => $x['id'] === (int)$stamp['id']))[0];
check(!$card['eligible'] && $card['stamps'] === ['have' => 1, 'need' => 2] && str_contains($card['reason'], '1 more and the next is free'), 'after 1 game: 1 of 2 stamps, "1 more and the next is free"');
$paidGame($asha['id'], "$sat 08:00:00");
$free = CommerceCheckout::quote($db, 'booking', $hour($sat, '10'), $asha['id']);
check($free['offers']['applied'] === (int)$stamp['id'] && $free['snapshot']['price']['venue']['total'] === 0, 'after 2 games the 3rd is free: nothing to the business');
check($free['amount'] >= 1 && $free['snapshot']['price']['fee']['total'] > 0, "and the customer pays only KoCourt's fee");
check((array_values(array_filter(Offers::forPlace($db, $court, $asha['id'], $today), fn($x) => $x['kind'] === 'nth_free'))[0]['stamps']['have'] ?? null) === 2, 'the place page shows her stamps');

// ── 4. First visit ──────────────────────────────────────────────────────────
$first = Offers::create($db, $court, ['kind' => 'first_visit', 'value' => 100], $owner['id'], $today);
$newbie = CommerceCheckout::quote($db, 'booking', $hour($sat, '11', ['offer' => (int)$first['id']]), $ravi['id']);
check($newbie['offers']['applied'] === (int)$first['id'], 'someone new here gets ₹100 off a first visit');
$again = CommerceCheckout::quote($db, 'booking', $hour($sat, '11', ['offer' => (int)$first['id']]), $asha['id']);
$f = array_values(array_filter($again['offers']['list'], fn($x) => $x['id'] === (int)$first['id']))[0];
check(!$f['eligible'] && $f['reason'] === 'For new customers only', 'someone who has played here does not');
Offers::end($db, (int)$first['id']);
check(!in_array((int)$first['id'], array_column(Offers::forPlace($db, $court, null, $today), 'id'), true), 'an ended offer is gone from the place page');

// ── 5. KoCourt points pay toward KoCourt's fee only ─────────────────────────
$db->prepare("INSERT INTO point_ledger (user_id, delta, reason, ref) VALUES (?, 5000, 'invited', ?)")->execute([$ravi['id'], $ravi['id']]);
$fee = $plain['snapshot']['price']['fee']['total'];
$noPts = CommerceCheckout::quote($db, 'booking', $hour($sat, '07'), $ravi['id']);
check($noPts['points']['balance'] === 5000 && $noPts['points']['usable_paise'] === intdiv($fee, 10) * 10 && $noPts['points']['used'] === 0, 'with 5,000 points, only as many as the fee can be used, and none until asked');
$pts = CommerceCheckout::quote($db, 'booking', $hour($sat, '07', ['use_points' => true]), $ravi['id']);
check($pts['snapshot']['price']['venue'] === $noPts['snapshot']['price']['venue'], "using points leaves the business's share alone");
check($pts['snapshot']['price']['fee']['total'] === $fee - $pts['points']['used_paise'] && $pts['snapshot']['points']['used'] === $pts['points']['used'], 'points come off the fee');
check(abs($pts['amount'] * 100 - ($pts['snapshot']['price']['venue']['total'] + $pts['snapshot']['price']['fee']['total'])) < 0.5, 'and what is paid is the two parts');
check($noPts['points']['earn'] === Points::earnFor((int)round($noPts['amount'] * 100)), 'the review says how many points the booking earns');

// ── 6. Points on payment and on refund ─────────────────────────────────────
$snapshot = $pts['snapshot'] + ['gateway' => ['mode' => 'demo', 'environment' => 'sandbox', 'splits' => []]];
$pay = $insert('payments', ['user_id' => $ravi['id'], 'cf_order_id' => 'demo_p_' . bin2hex(random_bytes(6)), 'amount' => $pts['amount'], 'type' => 'booking',
    'payload' => '{}', 'commerce_snapshot' => json_encode($snapshot), 'status' => 'paid']);
$row = $db->query("SELECT * FROM payments WHERE id = $pay")->fetch(PDO::FETCH_ASSOC);
$before = Points::balance($db, $ravi['id']);
Points::settled($db, $row);
Points::settled($db, $row);
$earned = Points::earnFor((int)round($pts['amount'] * 100));
check(Points::balance($db, $ravi['id']) === $before - $pts['points']['used'] + $earned, 'a paid booking uses its points and earns 2 for every ₹10, once');
$db->beginTransaction();
$half = (int)round($snapshot['price']['venue']['total'] / 2);
(new RefundService($db))->enqueue($pay, null, 'test-half-' . $pay, 'cancellation', $half, 0, $ravi['id']);
$db->commit();
$afterHalf = Points::balance($db, $ravi['id']);
check($afterHalf < $before - $pts['points']['used'] + $earned && $afterHalf >= $before - $pts['points']['used'], 'a half refund takes back about half the points earned, and no points used come back while the fee is kept');
$db->beginTransaction();
(new RefundService($db))->enqueueLeft($pay, null, 'test-rest-' . $pay, 'cancellation', $snapshot['price']['venue']['total'], $snapshot['price']['fee']['total'], $ravi['id']);
$db->commit();
check(Points::balance($db, $ravi['id']) === $before, 'refunding the rest, fee too, takes back every point earned and gives back every point used');

// ── 7. Invites ──────────────────────────────────────────────────────────────
$code7 = Points::inviteCode($ravi['id'], 'Ravi Kumar');
check($code7 === 'RAVI' . $ravi['id'] && Points::inviterOf($db, strtolower($code7)) === $ravi['id'], 'Ravi\'s code is RAVI and his number, in any case');
check(Points::inviterOf($db, 'ASHA' . $ravi['id']) === null, 'a made-up code is not found');
$meena = $user('Meena');
check(refusal(fn() => Points::acceptInvite($db, $ravi['id'], $code7)) === 'That is your own code', 'nobody uses their own code');
check(refusal(fn() => Points::acceptInvite($db, $asha['id'], $code7)) === 'Invite codes are for your first booking', 'someone who has paid before cannot');
Points::acceptInvite($db, $meena['id'], $code7);
check(refusal(fn() => Points::acceptInvite($db, $meena['id'], $code7)) !== null, 'a code is used once');
$raviBefore = Points::balance($db, $ravi['id']);
$mPay = $insert('payments', ['user_id' => $meena['id'], 'cf_order_id' => 'demo_m_' . bin2hex(random_bytes(6)), 'amount' => 414.16, 'type' => 'booking', 'payload' => '{}', 'status' => 'paid']);
Points::settled($db, $db->query("SELECT * FROM payments WHERE id = $mPay")->fetch(PDO::FETCH_ASSOC));
check(Points::balance($db, $ravi['id']) === $raviBefore + 1000 && Points::balance($db, $meena['id']) === 1000 + 82, "Meena's first paid booking gives both 1,000 points (and her own 82)");

// ── 8. Rewards and Home ─────────────────────────────────────────────────────
$r = OfferController::rewards($db, $asha + ['name' => 'Asha'], $today);
check($r['stamps'][0]['have'] === 2 && $r['stamps'][0]['need'] === 2 && $r['stamps'][0]['place'] === 'Smash Arena', "Asha's Rewards show her stamp card: 2 of 2, the next one free");
check($r['tier']['name'] === 'Member' && $r['tier']['next']['name'] === 'Silver' && $r['tier']['next']['more'] === 3, 'and her level: Member, 3 more bookings to Silver');
check($r['invite']['code'] === 'ASHA' . $asha['id'] && $r['invite']['can_enter'] === false, 'and her own invite code');
$near = OfferController::near($db, 13.08, 80.21, $today);
check(in_array((int)$evening['id'], array_column($near, 'id'), true) && !in_array((int)$code['id'], array_column($near, 'id'), true), 'Home shows the evening offer nearby, not the code one');
$shown = array_values(array_filter($near, fn($o) => (int)$o['id'] === (int)$evening['id']));
check(($shown[0]['place']['name'] ?? '') === 'Smash Arena', 'with its place');
check(OfferController::near($db, 28.6, 77.2, $today) === [], 'nothing from Chennai shows in Delhi');
$est = Offers::estimate($db, $court, ['kind' => 'percent', 'value' => 20, 'days' => '1111111'], date('Y-m-d', strtotime("$sat +3 days")));
check($est !== null && $est['bookings'] >= 2, 'a new offer\'s estimate counts last month\'s bookings in its hours');
check(Offers::slotPrice(Offers::live($db, $court, $today), "$tue 18:00:00", 400) === 320.0 && Offers::slotPrice(Offers::live($db, $court, $today), "$sat 18:00:00", 400) === null, 'the slot grid shows ₹320 on Tuesday evening, nothing on Saturday');

ob_end_flush();
echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
