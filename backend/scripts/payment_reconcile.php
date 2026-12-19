<?php
/**
 * Confirms paid orders that the app never confirmed, retries queued refunds,
 * and tells support (admins' in-app inbox and the server log) about anything
 * that still needs a person.
 *
 * Run every 5 minutes from the server's cron (command line only), for example:
 *   0-59/5 * * * * php /path/to/backend/scripts/payment_reconcile.php
 *
 * Safe to run often and alongside the app: each order is confirmed at most once,
 * each refund keeps its idempotency key, and each support notice is sent once.
 * Does nothing with the gateway in demo mode.
 */
if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit('Command line only.');
}

require_once __DIR__ . '/../config/env.php';
require_once __DIR__ . '/../config/database.php';
require_once __DIR__ . '/../src/Controllers/PaymentController.php';
require_once __DIR__ . '/../src/PaymentReconcile.php';
require_once __DIR__ . '/../src/PaymentAlert.php';
require_once __DIR__ . '/../src/RefundService.php';

$db = Database::getConnection();
$controller = new PaymentController();
$counts = ['confirmed' => 0, 'refunded' => 0, 'open' => 0, 'unresolved' => 0];

if ($controller->gatewayConfigured()) {
    foreach (PaymentReconcile::candidates($db) as $orderId) {
        try {
            $result = $controller->settle((string)$orderId, null);
        } catch (Throwable $e) {
            $result = ['http' => 500, 'json' => ['message' => $e->getMessage()]];
        }
        $outcome = PaymentReconcile::outcome((int)$result['http'], $result['json']);
        $counts[$outcome]++;
        if ($outcome === 'unresolved') {
            PaymentAlert::raise($db, (string)$orderId, 'unresolved', 'still not confirmed by the server (' . $result['http'] . ': ' . ($result['json']['message'] ?? 'no message') . '). Check it in the Cashfree dashboard.');
        }
    }
} else {
    echo "Cashfree is not configured (demo mode): no gateway orders checked.\n";
}

$refundsRun = 0;
try {
    $refundsRun = (new RefundService($db))->run(50);
} catch (Throwable $e) {
    error_log('[payment] refund outbox run failed: ' . $e->getMessage());
}

$review = 0;
foreach (PaymentReconcile::refundsNeedingReview($db) as $refund) {
    $review++;
    PaymentAlert::raise($db, (string)$refund['cf_order_id'], 'refund_review_' . $refund['id'], 'refund ' . $refund['refund_id'] . ' of INR ' . number_format($refund['amount_paise'] / 100, 2, '.', '') . ' needs review (' . ($refund['error_code'] ?: 'manual review') . ').', null, false);
}

printf(
    "orders confirmed=%d refunded=%d still_open=%d unresolved=%d | refunds processed=%d | refunds needing review=%d\n",
    $counts['confirmed'], $counts['refunded'], $counts['open'], $counts['unresolved'], $refundsRun, $review
);
