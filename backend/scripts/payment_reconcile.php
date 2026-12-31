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
require_once __DIR__ . '/../src/ScheduledJobs.php';

$db = Database::getConnection();
$c = ScheduledJobs::payments($db);
if (!empty($c['demo'])) echo "Cashfree is not configured (demo mode): no gateway orders checked.\n";
printf(
    "orders confirmed=%d refunded=%d still_open=%d unresolved=%d | refunds processed=%d | refunds needing review=%d\n",
    $c['confirmed'], $c['refunded'], $c['open'], $c['unresolved'], $c['refunds_run'], $c['refunds_review']
);
