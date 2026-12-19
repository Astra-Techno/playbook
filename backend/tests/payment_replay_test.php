<?php

require_once __DIR__ . '/../src/PaymentReplay.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) {
        echo "ok  $message\n";
        return;
    }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$booked = PaymentReplay::reply(['type' => 'booking', 'status' => 'paid'], [41, 42]);
check($booked['http'] === 200 && $booked['json']['booking_ids'] === [41, 42], 'a booked order returns its bookings again');
check(PaymentReplay::reply(['type' => 'booking', 'status' => 'paid'], []) === null, 'a paid order without bookings is not claimed as booked');
check(PaymentReplay::reply(['type' => 'booking', 'status' => 'refund_pending'], [])['http'] === 409, 'an unfulfilled order still reports the refund');
check(PaymentReplay::reply(['type' => 'subscription', 'status' => 'paid'], [])['http'] === 200, 'an activated membership replays as success');
check(PaymentReplay::reply(['type' => 'subscription', 'status' => 'refund_pending'], [])['http'] === 409, 'a failed membership replays as refund');
check(PaymentReplay::reply(['type' => 'booking', 'status' => 'created'], []) === null, 'an unverified order is not replayed');

// BUG-010 / BUG-011: a retry after a partial booking repeats what was missed and the refund.
$refund = ['id' => 9, 'status' => 'simulated', 'amount' => 600, 'reference' => 'kcabc', 'bank_reference' => null];
$partial = PaymentReplay::reply(['type' => 'booking', 'status' => 'paid'], [41, 42], ['skipped' => ['2026-12-20 20:00:00'], 'refund' => $refund]);
check($partial['json']['skipped'] === ['2026-12-20 20:00:00'], 'a retry returns the same missed slot');
check($partial['json']['refund'] === $refund, 'a retry returns the recorded refund reference and status');
check(PaymentReplay::reply(['type' => 'booking', 'status' => 'refund_pending'], [], ['refund' => $refund])['json']['refund'] === $refund, 'an unfulfilled order replays its refund');
check(PaymentReplay::reply(['type' => 'subscription', 'status' => 'refund_pending'], [], ['refund' => $refund])['json']['refund'] === $refund, 'a failed membership replays its refund');

$paid = ['2026-12-20 18:00:00', '2026-12-20 19:00:00', '2026-12-20 20:00:00'];
check(PaymentReplay::skipped($paid, ['2026-12-20 18:00:00', '2026-12-20 19:00:00'], false, false) === ['2026-12-20 20:00:00'], 'two of three booked: the third is skipped');
check(PaymentReplay::skipped($paid, $paid, false, false) === [], 'all booked: nothing skipped');
check(PaymentReplay::skipped($paid, $paid, true, false) === ['add-ons (sold out, refunded)'], 'add-ons paid but never reserved are reported');
check(PaymentReplay::skipped($paid, $paid, true, true) === [], 'reserved add-ons are not reported');
check(PaymentReplay::skipped($paid, ['2026-12-20 19:00:00'], true, false) === ['2026-12-20 18:00:00', '2026-12-20 20:00:00'], 'add-ons refunded with an unbooked first slot are not listed twice');

// BUG-012: a retried tournament entry returns its result instead of 404.
$entry = PaymentReplay::reply(['type' => 'tournament', 'status' => 'paid'], [], ['registration' => ['id' => 12, 'state' => 'confirmed']]);
check($entry['http'] === 200 && $entry['json']['registration_id'] === 12 && $entry['json']['state'] === 'confirmed', 'a confirmed tournament entry replays as confirmed');
$waiting = PaymentReplay::reply(['type' => 'tournament', 'status' => 'paid'], [], ['registration' => ['id' => 12, 'state' => 'pending_approval']]);
check($waiting['http'] === 200 && $waiting['json']['state'] === 'pending_approval', 'an entry waiting for approval replays as waiting');
check(PaymentReplay::reply(['type' => 'tournament', 'status' => 'refund_pending'], [], ['refund' => $refund])['http'] === 409, 'a refused tournament entry replays its refund');
check(PaymentReplay::reply(['type' => 'tournament', 'status' => 'paid'], []) === null, 'a tournament payment without its entry is not claimed as confirmed');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
