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
check(PaymentReplay::reply(['type' => 'tournament', 'status' => 'paid'], []) === null, 'tournament entries keep their own flow');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
