<?php

// The new-order popup asks GET /notifications/list?after_id=N every few seconds: only rows newer
// than N, oldest first, only the caller's own, and latest_id to remember for the next ask.
// Runs when KOCOURT_TEST_MYSQL_HOST is set (CI starts MySQL); skips otherwise.

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

if (!getenv('KOCOURT_TEST_MYSQL_HOST')) {
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the new-notice tests on MySQL\n";
    exit(0);
}
$name = getenv('KOCOURT_TEST_MYSQL_DB') ?: 'kocourt_test';
if (stripos($name, 'test') === false) { fwrite(STDERR, "FAIL refusing a database not named *test*: $name\n"); exit(1); }
foreach (['HOST' => getenv('KOCOURT_TEST_MYSQL_HOST'), 'PORT' => getenv('KOCOURT_TEST_MYSQL_PORT') ?: '3306', 'NAME' => $name,
    'USER' => getenv('KOCOURT_TEST_MYSQL_USER') ?: 'root', 'PASS' => (string)getenv('KOCOURT_TEST_MYSQL_PASS')] as $key => $value) {
    putenv("DB_$key=$value");
}

ob_start();
date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../config/database.php';
require_once __DIR__ . '/../src/Auth.php';
new PDO('mysql:host=' . getenv('DB_HOST') . ';port=' . getenv('DB_PORT') . ";dbname=$name", getenv('DB_USER'), getenv('DB_PASS'));
$db = Database::getConnection();
require_once __DIR__ . '/../src/Notify.php';
require_once __DIR__ . '/../src/Controllers/NotificationController.php';

$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)])];
$list = function (array $who, int|string|null $after) use ($db): array {
    $token = bin2hex(random_bytes(32));
    $db->prepare('UPDATE users SET auth_token = ? WHERE id = ?')->execute([$token, $who['id']]);
    $_SERVER['REQUEST_METHOD'] = 'GET';
    $_SERVER['HTTP_AUTHORIZATION'] = "Bearer $token";
    $_GET = $after === null ? [] : ['after_id' => (string)$after];
    (new ReflectionProperty(Auth::class, 'resolved'))->setValue(null, null); // a new request
    ob_start();
    (new NotificationController())->list();
    return json_decode((string)ob_get_clean(), true);
};

$owner = $user('Owner');
$other = $user('Someone else');
$list($owner, null); // the controller makes the table on a fresh database
Notify::row($db, $owner['id'], 'booking', 'Old booking', 'Before the app opened', null);
$first = $list($owner, null);
check($first['latest_id'] > 0 && count($first['notifications']) === 1, 'the full list carries latest_id, the newest row the business has');
check(count($list($owner, $first['latest_id'])['notifications']) === 0, 'nothing newer: the popup has nothing to show');

Notify::row($db, $owner['id'], 'booking', 'New booking', 'Ravi booked Court 1', null, ['booking_id' => '41']);
Notify::row($db, $other['id'], 'booking', 'Not yours', 'Another business', null);
Notify::row($db, $owner['id'], 'enquiry', 'New enquiry: Wedding', 'Priya asks for 3 Feb', null);
$next = $list($owner, $first['latest_id']);
check(array_column($next['notifications'], 'title') === ['New booking', 'New enquiry: Wedding'], 'after_id gives only the newer rows, oldest first, and never another user\'s');
check(($next['notifications'][0]['booking_id'] ?? null) === '41', 'a new row keeps what it is about, so View opens it');
check($next['latest_id'] === (int)end($next['notifications'])['id'], 'latest_id moves to the newest row');
check($next['unread_count'] >= 3, 'the unread count is still there for the bell');
check(count($list($owner, $next['latest_id'])['notifications']) === 0, 'asking again with the new latest_id shows nothing twice');

for ($i = 0; $i < 25; $i++) Notify::row($db, $owner['id'], 'booking', "Rush $i", 'x', null);
$many = $list($owner, $next['latest_id']);
check(count($many['notifications']) === 20 && $many['notifications'][0]['title'] === 'Rush 0', 'a rush gives at most 20 rows a time, oldest first');
check(count($list($owner, (int)end($many['notifications'])['id'])['notifications']) === 5, 'the next ask brings the rest');

check(count($list($owner, 'abc')['notifications']) > 20, 'a bad after_id gives the usual list');

exit($failed ? 1 : 0);
