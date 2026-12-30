<?php
/**
 * Places booked by the session (day booking PR 4). Run every hour from the server's cron
 * (command line only), next to payment_reconcile.php and membership_reminders.php:
 *   15 * * * * php /path/to/backend/scripts/day_booking_reminders.php
 *
 * - Quotes past their time, and enquiries unanswered for 14 days, close as 'expired'
 *   (a quote's hold already stops blocking at its end; this releases it and tells the player).
 * - A quote ending within 6 hours: one reminder to the player.
 * - Balances: the player is reminded 3 days before and on the due day; the venue the day after.
 * - Appointments (salons, garages): one reminder about two hours before.
 * - Licences: the owner 30 and 7 days before one ends, and on the day it has run out.
 * - Sports bookings: the customer, as long before as they chose (2 hours unless they changed it).
 * Safe to run more than once: every message has an event key and is sent once.
 */
if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit('Command line only.');
}

require_once __DIR__ . '/../config/env.php';
require_once __DIR__ . '/../config/database.php';
require_once __DIR__ . '/../src/Enquiry.php';
require_once __DIR__ . '/../src/DayBookingMoney.php';
require_once __DIR__ . '/../src/ServiceBooking.php';
require_once __DIR__ . '/../src/Appointment.php';
require_once __DIR__ . '/../src/Visit.php';
require_once __DIR__ . '/../src/ClassBatch.php';
require_once __DIR__ . '/../src/LicenceCheck.php';
require_once __DIR__ . '/../src/Reminders.php';

$db = Database::getConnection();
$now = DayBooking::now();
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
// Watches whose day has passed are over.
SlotWatch::expire($db, $now);

echo date('c') . ' day booking: ' . json_encode($counts) . "\n";
