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
expect_push('a business push goes to the business app\'s loud channel', (Push::message('tok', 'New booking', 'x', ['for' => 'business'])['android']['notification']['channel_id'] ?? '') === 'new_orders');
expect_push('a customer push keeps the default channel', !isset(Push::message('tok', 'a', 'b', ['for' => 'customer'])['android']['notification']['channel_id']));
expect_push('pushes pop up (high priority)', $m['android']['notification']['notification_priority'] === 'PRIORITY_HIGH');
expect_push('no data means no data key', !isset(Push::message('tok', 'a', 'b', [])['data']));
// The admin push check stops at the first step that fails and says why.
$db = new PDO('sqlite::memory:');
putenv('FCM_SERVICE_ACCOUNT_FILE=');
$c = Push::check($db, 1, false);
expect_push('check: no setting is the failing step', !$c['ok'] && count($c['steps']) === 1 && str_contains($c['steps'][0]['detail'], 'not set'));
putenv('FCM_SERVICE_ACCOUNT_FILE=secrets/missing-firebase.json');
$c = Push::check($db, 1, false);
expect_push('check: a relative path is read from the backend folder', str_contains($c['steps'][1]['detail'], dirname(__DIR__) . '/secrets/missing-firebase.json') && !$c['steps'][1]['ok']);
$bad = tempnam(sys_get_temp_dir(), 'fcm');
file_put_contents($bad, '{"type":"service_account"}');
putenv("FCM_SERVICE_ACCOUNT_FILE=$bad");
$c = Push::check($db, 1, false);
expect_push('check: a file that is not a service account', !end($c['steps'])['ok'] && str_contains(end($c['steps'])['detail'], 'service-account'));
unlink($bad);
putenv('FCM_SERVICE_ACCOUNT_FILE=');
expect_push('404 means the app was removed', Push::tokenIsDead(404, ''));
expect_push('UNREGISTERED means the token is dead', Push::tokenIsDead(400, '{"error":{"details":[{"errorCode":"UNREGISTERED"}]}}'));
expect_push('a server error keeps the token', !Push::tokenIsDead(500, 'UNREGISTERED'));

echo "push ok\n";
