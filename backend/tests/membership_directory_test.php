<?php

require_once __DIR__ . '/../src/MembershipDirectory.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) {
        echo "ok  $message\n";
        return;
    }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$row = MembershipDirectory::row([
    'id' => 4,
    'user_id' => 9,
    'user_name' => 'Ada',
    'user_phone' => '9999900000',
    'plan_name' => 'Evening',
    'slot_type' => 'evening',
    'status' => 'active',
    'start_date' => '2026-11-01',
    'end_date' => '2026-12-01',
]);
check($row['user_name'] === 'Ada' && $row['slot_type'] === 'evening', 'a member keeps the name and peak window');
check(!array_key_exists('user_phone', $row), 'a phone number is left off the owner list');

$frozen = MembershipDirectory::row([
    'id' => 5, 'user_name' => 'Bo', 'status' => 'active',
    'frozen_from' => '2026-11-20', 'frozen_until' => '2026-11-27',
    'visits_this_month' => '3', 'last_visit' => '2026-11-19 18:02:00',
]);
check($frozen['frozen_from'] === '2026-11-20' && $frozen['frozen_until'] === '2026-11-27', 'a freeze reaches the desk list');
check($frozen['visits_this_month'] === 3 && $frozen['last_visit'] === '2026-11-19 18:02:00', 'visits reach the desk list');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
