<?php

require_once __DIR__ . '/../src/ServiceBooking.php';
require_once __DIR__ . '/../src/DayBooking.php';
require_once __DIR__ . '/../src/Appointment.php';
require_once __DIR__ . '/../src/VisitCare.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
function refused(callable $fn): ?string
{
    try { $fn(); return null; } catch (InvalidArgumentException $e) { return $e->getMessage(); }
}

check(VisitCare::cleanSetup(['urgent' => ['minutes' => 90, 'fee' => 200], 'repeat_months' => [6, '3', 6]]) === ['urgent' => ['minutes' => 90, 'fee_paise' => 20000], 'repeat_months' => [3, 6]], 'urgent in 90 minutes for ₹200; every 3 or 6 months');
check(VisitCare::cleanSetup(['urgent' => null, 'repeat_months' => []]) === ['urgent' => null, 'repeat_months' => []], 'both off');
check(VisitCare::cleanSetup(['per_window' => 2]) === [], 'left out: unchanged');
check(refused(fn() => VisitCare::cleanSetup(['urgent' => ['minutes' => 45]])) !== null, 'arrive within 60, 90 or 120');
check(refused(fn() => VisitCare::cleanSetup(['urgent' => ['minutes' => 60, 'fee' => 5000]])) !== null, 'a charge up to ₹2000');
check(refused(fn() => VisitCare::cleanSetup(['repeat_months' => [12]])) !== null, 'every 3 or 6 months only');

$u = ['minutes' => 90, 'fee' => 200];
$wed = '2027-01-06'; // a Wednesday
$at = VisitCare::urgentNow($u, "$wed 14:07:31", '09:00', '19:00', [], false, [], 1);
check($at['start'] === "$wed 14:07:00" && $at['end'] === "$wed 15:37:00" && $at['free'] && $at['fee'] == 200, 'from now, within 90 minutes');
check(VisitCare::urgentNow($u, "$wed 08:30:00", '09:00', '19:00', [], false, [], 1) === null, 'not before opening');
check(VisitCare::urgentNow($u, "$wed 18:31:00", '09:00', '19:00', [], false, [], 1) === null && VisitCare::urgentNow($u, "$wed 18:30:00", '09:00', '19:00', [], false, [], 1) !== null, 'until half an hour before closing');
check(VisitCare::urgentNow($u, "$wed 14:00:00", '09:00', '19:00', [3], false, [], 1) === null, 'not on a closed day');
check(VisitCare::urgentNow($u, "$wed 14:00:00", '09:00', '19:00', [], true, [], 1) === null, 'not when not taking bookings');
check(VisitCare::urgentNow(null, "$wed 14:00:00", '09:00', '19:00', [], false, [], 1) === null, 'not when urgent is off');
check(VisitCare::urgentNow($u, "$wed 14:00:00", '09:00', '19:00', [], false, [["$wed 13:00:00", "$wed 15:00:00"]], 1)['free'] === false, 'busy when the team is out');
check(VisitCare::nextDue("$wed 10:00:00", 3) === '2027-04-06' && VisitCare::nextDue("$wed 10:00:00", 6) === '2027-07-06', 'next one due in 3 or 6 months');
check(VisitCare::cleanRepeat(null, [3]) === null && VisitCare::cleanRepeat('0', [3]) === null && VisitCare::cleanRepeat('3', [3, 6]) === 3, 'just once, or a repeat offered');
check(refused(fn() => VisitCare::cleanRepeat(6, [3])) !== null, 'not a repeat they do not offer');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
