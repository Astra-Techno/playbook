<?php

/**
 * Answer for a repeat POST /payments/verify on an order already settled.
 * The app retries verify after a timeout; the first call may have booked already.
 * A retry gets the same answer as the first call: the same bookings, the same
 * skipped slots and the same refund.
 */
class PaymentReplay
{
    /**
     * @param array{type:string, status:string} $payment
     * @param list<int> $bookingIds bookings created by this payment
     * @param array{skipped?:list<string>, refund?:?array, registration?:?array} $context
     *        skipped: what the first call could not book (see skipped());
     *        refund: RefundService::publicStatus() of the order's fulfilment refund;
     *        registration: tournament entry row (id, state) for a tournament payment
     * @return array{http:int, json:array<string,mixed>}|null null when there is nothing to replay
     */
    public static function reply(array $payment, array $bookingIds, array $context = []): ?array
    {
        $type = (string)$payment['type'];
        $status = (string)$payment['status'];
        $refund = $context['refund'] ?? null;
        if ($type === 'booking' && $status === 'paid' && $bookingIds) {
            return ['http' => 200, 'json' => [
                'message' => count($bookingIds) . ' slot(s) booked!',
                'booking_ids' => $bookingIds,
                'skipped' => array_values($context['skipped'] ?? []),
                'refund' => $refund,
            ]];
        }
        if ($type === 'booking' && $status === 'refund_pending') {
            return ['http' => 409, 'json' => ['message' => 'Selected slots could not be booked. Refund has been recorded.', 'refund' => $refund ?? ['status' => 'manual_review']]];
        }
        if ($type === 'balance' && $status === 'paid') {
            return ['http' => 200, 'json' => ['message' => 'Balance paid.', 'installment_id' => (int)($payment['reference_id'] ?? 0)]];
        }
        if ($type === 'balance' && $status === 'refund_pending') {
            return ['http' => 409, 'json' => ['message' => 'This balance was already settled, so the payment will be refunded.', 'refund' => $refund ?? ['status' => 'manual_review']]];
        }
        if ($type === 'subscription' && $status === 'paid') {
            return ['http' => 200, 'json' => ['message' => 'Subscription activated!']];
        }
        if ($type === 'subscription' && $status === 'refund_pending') {
            return ['http' => 409, 'json' => ['message' => 'Subscription activation failed. Refund has been recorded.', 'refund' => $refund ?? ['status' => 'manual_review']]];
        }
        $entry = $context['registration'] ?? null;
        if ($type === 'tournament' && $status === 'paid' && $entry && in_array($entry['state'] ?? '', ['confirmed', 'pending_approval'], true)) {
            $message = $entry['state'] === 'pending_approval'
                ? 'Payment received. The organizer still needs to approve the entry.'
                : 'Entry confirmed.';
            return ['http' => 200, 'json' => ['message' => $message, 'registration_id' => (int)$entry['id'], 'state' => $entry['state']]];
        }
        if ($type === 'tournament' && $status === 'refund_pending') {
            return ['http' => 409, 'json' => ['message' => 'This entry could not be confirmed. Refund has been recorded.', 'refund' => $refund ?? ['status' => 'manual_review']]];
        }
        return null;
    }

    /**
     * What the first verify could not book, rebuilt from what it saved:
     * each paid slot start without a booking, and the add-ons when they were
     * paid for but never reserved. Members-only refusals show as their start time.
     *
     * @param list<string> $paidStarts start_time of each slot in the order
     * @param list<string> $bookedStarts start_time of each booking the order made
     */
    public static function skipped(array $paidStarts, array $bookedStarts, bool $addonsPaid, bool $addonsReserved): array
    {
        $left = array_count_values(array_map('strval', $bookedStarts));
        $skipped = [];
        foreach ($paidStarts as $start) {
            $start = (string)$start;
            if (($left[$start] ?? 0) > 0) {
                $left[$start]--;
                continue;
            }
            $skipped[] = $start;
        }
        // Add-ons ride on the first slot; when that slot was not booked they were refunded with it.
        $firstBooked = $paidStarts && in_array((string)$paidStarts[0], array_map('strval', $bookedStarts), true);
        if ($addonsPaid && !$addonsReserved && $firstBooked) {
            $skipped[] = 'add-ons (sold out, refunded)';
        }
        return $skipped;
    }
}
