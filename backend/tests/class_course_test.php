<?php

// Courses of a set number of classes (ClassCourse): the rules alone, no database.
require_once __DIR__ . '/../src/ClassBatch.php';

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

check(ClassCourse::cleanBatch(['course' => ['sessions' => 15, 'note' => '  LLR   included ']], null, 0) === ['course_sessions' => 15, 'course_note' => 'LLR included'], '15 classes, LLR included');
check(ClassCourse::cleanBatch(['name' => 'x'], ['course_sessions' => 8, 'course_note' => null], 3) === ['course_sessions' => 8, 'course_note' => null], 'left out: kept as it was');
check(ClassCourse::cleanBatch(['course' => ['sessions' => 20]], ['course_sessions' => 15], 3)['course_sessions'] === 20, 'with students, the number of classes can change');
check(ClassCourse::cleanBatch(['course' => null], ['course_sessions' => 15], 0) === ['course_sessions' => null, 'course_note' => null], 'no students: back to monthly');
check(refused(fn() => ClassCourse::cleanBatch(['course' => null], ['course_sessions' => 15], 2)) !== null, 'with students: stays a course');
check(refused(fn() => ClassCourse::cleanBatch(['course' => ['sessions' => 10]], ['course_sessions' => null], 2)) !== null, 'with students: a monthly batch stays monthly');
check(refused(fn() => ClassCourse::cleanBatch(['course' => ['sessions' => 0]], null, 0)) === 'A course has 1 to 100 classes', 'at least one class');
check(refused(fn() => ClassCourse::cleanBatch(['course' => ['sessions' => 101]], null, 0)) !== null, 'up to 100 classes');
check(refused(fn() => ClassCourse::cleanBatch(['course' => ['sessions' => 5, 'note' => str_repeat('a', 121)]], null, 0)) !== null, 'a short note');

check(ClassCourse::batchView(['course_sessions' => 15, 'course_note' => 'LLR included']) === ['course' => ['sessions' => 15, 'note' => 'LLR included']], 'the batch shows the course');
check(ClassCourse::batchView(['course_sessions' => null]) === ['course' => null], 'a monthly batch has none');
$s = ['course_sessions' => 15, 'course_note' => null, 'sessions_done' => 4, 'finished_on' => null];
check(ClassCourse::studentView($s) === ['sessions' => 15, 'done' => 4, 'left' => 11, 'note' => null, 'finished_on' => null], 'class 4 of 15 done, 11 left');
check(ClassCourse::studentView(['course_sessions' => null]) === null, 'no course for a monthly student');

check(ClassCourse::feeState(['paid_until' => '2027-01-02'], '2027-01-02', '2027-03-01') === 'paid', 'a course paid once stays paid');
check(ClassCourse::feeState(['paid_until' => null], '2027-01-05', '2027-01-02') === 'first', 'not paid yet: the first fee');
check(ClassCourse::feeState(['paid_until' => null], '2027-01-05', '2027-01-20') === 'overdue', 'and overdue a week after');

// A course batch cannot sell months or freeze; the trial stays.
$c = ClassBatch::clean(['name' => 'Car, 15 classes', 'weekdays' => [1, 2, 3, 4, 5, 6], 'start_time' => '07:00', 'end_time' => '07:30', 'seats' => 5, 'fee' => 4500,
    'course' => ['sessions' => 15, 'note' => 'LLR included'], 'plans' => [['months' => 3, 'fee' => 9000]], 'freeze_days' => 10, 'trial' => ['fee' => 0]], null, 0, '2027-01-01');
check($c['course_sessions'] === 15 && $c['plans'] === [] && $c['freeze_days'] === 0 && $c['trial_fee_paise'] === 0, 'a course: no plans, no freezing, a trial is fine');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
