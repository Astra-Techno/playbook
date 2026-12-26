<?php

require_once __DIR__ . '/../src/BusinessCategory.php';
require_once __DIR__ . '/../src/CommerceSettings.php';
require_once __DIR__ . '/../src/DayBookingSchema.php';
require_once __DIR__ . '/../src/Models/Court.php';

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

// ── The registry is well formed ────────────────────────────────────────────
$tamil = require __DIR__ . '/../lang/ta.php';
foreach (BusinessCategory::ALL as $key => $c) {
    $ok = preg_match('/^[a-z_]{2,20}$/', $key) && isset(BusinessCategory::MODELS[$c['model']]) && $c['label'] !== ''
        && isset(BusinessCategory::SECTORS[$c['sector']]) && in_array($c['price'], BusinessCategory::PRICES, true)
        && $c['where'] && !array_diff($c['where'], BusinessCategory::WHERE)
        && $c['regions'] && !array_filter($c['regions'], fn($r) => $r !== 'all' && !preg_match('/^[A-Z]{2}$/', $r))
        && ($tamil['category'][$key] ?? '') !== '' && $tamil['category'][$key] !== $c['label'];
    foreach ($c['details'] as $field => $f) {
        $ok = $ok && preg_match('/^[a-z_]+$/', $field) && in_array($f['type'], ['bool', 'number', 'enum'], true)
            && ($f['type'] !== 'enum' || !empty($f['options']));
    }
    check((bool)$ok, "$key: a known model, sector, price and places, regions as country codes, a Tamil name, valid details");
}
foreach (BusinessCategory::SECTORS as $key => $label) check(($tamil['sector'][$key] ?? '') !== '', "sector $key has a Tamil name");
check(!array_diff_key($tamil['category'], BusinessCategory::ALL) && !array_diff_key($tamil['sector'], BusinessCategory::SECTORS), 'the Tamil file names no kind or sector that does not exist');
check(strlen('farmhouse') <= 20, 'category keys fit courts.category (VARCHAR 20)');

// ── Booking models ─────────────────────────────────────────────────────────
check(BusinessCategory::model('hall') === 'session' && BusinessCategory::model('farmhouse') === 'session', 'halls and farm houses are booked by the session');
check(BusinessCategory::model('sports') === 'slot' && BusinessCategory::model(null) === 'slot' && BusinessCategory::model('unknown') === 'slot', 'courts, and anything unknown, are booked by the hour as before');
check(BusinessCategory::withModel('session') === ['hall', 'farmhouse', 'studio', 'community_hall', 'temple_hall'], 'the session API serves every session category');
$cat = BusinessCategory::catalogue();
check(count($cat) === count(BusinessCategory::ALL) && $cat[1]['key'] === 'hall' && $cat[1]['bookable'] === true && $cat[1]['details'][1]['key'] === 'ac' && $cat[1]['details'][1]['filter'] === true, 'the catalogue lists each kind with its model, details and filters');
check(BusinessCategory::MODELS['quote'] === true && BusinessCategory::MODELS['appointment'] === true && BusinessCategory::MODELS['visit'] === true, 'jobs priced by quote, appointments and home visits can be booked');
check(BusinessCategory::bookable('salon') && BusinessCategory::bookable('clinic') && BusinessCategory::bookable('plumber') && BusinessCategory::bookable('electrician'), 'kinds needing a licence are bookable; each place waits for its check (licence_test)');
check($cat[1]['label_ta'] === 'திருமண மண்டபம்' && $cat[1]['sector'] === 'venues' && $cat[1]['sector_label_ta'] !== '' && $cat[1]['where'] === ['place'], 'the catalogue gives Tamil names, sector and where');
check(BusinessCategory::label('caterer', 'ta') === 'கேட்டரிங் சேவை' && BusinessCategory::label('caterer', 'hi') === 'Caterers' && BusinessCategory::label('caterer', '../x') === 'Caterers', 'a missing language or a bad code falls back to English');
$keys = fn($list) => array_column($list, 'key');
check(in_array('nadaswaram', $keys(BusinessCategory::catalogue('IN')), true) && !in_array('nadaswaram', $keys(BusinessCategory::catalogue('GB')), true) && in_array('caterer', $keys(BusinessCategory::catalogue('GB')), true), 'a country sees only the kinds that make sense there');
check(count(BusinessCategory::catalogue()) === count(BusinessCategory::ALL), 'without a country, every kind is listed');
check(BusinessCategory::withModel('session') === ['hall', 'farmhouse', 'studio', 'community_hall', 'temple_hall'] && BusinessCategory::withModel('quote') !== [], 'only halls join the session API');
$sql = Court::hourlyOnlySql('c');
check(str_contains($sql, "'hall'") && str_contains($sql, "'caterer'") && str_contains($sql, "'salon'") && !str_contains(explode('NOT IN', $sql)[1], "'sports'"), 'sports lists hide every kind not booked by the hour');

// ── Details ────────────────────────────────────────────────────────────────
$hall = BusinessCategory::cleanDetails('hall', ['ac' => 'full', 'rooms' => '8', 'veg_only' => true, 'parking_cars' => null]);
check($hall === ['ac' => 'full', 'rooms' => 8, 'veg_only' => true], 'hall details are checked and tidied');
check(rejected(fn() => BusinessCategory::cleanDetails('hall', ['pool' => true])), 'a detail of another kind is refused (a hall has no pool field)');
check(rejected(fn() => BusinessCategory::cleanDetails('hall', ['ac' => 'yes'])), 'an enum outside its options is refused');
check(rejected(fn() => BusinessCategory::cleanDetails('hall', ['rooms' => 2.5])) && rejected(fn() => BusinessCategory::cleanDetails('hall', ['rooms' => -1])), 'numbers are whole and not negative');
check(rejected(fn() => BusinessCategory::cleanDetails('farmhouse', ['pool' => 'yes'])), 'yes/no details take true or false');
check(rejected(fn() => BusinessCategory::cleanDetails('nope', [])), 'an unknown kind is refused');

// ── Filters ────────────────────────────────────────────────────────────────
check(BusinessCategory::matches('hall', $hall, ['ac' => 'full', 'veg_only' => '1', 'rooms' => '5']), 'a hall matching every filter is listed');
check(!BusinessCategory::matches('hall', $hall, ['rooms' => '10']), 'too few rooms is not');
check(!BusinessCategory::matches('hall', ['ac' => 'none'], ['ac' => 'full']), 'the wrong AC is not');
check(!BusinessCategory::matches('farmhouse', ['rooms' => 3], ['pool' => '1']), 'a farm house without a pool is not, when a pool is asked for');
check(BusinessCategory::matches('farmhouse', ['rooms' => 3], ['veg_only' => '1', 'lat' => '13.0']), "another kind's filters and other parameters are ignored");

// ── Terms follow the booking model ─────────────────────────────────────────
check(isset(CommerceSettings::MODEL_DEFAULTS['session']) && !isset(CommerceSettings::MODEL_DEFAULTS['slot']), 'session places start from the long cancellation terms; courts keep the platform terms');

// ── Migration ──────────────────────────────────────────────────────────────
foreach (DayBookingSchema::FILES as $file) check(is_file(__DIR__ . '/../migrations/' . $file), "$file exists");
$sql = preg_replace('/^--.*$/m', '', (string)file_get_contents(__DIR__ . '/../migrations/055_booking_profiles.sql'));
$statements = array_values(array_filter(array_map('trim', explode(';', $sql))));
check(count($statements) === 1 && str_starts_with($statements[0], 'CREATE TABLE IF NOT EXISTS booking_profiles'), '055 only adds booking_profiles, safely re-runnable');
check(str_contains($statements[0], 'details           LONGTEXT') && str_contains($statements[0], 'advance_percent   DECIMAL(5,2) NOT NULL DEFAULT 25.00') && str_contains($statements[0], 'balance_due_days  INT NOT NULL DEFAULT 7'), 'details are JSON text; advance 25% and balance 7 days by default');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
