<?php

// Appointment rules without a database: which kinds book appointments, the setup, the menu,
// picking services, and the start times a day offers (docs/services/APPOINTMENTS.md).

require_once __DIR__ . '/../src/Appointment.php';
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
check(Appointment::bookable('salon') && Appointment::bookable('car_service') && Appointment::bookable('barber'), 'salons, garages and barbers book appointments');
check(Appointment::bookable('dentist') && Appointment::bookable('clinic') && LicenceCheck::needed('dentist') && !LicenceCheck::needed('salon'), 'health care books appointments once its registration is checked');
check(!Appointment::isAppointment('caterer') && !Appointment::isAppointment('hall') && !Appointment::isAppointment(null), 'services, halls and courts are not appointments');
check(BusinessCategory::bookable('salon') && BusinessCategory::bookable('dentist') && BusinessCategory::bookable('electrician') && BusinessCategory::bookable('caterer'), 'the catalogue says the same');
check(in_array('dentist', Appointment::kinds(), true) && in_array('salon', Appointment::kinds(), true), 'the kinds served include health care');
check(in_array('060_appointments.sql', DayBookingSchema::FILES, true), 'migration 060 is applied with the others');

// ── Setup ──────────────────────────────────────────────────────────────────
$s = Appointment::cleanSetup(['at_once' => 3, 'open_time' => '9:30', 'close_time' => '21:00', 'closed_days' => [2, '0', 2]], []);
check($s === ['at_once' => 3, 'open_time' => '09:30', 'close_time' => '21:00', 'closed_days' => '0,2'], 'customers at once, hours and closed days are cleaned');
check(Appointment::cleanSetup(['at_once' => 1], [])['open_time'] === '09:00' && Appointment::cleanSetup(['at_once' => 1], [])['close_time'] === '20:00', 'hours default to 9 AM to 8 PM');
check(Appointment::cleanSetup(['at_once' => 1, 'open_time' => '18:00', 'close_time' => '00:00'], [])['close_time'] === '00:00', 'closing at midnight is allowed');
check(Appointment::cleanSetup([], ['at_once' => 2, 'open_time' => '10:00:00', 'close_time' => '19:00:00', 'closed_days' => '1'])['closed_days'] === '1', 'what is not sent stays as it was');
check(str_contains((string)refused(fn() => Appointment::cleanSetup([], [])), 'how many customers'), 'customers at once is needed');
check(refused(fn() => Appointment::cleanSetup(['at_once' => 21], [])) !== null && refused(fn() => Appointment::cleanSetup(['at_once' => 0], [])) !== null, '1 to 20 at once');
check(refused(fn() => Appointment::cleanSetup(['at_once' => 1, 'open_time' => '10:00', 'close_time' => '10:30'], [])) === 'Close at least an hour after you open', 'open at least an hour');
check(refused(fn() => Appointment::cleanSetup(['at_once' => 1, 'closed_days' => [0, 1, 2, 3, 4, 5, 6]], [])) === 'Keep at least one day open', 'not closed every day');
check(refused(fn() => Appointment::cleanSetup(['at_once' => 1, 'closed_days' => [7]], [])) !== null, 'weekdays are 0 to 6');
check(refused(fn() => Appointment::cleanSetup(['at_once' => 1, 'open_time' => '9am'], [])) === 'Times are HH:MM, like 09:30', 'times are HH:MM');
check(Appointment::closedList('0,2') === [0, 2] && Appointment::closedList(null) === [], 'closed days read back as numbers');

// ── Menu ───────────────────────────────────────────────────────────────────
check(Appointment::cleanMenuItem(['name' => '  Hair   cut ', 'minutes' => 30, 'price' => 150]) === ['name' => 'Hair cut', 'minutes' => 30, 'price_paise' => 15000, 'active' => true], 'a service: name, minutes, price');
check(Appointment::cleanMenuItem(['name' => 'Check-up', 'minutes' => '45', 'price' => '0', 'active' => false])['active'] === false, 'free and hidden is fine');
check(refused(fn() => Appointment::cleanMenuItem(['name' => 'Cut', 'minutes' => 7, 'price' => 1])) !== null, 'minutes in steps of 5');
check(refused(fn() => Appointment::cleanMenuItem(['name' => 'Cut', 'minutes' => 485, 'price' => 1])) !== null, 'at most 8 hours');
check(refused(fn() => Appointment::cleanMenuItem(['name' => 'Cut', 'minutes' => 30, 'price' => -1])) !== null, 'no negative price');
check(refused(fn() => Appointment::cleanMenuItem(['name' => 'C', 'minutes' => 30, 'price' => 1])) !== null, 'a name is needed');

$menu = [
    ['id' => 1, 'name' => 'Haircut', 'minutes' => 30, 'price_paise' => 15000, 'active' => true],
    ['id' => 2, 'name' => 'Shave', 'minutes' => 15, 'price_paise' => 6000, 'active' => true],
    ['id' => 3, 'name' => 'Old', 'minutes' => 15, 'price_paise' => 100, 'active' => false],
];
$p = Appointment::pickItems($menu, [2, '1']);
check($p['minutes'] === 45 && $p['paise'] === 21000 && array_column($p['items'], 'name') === ['Shave', 'Haircut'], 'services add up, in the order picked');
check(Appointment::itemsLine($p['items']) === 'Shave, Haircut', 'one line for lists');
check(refused(fn() => Appointment::pickItems($menu, [3])) === 'That service is not on the menu now', 'a hidden service cannot be booked');
check(refused(fn() => Appointment::pickItems($menu, [1, 1])) === 'Each service once', 'each service once');
check(refused(fn() => Appointment::pickItems($menu, [])) === 'Choose a service', 'at least one');
check(refused(fn() => Appointment::pickItems($menu, [1, 2, 3, 4, 5, 6])) !== null, 'at most five');

// ── Start times ────────────────────────────────────────────────────────────
$wed = '2027-01-06'; // a Wednesday
$t = Appointment::startTimes($wed, '09:00', '12:00', 45, [], [], 1, '2027-01-01 10:00:00');
check(count($t) === 10 && $t[0]['time'] === '09:00' && end($t)['time'] === '11:15', 'every 15 minutes while the visit ends by closing');
check(Appointment::startTimes($wed, '09:00', '12:00', 45, [3], [], 1, '2027-01-01 10:00:00') === [], 'none on a closed weekday');
$today = Appointment::startTimes($wed, '09:00', '12:00', 30, [], [], 1, "$wed 09:20:00");
check($today[0]['time'] === '10:00', 'today starts 30 minutes from now, on the grid');
$walkIn = Appointment::startTimes($wed, '09:00', '12:00', 30, [], [], 1, "$wed 09:20:00", -15);
check($walkIn[0]['time'] === '09:15', 'the business can fit a walk-in in from just now');
$busy = [["$wed 10:00:00", "$wed 10:30:00"], ["$wed 10:15:00", "$wed 11:00:00"]];
$free = fn(array $times) => array_column(array_filter($times, fn($x) => $x['free']), 'time');
$one = Appointment::startTimes($wed, '09:00', '12:00', 30, [], $busy, 1, '2027-01-01 10:00:00');
check(!in_array('09:45', $free($one), true) && in_array('09:30', $free($one), true) && in_array('11:00', $free($one), true), 'one chair: a visit may end as another starts, not overlap it');
$two = Appointment::startTimes($wed, '09:00', '12:00', 30, [], $busy, 2, '2027-01-01 10:00:00');
check(in_array('10:30', $free($two), true) && !in_array('10:15', $free($two), true), 'two chairs: full only while both are busy');
check(count(Appointment::startTimes($wed, '18:00', '00:00', 60, [], [], 1, '2027-01-01 10:00:00')) === 21, 'closing at midnight runs to the end of the day');
check(Appointment::window($wed, 23 * 60 + 30, 60) === ["$wed 23:30:00", '2027-01-07 00:30:00'], 'a visit can end after midnight');

// ── Vehicle drop-offs ─────────────────────────────────────────────────────
check(Appointment::isDropOff('bike_service') && Appointment::isDropOff('car_ac') && !Appointment::isDropOff('salon') && !Appointment::isDropOff('vehicle_wash'), 'bike, car, auto and car AC service are drop-offs; a wash is not');
check(Appointment::offersPickup('car_service', '{"pickup":true}') && !Appointment::offersPickup('car_service', '{}') && !Appointment::offersPickup('salon', '{"pickup":true}'), 'pickup only when a garage says so');
check(Appointment::cleanPickup(null) === null && Appointment::cleanPickup(['address' => '  ']) === null, 'no address, no pickup');
check(Appointment::cleanPickup(['address' => " 12, Gandhi  Road,\n Sivakasi ", 'drop' => true]) === ['address' => '12, Gandhi Road, Sivakasi', 'drop' => true], 'an address is tidied, with drop back');
check(refused(fn() => Appointment::cleanPickup(['address' => 'Home'])), 'a too-short address is refused');
check(Appointment::cleanReadyBy('17:30', '2027-01-05 09:30:00') === '2027-01-05 17:30:00', 'ready-by as a time on the drop-off day');
check(Appointment::cleanReadyBy('2027-01-06 11:00', '2027-01-05 09:30:00') === '2027-01-06 11:00:00', 'or the next day');
check(refused(fn() => Appointment::cleanReadyBy('09:00', '2027-01-05 09:30:00')), 'not before the drop-off');
check(refused(fn() => Appointment::cleanReadyBy('2027-01-20 10:00', '2027-01-05 09:30:00')), 'not more than 7 days on');
check(refused(fn() => Appointment::cleanReadyBy('soon', '2027-01-05 09:30:00')), 'a time is needed');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
