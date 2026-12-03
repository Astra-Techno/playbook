<?php

require_once __DIR__ . '/../src/Push.php';

function expect_push($label, $condition) {
    if (!$condition) {
        fwrite(STDERR, "FAIL $label\n");
        exit(1);
    }
    echo "PASS $label\n";
}

$m = Push::message('tok', 'Booked', 'See you at 6', ['type' => 'booking', 'court_id' => 7, 'none' => null]);
expect_push('the device token is set', $m['token'] === 'tok');
expect_push('title and body go in the notification', $m['notification'] === ['title' => 'Booked', 'body' => 'See you at 6']);
expect_push('data values become strings', $m['data'] === ['type' => 'booking', 'court_id' => '7']);
expect_push('no data means no data key', !isset(Push::message('tok', 'a', 'b', [])['data']));
expect_push('404 means the app was removed', Push::tokenIsDead(404, ''));
expect_push('UNREGISTERED means the token is dead', Push::tokenIsDead(400, '{"error":{"details":[{"errorCode":"UNREGISTERED"}]}}'));
expect_push('a server error keeps the token', !Push::tokenIsDead(500, 'UNREGISTERED'));

echo "push ok\n";
