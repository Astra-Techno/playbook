<?php

// Visit rules without a database: which kinds book visits, the setup, arrival windows, the
// distance check and the address (docs/services/VISITS.md).

require_once __DIR__ . '/../src/Visit.php';
require_once __DIR__ . '/../src/LicenceCheck.php';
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
check(Visit::bookable('ac_service') && Visit::bookable('plumber') && Visit::bookable('deep_cleaning') && Visit::bookable('vehicle_battery'), 'AC service, plumbers, cleaning and batteries book visits');
check(Visit::bookable('electrician') && Visit::bookable('pest_control') && LicenceCheck::needed('electrician') && LicenceCheck::needed('pest_control') && !LicenceCheck::needed('plumber'), 'electricians and pest control book visits once their licence is checked');
check(!Visit::isVisit('salon') && !Visit::isVisit('caterer') && !Visit::isVisit(null), 'salons and caterers are not visits');
check(in_array('electrician', Visit::kinds(), true) && in_array('ro_service', Visit::kinds(), true) && count(Visit::kinds()) === 20, 'all twenty visit kinds are served');
check(BusinessCategory::bookable('plumber') && BusinessCategory::bookable('electrician'), 'the catalogue says the same');
check(in_array('061_visits.sql', DayBookingSchema::FILES, true), 'migration 061 is applied with the others');
// The type column is changed by files that run again on each upgrade: each must list every type.
foreach (['054_day_booking.sql', '060_appointments.sql', '061_visits.sql'] as $f) {
    preg_match("/bookings MODIFY(?: COLUMN)? type ENUM\(([^)]*)\)/", (string)file_get_contents(__DIR__ . "/../migrations/$f"), $m);
    check(isset($m[1]) && str_contains($m[1], "'appointment'") && str_contains($m[1], "'visit'"), "$f keeps every booking type");
}

// ── Setup ──────────────────────────────────────────────────────────────────
$s = Visit::cleanSetup(['at_once' => 2, 'open_time' => '09:00', 'close_time' => '19:00', 'closed_days' => [0], 'area_km' => 8], []);
check($s === ['at_once' => 2, 'open_time' => '09:00', 'close_time' => '19:00', 'closed_days' => '0', 'area_km' => 8], 'visits per window, hours, closed Sunday and distance');
check(Visit::cleanSetup(['at_once' => 1], [])['area_km'] === Visit::DEFAULT_AREA_KM, 'distance defaults to 10 km');
check(Visit::cleanSetup([], ['at_once' => 1, 'area_km' => 15])['area_km'] === 15, 'what is not sent stays as it was');
check(str_contains((string)refused(fn() => Visit::cleanSetup([], [])), 'visits you can make'), 'visits per window is needed, in a visit\'s words');
check(refused(fn() => Visit::cleanSetup(['at_once' => 1, 'area_km' => 0], [])) !== null && refused(fn() => Visit::cleanSetup(['at_once' => 1, 'area_km' => 51], [])) !== null
    && refused(fn() => Visit::cleanSetup(['at_once' => 1, 'area_km' => 2.5], [])) !== null, '1 to 50 whole km');
check(refused(fn() => Visit::cleanSetup(['at_once' => 1, 'open_time' => '09:00', 'close_time' => '10:30'], [])) === 'Work at least two hours a day, for one arrival window', 'at least one window a day');

// ── Windows ────────────────────────────────────────────────────────────────
$mon = '2027-01-04';
$w = Visit::windows($mon, '09:00', '19:00', [0], [], 1, '2027-01-01 10:00:00');
check(array_column($w, 'from') === ['09:00', '11:00', '13:00', '15:00', '17:00'] && $w[4]['to'] === '19:00', 'two-hour windows from opening, ending by closing');
check(array_column(Visit::windows($mon, '09:00', '18:00', [], [], 1, '2027-01-01 10:00:00'), 'from') === ['09:00', '11:00', '13:00', '15:00'], 'a short last stretch is not a window');
check(Visit::windows('2027-01-03', '09:00', '19:00', [0], [], 1, '2027-01-01 10:00:00') === [], 'none on a closed weekday');
check(array_column(Visit::windows($mon, '09:00', '19:00', [], [], 1, "$mon 10:30:00"), 'from') === ['13:00', '15:00', '17:00'], 'today, from an hour ahead');
check(array_column(Visit::windows($mon, '09:00', '19:00', [], [], 1, "$mon 10:30:00", -1), 'from') === ['09:00', '11:00', '13:00', '15:00', '17:00'], 'the team can book the window under way');
$busy = [["$mon 11:00:00", "$mon 13:00:00"], ["$mon 11:00:00", "$mon 13:00:00"], ["$mon 13:00:00", "$mon 15:00:00"]];
$two = Visit::windows($mon, '09:00', '19:00', [], $busy, 2, '2027-01-01 10:00:00');
check(!$two[1]['free'] && $two[1]['left'] === 0 && $two[2]['free'] && $two[2]['left'] === 1 && $two[0]['left'] === 2, 'two a window: full at two, one left after one');

// ── Where ──────────────────────────────────────────────────────────────────
check(abs(Visit::km(9.4600, 77.8000, 9.4545, 77.8031) - 0.70) < 0.05, 'straight-line distance in km');
$base = ['lat' => 9.46, 'lng' => 77.80];
$ok = Visit::cleanWhere(['address' => "  12, Gandhi   Street,\n Anna Nagar ", 'lat' => '9.4545', 'lng' => 77.8031], $base, 8, false);
check($ok['address'] === '12, Gandhi Street, Anna Nagar' && $ok['lat'] === 9.4545 && $ok['km'] === 0.7, 'the address is tidied and the distance kept');
check(refused(fn() => Visit::cleanWhere(['address' => '12, Gandhi Street', 'lat' => 9.60, 'lng' => 77.80], $base, 8, false)) === 'This address is 15.6 km away. They travel up to 8 km.', 'too far is refused, with how far');
check(Visit::cleanWhere(['address' => '12, Gandhi Street', 'lat' => 9.60, 'lng' => 77.80], $base, 8, true)['km'] === 15.6, 'the business may take a far job by phone');
check(refused(fn() => Visit::cleanWhere(['address' => '12, Gandhi Street'], $base, 8, false)) === 'Mark the spot on the map', 'a customer marks the spot');
check(refused(fn() => Visit::cleanWhere(['address' => '12, Gandhi Street', 'lat' => 0, 'lng' => 0], $base, 8, false)) === 'Mark the spot on the map', '0, 0 is no spot');
check(Visit::cleanWhere(['address' => '12, Gandhi Street'], $base, 8, true)['lat'] === null, 'a phone booking may give the address alone');
check(refused(fn() => Visit::cleanWhere(['address' => 'Home', 'lat' => 9.46, 'lng' => 77.8], $base, 8, false)) !== null, 'an address needs house, street and area');
check(Visit::base(['lat' => null, 'lng' => null]) === null && Visit::base(['lat' => '0', 'lng' => '0']) === null && Visit::base(['lat' => '9.46', 'lng' => '77.8']) === ['lat' => 9.46, 'lng' => 77.8], 'a business base on the map');

// ── Words ──────────────────────────────────────────────────────────────────
check(Visit::whenLine('2027-01-04 11:00:00', '2027-01-04 13:00:00') === 'Mon 4 Jan, 11 AM–1 PM', 'a window across noon');
check(Visit::whenLine('2027-01-04 09:00:00', '2027-01-04 11:00:00') === 'Mon 4 Jan, 9–11 AM', 'a morning window');
check(Visit::whenLine('2027-01-04 13:30:00', '2027-01-04 15:30:00') === 'Mon 4 Jan, 1:30–3:30 PM', 'a window off the hour');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
