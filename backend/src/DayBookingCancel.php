<?php

require_once __DIR__ . '/DayBookingMoney.php';
require_once __DIR__ . '/CommerceSettings.php';
require_once __DIR__ . '/RefundService.php';

/**
 * Cancelling a hall booking cancels every session the order booked (both days of a
 * wedding), with one refund worked out from the first session's notice:
 * - the advance, by the booking's own cancellation terms
 * - the balance, if it was paid online, by the same percentage
 * - a balance paid at the venue is the venue's to return; the reply says so
 * - a venue cancellation refunds everything paid online
 */
final class DayBookingCancel
{
    /** @return array{http:int, json:array<string,mixed>, cancelled?:int} */
    public static function run(PDO $db, array $booking, int $actorId, bool $venueCancelled): array
    {
        $paymentId = (int)$booking['payment_id'];
        $group = DayBookingMoney::group($paymentId);
        $queue = [];
        $db->beginTransaction();
        try {
            $stmt = $db->prepare("SELECT * FROM bookings WHERE payment_id = ? AND status <> 'cancelled' ORDER BY start_time FOR UPDATE");
            $stmt->execute([$paymentId]);
            $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
            if (!$rows) {
                $db->rollBack();
                return ['http' => 409, 'json' => ['message' => 'Booking already cancelled']];
            }
            $terms = DayBookingMoney::combine(array_map(fn($r) => json_decode($r['commerce_snapshot'] ?? 'null', true), $rows));
            $policy = $terms['policy'] ?? CommerceSettings::load($db, (int)$booking['court_id']);
            if (!$venueCancelled && !$policy['cancellation.enabled']) {
                $db->rollBack();
                return ['http' => 422, 'json' => ['message' => 'Customer cancellation is disabled for this booking']];
            }
            $stmt = $db->prepare("SELECT * FROM booking_installments WHERE booking_group = ? AND kind = 'balance' FOR UPDATE");
            $stmt->execute([$group]);
            $balance = $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
            $paidOnline = $balance && $balance['status'] === 'paid' && !empty($balance['payment_id']) ? (int)$balance['amount_paise'] : 0;
            $paidAtVenue = $balance && $balance['status'] === 'paid' && empty($balance['payment_id']) ? (int)$balance['amount_paise'] : 0;

            $hours = (strtotime($rows[0]['start_time']) - time()) / 3600;
            $refund = $terms ? DayBookingMoney::refund($terms, $paidOnline, $hours, $venueCancelled) : null;

            $db->prepare("UPDATE bookings SET status = 'cancelled' WHERE payment_id = ? AND status <> 'cancelled'")->execute([$paymentId]);
            if ($balance && $balance['status'] === 'due') {
                $db->prepare("UPDATE booking_installments SET status = 'cancelled' WHERE id = ?")->execute([(int)$balance['id']]);
            }

            $refundId = null;
            $advanceRequest = null;
            if ($refund === null || $refund['total'] > 0) {
                $breakdown = $refund ?? ['note' => 'No stored terms: review the payment manually'];
                $breakdown['group'] = $group;
                $breakdown['sessions'] = count($rows);
                if ($paidAtVenue > 0) $breakdown['balance_paid_at_venue'] = $paidAtVenue;
                $db->prepare('INSERT INTO booking_refunds (booking_id, amount_paise, breakdown, requested_by) VALUES (?, ?, ?, ?)')
                    ->execute([(int)$booking['id'], $refund['total'] ?? 0, json_encode($breakdown), $actorId]);
                $refundId = (int)$db->lastInsertId();
                $service = new RefundService($db);
                if ($refund && $refund['advance']['venue'] + $refund['advance']['fee'] > 0) {
                    $advanceRequest = $service->enqueueLeft($paymentId, (int)$booking['id'], 'cancel:' . $group, 'cancellation', $refund['advance']['venue'], $refund['advance']['fee'], $actorId);
                    if ($advanceRequest) {
                        $queue[] = $advanceRequest;
                        $db->prepare('UPDATE booking_refunds SET refund_request_id = ? WHERE id = ?')->execute([$advanceRequest['id'], $refundId]);
                    }
                }
                if ($refund && $refund['balance'] > 0) {
                    $balanceRequest = $service->enqueueLeft((int)$balance['payment_id'], (int)$booking['id'], 'cancel-balance:' . $group, 'cancellation', $refund['balance'], 0, $actorId);
                    if ($balanceRequest) $queue[] = $balanceRequest;
                }
                if ($refund && !$queue && $refund['total'] > 0) { // refunded in full already: nothing waits for review
                    $db->prepare('DELETE FROM booking_refunds WHERE id = ?')->execute([$refundId]);
                    $refundId = null;
                }
            }
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        }
        // A network failure cannot undo the committed cancellation; the reconcile script retries.
        foreach ($queue as $i => $request) {
            if ($request['status'] !== 'queued') continue;
            try { $queue[$i] = (new RefundService($db))->process((int)$request['id']); } catch (Throwable $e) { /* stays queued */ }
        }
        $status = $queue ? RefundService::publicStatus($queue[0]) : ['id' => $refundId, 'status' => $refundId ? 'manual_review' : 'not_due', 'amount' => $refund ? $refund['total'] / 100 : null];
        // What is refunded now: less than the terms say when part was refunded before.
        $status['amount'] = $queue ? array_sum(array_map(fn($r) => (int)$r['amount_paise'], $queue)) / 100 : ($refund && $refundId ? $refund['total'] / 100 : ($status['amount'] ?? null));
        $status['percent'] = $refund['percent'] ?? null;
        $status['expected_business_days'] = $policy['refund.expected_days'];
        $count = count($rows);
        require_once __DIR__ . '/ServiceBooking.php';
        $stmt = $db->prepare('SELECT category FROM courts WHERE id = ?');
        $stmt->execute([(int)$booking['court_id']]);
        $unit = ServiceBooking::isService($stmt->fetchColumn() ?: null) ? 'dates' : 'sessions';
        $message = $count > 1 ? "Booking cancelled ($count $unit)." : 'Booking cancelled.';
        if ($refundId) $message .= ' Refund status: ' . str_replace('_', ' ', $status['status']) . '.';
        if ($paidAtVenue > 0) $message .= ' A balance paid at the venue is returned by the venue.';
        return ['http' => 200, 'json' => ['message' => $message, 'refund' => $status, 'cancelled' => $count], 'cancelled' => $count];
    }
}
