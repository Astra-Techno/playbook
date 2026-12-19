<?php

// BUG-001 / BUG-015: the server confirms orders the app never confirmed, and
// tells support (with the order reference) about anything it cannot settle.
require_once __DIR__ . '/../src/PaymentReconcile.php';
require_once __DIR__ . '/../src/PaymentAlert.php';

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

check(PaymentReconcile::outcome(200, ['booking_ids' => [4]]) === 'confirmed', 'a booked order is confirmed');
check(PaymentReconcile::outcome(409, ['refund' => ['status' => 'queued']]) === 'refunded', 'an order whose slot was taken records a refund');
check(PaymentReconcile::outcome(402, ['message' => 'Payment not completed. Status: ACTIVE']) === 'open', 'an unpaid order is left alone');
check(PaymentReconcile::outcome(404, []) === 'confirmed', 'an order settled by the app meanwhile is not flagged');
check(PaymentReconcile::outcome(502, ['message' => 'Could not verify payment with Cashfree']) === 'unresolved', 'a gateway failure goes to support');
check(PaymentReconcile::outcome(503, ['message' => 'Payment fulfilment failed.']) === 'unresolved', 'a failed fulfilment goes to support');
check(PaymentReconcile::outcome(409, ['message' => 'Payment amount mismatch. Contact support.']) === 'unresolved', 'an amount mismatch goes to support');
check(PaymentReconcile::GRACE_MINUTES < 10, 'the server steps in before the ten-minute slot hold runs out');

$line = PaymentAlert::logLine('pb_5_abc', 'refund reservation failed', new RuntimeException('Deadlock found'));
check(str_contains($line, 'pb_5_abc') && str_contains($line, 'RuntimeException: Deadlock found'), 'the log line carries the order reference and the underlying error');
check(strlen(PaymentAlert::eventKey(str_repeat('x', 120), 'fulfilment_failed')) <= 80, 'the support notice key fits the column');
check(PaymentAlert::eventKey('pb_1', 'Refund Review 7!') === 'payment:refundreview7:pb_1', 'the notice key is stable for repeat checks');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
