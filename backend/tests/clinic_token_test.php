<?php

require_once __DIR__ . '/../src/ClinicToken.php';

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

$ok = ClinicToken::cleanSetup(['minutes' => '12', 'sessions' => [
    ['name' => ' Evening ', 'start' => '17', 'end' => '21:00', 'limit' => '40'],
    ['name' => 'Morning', 'start' => '9:30', 'end' => '13:00', 'limit' => 30],
]]);
check($ok === ['minutes' => 12, 'sessions' => [['name' => 'Morning', 'start' => '09:30', 'end' => '13:00', 'limit' => 30], ['name' => 'Evening', 'start' => '17:00', 'end' => '21:00', 'limit' => 40]]], 'sessions are tidied and sorted by start');
check(ClinicToken::cleanSetup(null) === null && ClinicToken::cleanSetup(['on' => false]) === null, 'tokens off: exact times');
check((string)refused(fn() => ClinicToken::cleanSetup(['minutes' => 2, 'sessions' => []])) === 'Minutes per patient: 3 to 60', 'minutes per patient have limits');
check((string)refused(fn() => ClinicToken::cleanSetup(['minutes' => 10, 'sessions' => []])) === 'Add at least one session', 'a session is needed');
check(str_contains((string)refused(fn() => ClinicToken::cleanSetup(['minutes' => 10, 'sessions' => [['name' => 'A1', 'start' => '9', 'end' => '13', 'limit' => 5], ['name' => 'B1', 'start' => '12', 'end' => '15', 'limit' => 5]]])), 'overlap'), 'sessions must not overlap');
check(str_contains((string)refused(fn() => ClinicToken::cleanSetup(['minutes' => 10, 'sessions' => [['name' => 'Quick', 'start' => '9', 'end' => '9:15', 'limit' => 5]]])), '30 minutes'), 'a session lasts 30 minutes at least');
check(str_contains((string)refused(fn() => ClinicToken::cleanSetup(['minutes' => 10, 'sessions' => [['name' => 'Morning', 'start' => '9', 'end' => '13', 'limit' => 0]]])), 'Tokens in Morning'), 'a session takes 1 token at least');
check(ClinicToken::isTokenKind('dentist') && ClinicToken::isTokenKind('vet_clinic') && !ClinicToken::isTokenKind('salon'), 'clinics, dentists and vets can give tokens');
check(ClinicToken::setupOf('clinic', json_encode($ok)) === $ok && ClinicToken::setupOf('salon', json_encode($ok)) === null && ClinicToken::setupOf('clinic', null) === null, 'the stored setup, for clinics only');

$morning = ['name' => 'Morning', 'start' => '09:30', 'end' => '13:00', 'limit' => 30];
check(ClinicToken::estimate('2027-01-06', $morning, 12, 1) === '2027-01-06 09:30:00', 'token 1 at the start');
check(ClinicToken::estimate('2027-01-06', $morning, 12, 6) === '2027-01-06 10:30:00', 'token 6 after five patients');
check(ClinicToken::liveEstimate('2027-01-06 10:30:00', 6, 0, 12, '2027-01-06 09:00:00') === '2027-01-06 10:30:00', 'before calling starts, the plan');
check(ClinicToken::liveEstimate('2027-01-06 10:30:00', 6, 2, 12, '2027-01-06 10:20:00') === '2027-01-06 11:08:00', 'running late: now plus the patients ahead');
check(ClinicToken::liveEstimate('2027-01-06 10:30:00', 6, 4, 12, '2027-01-06 09:40:00') === '2027-01-06 10:30:00', 'running early: never before the plan');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
