<?php

// Class rules without a database: which kinds are classes, a batch's fields, the next class,
// the fee day and where a fee stands (docs/services/CLASSES.md).

require_once __DIR__ . '/../src/BusinessCategory.php';
require_once __DIR__ . '/../src/ClassBatch.php';
require_once __DIR__ . '/../src/DayBookingSchema.php';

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

// ── Which kinds ────────────────────────────────────────────────────────────
check(ClassBatch::bookable('tuition') && ClassBatch::bookable('bharatanatyam') && ClassBatch::bookable('silambam'), 'tuition, dance and silambam take students');
check(!ClassBatch::isClass('salon') && !ClassBatch::isClass(null) && !ClassBatch::isClass('sports'), 'salons and courts are not classes');
check(count(ClassBatch::kinds()) === 16 && in_array('abacus', ClassBatch::kinds(), true) && in_array('fitness_gym', ClassBatch::kinds(), true), 'the sixteen class kinds are served');
check(in_array('062_classes.sql', DayBookingSchema::FILES, true), 'migration 062 is applied with the others');

// ── A batch ────────────────────────────────────────────────────────────────
$today = '2026-12-25';
$good = ['name' => '  Class 10   Maths ', 'weekdays' => [5, 1, 3, 3], 'start_time' => '17:00', 'end_time' => '18:00', 'seats' => 15, 'fee' => 1200];
$c = ClassBatch::clean($good, null, 0, $today);
check($c['name'] === 'Class 10 Maths' && $c['weekdays'] === [1, 3, 5] && $c['seats'] === 15 && $c['fee'] === 1200 && $c['mode'] === 'place' && $c['status'] === 'open' && $c['for_whom'] === null && $c['starts_on'] === null,
    'a batch: name tidied, days sorted, at the class, open');
check(ClassBatch::clean(['weekdays' => '2,4'] + $good, null, 0, $today)['weekdays'] === [2, 4], 'days can come as "2,4"');
check(refused(fn() => ClassBatch::clean(['name' => 'A'] + $good, null, 0, $today)) === 'Name the batch, like "Class 10 Maths" or "Beginners"', 'a batch needs a name');
check(refused(fn() => ClassBatch::clean(['weekdays' => []] + $good, null, 0, $today)) === 'Choose the days the batch meets', 'and at least one day');
check(refused(fn() => ClassBatch::clean(['weekdays' => [0]] + $good, null, 0, $today)) === 'Choose the days the batch meets', 'Monday is 1 and Sunday 7');
check(refused(fn() => ClassBatch::clean(['end_time' => '17:00'] + $good, null, 0, $today)) === 'The class must end after it starts', 'it ends after it starts');
check(refused(fn() => ClassBatch::clean(['end_time' => '23:30', 'start_time' => '06:00'] + $good, null, 0, $today)) === 'A class can be up to 6 hours', 'up to 6 hours');
check(refused(fn() => ClassBatch::clean(['start_time' => '5 PM'] + $good, null, 0, $today)) === 'Give the start and end time', 'times as HH:MM');
check(refused(fn() => ClassBatch::clean(['seats' => 0] + $good, null, 0, $today)) === 'Seats: 1 to 200', 'at least one seat');
check(refused(fn() => ClassBatch::clean(['seats' => 4] + $good, null, 5, $today)) === "This batch has 5 students. Seats can't be fewer.", 'seats not below the students in it');
check(ClassBatch::clean(['fee' => 0] + $good, null, 0, $today)['fee'] === 0, 'a free class is allowed');
check(refused(fn() => ClassBatch::clean(['fee' => 12.5] + $good, null, 0, $today)) === 'The monthly fee in rupees: 0 to 100,000', 'the fee in whole rupees');
check(refused(fn() => ClassBatch::clean(['mode' => 'home'] + $good, null, 0, $today)) === 'At the class or online?', 'at the class or online');
check(refused(fn() => ClassBatch::clean(['starts_on' => '2027-02-30'] + $good, null, 0, $today)) === 'The start date is not a date', 'a real start date');
check(refused(fn() => ClassBatch::clean(['starts_on' => '2027-08-01'] + $good, null, 0, $today)) === 'Start within 6 months', 'starting within 6 months');
$current = ['name' => 'Old', 'weekdays' => '6', 'start_time' => '10:00:00', 'end_time' => '11:00:00', 'seats' => 10, 'fee' => 800, 'mode' => 'online', 'starts_on' => '2026-06-01', 'status' => 'open'];
$changed = ClassBatch::clean(['fee' => 900], $current, 3, $today);
check($changed['name'] === 'Old' && $changed['weekdays'] === [6] && $changed['start_time'] === '10:00' && $changed['mode'] === 'online' && $changed['fee'] === 900 && $changed['starts_on'] === '2026-06-01',
    'a change keeps what it does not name, and a past start date');

// ── Words ──────────────────────────────────────────────────────────────────
check(ClassBatch::daysLine([1, 3, 5]) === 'Mon, Wed, Fri' && ClassBatch::daysLine([1, 2, 3, 4, 5, 6]) === 'Mon to Sat' && ClassBatch::daysLine(range(1, 7)) === 'Every day' && ClassBatch::daysLine([6, 7]) === 'Sat, Sun', 'the days in words');
check(ClassBatch::timeLine('17:00', '18:00') === '5–6 PM' && ClassBatch::timeLine('10:30', '12:00') === '10:30 AM–12 PM' && ClassBatch::timeLine('06:00', '07:00') === '6–7 AM', 'the time in words');

// ── The next class ─────────────────────────────────────────────────────────
// 25 Dec 2026 is a Friday.
check(ClassBatch::nextClass([1, 3, 5], '17:00', '18:00', null, '2026-12-25 10:00:00') === ['start' => '2026-12-25 17:00:00', 'end' => '2026-12-25 18:00:00'], "today's class when it is still ahead");
check(ClassBatch::nextClass([1, 3, 5], '17:00', '18:00', null, '2026-12-25 17:30:00')['start'] === '2026-12-25 17:00:00', 'and while it is on');
check(ClassBatch::nextClass([1, 3, 5], '17:00', '18:00', null, '2026-12-25 18:00:00')['start'] === '2026-12-28 17:00:00', 'then Monday');
check(ClassBatch::nextClass([6], '10:00', '11:00', '2027-01-09', '2026-12-25 10:00:00')['start'] === '2027-01-09 10:00:00', 'a batch starting later: its first class');

// ── Fees ───────────────────────────────────────────────────────────────────
check(ClassBatch::firstDue('2026-12-25', null) === '2026-12-25' && ClassBatch::firstDue('2026-12-25', '2027-01-04') === '2027-01-04' && ClassBatch::firstDue('2026-12-25', '2026-06-01') === '2026-12-25',
    'the first fee: when joining, or when the batch starts if later');
check(ClassBatch::feeDay('2026-12-25') === 25 && ClassBatch::feeDay('2027-01-31') === 28, 'fees fall on the same day, the 29th to 31st counting as the 28th');
check(ClassBatch::monthAfter('2026-12-25', 25) === '2027-01-25' && ClassBatch::monthAfter('2027-01-31', 28) === '2027-02-28' && ClassBatch::monthAfter('2027-02-28', 28) === '2027-03-28', 'one month on');
check(ClassBatch::feeState(null, '2026-12-28', '2026-12-25') === 'first', 'before the first fee day: the first fee is to come');
check(ClassBatch::feeState(null, '2026-12-25', '2026-12-25') === 'due', 'due on the day');
check(ClassBatch::feeState(null, '2026-12-25', '2027-01-01') === 'overdue', 'overdue 7 days after');
check(ClassBatch::feeState('2027-01-25', '2026-12-25', '2027-01-10') === 'paid', 'paid until a later day');
check(ClassBatch::feeState('2027-01-25', '2026-12-25', '2027-01-25') === 'due', 'then due again on the fee day');

if ($failed) { fwrite(STDERR, "$failed failed\n"); exit(1); }
echo "all class rules pass\n";
