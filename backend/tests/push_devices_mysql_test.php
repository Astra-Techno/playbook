<?php

// Push devices against a real MySQL server: every phone and the website get pushes, a notice to a
// business goes to the business app and the rest to the customer app, and signing out stops one phone.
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

if (!getenv('KOCOURT_TEST_MYSQL_HOST')) {
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the push device tests on MySQL\n";
    exit(0);
}
$name = getenv('KOCOURT_TEST_MYSQL_DB') ?: 'kocourt_test';
if (stripos($name, 'test') === false) { fwrite(STDERR, "FAIL refusing a database not named *test*: $name\n"); exit(1); }
foreach (['HOST' => getenv('KOCOURT_TEST_MYSQL_HOST'), 'PORT' => getenv('KOCOURT_TEST_MYSQL_PORT') ?: '3306', 'NAME' => $name,
    'USER' => getenv('KOCOURT_TEST_MYSQL_USER') ?: 'root', 'PASS' => (string)getenv('KOCOURT_TEST_MYSQL_PASS')] as $key => $value) {
    putenv("DB_$key=$value");
}

ob_start();
require_once __DIR__ . '/../config/database.php';
require_once __DIR__ . '/../src/Notify.php';
$db = Database::getConnection();
foreach (glob(__DIR__ . '/../migrations/*.sql') as $file) {
    foreach (array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', file_get_contents($file))))) as $statement) {
        try { $db->exec($statement); } catch (PDOException $e) { /* already applied */ }
    }
}
ob_end_clean();

$stamp = bin2hex(random_bytes(4));
$mk = function (string $who) use ($db, $stamp): int {
    $db->prepare('INSERT INTO users (name, phone) VALUES (?, ?)')->execute([$who, '9' . random_int(100000000, 999999999)]);
    return (int)$db->lastInsertId();
};
$owner = $mk('Owner');
$staff = $mk('Staff');
$player = $mk('Player');
$db->prepare("INSERT INTO courts (name, owner_id, location, hourly_rate) VALUES (?, ?, 'Madurai', 500)")->execute(["Court $stamp", $owner]);
$court = (int)$db->lastInsertId();
$db->prepare("INSERT INTO court_staff (court_id, user_id, added_by) VALUES (?, ?, ?)")->execute([$court, $staff, $owner]);

// Routing
check(Push::appFor($db, $owner, ['court_id' => $court]) === 'business', "the venue's owner gets it in the business app");
check(Push::appFor($db, $staff, ['court_id' => (string)$court]) === 'business', 'so does its staff');
check(Push::appFor($db, $player, ['court_id' => $court]) === 'customer', 'a customer of the venue gets it in the customer app');
check(Push::appFor($db, $owner, []) === 'customer', 'a notice about no venue is a customer notice');
check(Push::appFor($db, $owner, ['court_id' => $court, 'app' => 'customer']) === 'customer', 'the sender can say which app');
check(Push::appFor($db, $owner, ['app' => 'all']) === 'all', 'or every app');

// Devices
Push::remember($db, $owner, "biz-$stamp", 'business', 'android');
Push::remember($db, $owner, "cust-$stamp", 'customer', 'android');
Push::remember($db, $owner, "web-$stamp", 'web', 'web');
$sorted = function (array $t) { sort($t); return $t; };
check($sorted(Push::tokens($db, $owner, 'business')) === $sorted(["biz-$stamp", "web-$stamp"]), 'a business notice goes to the business app and the website');
check($sorted(Push::tokens($db, $owner, 'customer')) === $sorted(["cust-$stamp", "web-$stamp"]), 'a customer notice goes to the customer app and the website');
check(count(Push::tokens($db, $owner, 'all')) === 3, 'an alert for everything goes everywhere');

// A phone signed in to another account moves over to it.
Push::remember($db, $player, "cust-$stamp", 'customer', 'android');
check(Push::tokens($db, $owner, 'customer') === ["web-$stamp"], 'the phone stops getting the old account\'s pushes');
check(Push::tokens($db, $player, 'customer') === ["cust-$stamp"], 'and gets the new account\'s');

// Signing out on one phone keeps the others.
Push::forget($db, $owner, "biz-$stamp");
check(Push::tokens($db, $owner, 'business') === ["web-$stamp"], 'signing out stops only that phone');

// Apps from before this change saved one token on the user.
$old = $mk('Old app');
$db->prepare('UPDATE users SET fcm_token = ? WHERE id = ?')->execute(["legacy-$stamp", $old]);
check(Push::tokens($db, $old, 'customer') === ["legacy-$stamp"], 'an old app still gets customer pushes');
check(Push::tokens($db, $old, 'business') === [], 'but not business ones');
Push::remember($db, $old, "legacy-$stamp", 'customer', 'android');
check((string)$db->query("SELECT COALESCE(fcm_token, '') FROM users WHERE id = $old")->fetchColumn() === '', 'once saved as a device, the old column is cleared');
check(Push::tokens($db, $old, 'customer') === ["legacy-$stamp"], 'and the push still arrives once');

// A notice row plus push leaves the row even when no Firebase is set up.
Notify::send($db, $owner, 'booking', 'New booking', 'Test', $court, ['booking_id' => '1', 'app' => 'business']);
check((int)$db->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = $owner AND type = 'booking'")->fetchColumn() === 1, 'the in-app notice is saved');

$db->exec("DELETE FROM push_devices WHERE user_id IN ($owner, $staff, $player, $old)");
$db->exec("DELETE FROM user_notifications WHERE user_id = $owner");
$db->exec("DELETE FROM court_staff WHERE court_id = $court");
$db->exec("DELETE FROM courts WHERE id = $court");
$db->exec("DELETE FROM users WHERE id IN ($owner, $staff, $player, $old)");

if ($failed) { fwrite(STDERR, "$failed failed\n"); exit(1); }
echo "push devices ok\n";
