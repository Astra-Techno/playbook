<?php

// BUG-008, 009, 013, 016: weekly walk-ins check each date, keep overnight ends,
// account for every date, and say clearly when nothing was booked.
require_once __DIR__ . '/../src/WeeklySeries.php';
require_once __DIR__ . '/../src/CommerceCheckout.php';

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

// 2026-12-21 is a Monday.
$mondays = WeeklySeries::slots('2026-12-21 18:00:00', '2026-12-21 19:00:00', [1], '2027-01-11');
check(array_column($mondays, 'date') === ['2026-12-21', '2026-12-28', '2027-01-04', '2027-01-11'], 'one slot per Monday up to the last date');
check($mondays[3]['start'] === '2027-01-11 18:00:00' && $mondays[3]['end'] === '2027-01-11 19:00:00', 'each slot keeps the hour');

// BUG-009: 11 PM to midnight keeps the next-day end on every date.
$late = WeeklySeries::slots('2026-12-21 23:00:00', '2026-12-22 00:00:00', [1], '2027-01-04');
check($late[0]['end'] === '2026-12-22 00:00:00' && $late[2]['end'] === '2027-01-05 00:00:00', 'an 11 PM slot ends at the next midnight each week');
check(count(array_filter($late, fn ($slot) => $slot['end'] <= $slot['start'])) === 0, 'no slot ends before it starts');
$overnight = WeeklySeries::slots('2026-12-21 22:00:00', '2026-12-22 01:00:00', [1], '2026-12-28');
check($overnight[1]['end'] === '2026-12-29 01:00:00', 'an overnight slot keeps its length');

$bad = false;
try { WeeklySeries::slots('2026-12-21 23:00:00', '2026-12-21 00:00:00', [1], '2027-01-04'); } catch (InvalidArgumentException $e) { $bad = true; }
check($bad, 'an end before the start is refused clearly');
$cap = WeeklySeries::slots('2026-12-21 18:00:00', '2026-12-21 19:00:00', [1], '2027-12-31');
check(count($cap) === 13 && end($cap)['date'] === '2027-03-15', 'a series stops at 12 weeks');

// BUG-008: each date gets the opening-hours check (open 6 AM to 10 PM here).
$court = ['open_time' => '06:00:00', 'close_time' => '22:00:00'];
$closedLate = false;
try { CommerceCheckout::validateOpenHours($court, $late[0]['start'], $late[0]['end']); } catch (InvalidArgumentException $e) { $closedLate = true; }
check($closedLate, 'an 11 PM weekly slot at a venue that closes at 10 PM is refused');

// BUG-013 / BUG-016: every date is either booked or skipped with a reason.
$skipped = [
    ['date' => '2026-12-28', 'reason' => 'taken', 'message' => ''],
    ['date' => '2027-01-04', 'reason' => 'not_saved', 'message' => ''],
];
$some = WeeklySeries::result([41, 42], $skipped);
check($some['http'] === 201 && $some['json']['skipped'] === ['2026-12-28', '2027-01-04'], 'skipped dates stay a list of dates for older apps');
check($some['json']['skipped_details'][1]['reason'] === 'not_saved', 'a date that could not be saved is reported with its reason');
check(str_contains($some['json']['message'], '1 already booked or blocked') && str_contains($some['json']['message'], '1 could not be saved'), 'the message counts each reason');
$none = WeeklySeries::result([], [['date' => '2026-12-21', 'reason' => 'closed', 'message' => '']]);
check($none['http'] === 409 && str_starts_with($none['json']['message'], 'No bookings were created.'), 'a series where every date is skipped is not reported as created');
check(str_contains($none['json']['message'], 'outside opening hours'), 'the no-bookings answer shows why');
check(WeeklySeries::result([], [])['http'] === 409, 'no matching weekday is not a success either');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
