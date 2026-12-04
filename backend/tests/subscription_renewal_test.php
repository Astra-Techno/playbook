<?php

require_once __DIR__ . '/../src/Models/Subscription.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    echo ($ok ? 'ok  ' : 'FAIL ') . $message . "\n";
    if (!$ok) $failed++;
}

$today = '2026-12-04';
check(Subscription::startAfter(null, $today) === $today, 'no membership: starts today');
check(Subscription::startAfter('2026-12-03', $today) === $today, 'ended yesterday: starts today');
check(Subscription::startAfter('2026-12-04', $today) === '2026-12-05', 'last day today: starts tomorrow');
check(Subscription::startAfter('2026-12-31', $today) === '2027-01-01', 'running: starts the day after it ends');
check(Subscription::coversSlot('full_day', 'evening'), 'full day covers evening peak');
check(!Subscription::coversSlot('morning', 'evening'), 'morning plan does not cover evening peak');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
