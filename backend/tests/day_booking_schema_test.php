<?php

require_once __DIR__ . '/../src/Controllers/PlacesController.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$type = fn(string $name, array $types = []) => PlacesController::inferType($name, $types);

// Halls are recognised by name or by Google's place type.
check($type('Sri Murugan Kalyana Mandapam') === 'hall', 'a kalyana mandapam is a hall');
check($type('Sivakasi Thirumana Mahal') === 'hall', 'a mahal is a hall');
check($type('Royal Marriage Hall') === 'hall', 'a marriage hall is a hall');
check($type('Grand Banquet') === 'hall', 'a banquet is a hall');
check($type('City Convention Centre') === 'hall', 'a convention centre is a hall');
check($type('Lakshmi Party Hall') === 'hall', 'a party hall is a hall');
check($type('ஸ்ரீ முருகன் திருமண மண்டபம்') === 'hall', 'a Tamil-script mandapam is a hall');
check($type('Anbu Residency', ['wedding_venue', 'point_of_interest']) === 'hall', "Google's wedding_venue type makes a hall");
check($type('Star Events', ['event_venue']) === 'hall', "Google's event_venue type makes a hall");

// Sports places stay sports, even when "hall" is in the name.
check($type('Smash Badminton Hall') === 'shuttle', 'a badminton hall stays badminton');
check($type('Indoor Sports Hall') === 'other', 'a bare "hall" is not a wedding hall');
check($type('Mahal Box Cricket') === 'cricket', 'a sport in the name wins over "mahal"');
check($type('Hallmark Fitness') === 'gym', '"Hallmark" is not a hall');
check($type('Tawker Sports Club') === 'other', 'an unrelated club stays other');

// The migration only adds: no DROP, no data rewrites, every new table guarded.
$sql = (string)file_get_contents(__DIR__ . '/../migrations/054_day_booking.sql');
$statements = array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', $sql))));
check(count(array_filter($statements, fn($s) => !preg_match('/^(ALTER TABLE \w+ (ADD|MODIFY) |CREATE TABLE IF NOT EXISTS )/i', $s))) === 0, 'every statement only adds a table, column or index, or widens a type');
check(count(array_filter($statements, fn($s) => stripos($s, 'CREATE TABLE') === 0 && stripos($s, 'IF NOT EXISTS') === false)) === 0, 'every new table is CREATE TABLE IF NOT EXISTS');
check(str_contains($sql, "category VARCHAR(20) NOT NULL DEFAULT 'sports'"), 'existing venues default to sports');
check(str_contains($sql, "ENUM('hourly', 'subscription', 'day', 'appointment', 'visit')"), 'bookings keep every type: this file runs again on each upgrade');
check(str_contains($sql, "ENUM('booking','subscription','tournament','balance')"), 'payments keep their old types and add balance');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
