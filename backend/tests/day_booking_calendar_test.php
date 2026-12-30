<?php

require_once __DIR__ . '/../src/DayBooking.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

// ── Windows and prices (pure) ──────────────────────────────────────────────
$morning = ['id' => 1, 'name' => 'Morning', 'start_time' => '06:00:00', 'end_time' => '15:00:00', 'ends_next_day' => 0, 'price' => '40000.00'];
$evening = ['id' => 2, 'name' => 'Evening', 'start_time' => '16:00', 'end_time' => '01:00', 'ends_next_day' => 1, 'price' => '45000.00'];
$fullDay = ['id' => 3, 'name' => 'Full day', 'start_time' => '06:00:00', 'end_time' => '23:30:00', 'ends_next_day' => 0, 'price' => '75000.00'];

check(DayBooking::window($morning, '2027-02-14') === ['2027-02-14 06:00:00', '2027-02-14 15:00:00'], 'a session is a window on its date');
check(DayBooking::window($evening, '2027-02-28') === ['2027-02-28 16:00:00', '2027-03-01 01:00:00'], 'a reception past midnight ends the next day, across a month end');
$wedding = ['id' => 6, 'name' => 'Wedding', 'start_time' => '15:00:00', 'end_time' => '14:00:00', 'ends_next_day' => 0, 'starts_day_before' => 1, 'price' => '90000.00'];
check(DayBooking::window($wedding, '2027-03-01') === ['2027-02-28 15:00:00', '2027-03-01 14:00:00'], 'a wedding package starts the afternoon before its date, across a month start');

$rates = [
    ['id' => 1, 'session_id' => null, 'date_from' => '2027-02-01', 'date_to' => '2027-02-28', 'price' => null, 'percent' => '20', 'label' => 'Season'],
    ['id' => 2, 'session_id' => 1, 'date_from' => '2027-02-14', 'date_to' => '2027-02-14', 'price' => '60000', 'percent' => null, 'label' => 'Muhurtham'],
    ['id' => 3, 'session_id' => null, 'date_from' => '2027-02-20', 'date_to' => '2027-02-20', 'price' => '50000', 'percent' => null, 'label' => 'Muhurtham'],
];
check(DayBooking::price($morning, '2027-01-10', $rates) === ['paise' => 4000000, 'label' => null], 'no rate: the session price');
check(DayBooking::price($morning, '2027-02-10', $rates) === ['paise' => 4800000, 'label' => 'Season'], 'a season percentage raises the price');
check(DayBooking::price($morning, '2027-02-14', $rates) === ['paise' => 6000000, 'label' => 'Muhurtham'], "a rate for this session beats one for every session");
check(DayBooking::price($evening, '2027-02-14', $rates) === ['paise' => 5400000, 'label' => 'Season'], "another session's rate does not apply");
check(DayBooking::price($evening, '2027-02-20', $rates) === ['paise' => 5000000, 'label' => 'Muhurtham'], 'a fixed price beats a percentage');
$odd = [['id' => 9, 'session_id' => null, 'date_from' => '2027-03-01', 'date_to' => '2027-03-01', 'price' => null, 'percent' => '-12.5', 'label' => null]];
check(DayBooking::price(['id' => 4, 'price' => '33333.00'] + $morning, '2027-03-01', $odd)['paise'] === 2916600, 'a percentage rounds to whole rupees');

// ── Status (pure) ──────────────────────────────────────────────────────────
$now = '2027-02-01 09:00:00';
$busy = [
    ['start' => '2027-02-14 06:00:00', 'end' => '2027-02-14 15:00:00', 'kind' => 'booked'],
    ['start' => '2027-02-15 16:00:00', 'end' => '2027-02-16 01:00:00', 'kind' => 'held'],
    ['start' => '2027-02-16 00:00:00', 'end' => '2027-02-17 00:00:00', 'kind' => 'blocked'],
];
$annual = [['start_time' => '2026-01-26 00:00:00', 'end_time' => '2026-01-26 23:59:00']];
$st = fn($s, $d) => DayBooking::status(...array_merge(DayBooking::window($s, $d), [$busy, $annual, $now]));
check($st($morning, '2027-02-14') === 'booked', 'a booking takes its session');
check($st($fullDay, '2027-02-14') === 'booked', 'a booked Morning also takes Full day (sessions overlap)');
check($st($evening, '2027-02-14') === 'free', 'the Evening of that day stays free');
check($st($evening, '2027-02-15') === 'blocked', 'a block wins over a hold (the reception runs into a blocked day)');
check($st($morning, '2027-02-16') === 'blocked', 'a whole-day block takes the morning');
check($st($morning, '2028-01-26') === 'blocked', 'a yearly block (Republic Day) applies every year');
check($st($morning, '2027-01-31') === 'past', 'a session that has started is past');
check(DayBooking::status('2027-02-15 16:00:00', '2027-02-15 20:00:00', [$busy[1]], [], $now) === 'held', 'an open hold shows as held');

check(DayBooking::monthRange('2027-02') === ['2027-02-01', '2027-02-28'], 'February has 28 days in 2027');
check(DayBooking::monthRange('2028-02') === ['2028-02-01', '2028-02-29'], 'and 29 in 2028');
check(DayBooking::monthRange('2027-13') === null && DayBooking::monthRange('Feb') === null, 'a bad month is refused');

// ── Loading from the database ──────────────────────────────────────────────
if (!in_array('sqlite', PDO::getAvailableDrivers(), true)) {
    echo "skip: pdo_sqlite not installed\n";
    exit($failed ? 1 : 0);
}
$db = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
$db->exec('CREATE TABLE sub_courts (id INTEGER PRIMARY KEY, court_id INT, name TEXT, sort_order INT DEFAULT 0)');
$db->exec('CREATE TABLE hall_sessions (id INTEGER PRIMARY KEY, court_id INT, sub_court_id INT, name TEXT, start_time TEXT, end_time TEXT, ends_next_day INT DEFAULT 0, starts_day_before INT DEFAULT 0, price REAL, sort_order INT DEFAULT 0, active INT DEFAULT 1)');
$db->exec('CREATE TABLE hall_date_rates (id INTEGER PRIMARY KEY, court_id INT, session_id INT, date_from TEXT, date_to TEXT, price REAL, percent REAL, label TEXT)');
$db->exec("CREATE TABLE bookings (id INTEGER PRIMARY KEY, court_id INT, sub_court_id INT, start_time TEXT, end_time TEXT, status TEXT)");
$db->exec('CREATE TABLE booking_holds (id INTEGER PRIMARY KEY, court_id INT, sub_court_id INT, start_time TEXT, end_time TEXT, expires_at TEXT, released_at TEXT)');
$db->exec('CREATE TABLE blocked_slots (id INTEGER PRIMARY KEY, court_id INT, sub_court_id INT, start_time TEXT, end_time TEXT, repeat_annually INT DEFAULT 0)');

// Venue 1 has two halls (Main 10, Dining 11); venue 2 has none.
$db->exec("INSERT INTO sub_courts VALUES (10, 1, 'Main hall', 0), (11, 1, 'Mini hall', 1)");
$db->exec("INSERT INTO hall_sessions (id, court_id, sub_court_id, name, start_time, end_time, ends_next_day, price, sort_order, active) VALUES
    (1, 1, NULL, 'Morning', '06:00:00', '15:00:00', 0, 40000, 0, 1),
    (2, 1, NULL, 'Evening', '16:00:00', '01:00:00', 1, 45000, 1, 1),
    (3, 1, 11, 'Mini hall day', '08:00:00', '20:00:00', 0, 12000, 2, 1),
    (4, 1, NULL, 'Retired', '06:00:00', '23:00:00', 0, 1, 3, 0),
    (5, 2, NULL, 'Full day', '06:00:00', '23:00:00', 0, 30000, 0, 1)");
$db->exec("INSERT INTO hall_date_rates VALUES (1, 1, NULL, '2027-02-14', '2027-02-14', 60000, NULL, 'Muhurtham')");
$db->exec("INSERT INTO bookings VALUES
    (1, 1, 10, '2027-02-14 06:00:00', '2027-02-14 15:00:00', 'confirmed'),
    (2, 1, NULL, '2027-02-20 06:00:00', '2027-02-20 15:00:00', 'confirmed'),
    (3, 1, 10, '2027-02-21 06:00:00', '2027-02-21 15:00:00', 'cancelled'),
    (4, 1, 10, '2027-03-01 00:30:00', '2027-03-01 00:45:00', 'confirmed')");
$db->exec("INSERT INTO booking_holds VALUES
    (1, 1, 10, '2027-02-22 16:00:00', '2027-02-23 01:00:00', '2027-02-03 00:00:00', NULL),
    (2, 1, 10, '2027-02-23 16:00:00', '2027-02-24 01:00:00', '2027-01-31 00:00:00', NULL),
    (3, 1, 10, '2027-02-24 16:00:00', '2027-02-25 01:00:00', '2027-02-03 00:00:00', '2027-02-01 08:00:00')");
$db->exec("INSERT INTO blocked_slots VALUES
    (1, 1, 11, '2027-02-14 00:00:00', '2027-02-15 00:00:00', 0),
    (2, 1, NULL, '2026-01-26 00:00:00', '2026-01-26 23:59:00', 1)");

$day = function (array $days, string $date, int $session) {
    foreach ($days as $d) if ($d['date'] === $date) foreach ($d['sessions'] as $s) if ($s['session_id'] === $session) return $s;
    return null;
};
[$from, $to] = DayBooking::monthRange('2027-02');
$main = DayBooking::days($from, $to, DayBooking::load($db, 1, 10, $from, $to, $now), $now);
check(count($main) === 28, 'one entry per day of the month');
check(array_column($main[0]['sessions'], 'name') === ['Morning', 'Evening'], "the main hall sells the venue's sessions, not the mini hall's or a retired one");
check($day($main, '2027-02-14', 1)['status'] === 'booked' && $day($main, '2027-02-14', 1)['label'] === 'Muhurtham' && $day($main, '2027-02-14', 1)['price'] === 60000.0, 'booked muhurtham morning, with its price');
check($day($main, '2027-02-20', 1)['status'] === 'booked', 'a whole-venue booking takes every hall');
check($day($main, '2027-02-21', 1)['status'] === 'free', 'a cancelled booking frees the date');
check($day($main, '2027-02-22', 2)['status'] === 'held', 'an open hold shows as held');
check($day($main, '2027-02-23', 2)['status'] === 'free' && $day($main, '2027-02-24', 2)['status'] === 'free', 'an expired or released hold does not');
check($day($main, '2027-02-28', 2)['status'] === 'booked', 'a booking just after midnight takes the reception that runs into it');
check($day($main, '2027-02-14', 2)['status'] === 'free', "the mini hall's block does not touch the main hall");
check($main[13]['free'] === 1, 'the day counts its free sessions');

$mini = DayBooking::days($from, $to, DayBooking::load($db, 1, 11, $from, $to, $now), $now);
check(array_column($mini[0]['sessions'], 'name') === ['Morning', 'Evening', 'Mini hall day'], "the mini hall sells the venue's sessions and its own");
check($day($mini, '2027-02-14', 3)['status'] === 'blocked' && $day($mini, '2027-02-14', 1)['status'] === 'blocked', "its own block takes the mini hall's day");

[$jf, $jt] = DayBooking::monthRange('2028-01');
check($day(DayBooking::days($jf, $jt, DayBooking::load($db, 1, 10, $jf, $jt, $now), $now), '2028-01-26', 1)['status'] === 'blocked', 'the yearly venue block repeats');

// A wedding package on venue 2: booked on the wedding date, it starts the afternoon before.
$db->exec("INSERT INTO hall_sessions (id, court_id, sub_court_id, name, start_time, end_time, ends_next_day, starts_day_before, price, sort_order, active) VALUES (6, 2, NULL, 'Wedding', '15:00:00', '14:00:00', 0, 1, 90000, 1, 1)");
$db->exec("INSERT INTO hall_date_rates VALUES (7, 2, NULL, '2027-03-11', '2027-03-11', 120000, NULL, 'Muhurtham')");
$db->exec("INSERT INTO bookings VALUES (40, 2, NULL, '2027-03-10 18:00:00', '2027-03-10 22:00:00', 'confirmed')");
$wk = DayBooking::days('2027-03-11', '2027-03-12', DayBooking::load($db, 2, null, '2027-03-11', '2027-03-12', $now), $now);
$pkg = $day($wk, '2027-03-11', 6);
check($pkg['date'] === '2027-03-11' && $pkg['start'] === '2027-03-10 15:00:00' && $pkg['end'] === '2027-03-11 14:00:00', 'the package shows on the wedding date, from 3 PM the day before');
check($pkg['status'] === 'booked', 'an evening booking the day before takes the package, though the month starts on the wedding date');
check($pkg['price'] === 120000.0 && $pkg['label'] === 'Muhurtham', "the wedding date's muhurtham price applies");
check($day($wk, '2027-03-12', 6)['status'] === 'free', 'the next day is free');

check(DayBooking::space($db, 1, null) === [null, 'Choose which space to book'], 'a venue with two halls asks which');
check(DayBooking::space($db, 1, 11) === [11, null], 'a chosen hall of the venue is used');
check(DayBooking::space($db, 1, 99) === [null, 'That space is not part of this place'], "another venue's hall is refused");
check(DayBooking::space($db, 2, null) === [null, null], 'a venue without halls is booked as a whole');
$whole = DayBooking::days($from, $to, DayBooking::load($db, 2, null, $from, $to, $now), $now);
check($day($whole, '2027-02-14', 5)['status'] === 'free', "another venue's bookings never show");

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
