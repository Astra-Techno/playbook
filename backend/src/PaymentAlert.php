<?php

require_once __DIR__ . '/Notify.php';

/**
 * Tells support about a payment that needs a person: it writes the server log
 * and sends every admin one in-app notice per order and problem.
 * It never throws, because it runs on error paths.
 */
final class PaymentAlert
{
    /** One line for the server log, with the order reference and the underlying error. */
    public static function logLine(string $orderId, string $problem, ?Throwable $error = null): string
    {
        $line = '[payment] order ' . $orderId . ': ' . $problem;
        if ($error) {
            $line .= ' | ' . get_class($error) . ': ' . $error->getMessage() . ' at ' . basename($error->getFile()) . ':' . $error->getLine();
        }
        return $line;
    }

    /** Event key for Notify::once (fits user_notifications.event_key, 80 chars). */
    public static function eventKey(string $orderId, string $kind): string
    {
        return substr('payment:' . preg_replace('/[^a-z0-9_]/', '', strtolower($kind)) . ':' . $orderId, 0, 80);
    }

    /**
     * @param bool $logEveryTime false for checks that repeat (the reconciler): the server log
     *        then gets a line only when the notice is new.
     */
    public static function raise(PDO $db, string $orderId, string $kind, string $problem, ?Throwable $error = null, bool $logEveryTime = true): void
    {
        $line = self::logLine($orderId, $problem, $error);
        if ($logEveryTime) error_log($line);
        try {
            if ($db->inTransaction()) {
                if (!$logEveryTime) error_log($line);
                return; // Never write a notice into a transaction that may be rolled back.
            }
            $admins = $db->query("SELECT id FROM users WHERE role = 'admin'")->fetchAll(PDO::FETCH_COLUMN);
            $new = false;
            foreach ($admins as $adminId) {
                $new = Notify::once($db, (int)$adminId, 'payment_alert', 'Payment needs support', "Order $orderId: $problem", null, self::eventKey($orderId, $kind), ['order_id' => $orderId, 'app' => 'all']) || $new;
            }
            if (!$logEveryTime && ($new || !$admins)) error_log($line);
        } catch (Throwable $ignored) {
            error_log(self::logLine($orderId, 'support notice could not be saved', $ignored));
        }
    }
}
