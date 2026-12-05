<?php

require_once __DIR__ . '/../src/PayoutRequest.php';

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

$ok = PayoutRequest::plan(600, 250, false, ' bank ');
check($ok['ok'] === true && $ok['amount'] === 250.0 && $ok['note'] === 'bank', 'an amount within the unpaid balance can be requested');
check(PayoutRequest::plan(600, 250, true, '')['ok'] === false, 'a second request waits until the open one is closed');
check(PayoutRequest::plan(600, 0, false, '')['ok'] === false, 'a zero amount is refused');
check(PayoutRequest::plan(100, 150, false, '')['ok'] === false, 'a request cannot pass what has not yet been paid out');
check(PayoutRequest::plan(100, 50, false, str_repeat('a', 201))['ok'] === false, 'a long note is refused');

if (!in_array('sqlite', PDO::getAvailableDrivers(), true)) {
    echo "skip settleOpen checks: pdo_sqlite not installed
";
} else {
$db = new PDO('sqlite::memory:');
$db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
PayoutRequest::settleOpen($db, 7);
check(true, 'settling with no request table yet is a no-op');
$db->exec("CREATE TABLE payout_requests (id INTEGER PRIMARY KEY, owner_id INT, status TEXT)");
$db->exec("INSERT INTO payout_requests (owner_id, status) VALUES (7, 'requested'), (8, 'requested')");
PayoutRequest::settleOpen($db, 7);
$states = $db->query('SELECT owner_id, status FROM payout_requests ORDER BY owner_id')->fetchAll(PDO::FETCH_KEY_PAIR);
check($states[7] === 'paid', 'a recorded payout closes that owner open request');
check($states[8] === 'requested', 'another owner request stays open');
}

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
