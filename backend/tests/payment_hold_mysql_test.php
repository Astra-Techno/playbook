<?php

// Payment holds against a real MySQL server: a customer who closed or cancelled the payment page
// can start paying again for the same time; everyone else is still held off for 10 minutes.
// Runs when KOCOURT_TEST_MYSQL_HOST is set (CI starts MySQL); skips otherwise.
// It creates the whole schema, so it refuses a database whose name does not contain "test".

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
function refusal(callable $fn): ?string
{
    try { $fn(); return null; } catch (InvalidArgumentException | DomainException $e) { return $e->getMessage(); }
}

if (!getenv('KOCOURT_TEST_MYSQL_HOST')) {
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the payment hold tests on MySQL\n";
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
require_once __DIR__ . '/../src/PaymentHold.php';
new PDO('mysql:host=' . getenv('DB_HOST') . ';port=' . getenv('DB_PORT') . ";dbname=$name", getenv('DB_USER'), getenv('DB_PASS'));
$db = Database::getConnection();
$files = glob(__DIR__ . '/../migrations/*.sql');
sort($files);
foreach ($files as $file) {
    foreach (array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', file_get_contents($file))))) as $statement) {
        try { $db->exec($statement); } catch (PDOException $e) { /* already applied */ }
    }
}
$now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
$court = 990000 + random_int(1, 9999);
$me = 880000 + random_int(1, 9999);
$other = $me + 1;
$slot = ['start' => '2031-05-07 17:00:00', 'end' => '2031-05-07 18:00:00', 'sub_court_id' => null];
$active = fn() => (int)$db->query("SELECT COUNT(*) FROM booking_holds WHERE court_id = $court AND released_at IS NULL")->fetchColumn();
$pay = function (int $user, string $status) use ($db): int {
    $db->prepare("INSERT INTO payments (user_id, cf_order_id, amount, type, payload, status) VALUES (?, ?, 100, 'booking', '{}', ?)")
        ->execute([$user, 'test_' . bin2hex(random_bytes(6)), $status]);
    return (int)$db->lastInsertId();
};

// The customer started paying, then cancelled: their hold blocks the time for 10 minutes.
PaymentHold::place($db, 'k1', $me, $court, [$slot], $now);
PaymentHold::attach($db, 'k1', $pay($me, 'created'));
check($active() === 1, 'starting to pay holds the time');
check(PaymentHold::releaseOwnUnpaid($db, $other, $court, [$slot], $now) === 0 && $active() === 1, 'someone else cannot release it');
check(PaymentHold::releaseOwnUnpaid($db, $me, $court, [$slot], $now) === 1 && $active() === 0, 'trying again releases their own unpaid hold');

// Another time is not touched, nor a paid payment's hold, nor a quote's hold.
PaymentHold::place($db, 'k2', $me, $court, [['start' => '2031-05-07 19:00:00', 'end' => '2031-05-07 20:00:00', 'sub_court_id' => null]], $now);
check(PaymentHold::releaseOwnUnpaid($db, $me, $court, [$slot], $now) === 0 && $active() === 1, 'a hold on another time stays');
PaymentHold::place($db, 'k3', $me, $court, [$slot], $now);
PaymentHold::attach($db, 'k3', $pay($me, 'paid'));
check(PaymentHold::releaseOwnUnpaid($db, $me, $court, [$slot], $now) === 0, 'a paid payment keeps its hold');

foreach (['k1', 'k2', 'k3'] as $k) $db->prepare('DELETE FROM booking_holds WHERE hold_key = ?')->execute([$k]);
$db->prepare("DELETE FROM payments WHERE user_id IN (?, ?) AND cf_order_id LIKE 'test\\_%'")->execute([$me, $other]);

ob_end_flush();
echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
