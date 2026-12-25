<?php

require_once __DIR__ . '/../src/ServiceBooking.php';
require_once __DIR__ . '/../src/CommerceSettings.php';
require_once __DIR__ . '/../src/DayBookingSchema.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
function rejected(callable $fn): bool
{
    try { $fn(); return false; } catch (InvalidArgumentException $e) { return true; }
}

// ── Which kinds are services ───────────────────────────────────────────────
check(ServiceBooking::isService('caterer') && ServiceBooking::isService('nadaswaram') && ServiceBooking::isService('photographer'), 'caterers, nadaswaram and photographers are priced per job');
check(!ServiceBooking::isService('hall') && !ServiceBooking::isService('sports') && !ServiceBooking::isService(null) && !ServiceBooking::isService('salon'), 'halls, courts, unknown kinds and salons are not');
check(CommerceSettings::MODEL_ALIASES[BusinessCategory::QUOTE] === BusinessCategory::SESSION, 'services start from the same cancellation terms as halls');

// ── A date's window ────────────────────────────────────────────────────────
check(ServiceBooking::window('2027-02-14', '06:00', '14:00') === ['2027-02-14 06:00:00', '2027-02-14 14:00:00'], 'a morning event');
check(ServiceBooking::window('2027-02-14', '18:00', '01:00') === ['2027-02-14 18:00:00', '2027-02-15 01:00:00'], 'an end before the start is the next day');
check(ServiceBooking::window('2027-02-28', '20:00', '20:00') === ['2027-02-28 20:00:00', '2027-03-01 20:00:00'], 'the same time is a full day, across a month end');
check(ServiceBooking::window('2027-02-14', null, '') === ['2027-02-14 06:00:00', '2027-02-14 22:00:00'], 'no times means 6 AM to 10 PM');
check(rejected(fn() => ServiceBooking::window('2027-02-14', '6am', null)) && rejected(fn() => ServiceBooking::window('2027-02-14', '24:00', null)), 'times are HH:MM');

// ── How busy a time is ─────────────────────────────────────────────────────
$a = ['2027-02-14 06:00:00', '2027-02-14 14:00:00'];
$b = ['2027-02-14 17:00:00', '2027-02-14 23:00:00'];
$c = ['2027-02-14 10:00:00', '2027-02-14 12:00:00'];
$day = ['2027-02-14 00:00:00', '2027-02-15 00:00:00'];
check(ServiceBooking::peak([$a, $b], ...$day) === 1, 'a lunch and a dinner are one at a time');
check(ServiceBooking::peak([$a, $b, $c], ...$day) === 2, 'a function during the lunch makes two at once');
check(ServiceBooking::peak([['2027-02-14 06:00:00', '2027-02-14 10:00:00'], ['2027-02-14 10:00:00', '2027-02-14 12:00:00']], ...$day) === 1, 'back-to-back events do not overlap');
check(ServiceBooking::peak([['2027-02-13 20:00:00', '2027-02-14 02:00:00'], $a], ...$day) === 1, 'an event from the night before counts for its part of the day');
check(ServiceBooking::peak([], ...$day) === 0 && ServiceBooking::peak([['2027-02-15 06:00:00', '2027-02-15 08:00:00']], ...$day) === 0, 'nothing on the day is zero');

check(ServiceBooking::status(0, 0, 2, false, false) === 'free' && ServiceBooking::status(1, 0, 2, false, false) === 'free', 'room left is free');
check(ServiceBooking::status(1, 1, 2, false, false) === 'held', 'full only because of quotes is held');
check(ServiceBooking::status(2, 0, 2, false, false) === 'booked', 'full with bookings is booked');
check(ServiceBooking::status(0, 0, 2, true, false) === 'blocked' && ServiceBooking::status(0, 0, 2, false, true) === 'past', 'a blocked or past date is neither');
check(ServiceBooking::status(0, 0, 0, false, false) === 'free' && ServiceBooking::status(1, 0, 0, false, false) === 'booked', 'no number set counts as one event at a time');

// ── Setup ──────────────────────────────────────────────────────────────────
$current = ['events_at_once' => 1, 'price_from_paise' => null, 'service_area_km' => null];
check(ServiceBooking::cleanSetup(['events_at_once' => '3', 'price_from' => '250', 'area_km' => 60], $current) === ['events_at_once' => 3, 'price_from_paise' => 25000, 'service_area_km' => 60], 'events at once, a starting price and a distance are kept');
check(ServiceBooking::cleanSetup(['price_from' => null, 'area_km' => ''], ['events_at_once' => 2, 'price_from_paise' => 25000, 'service_area_km' => 60]) === ['price_from_paise' => null, 'service_area_km' => null, 'events_at_once' => 2], 'a price and a distance can be cleared');
check(ServiceBooking::cleanSetup([], $current) === $current, 'nothing sent changes nothing');
foreach ([['events_at_once' => 0], ['events_at_once' => 21], ['events_at_once' => 1.5], ['price_from' => 0], ['area_km' => 501], ['area_km' => 2.5]] as $bad) {
    check(rejected(fn() => ServiceBooking::cleanSetup($bad, $current)), 'refused: ' . json_encode($bad));
}

// ── Where the event is ─────────────────────────────────────────────────────
check(ServiceBooking::cleanVenue(['venue_court_id' => '7', 'venue_text' => 'ignored']) === ['venue_court_id' => 7, 'venue_text' => null], 'a hall in the app wins over typed text');
check(ServiceBooking::cleanVenue(['venue_text' => '  Our house, Velayutham Rd ']) === ['venue_court_id' => null, 'venue_text' => 'Our house, Velayutham Rd'], 'or an address');
check(rejected(fn() => ServiceBooking::cleanVenue([])) && rejected(fn() => ServiceBooking::cleanVenue(['venue_text' => 'ab'])) && rejected(fn() => ServiceBooking::cleanVenue(['venue_court_id' => 'x'])), 'one of them is needed');

// ── Migration ──────────────────────────────────────────────────────────────
check(in_array('057_services.sql', DayBookingSchema::FILES, true), '057 runs with the day-booking migrations');
$sql = preg_replace('/^--.*$/m', '', (string)file_get_contents(__DIR__ . '/../migrations/057_services.sql'));
$statements = array_values(array_filter(array_map('trim', explode(';', $sql))));
check(count($statements) === 4 && !array_filter($statements, fn($s) => !str_starts_with($s, 'ALTER TABLE') || !str_contains($s, 'ADD COLUMN')), '057 only adds columns, safely re-runnable');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
