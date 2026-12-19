<?php

// BUG-003: add-ons that sold out before payment landed are refunded at payment time.
// The booking's stored terms must drop them, or a later cancellation refunds them again
// and the refund cap rejects the cancellation.
require_once __DIR__ . '/../src/CommerceCheckout.php';
require_once __DIR__ . '/../src/RefundService.php';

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

$policy = CommerceSettings::defaults();
// Court 600 + racket 100 = 700, no fee, no tax.
$slot = ['version' => 1, 'policy' => $policy, 'price' => [
    'venue' => ['base' => 70000, 'tax' => 0, 'total' => 70000],
    'fee' => ['base' => 0, 'tax' => 0, 'total' => 0],
    'total' => 70000,
]];

$adjusted = CommerceCheckout::withoutRefundedPart($slot, 10000, 0, 'addons_sold_out');
check($adjusted['price']['venue']['total'] === 60000 && $adjusted['price']['total'] === 60000, 'the stored price drops the refunded racket');
check($adjusted['refunded_at_payment'] === [['reason' => 'addons_sold_out', 'venue' => 10000, 'fee' => 0]], 'the snapshot records what was refunded at payment');
check($adjusted['policy'] === $policy, 'the cancellation terms are kept');

$taxed = ['price' => [
    'venue' => ['base' => 10000, 'tax' => 1800, 'total' => 11800],
    'fee' => ['base' => 1000, 'tax' => 180, 'total' => 1180],
    'total' => 12980,
]];
$cut = CommerceCheckout::withoutRefundedPart($taxed, 5900, 590, 'addons_sold_out');
check($cut['price']['venue'] === ['base' => 5000, 'tax' => 900, 'total' => 5900], 'venue tax shrinks with the venue total');
check($cut['price']['fee'] === ['base' => 500, 'tax' => 90, 'total' => 590], 'fee tax shrinks with the fee total');
check($cut['price']['total'] === 6490, 'the total is the sum of the parts');
$floor = CommerceCheckout::withoutRefundedPart($slot, 90000, 0, 'addons_sold_out');
check($floor['price']['venue']['total'] === 0, 'a stored price never goes below zero');

// End to end against the refund outbox (SQLite stands in for MySQL).
$db = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
$db->exec("CREATE TABLE config (`key` TEXT PRIMARY KEY, `value` TEXT)");
$db->exec("CREATE TABLE payments (id INTEGER PRIMARY KEY, user_id INT, cf_order_id TEXT, cf_payment_id TEXT, amount REAL, status TEXT, commerce_snapshot TEXT)");
$db->exec("CREATE TABLE refund_requests (id INTEGER PRIMARY KEY AUTOINCREMENT, request_key TEXT UNIQUE, payment_id INT, booking_id INT, reason TEXT, amount_paise INT, venue_paise INT, fee_paise INT, vendor_paise INT DEFAULT 0, refund_id TEXT UNIQUE, idempotency_key TEXT UNIQUE, request_body TEXT, environment TEXT, status TEXT, provider_status TEXT, cf_refund_id TEXT, bank_reference TEXT, error_code TEXT, attempts INT DEFAULT 0, polls INT DEFAULT 0, next_attempt_at TEXT, lease_token TEXT, lease_until TEXT, requested_by INT, created_at TEXT, updated_at TEXT)");
$db->exec("CREATE TABLE refund_events (id INTEGER PRIMARY KEY AUTOINCREMENT, refund_request_id INT, status TEXT, source TEXT, detail TEXT, created_at TEXT)");
$order = $slot;
$order['slots'] = [$slot];
$order['gateway'] = ['mode' => 'demo', 'environment' => 'sandbox', 'splits' => []];
$db->prepare("INSERT INTO payments (id, user_id, cf_order_id, amount, status, commerce_snapshot) VALUES (1, 5, 'demo_5_x', 700, 'paid', ?)")->execute([json_encode($order)]);

$service = new RefundService($db);
$db->beginTransaction();
$kit = $service->enqueue(1, null, 'fulfilment:1', 'unfulfilled_slots', 10000, 0, 5);
$db->commit();
check((int)$kit['amount_paise'] === 10000, 'the sold-out racket is refunded at payment');

$early = 48.0; // hours before play: a full refund under the default terms
$before = CommerceSettings::refund($slot, $early, false);
$db->beginTransaction();
$rejected = false;
try { $service->enqueue(1, 7, 'cancel:7', 'cancellation', $before['venue'], $before['fee'], 5); }
catch (LogicException $e) { $rejected = $e->getMessage() === 'Refund exceeds original payment components'; }
$db->rollBack();
check($before['total'] === 70000 && $rejected, 'with the old terms the cancellation would count the racket again and be refused');

$after = CommerceSettings::refund($adjusted, $early, false);
$db->beginTransaction();
$cancel = $service->enqueue(1, 7, 'cancel:7', 'cancellation', $after['venue'], $after['fee'], 5);
$db->commit();
check($after['total'] === 60000 && (int)$cancel['amount_paise'] === 60000, 'with the adjusted terms the remaining refund is 600 and the cancellation goes through');
$sum = (int)$db->query('SELECT SUM(amount_paise) FROM refund_requests WHERE payment_id = 1')->fetchColumn();
check($sum === 70000, 'the player gets back exactly what they paid, once');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
