<?php

// Step 6 (docs/trust/TRUST.md): the cancellation steps shown before paying and on the ticket,
// and the refund stages of the help chat's refund card. No database.

require_once __DIR__ . '/../src/Trust.php';
require_once __DIR__ . '/../src/HelpChat.php';
date_default_timezone_set('Asia/Kolkata');

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$policy = ['cancellation.enabled' => true, 'cancellation.full_hours' => 12, 'cancellation.partial_hours' => 6,
    'cancellation.partial_percent' => 50, 'cancellation.late_percent' => 0, 'cancellation.fee_refund' => 'full_refund_only'];
$now = strtotime('2027-01-10 08:00:00');
$start = strtotime('2027-01-11 19:00:00');

$t = Trust::steps($policy, $start, 40000, 2000, $now);
check(count($t['steps']) === 3, 'three steps: all, half, nothing');
check($t['steps'][0] === ['until' => '2027-01-11 07:00', 'percent' => 100, 'paise' => 42000], 'all back, fee too, till 12 hours before');
check($t['steps'][1] === ['until' => '2027-01-11 13:00', 'percent' => 50, 'paise' => 20000], 'half the place price till 6 hours before, fee kept');
check($t['steps'][2] === ['until' => null, 'percent' => 0, 'paise' => 0], 'nothing back after');
check($t['now'] === ['percent' => 100, 'paise' => 42000], 'cancelled now: all back');

$t = Trust::steps($policy, $start, 40000, 2000, strtotime('2027-01-11 10:00:00'));
check(count($t['steps']) === 2 && $t['steps'][0]['percent'] === 50, 'a step already past is left out');
check($t['now']['paise'] === 20000, 'cancelled now: half back');

$t = Trust::steps($policy, $start, 40000, 2000, strtotime('2027-01-11 20:00:00'));
check($t['now']['paise'] === 0 && count($t['steps']) === 1, 'after the start nothing comes back');

$t = Trust::steps(['cancellation.partial_percent' => 0] + $policy, $start, 40000, 2000, $now);
check(count($t['steps']) === 2 && $t['steps'][1] === ['until' => null, 'percent' => 0, 'paise' => 0], 'a half step that pays nothing joins the last step');

$t = Trust::steps(['cancellation.enabled' => false] + $policy, $start, 40000, 2000, $now);
check(!$t['enabled'] && $t['steps'] === [] && $t['now']['paise'] === 0, 'no cancelling: no steps');

$t = Trust::steps(['cancellation.late_percent' => 50] + $policy, $start, 40000, 2000, $now);
check(count($t['steps']) === 2 && $t['steps'][1]['until'] === null && $t['steps'][1]['paise'] === 20000, 'half back to the end when late cancelling also pays half');

$snap = json_encode(['version' => 1, 'policy' => $policy, 'price' => ['venue' => ['total' => 40000], 'fee' => ['total' => 2000]]]);
$b = ['status' => 'confirmed', 'start_time' => '2027-01-11 19:00:00', 'commerce_snapshot' => $snap];
check(Trust::forBooking($b, $now)['now']['paise'] === 42000, 'a booking uses the terms it was paid under');
check(Trust::forBooking(['status' => 'cancelled'] + $b, $now) === null, 'a cancelled booking shows no steps');
check(Trust::forBooking(['commerce_snapshot' => null] + $b, $now) === null, 'paid at the place: no steps');

check(HelpChat::stage('success') === 'done' && HelpChat::stage('failed') === 'problem', 'refund done or a problem');
check(HelpChat::stage('pending') === 'asked' && HelpChat::stage('submitting') === 'sent', 'refund asked, then sent to the bank');

if ($failed) { fwrite(STDERR, "$failed failed\n"); exit(1); }
echo "all trust tests passed\n";
