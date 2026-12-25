<?php

/**
 * Server-side recovery for paid orders whose app never confirmed them (phone off,
 * app closed, network lost after paying). scripts/payment_reconcile.php runs this
 * from cron; PaymentController::settle() does the actual confirm-or-refund, so an
 * order is confirmed at most once whether the app or the server gets there first.
 */
final class PaymentReconcile
{
    /** Wait this long after an order is created before the server steps in. */
    public const GRACE_MINUTES = 3;
    /** Cashfree checkout links do not outlive this; older open orders are not chased. */
    public const MAX_AGE_HOURS = 72;
    public const BATCH = 100;
    /** Every kind of order the gateway takes money for. A new payment type must be added here too. */
    public const TYPES = ['booking', 'subscription', 'tournament', 'balance'];

    /**
     * What one settle() answer means for the reconciler.
     * confirmed: delivered; refunded: a refund was recorded instead; open: not paid yet;
     * unresolved: paid or unknown and still not settled, so support must look.
     */
    public static function outcome(int $http, array $json): string
    {
        if ($http === 200) return 'confirmed';
        if ($http === 402) return 'open';
        if ($http === 409 && isset($json['refund'])) return 'refunded';
        if ($http === 404) return 'confirmed'; // settled by someone else between the scan and the lock
        return 'unresolved';
    }

    /** Orders worth asking Cashfree about: real gateway orders still open after the grace period. */
    public static function candidates(PDO $db): array
    {
        $types = "'" . implode("', '", self::TYPES) . "'";
        $stmt = $db->prepare("
            SELECT cf_order_id FROM payments
            WHERE status = 'created' AND type IN ($types)
              AND cf_order_id LIKE 'pb\\_%'
              AND created_at < NOW() - INTERVAL " . self::GRACE_MINUTES . " MINUTE
              AND created_at > NOW() - INTERVAL " . self::MAX_AGE_HOURS . " HOUR
            ORDER BY id LIMIT " . self::BATCH
        );
        $stmt->execute();
        return $stmt->fetchAll(PDO::FETCH_COLUMN);
    }

    /** Refunds waiting on a person (approval, mismatch, retry limit), for the support notice. */
    public static function refundsNeedingReview(PDO $db): array
    {
        return $db->query("
            SELECT r.id, r.refund_id, r.error_code, r.amount_paise, p.cf_order_id
            FROM refund_requests r JOIN payments p ON p.id = r.payment_id
            WHERE r.status = 'manual_review'
            ORDER BY r.id DESC LIMIT 200
        ")->fetchAll(PDO::FETCH_ASSOC);
    }
}
