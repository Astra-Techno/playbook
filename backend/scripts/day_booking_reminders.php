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
require_once __DIR__ . '/../src/ScheduledJobs.php';

// The work itself is in ScheduledJobs::reminders(); without a cron, the API runs it (Jobs::tick).
$db = Database::getConnection();
$counts = ScheduledJobs::reminders($db, DayBooking::now());
echo date('c') . ' day booking: ' . json_encode($counts) . "\n";
