<?php

// Licence check rules without a database: which kinds need one, what a business sends, the file,
// where a check stands, the visibility rule and the reminders (docs/services/LICENCES.md).

require_once __DIR__ . '/../src/LicenceCheck.php';
require_once __DIR__ . '/../src/VenuePublicationPolicy.php';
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

$today = '2027-01-10';

// ── Which kinds ────────────────────────────────────────────────────────────
$kinds = LicenceCheck::kinds();
sort($kinds);
check($kinds === ['clinic', 'dentist', 'electrician', 'eye_clinic', 'lab_test', 'pest_control', 'physiotherapy', 'siddha', 'termite_control', 'vet_clinic'], 'ten kinds need a licence: health care, vets, electricians, pest and termite control');
check(!array_diff($kinds, array_keys(LicenceCheck::DOCS)), 'each of them says what to send');
foreach ($kinds as $k) check(!empty(LicenceCheck::DOCS[$k]['doc']) && !empty(LicenceCheck::DOCS[$k]['issued_by']), "$k says what to send and who issues it");
check(!LicenceCheck::needed('plumber') && !LicenceCheck::needed('salon') && !LicenceCheck::needed(null) && !LicenceCheck::needed('nonsense'), 'plumbers and salons need none');
check(in_array('063_licences.sql', DayBookingSchema::FILES, true), 'migration 063 is applied with the others');

// ── What a business sends ──────────────────────────────────────────────────
$good = ['number' => ' tnelb/ec  1234 ', 'holder_name' => ' Murugan  K ', 'valid_until' => '2028-03-31'];
$c = LicenceCheck::clean('electrician', $good, $today);
check($c['number'] === 'TNELB/EC 1234' && $c['holder_name'] === 'Murugan K', 'the number is upper-cased, spaces tidied');
check($c['issued_by'] === 'Tamil Nadu Electrical Licensing Board' && $c['valid_until'] === '2028-03-31', 'who issued it defaults by kind');
check(LicenceCheck::clean('clinic', ['issued_by' => 'National Medical Commission'] + $good, $today)['issued_by'] === 'National Medical Commission', 'a business can say another body issued it');
check(LicenceCheck::clean('dentist', ['no_end_date' => 'true', 'valid_until' => ''] + $good, $today)['valid_until'] === null, 'a registration for life has no end date');
check(str_contains((string)refused(fn() => LicenceCheck::clean('plumber', $good, $today)), 'needs no licence'), 'a plumber is refused');
check(str_contains((string)refused(fn() => LicenceCheck::clean('electrician', ['number' => ''] + $good, $today)), 'Enter the licence'), 'a number is needed');
check(str_contains((string)refused(fn() => LicenceCheck::clean('electrician', ['number' => 'AB#12'] + $good, $today)), 'as it is on the certificate'), 'odd signs in the number are refused');
check(str_contains((string)refused(fn() => LicenceCheck::clean('electrician', ['number' => 'A1'] + $good, $today)), 'as it is'), 'too short a number is refused');
check(str_contains((string)refused(fn() => LicenceCheck::clean('electrician', ['holder_name' => 'K'] + $good, $today)), 'name on the certificate'), 'the name on it is needed');
check(str_contains((string)refused(fn() => LicenceCheck::clean('electrician', ['valid_until' => ''] + $good, $today)), 'No end date'), 'an end date, or no end date');
check(str_contains((string)refused(fn() => LicenceCheck::clean('electrician', ['valid_until' => '2028-02-30'] + $good, $today)), 'as on the certificate'), 'a date that does not exist');
check(str_contains((string)refused(fn() => LicenceCheck::clean('electrician', ['valid_until' => '2027-01-09'] + $good, $today)), 'already run out'), 'a licence that has run out');
check(LicenceCheck::clean('electrician', ['valid_until' => $today] + $good, $today)['valid_until'] === $today, 'one ending today is still good');

// ── The file ───────────────────────────────────────────────────────────────
check(LicenceCheck::fileType('image/jpeg', 2000) === 'jpg' && LicenceCheck::fileType('application/pdf', 2000) === 'pdf', 'photos and PDFs are taken');
check(str_contains((string)refused(fn() => LicenceCheck::fileType('text/html', 200)), 'photo'), 'other files are refused');
check(str_contains((string)refused(fn() => LicenceCheck::fileType('image/png', LicenceCheck::MAX_BYTES + 1)), '5 MB'), 'files over 5 MB are refused');
check(str_contains((string)refused(fn() => LicenceCheck::fileType('image/png', 0)), 'Add a photo'), 'an empty file is refused');

// ── Where a check stands ───────────────────────────────────────────────────
$a = ['id' => 1, 'valid_until' => '2028-01-01'];
check(LicenceCheck::state(null, null, null, $today) === 'none', 'nothing sent yet');
check(LicenceCheck::state(null, ['id' => 2], null, $today) === 'pending', 'sent, waiting');
check(LicenceCheck::state($a, null, null, $today) === 'approved', 'approved');
check(LicenceCheck::state(['id' => 1, 'valid_until' => null], null, null, $today) === 'approved', 'approved for life');
check(LicenceCheck::state(['id' => 1, 'valid_until' => '2027-02-01'], null, null, $today) === 'expiring', 'ends within 30 days');
check(LicenceCheck::state(['id' => 1, 'valid_until' => '2027-01-01'], null, null, $today) === 'expired', 'ran out');
check(LicenceCheck::state($a, ['id' => 3], null, $today) === 'pending', 'a renewal waiting shows as waiting');
check(LicenceCheck::state(null, null, ['id' => 4], $today) === 'rejected', 'rejected, nothing approved');

// ── Who customers can find ─────────────────────────────────────────────────
check(LicenceCheck::cleared(['category' => 'plumber'], $today) && LicenceCheck::cleared([], $today), 'kinds without a licence are always cleared');
check(!LicenceCheck::cleared(['category' => 'electrician', 'licence_until' => null], $today), 'an electrician without a checked licence is hidden');
check(!LicenceCheck::cleared(['category' => 'electrician'], $today), 'a row read without the column stays hidden');
check(LicenceCheck::cleared(['category' => 'electrician', 'licence_until' => $today], $today), 'shown up to its last day');
check(!LicenceCheck::cleared(['category' => 'electrician', 'licence_until' => '2027-01-09'], $today), 'hidden the day after');
check(LicenceCheck::cleared(['category' => 'clinic', 'licence_until' => LicenceCheck::NO_END], $today), 'a registration for life stays shown');
$live = ['publication_state' => 'live', 'claim_status' => null, 'suspended_at' => null];
check(VenuePublicationPolicy::visible($live + ['category' => 'salon']) && !VenuePublicationPolicy::visible($live + ['category' => 'dentist', 'licence_until' => null]), 'the visibility rule includes the licence');
$sql = LicenceCheck::clearedSql('c', $today);
check(str_contains($sql, "'electrician'") && str_contains($sql, "c.licence_until >= '2027-01-10'") && str_contains(VenuePublicationPolicy::visibleSql('x'), 'x.licence_until'), 'the SQL rule says the same');
check(!str_contains(LicenceCheck::clearedSql("c'; DROP", "2027'--"), "'--"), 'the SQL rule takes only safe characters');

// ── Reminders ──────────────────────────────────────────────────────────────
check(LicenceCheck::reminderFor('2027-02-20', $today) === null, 'nothing 41 days ahead');
check(LicenceCheck::reminderFor('2027-02-09', $today) === '30', 'a month ahead');
check(LicenceCheck::reminderFor('2027-01-17', $today) === '7', 'a week ahead');
check(LicenceCheck::reminderFor($today, $today) === '7', 'on the last day, still the week reminder');
check(LicenceCheck::reminderFor('2027-01-09', $today) === 'expired', 'after it ends');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
