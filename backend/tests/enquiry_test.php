<?php

require_once __DIR__ . '/../src/Enquiry.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

// ── What can happen in each state ──────────────────────────────────────────
check(Enquiry::can('new', 'quote') && Enquiry::can('quoted', 'quote'), 'the venue can quote a new enquiry, and send a new quote over an old one');
check(!Enquiry::can('new', 'pay') && Enquiry::can('quoted', 'pay'), 'only a quoted enquiry can be paid');
check(Enquiry::can('new', 'withdraw') && Enquiry::can('quoted', 'decline'), 'either side can close an open enquiry');
foreach (['booked', 'declined', 'expired', 'withdrawn'] as $done) {
    check(!Enquiry::can($done, 'quote') && !Enquiry::can($done, 'pay') && !Enquiry::can($done, 'withdraw') && !Enquiry::open($done), "a $done enquiry is closed");
}

// ── Expiry ─────────────────────────────────────────────────────────────────
$now = '2027-01-10 12:00:00';
check(Enquiry::expiry(['status' => 'quoted', 'quote_expires_at' => '2027-01-10 11:59:59', 'created_at' => '2027-01-09 10:00:00'], $now) === 'quote', 'a quote past its time expires');
check(Enquiry::expiry(['status' => 'quoted', 'quote_expires_at' => '2027-01-10 12:00:01', 'created_at' => '2026-12-01 10:00:00'], $now) === null, 'a live quote stays, however old the enquiry');
check(Enquiry::expiry(['status' => 'new', 'quote_expires_at' => null, 'created_at' => '2026-12-27 12:00:00'], $now) === 'unanswered', 'an enquiry unanswered for 14 days expires');
check(Enquiry::expiry(['status' => 'new', 'quote_expires_at' => null, 'created_at' => '2026-12-27 12:00:01'], $now) === null, 'one answered within 14 days does not');
check(Enquiry::expiry(['status' => 'booked', 'quote_expires_at' => '2026-01-01 00:00:00', 'created_at' => '2026-01-01 00:00:00'], $now) === null, 'a booked enquiry never expires');
check(Enquiry::expiresAt('2027-01-30 20:00:00', 48) === '2027-02-01 20:00:00', 'a 48-hour quote ends two days later, across a month end');
check(Enquiry::expiringSoon(['status' => 'quoted', 'quote_expires_at' => '2027-01-10 17:30:00'], $now), 'a quote ending in 5½ hours gets a reminder');
check(!Enquiry::expiringSoon(['status' => 'quoted', 'quote_expires_at' => '2027-01-10 18:00:01'], $now) && !Enquiry::expiringSoon(['status' => 'quoted', 'quote_expires_at' => '2027-01-10 11:00:00'], $now), 'not one ending later, or already ended');

// ── Balance reminders, by calendar day ─────────────────────────────────────
check(Enquiry::balanceReminder('2027-01-13 06:00:00', '2027-01-10 23:00:00') === 'due-3', '3 days before: the player is reminded');
check(Enquiry::balanceReminder('2027-01-10 06:00:00', '2027-01-10 09:00:00') === 'due-0', 'on the day: again');
check(Enquiry::balanceReminder('2027-01-09 06:00:00', '2027-01-10 09:00:00') === 'overdue', 'the day after: the venue is told');
check(Enquiry::balanceReminder('2027-01-12 06:00:00', '2027-01-10 09:00:00') === null && Enquiry::balanceReminder('2027-01-05 06:00:00', '2027-01-10 09:00:00') === null, 'other days: nothing');
check(Enquiry::balanceReminder('2027-03-31 06:00:00', '2027-03-28 22:00:00') === 'due-3', 'days are counted across a month end');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
