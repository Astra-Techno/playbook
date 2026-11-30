<?php

require_once __DIR__ . '/../src/TournamentDraft.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) {
        echo "ok  $message\n";
        return;
    }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$draft = TournamentDraft::fromInput([
    'title' => ' City Open ',
    'sport' => 'Badminton',
    'visibility' => 'public',
    'start_time' => '2026-12-01 09:00:00',
], 12);
check($draft['ok'] === true, 'a signed-in user can draft an event');
check($draft['tournament']['status'] === 'draft', 'a new event stays a draft');
check($draft['tournament']['court_id'] === null, 'a venue is optional');
check($draft['tournament']['created_by'] === 12 && $draft['organizer']['role'] === 'organizer', 'the creator is the organizer without becoming a venue owner');
check($draft['tournament']['visibility'] === 'public' && $draft['tournament']['timezone'] === 'Asia/Kolkata', 'visibility and timezone are stored on the event');

$forced = TournamentDraft::fromInput(['title' => 'Open', 'sport' => 'Tennis', 'status' => 'published'], 4);
check($forced['tournament']['status'] === 'draft', 'the client cannot publish through the draft');

check(TournamentDraft::fromInput(['title' => '', 'sport' => 'Tennis'], 4)['ok'] === false, 'a title is required');
check(TournamentDraft::fromInput(['title' => 'Open', 'sport' => 'Tennis', 'visibility' => 'hidden'], 4)['ok'] === false, 'an unknown visibility is rejected');
check(TournamentDraft::fromInput(['title' => 'Open', 'sport' => 'Tennis', 'start_time' => 'tomorrow'], 4)['ok'] === false, 'a time must be a full datetime');

$sql = file_get_contents(__DIR__ . '/../migrations/022_tournaments.sql');
foreach (TournamentDraft::TABLES as $table) {
    check(str_contains($sql, 'CREATE TABLE IF NOT EXISTS ' . $table . ' ('), $table . ' is in the migration');
}
check(!str_contains($sql, 'event_registrations') && !str_contains($sql, 'tournament_matches'), 'draws and the partner event_* names are not in this migration');

$run = TournamentDraft::fromInput(['title' => 'Sivakasi 5K', 'sport' => 'running', 'kind' => 'run', 'place' => 'Bus stand', 'description' => 'Start at 5:30 AM', 'lat' => '9.4533', 'lng' => '77.8024'], 4);
check($run['ok'] && $run['tournament']['kind'] === 'run', 'a run is an event kind');
check($run['tournament']['place'] === 'Bus stand' && $run['tournament']['lat'] === 9.4533, 'place and map point are kept');
check(TournamentDraft::fromInput(['title' => 'X', 'sport' => 'cricket'], 4)['tournament']['kind'] === 'tournament', 'kind defaults to tournament');
check(TournamentDraft::fromInput(['title' => 'X', 'sport' => 'cricket', 'kind' => 'party'], 4)['ok'] === false, 'an unknown kind is refused');
check(TournamentDraft::fromInput(['title' => 'X', 'sport' => 'cricket', 'lat' => '200', 'lng' => '77'], 4)['ok'] === false, 'a bad map point is refused');
check(TournamentDraft::fromInput(['title' => 'X', 'sport' => 'cricket', 'lat' => '9.4'], 4)['tournament']['lat'] === null, 'half a map point is ignored');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
