<?php

require_once __DIR__ . '/../src/DayBookingMoney.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
function rejected(callable $fn): bool
{
    try { $fn(); return false; } catch (InvalidArgumentException $e) { return true; }
}

// ── Advance and balance ────────────────────────────────────────────────────
$now = '2027-01-01 10:00:00';
$s = DayBookingMoney::split(10000000, 25, 7, '2027-02-14 06:00:00', $now);
check($s === ['advance' => 2500000, 'balance' => 7500000, 'balance_due_at' => '2027-02-07 06:00:00'], '25% of ₹1,00,000 now, ₹75,000 due a week before');
check(DayBookingMoney::split(8500000, 25, 7, '2027-02-14 06:00:00', $now)['advance'] === 2130000, 'the advance rounds to ₹100 (₹21,250 → ₹21,300)');
check(DayBookingMoney::split(8500000, 100, 7, '2027-02-14 06:00:00', $now) === ['advance' => 8500000, 'balance' => 0, 'balance_due_at' => null], 'a 100% advance leaves no balance');
check(DayBookingMoney::split(8500000, 25, 7, '2027-01-07 18:00:00', $now)['balance'] === 0, 'inside the balance window, everything is paid now');
check(DayBookingMoney::split(5000, 25, 7, '2027-02-14 06:00:00', $now)['advance'] === 5000, 'a price under ₹100 is paid in full');
check(DayBookingMoney::split(30000, 10, 7, '2027-02-14 06:00:00', $now)['advance'] === 10000, 'an advance never rounds down to nothing (at least ₹100)');
check(DayBookingMoney::split(10000000, 0, 0, '2027-02-14 06:00:00', $now)['advance'] === 10000, 'a 0% advance still takes ₹100 to hold the date');

// ── What is charged now ────────────────────────────────────────────────────
$policy = CommerceSettings::defaults();
$policy['venue.gst_registered'] = true;
$policy['venue.gstin'] = '33ABCDE1234F1Z5';
$policy['fee.enabled'] = true;
$policy['fee.mode'] = 'fixed';
$policy['fee.amount'] = 499;
$full = CommerceSettings::price(10000000, $policy); // ₹1,00,000 including 18% GST
$charged = DayBookingMoney::charged($full, 2500000);
check($charged['venue']['total'] === 2500000 && $charged['venue']['tax'] === (int)round($full['venue']['tax'] / 4), 'the advance carries a quarter of the GST');
check($charged['fee'] === $full['fee'] && $charged['total'] === 2500000 + 49900, 'the whole platform fee is charged once, with the advance');
$bal = DayBookingMoney::balancePrice(7500000, $full);
check($bal['venue']['total'] === 7500000 && $bal['fee']['total'] === 0 && $bal['venue']['tax'] + $charged['venue']['tax'] === $full['venue']['tax'], 'the balance carries the rest of the GST and no fee');

$parts = DayBookingMoney::shares(2500001, [4000000, 4500000, 1500000]);
check(array_sum($parts) === 2500001 && $parts[0] === 1000000, 'shares split by session price and add up exactly');

// ── Refunds (hall defaults: full 60+ days, half 60–30, nothing after) ─────
$hall = array_replace(CommerceSettings::defaults(), CommerceSettings::MODEL_DEFAULTS['session']);
$terms = ['policy' => $hall, 'price' => ['venue' => ['base' => 2500000, 'tax' => 0, 'total' => 2500000], 'fee' => ['base' => 49900, 'tax' => 0, 'total' => 49900], 'total' => 2549900]];
$r61 = DayBookingMoney::refund($terms, 7500000, 61 * 24, false);
check($r61['advance'] === ['venue' => 2500000, 'fee' => 49900] && $r61['balance'] === 7500000 && $r61['percent'] == 100, '61 days before: everything paid online comes back, fee too');
$r45 = DayBookingMoney::refund($terms, 7500000, 45 * 24, false);
check($r45['advance'] === ['venue' => 1250000, 'fee' => 0] && $r45['balance'] === 3750000, '45 days before: half the advance and half the balance, no fee');
$r10 = DayBookingMoney::refund($terms, 7500000, 10 * 24, false);
check($r10['total'] === 0, '10 days before: nothing');
$rv = DayBookingMoney::refund($terms, 0, 2, true);
check($rv['advance'] === ['venue' => 2500000, 'fee' => 49900] && $rv['balance'] === 0, 'the venue cancelling refunds all of it, even at the last minute');
check(DayBookingMoney::refund($terms, 0, 45 * 24, false)['balance'] === 0, 'a balance not paid online is not refunded online');

$combined = DayBookingMoney::combine([['policy' => $hall, 'price' => $terms['price']], ['policy' => $hall, 'price' => $terms['price']], null]);
check($combined['price']['venue']['total'] === 5000000 && $combined['price']['total'] === 5099800, 'the sessions of one order add up to one refund basis');
check(DayBookingMoney::combine([null]) === null, 'no stored terms gives no basis');

check(DayBookingMoney::group(42) === 'p42' && DayBookingMoney::paymentOf('p42') === 42 && DayBookingMoney::paymentOf('42') === null && DayBookingMoney::paymentOf('p0') === null, 'an order group names its payment');

// ── Policy layers ──────────────────────────────────────────────────────────
check(rejected(fn() => CommerceSettings::normalize(['cancellation.full_hours' => 8761])) && !rejected(fn() => CommerceSettings::normalize(['cancellation.full_hours' => 8760])), 'cancellation windows go up to a year');
check(CommerceSettings::categoryField('fee.amount') && CommerceSettings::categoryField('cancellation.full_hours') && !CommerceSettings::categoryField('company.gstin') && !CommerceSettings::categoryField('venue.gstin'), 'a kind of venue sets fee, booking and cancellation, never a GSTIN');

if (!in_array('sqlite', PDO::getAvailableDrivers(), true)) {
    echo "skip: pdo_sqlite not installed\n";
    exit($failed ? 1 : 0);
}
$db = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
$db->exec('CREATE TABLE config (`key` TEXT PRIMARY KEY, `value` TEXT)');
$db->exec("CREATE TABLE courts (id INTEGER PRIMARY KEY, category TEXT)");
$db->exec("INSERT INTO courts VALUES (1, 'sports'), (2, 'hall'), (3, 'hall')");
$db->exec("INSERT INTO config VALUES ('commerce_policy', '" . json_encode(['fee.enabled' => true, 'fee.mode' => 'percentage', 'fee.amount' => 5]) . "')");

$sports = CommerceSettings::load($db, 1);
$mahal = CommerceSettings::load($db, 2);
check($sports['cancellation.full_hours'] == 12 && $sports['fee.mode'] === 'percentage', 'a court keeps the platform terms');
check($mahal['cancellation.full_hours'] == 1440 && $mahal['cancellation.partial_hours'] == 720 && $mahal['cancellation.partial_percent'] == 50 && $mahal['cancellation.late_percent'] == 0, 'a hall starts from 60/30 days, 50%, then nothing');
check($mahal['fee.enabled'] === true && $mahal['fee.mode'] === 'fixed' && $mahal['fee.amount'] == 0, 'a hall fee is fixed and ₹0 until set, even when courts pay 5%');

$db->exec("INSERT INTO config VALUES ('commerce_policy.category.hall', '" . json_encode(['fee.amount' => 999]) . "')");
$db->exec("INSERT INTO config VALUES ('commerce_policy.venue.3', '" . json_encode(['cancellation.full_hours' => 2160]) . "')");
check(CommerceSettings::load($db, 2)['fee.amount'] == 999 && CommerceSettings::load($db, 1)['fee.amount'] == 5, 'the admin sets one fee for every hall without touching courts');
check(CommerceSettings::load($db, 3)['cancellation.full_hours'] == 2160 && CommerceSettings::load($db, 3)['fee.amount'] == 999, "a venue's own terms beat its kind's");
check(CommerceSettings::load($db, null, 'hall')['fee.amount'] == 999, 'the settings screen can read the hall defaults');

$old = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
$old->exec('CREATE TABLE config (`key` TEXT PRIMARY KEY, `value` TEXT)');
$old->exec('CREATE TABLE courts (id INTEGER PRIMARY KEY)');
check(CommerceSettings::load($old, 1)['cancellation.full_hours'] == 12, 'before the category column exists, venues load as before');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
