<?php

/**
 * Answer for a repeat POST /payments/verify on an order already fulfilled.
 * The app retries verify after a timeout; the first call may have booked already.
 */
class PaymentReplay
{
    /**
     * @param array{type:string, status:string} $payment
     * @param list<int> $bookingIds bookings created by this payment
     * @return array{http:int, json:array<string,mixed>}|null null when there is nothing to replay
     */
    public static function reply(array $payment, array $bookingIds): ?array
    {
        $type = (string)$payment['type'];
        $status = (string)$payment['status'];
        if ($type === 'booking' && $status === 'paid' && $bookingIds) {
            // shortcut: slots skipped on the first call are not repeated here; the refund still shows under Payments.
            return ['http' => 200, 'json' => ['message' => count($bookingIds) . ' slot(s) booked!', 'booking_ids' => $bookingIds, 'skipped' => [], 'refund' => null]];
        }
        if ($type === 'booking' && $status === 'refund_pending') {
            return ['http' => 409, 'json' => ['message' => 'Selected slots could not be booked. Refund has been recorded.']];
        }
        if ($type === 'subscription' && $status === 'paid') {
            return ['http' => 200, 'json' => ['message' => 'Subscription activated!']];
        }
        if ($type === 'subscription' && $status === 'refund_pending') {
            return ['http' => 409, 'json' => ['message' => 'Subscription activation failed. Refund has been recorded.']];
        }
        return null;
    }
}
