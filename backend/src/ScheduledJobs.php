<?php

require_once __DIR__ . '/Enquiry.php';
require_once __DIR__ . '/DayBookingMoney.php';
require_once __DIR__ . '/ServiceBooking.php';
require_once __DIR__ . '/Appointment.php';
require_once __DIR__ . '/Visit.php';
require_once __DIR__ . '/ClassBatch.php';
require_once __DIR__ . '/LicenceCheck.php';
require_once __DIR__ . '/Reminders.php';
require_once __DIR__ . '/MembershipCare.php';
require_once __DIR__ . '/Notify.php';
require_once __DIR__ . '/MemberImport.php';
require_once __DIR__ . '/Controllers/PaymentController.php';
require_once __DIR__ . '/PaymentReconcile.php';
require_once __DIR__ . '/PaymentAlert.php';
require_once __DIR__ . '/RefundService.php';

/**
 * The server's scheduled work: reminders, expiring quotes, membership renewals and payment
 * checks. The scripts in backend/scripts run it from a cron; without one, Jobs::tick() runs it
 * from the API itself, after a request has been answered. Every message has an event key and
 * is sent once, so running it more often, or both ways, never sends a message twice.
 */
final class ScheduledJobs
{
    /** Quotes, balances, the day before, appointments, visits, class fees, licences and bookings. */
    public static function reminders(PDO $db, string $now): array
    {
        $counts = ['expired' => 0, 'expiring' => 0, 'balance' => 0];

        $stmt = $db->query("SELECT e.*, c.name AS place, c.owner_id FROM hall_enquiries e JOIN courts c ON c.id = e.court_id WHERE e.status IN ('new', 'quoted')");
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $e) {
            $why = Enquiry::expiry($e, $now);
            if ($why !== null) {
                $upd = $db->prepare("UPDATE hall_enquiries SET status = 'expired' WHERE id = ? AND status = ?");
                $upd->execute([(int)$e['id'], $e['status']]);
                if (!$upd->rowCount()) continue;
                Enquiry::release($db, $e['hold_key'], $now);
                $body = $why === 'quote'
                    ? 'The quote for your ' . $e['event_type'] . ' ran out and the dates are free again. Ask ' . $e['place'] . ' for a new one.'
                    : $e['place'] . ' did not reply to your ' . $e['event_type'] . ' enquiry. Try another place, or call them.';
                Notify::once($db, (int)$e['user_id'], 'enquiry', $why === 'quote' ? 'Quote expired' : 'No reply yet', $body, (int)$e['court_id'], "enquiry-expired:{$e['id']}", ['enquiry_id' => (string)$e['id']]);
                $counts['expired']++;
            } elseif (Enquiry::expiringSoon($e, $now)) {
                $sent = Notify::once($db, (int)$e['user_id'], 'enquiry', 'Your quote ends soon',
                    'Pay the advance by ' . date('g:i A, D j M', strtotime($e['quote_expires_at'])) . ' to keep the dates at ' . $e['place'] . '.',
                    (int)$e['court_id'], "quote-expiring:{$e['id']}:{$e['quote_expires_at']}", ['enquiry_id' => (string)$e['id']]);
                if ($sent) $counts['expiring']++;
            }
        }

        // Orders paid in the app ("p…") remind the player; diary entries ("d…") have no player
        // account, so only the venue hears about them, when overdue.
        $stmt = $db->query("SELECT i.*, p.user_id FROM booking_installments i
            LEFT JOIN payments p ON i.booking_group LIKE 'p%' AND p.id = CAST(SUBSTRING(i.booking_group, 2) AS UNSIGNED)
            WHERE i.kind = 'balance' AND i.status = 'due' AND i.due_at IS NOT NULL");
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $i) {
            $which = Enquiry::balanceReminder((string)$i['due_at'], $now);
            if ($which === null || ($i['user_id'] === null && $which !== 'overdue')) continue;
            $paymentId = (int)DayBookingMoney::paymentOf((string)$i['booking_group']);
            $b = $db->prepare("SELECT b.court_id, MIN(b.start_time) AS first_start, c.name, c.owner_id, MAX(b.guest_name) AS guest FROM bookings b JOIN courts c ON c.id = b.court_id
                WHERE b.booking_group = ? AND b.status = 'confirmed' GROUP BY b.court_id, c.name, c.owner_id");
            $b->execute([(string)$i['booking_group']]);
            $booking = $b->fetch(PDO::FETCH_ASSOC);
            if (!$booking) continue;
            $amount = '₹' . number_format((int)$i['amount_paise'] / 100);
            $event = date('D j M', strtotime($booking['first_start']));
            $data = ['installment_id' => (string)$i['id']] + ($paymentId ? ['payment_id' => (string)$paymentId] : []);
            $who = $booking['guest'] ? " ({$booking['guest']})" : '';
            $sent = $which === 'overdue'
                ? Notify::once($db, (int)$booking['owner_id'], 'balance', 'Balance not received', "$amount for the booking on $event$who was due yesterday. Record it if it was paid at the venue.", (int)$booking['court_id'], "balance-$which:{$i['id']}", $data)
                : Notify::once($db, (int)$i['user_id'], 'balance', $which === 'due-0' ? 'Balance due today' : 'Balance due in 3 days', "$amount for {$booking['name']} on $event is due " . ($which === 'due-0' ? 'today' : 'on ' . date('D j M', strtotime($i['due_at']))) . '.', (int)$booking['court_id'], "balance-$which:{$i['id']}", $data);
            if ($sent) $counts['balance']++;
        }

        // The day before an app booking's first session: one note to the player, with any balance still due.
        $tomorrow = date('Y-m-d', strtotime(substr($now, 0, 10) . ' +1 day'));
        $stmt = $db->prepare("SELECT b.booking_group, b.payment_id, b.user_id, b.court_id, c.name, c.category, MIN(b.start_time) AS first_start, MAX(b.event_type) AS event_type,
                MAX(e.venue_court_id) AS venue_court_id, MAX(e.venue_text) AS venue_text
            FROM bookings b JOIN courts c ON c.id = b.court_id LEFT JOIN hall_enquiries e ON e.id = b.enquiry_id
            WHERE b.type = 'day' AND b.status = 'confirmed' AND b.booking_group LIKE 'p%' AND b.payment_id IS NOT NULL
            GROUP BY b.booking_group, b.payment_id, b.user_id, b.court_id, c.name, c.category
            HAVING DATE(MIN(b.start_time)) = ?");
        $stmt->execute([$tomorrow]);
        $counts['tomorrow'] = 0;
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $b) {
            $due = $db->prepare("SELECT amount_paise FROM booking_installments WHERE booking_group = ? AND kind = 'balance' AND status = 'due'");
            $due->execute([(string)$b['booking_group']]);
            $owed = (int)$due->fetchColumn();
            $at = date('g:i A', strtotime($b['first_start']));
            if (ServiceBooking::isService($b['category'])) {
                // A service comes to the family's venue: "Sri Lakshmi Caterers for your Wedding, 6:00 AM tomorrow at Sri Murugan Mahal."
                $where = ServiceBooking::venueLine($db, $b);
                $body = $b['name'] . ($b['event_type'] ? ' for your ' . $b['event_type'] : '') . ", $at tomorrow" . ($where ? " at $where." : '.');
            } else {
                $what = $b['event_type'] ? $b['event_type'] . ' at ' . $b['name'] : 'Your booking at ' . $b['name'];
                $body = "$what starts $at tomorrow.";
            }
            if ($owed > 0) $body .= ' ₹' . number_format($owed / 100) . ' balance is still due.';
            $sent = Notify::once($db, (int)$b['user_id'], 'balance', 'Your booking is tomorrow', $body, (int)$b['court_id'],
                "day-tomorrow:{$b['booking_group']}", ['payment_id' => (string)$b['payment_id']]);
            if ($sent) $counts['tomorrow']++;
        }

        $counts['appointment'] = Appointment::reminders($db, $now);
        $counts['visit'] = Visit::reminders($db, $now);
        $counts['visit_repeat'] = VisitCare::reminders($db, $now);
        $counts['class_fee'] = ClassBatch::reminders($db, $now);
        $counts['licence'] = LicenceCheck::reminders($db, substr($now, 0, 10));
        $counts['booking'] = Reminders::bookings($db, $now);
        $counts['prep'] = Reminders::prep($db, $now);
        $counts['owner_day'] = Reminders::ownerDay($db, $now);
        $counts['owner_marks'] = Reminders::ownerMarks($db, $now);
        // Watches whose day has passed are over.
        SlotWatch::expire($db, $now);
        return $counts;
    }

    /** Renewal reminders for members: 3 days before a membership ends and on its last day. */
    public static function memberships(PDO $db, string $today): int
    {
        MemberCheckIn::ensureSchema($db);
        $soon = (new DateTimeImmutable($today))->modify('+2 days')->format('Y-m-d');

        $stmt = $db->prepare("
            SELECT us.id, us.user_id, us.court_id, us.end_date, c.name AS venue_name
            FROM user_subscriptions us
            JOIN courts c ON c.id = us.court_id
            JOIN users u ON u.id = us.user_id
            WHERE us.status = 'active' AND us.end_date IN (?, ?)
              AND " . MemberImport::REMINDER_FILTER . "
        ");
        $stmt->execute([$today, $soon]);
        $sent = 0;
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $sub) {
            $end = substr((string)$sub['end_date'], 0, 10);
            if (!MembershipCare::autoReminderDue($end, $today)) {
                continue;
            }
            $msg = MembershipCare::reminder((string)$sub['venue_name'], $end, $today);
            $key = "renew:{$sub['id']}:$end:" . MemberCheckIn::daysLeft($end, $today);
            if (Notify::once($db, (int)$sub['user_id'], 'membership', $msg['title'], $msg['body'], (int)$sub['court_id'], $key, ['subscription_id' => (string)$sub['id']])) {
                $sent++;
            }
        }
        return $sent;
    }

    /** Gateway orders still open, the refund outbox, and refunds a person must look at. */
    public static function payments(PDO $db): array
    {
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
            $counts['demo'] = 1; // Cashfree is not configured: no gateway orders to check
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
        return $counts + ['refunds_run' => $refundsRun, 'refunds_review' => $review];
    }
}
