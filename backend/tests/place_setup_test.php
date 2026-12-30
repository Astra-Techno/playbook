<?php

require_once __DIR__ . '/../src/PlaceSetup.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
function refused(callable $fn, string $needle = ''): bool
{
    try { $fn(); return false; } catch (InvalidArgumentException $e) { return $needle === '' || str_contains($e->getMessage(), $needle); }
}

// ── Sessions ───────────────────────────────────────────────────────────────
$s = PlaceSetup::cleanSession(['name' => ' Morning ', 'start_time' => '06:00', 'end_time' => '15:00', 'price' => '40000']);
check($s['name'] === 'Morning' && $s['start_time'] === '06:00:00' && $s['end_time'] === '15:00:00' && $s['ends_next_day'] === 0 && $s['price'] === 40000.0, 'a day session is cleaned');
$n = PlaceSetup::cleanSession(['name' => 'Evening', 'start_time' => '16:00', 'end_time' => '01:00', 'ends_next_day' => true, 'price' => 45000]);
check($n['ends_next_day'] === 1 && $n['end_time'] === '01:00:00', 'an evening ending at 1 AM ends the next day');
check(PlaceSetup::cleanSession(['name' => 'Overnight', 'start_time' => '12:00', 'end_time' => '12:00', 'ends_next_day' => true, 'price' => 1])['ends_next_day'] === 1, 'exactly 24 hours is allowed');
check(refused(fn() => PlaceSetup::cleanSession(['name' => 'Evening', 'start_time' => '16:00', 'end_time' => '01:00', 'price' => 1]), 'ends next day'), 'ending before it starts asks for "ends next day"');
check(refused(fn() => PlaceSetup::cleanSession(['name' => 'Long', 'start_time' => '10:00', 'end_time' => '11:00', 'ends_next_day' => true, 'price' => 1]), '24 hours'), 'more than 24 hours is refused');
$w = PlaceSetup::cleanSession(['name' => 'Wedding', 'start_time' => '15:00', 'end_time' => '14:00', 'starts_day_before' => true, 'ends_next_day' => true, 'price' => 90000]);
check($w['starts_day_before'] === 1 && $w['ends_next_day'] === 0, 'a wedding package starts the day before and does not also end the next day');
check(refused(fn() => PlaceSetup::cleanSession(['name' => 'Too long', 'start_time' => '10:00', 'end_time' => '11:00', 'starts_day_before' => true, 'price' => 1])), 'a package longer than 24 hours is refused');
check(refused(fn() => PlaceSetup::cleanSession(['name' => 'X', 'start_time' => '06:00', 'end_time' => '15:00', 'price' => 1])), 'a one-letter name is refused');
check(refused(fn() => PlaceSetup::cleanSession(['name' => 'Day', 'start_time' => '6 AM', 'end_time' => '15:00', 'price' => 1]), 'such as 06:00'), 'times must be HH:MM');
check(refused(fn() => PlaceSetup::cleanSession(['name' => 'Day', 'start_time' => '06:00', 'end_time' => '15:00', 'price' => 0]), 'price'), 'a session needs a price');

// ── Special-date rates ─────────────────────────────────────────────────────
$r = PlaceSetup::cleanRate(['date_from' => '2027-02-14', 'price' => 60000, 'label' => 'Muhurtham']);
check($r['date_to'] === '2027-02-14' && $r['price'] === 60000.0 && $r['percent'] === null && $r['session_id'] === null, 'one date at a fixed price, for every session');
$p = PlaceSetup::cleanRate(['date_from' => '2027-04-01', 'date_to' => '2027-06-30', 'percent' => -20, 'session_id' => 4]);
check($p['percent'] === -20.0 && $p['price'] === null && $p['session_id'] === 4, 'a season 20% cheaper, for one session');
check(refused(fn() => PlaceSetup::cleanRate(['date_from' => '2027-02-14', 'price' => 1, 'percent' => 10]), 'either'), 'not both a price and a percentage');
check(refused(fn() => PlaceSetup::cleanRate(['date_from' => '2027-02-14']), 'either'), 'nor neither');
check(refused(fn() => PlaceSetup::cleanRate(['date_from' => '2027-02-14', 'date_to' => '2027-02-13', 'price' => 1]), 'ends before'), 'the end before the start is refused');
check(refused(fn() => PlaceSetup::cleanRate(['date_from' => '2027-01-01', 'date_to' => '2028-01-02', 'price' => 1]), 'a year'), 'more than a year is refused');
check(refused(fn() => PlaceSetup::cleanRate(['date_from' => '2027-02-30', 'price' => 1]), 'a date'), 'a date that does not exist is refused');
check(refused(fn() => PlaceSetup::cleanRate(['date_from' => '2027-02-14', 'percent' => -95])), 'more than 90% off is refused');

// ── Terms ──────────────────────────────────────────────────────────────────
$current = ['capacity' => null, 'advance_percent' => 25, 'balance_due_days' => 7, 'balance_online' => 0, 'instant_booking' => 0];
$t = PlaceSetup::cleanTerms(['advance_percent' => 30, 'instant_booking' => true, 'capacity' => '500'], $current);
check($t['advance_percent'] === 30.0 && $t['instant_booking'] === 1 && $t['capacity'] === 500 && $t['balance_due_days'] === 7, 'terms sent replace only those terms');
check(refused(fn() => PlaceSetup::cleanTerms(['advance_percent' => 5], $current), '10%'), 'an advance under 10% is refused');
check(refused(fn() => PlaceSetup::cleanTerms(['balance_due_days' => 120], $current)), 'a balance due 120 days before is refused');
check(refused(fn() => PlaceSetup::cleanTerms(['instant_booking' => 'yes'], $current)), 'switches must be true or false');

// ── Splitting a diary total over its sessions ──────────────────────────────
$sh = PlaceSetup::shares(8500000, [4000000, 4500000]);
check($sh === [4000000, 4500000], 'a total equal to the listed prices splits by them');
$sh = PlaceSetup::shares(7000000, [4000000, 4500000]);
check(array_sum($sh) === 7000000 && $sh[0] === 3294100 && $sh[0] % 100 === 0, 'an agreed total splits in whole rupees and adds up');
check(PlaceSetup::shares(100000, [0, 0]) === [50000, 50000], 'no listed prices: split evenly');
check(PlaceSetup::shares(0, [1, 2]) === [0, 0], 'a free booking stays free');

// ── Ready for players ──────────────────────────────────────────────────────
check(PlaceSetup::missing('hall', ['x' => 1], [['active' => true]]) === [], 'a hall with a profile and a session is ready');
check(PlaceSetup::missing('sports', null, []) === ['kind', 'profile', 'sessions'], 'a sports venue lacks all three');
check(PlaceSetup::missing('farmhouse', ['x' => 1], [['active' => false]]) === ['sessions'], 'sessions switched off do not count');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
