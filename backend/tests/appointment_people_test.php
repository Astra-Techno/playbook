<?php

require_once __DIR__ . '/../src/ServiceBooking.php';
require_once __DIR__ . '/../src/DayBooking.php';
require_once __DIR__ . '/../src/AppointmentPeople.php';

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

check(AppointmentPeople::cleanPeople([' Ravi ', ['id' => 4, 'name' => 'Selvi  K']]) === [['id' => null, 'name' => 'Ravi'], ['id' => 4, 'name' => 'Selvi K']], 'people are tidied, ids kept');
check(AppointmentPeople::cleanPeople(null) === null && AppointmentPeople::cleanPeople([]) === [], 'none, or leave as they are');
check(str_contains((string)refused(fn() => AppointmentPeople::cleanPeople(['Ravi', 'ravi'])), 'twice'), 'a name once');
check(str_contains((string)refused(fn() => AppointmentPeople::cleanPeople(['R'])), 'name'), 'a real name');
check(str_contains((string)refused(fn() => AppointmentPeople::cleanPeople(array_fill(0, 11, 'Ravi'))), 'Up to 10'), 'up to 10 people');
check(AppointmentPeople::cleanGap('10') === 10 && refused(fn() => AppointmentPeople::cleanGap(7)) !== null, 'gaps of 0, 5, 10 or 15');

$d = '2027-01-06';
$people = [['id' => 1, 'name' => 'Ravi'], ['id' => 2, 'name' => 'Selvi']];
$rows = [['start' => "$d 10:00:00", 'end' => "$d 10:30:00", 'person' => 1]];
check(AppointmentPeople::freeAt($rows, "$d 10:00:00", "$d 10:30:00", 0, $people, 1, 2) === null, 'Ravi is busy at 10');
check(AppointmentPeople::freeAt($rows, "$d 10:00:00", "$d 10:30:00", 0, $people, 2, 2) === 2, 'Selvi is free at 10');
check(AppointmentPeople::freeAt($rows, "$d 10:00:00", "$d 10:30:00", 0, $people, null, 2) === 2, 'anyone free at 10 is Selvi');
check(AppointmentPeople::freeAt($rows, "$d 10:30:00", "$d 11:00:00", 0, $people, 1, 2) === 1, 'Ravi free straight after, with no gap');
check(AppointmentPeople::freeAt($rows, "$d 10:30:00", "$d 11:00:00", 10, $people, 1, 2) === null, 'a 10 minute gap after his customer');
check(AppointmentPeople::freeAt($rows, "$d 10:40:00", "$d 11:00:00", 10, $people, 1, 2) === 1, 'free once the gap is over');
check(AppointmentPeople::freeAt($rows, "$d 09:30:00", "$d 10:00:00", 10, $people, 1, 2) === null, 'the gap after a new booking counts too');
check(AppointmentPeople::freeAt($rows, "$d 11:00:00", "$d 11:30:00", 0, $people, null, 2) === 2, 'anyone free goes to whoever has fewer that day');
$old = [['start' => "$d 10:00:00", 'end' => "$d 10:30:00", 'person' => null]];
check(AppointmentPeople::freeAt($old, "$d 10:00:00", "$d 10:30:00", 0, $people, 1, 2) === 1, 'an old booking with no one takes a chair, Ravi still free');
check(AppointmentPeople::freeAt(array_merge($old, $rows), "$d 10:00:00", "$d 10:30:00", 0, $people, 2, 2) === null, 'but not when Selvi is the only one left for it');
check(AppointmentPeople::freeAt($rows, "$d 10:15:00", "$d 10:45:00", 0, [], null, 1) === null && AppointmentPeople::freeAt($rows, "$d 10:15:00", "$d 10:45:00", 0, [], null, 2) === true, 'no people: chairs at once, as before');
check(AppointmentPeople::freeAt($rows, "$d 10:30:00", "$d 10:45:00", 5, [], null, 1) === null, 'no people: the gap still counts');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
