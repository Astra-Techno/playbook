<?php
/**
 * Daily renewal reminders for members: 3 days before a membership ends and on its last day.
 * Run once a day from the server's cron (command line only), for example at 9 AM:
 *   0 9 * * * php /path/to/backend/scripts/membership_reminders.php
 * Safe to run more than once a day: each reminder has a unique event key.
 */
if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit('Command line only.');
}

require_once __DIR__ . '/../config/env.php';
require_once __DIR__ . '/../config/database.php';
require_once __DIR__ . '/../src/ScheduledJobs.php';

$db = Database::getConnection();
$today = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d');
echo 'Membership reminders sent: ' . ScheduledJobs::memberships($db, $today) . "\n";
