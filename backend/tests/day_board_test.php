<?php

date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../src/DayBoard.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
function slot(array $space, int $hour): ?array
{
    foreach ($space['slots'] as $s) if ($s['hour'] === $hour) return $s;
    return null;
}

$court = ['open_time' => '06:00:00', 'close_time' => '22:00:00', 'hourly_rate' => '400', 'peak_members_only' => 0,
    'morning_peak_start' => '05:00:00', 'morning_peak_end' => '09:00:00', 'evening_peak_start' => '17:00:00', 'evening_peak_end' => '21:00:00'];
$spaces = [
    ['id' => '7', 'name' => 'Court A', 'hourly_rate' => null],
    ['id' => '8', 'name' => 'Court B', 'hourly_rate' => '600', 'peak_members_override' => '1'],
];
$rules = [
    ['id' => 1, 'sub_court_id' => null, 'day_type' => 'all', 'start_hour' => 18, 'end_hour' => 21, 'price' => '500', 'priority' => 0],
    ['id' => 2, 'sub_court_id' => 8, 'day_type' => 'weekend', 'start_hour' => 18, 'end_hour' => 21, 'price' => '800', 'priority' => 0],
];
$asked = [];
// Court A is taken from 6 to 7 PM.
$free = function (string $start, string $end, ?int $space) use (&$asked): bool {
    $asked[] = [$start, $end, $space];
    return !($space === 7 && $start === '2026-12-25 18:00:00');
};

$board = DayBoard::build($court, $spaces, $rules, '2026-12-25', $free); // a Friday
check($board['hours'] === range(6, 21), 'hours run from opening to the last full hour');
check(count($asked) === 32, 'every space is checked at every open hour');
check(slot($board['spaces'][0], 18)['free'] === false && slot($board['spaces'][1], 18)['free'] === true, 'one court taken, the other still free at that hour');
check(slot($board['spaces'][0], 10)['price'] == 400 && slot($board['spaces'][1], 10)['price'] == 600, "a court's own rate wins over the venue rate");
check(slot($board['spaces'][0], 18)['price'] == 500, 'a venue price rule applies at its hours');
check(slot($board['spaces'][1], 18)['price'] == 500, 'a weekend rule does not apply on a Friday');
check(slot(DayBoard::build($court, $spaces, $rules, '2026-12-26', $free)['spaces'][1], 18)['price'] == 800, "a court's own rule wins on the weekend");
check(slot($board['spaces'][0], 18)['members'] === null, 'open to everyone where the venue has no member hours');
check(slot($board['spaces'][1], 18)['members'] === 'evening' && slot($board['spaces'][1], 7)['members'] === 'morning', 'a court can keep its peak hours for members');
check(slot($board['spaces'][1], 12)['members'] === null, 'member hours are only at peak');

$one = DayBoard::build($court, [], $rules, '2026-12-25', fn($s, $e, $id) => $id === null);
check(count($one['spaces']) === 1 && $one['spaces'][0]['id'] === null && slot($one['spaces'][0], 6)['free'], 'a venue without spaces is one court');

$shared = DayBoard::build($court, [['id' => 9, 'name' => 'Pool', 'booking_mode' => 'shared', 'capacity' => 10], $spaces[0]], [], '2026-12-25',
    fn($s, $e, $id) => $s !== '2026-12-25 07:00:00', fn($s, $e, $id) => $s === '2026-12-25 08:00:00' ? 10 : 3);
check(slot($shared['spaces'][0], 6)['left'] === 7 && slot($shared['spaces'][0], 7)['left'] === 0, 'a shared space says how many places are left');
check(slot($shared['spaces'][0], 8)['left'] === 1, 'a free hour never says zero left');
check(slot($shared['spaces'][1], 6)['left'] === null, 'a whole court has no places count');

$midnight = DayBoard::build(['open_time' => '18:00:00', 'close_time' => '00:00:00'] + $court, [], [], '2026-12-31', $free);
check($midnight['hours'] === range(18, 23), 'a venue closing at midnight sells the 11 PM hour');
check(end($asked)[1] === '2027-01-01 00:00:00', 'the 11 PM hour ends on the next day');
$late = DayBoard::build(['open_time' => '17:00:00', 'close_time' => '02:00:00'] + $court, [], [], '2026-12-25', $free);
check($late['hours'] === [0, 1, 17, 18, 19, 20, 21, 22, 23], 'after-midnight hours belong to their own date');
$half = DayBoard::build(['open_time' => '05:30:00', 'close_time' => '08:30:00'] + $court, [], [], '2026-12-25', $free);
check($half['hours'] === [6, 7], 'only whole hours inside the opening times');

exit($failed ? 1 : 0);
