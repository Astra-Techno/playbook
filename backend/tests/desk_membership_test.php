<?php

require_once __DIR__ . '/../src/DeskMembership.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$today = '2026-12-03';
check(DeskMembership::startDate(null, $today) === $today, 'no start date means today');
check(DeskMembership::startDate('', $today) === $today, 'blank start date means today');
check(DeskMembership::startDate('2026-12-10', $today) === '2026-12-10', 'a later start is kept');
check(DeskMembership::startDate('2026-11-03', $today) === '2026-11-03', '30 days back is allowed');
check(DeskMembership::startDate('2026-11-02', $today) === null, 'more than 30 days back is refused');
check(DeskMembership::startDate('2027-03-04', $today) === null, 'more than 90 days ahead is refused');
check(DeskMembership::startDate('2026-02-30', $today) === null, 'an impossible date is refused');
check(DeskMembership::startDate('3/12/2026', $today) === null, 'other formats are refused');

exit($failed > 0 ? 1 : 0);
