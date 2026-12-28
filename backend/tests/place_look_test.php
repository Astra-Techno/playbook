<?php

require_once __DIR__ . '/../src/PlaceLook.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

// The kind printed on a ticket comes from the place's category; old places with none are sports venues.
check(PlaceLook::kind(null) === BusinessCategory::ALL['sports']['label'], 'a place with no category is a sports venue');
check(PlaceLook::kind('') === BusinessCategory::ALL['sports']['label'], 'an empty category is a sports venue');
check(PlaceLook::kind('salon') === BusinessCategory::ALL['salon']['label'], 'a salon reads as its label');
check(PlaceLook::kind('no_such_kind') === null, 'an unknown category gives no label');

exit($failed ? 1 : 0);
