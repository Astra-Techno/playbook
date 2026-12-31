<?php

// The business's own reminders (Reminders::ownerDay, ::ownerMarks), "came" marked after a booking
// ended, and the runner that sends reminders without a cron (Jobs), against a real MySQL server.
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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the owner reminder tests on MySQL\n";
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
$files = glob(__DIR__ . '/../migrations/*.sql');
sort($files);
foreach ($files as $file) {
    foreach (array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', file_get_contents($file))))) as $statement) {
        try { $db->exec($statement); } catch (PDOException $e) { /* already applied */ }
    }
}
require_once __DIR__ . '/../src/Notify.php';
require_once __DIR__ . '/../src/Reminders.php';
require_once __DIR__ . '/../src/Jobs.php';
require_once __DIR__ . '/../src/DayBooking.php';
require_once __DIR__ . '/../src/Controllers/BookingController.php';
Notify::row($db, 0, 'x', 'x', 'x', null); // the table exists from here on
$db->exec('DELETE FROM user_notifications WHERE user_id = 0');

$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]);
$owner = $user('Arena owner');
$raju = $user('Raju');
$place = $insert('courts', ['owner_id' => $owner, 'name' => 'KO Sports Arena', 'location' => 'Anna Nagar', 'hourly_rate' => 400,
    'category' => 'badminton', 'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$book = fn(?int $uid, string $start, string $status = 'confirmed', ?string $guest = null) => $insert('bookings', ['user_id' => $uid, 'court_id' => $place,
    'start_time' => $start, 'end_time' => date('Y-m-d H:i:s', strtotime($start) + 3600), 'type' => 'hourly',
    'total_price' => 400, 'status' => $status, 'payment_status' => 'paid', 'guest_name' => $guest]);
$notes = fn(string $type) => $db->query("SELECT title, body, data_json FROM user_notifications WHERE user_id = $owner AND type = '$type' ORDER BY id")->fetchAll(PDO::FETCH_ASSOC);

// A day far ahead, so no other test's bookings are on it.
$day = date('Y-m-d', strtotime('+40 days'));
$first = $book($raju, "$day 08:00:00");
$book($raju, "$day 18:00:00");
$book($raju, "$day 10:00:00", 'cancelled');

// ── The morning note ──
check(Reminders::ownerDay($db, "$day 06:30:00") === 0, 'not before 7 AM');
check(Reminders::ownerDay($db, "$day 07:05:00") === 1, 'from 7 AM: one note for the place');
$n = $notes('owner_day');
check(count($n) === 1 && $n[0]['title'] === 'Today at KO Sports Arena' && str_starts_with($n[0]['body'], '2 bookings today, the first at 8:00 AM.'), 'it counts the confirmed bookings and names the first (not the cancelled one)');
check(Reminders::ownerDay($db, "$day 09:00:00") === 0, 'once a day');
$later = date('Y-m-d', strtotime('+41 days'));
$book($raju, "$later 07:30:00");
check(Reminders::ownerDay($db, "$later 08:00:00") === 0, 'not when every booking of the day has started');

// ── Who came? ──
check(Reminders::ownerMarks($db, "$day 08:10:00") === 0, 'not in the first 15 minutes');
check(Reminders::ownerMarks($db, "$day 08:16:00") === 1, '15 minutes after the start, nobody marked it: the business is asked');
$m = $notes('checkin');
check($m[0]['title'] === 'Did Raju come?' && str_contains($m[0]['body'], '8:00 AM, KO Sports Arena. Mark check-in or no-show.'), 'it names the customer, the time and the place');
check(json_decode($m[0]['data_json'], true)['booking_id'] === (string)$first, 'and opens that booking');
check(Reminders::ownerMarks($db, "$day 08:40:00") === 0, 'asked once');
$checked = $book($raju, "$day 12:00:00");
$db->prepare("UPDATE bookings SET attendance = 'checked_in' WHERE id = ?")->execute([$checked]);
check(Reminders::ownerMarks($db, "$day 12:30:00") === 0, 'not for a booking already checked in');
$book($owner, "$day 15:00:00", 'confirmed', 'Walk-in Kumar');
$book($raju, "$day 15:00:00");
Reminders::bookings($db, "$day 14:30:00");
check((int)$db->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = $owner AND type = 'booking_reminder'")->fetchColumn() === 0, 'a walk-in, booked under the business\'s own account, does not remind the business as if it were the customer');
check(Reminders::ownerMarks($db, "$day 15:20:00") === 1, 'two bookings starting together: one note');
$m = $notes('checkin');
check(end($m)['title'] === '2 bookings at 3:00 PM not marked', 'which counts them');
check(Reminders::ownerMarks($db, "$day 22:00:00") === 0, 'a booking that started more than 3 hours ago is not asked about late (18:00 was 4 hours ago)');

// ── The runner without a cron ──
$stamp = sys_get_temp_dir() . '/jobs_test_' . getmypid();
@unlink($stamp);
check(Jobs::due($stamp, time()) === true, 'no run yet: due');
touch($stamp, time() - 60);
check(Jobs::due($stamp, time()) === false, 'a run a minute ago: not due');
touch($stamp, time() - 5 * 60);
check(Jobs::due($stamp, time()) === true, 'five minutes on: due again');
@unlink($stamp);
check(Jobs::membershipsDue(null, "$day 08:59:00") === false, 'membership reminders wait for 9 AM');
check(Jobs::membershipsDue(null, "$day 09:00:00") === true, 'and go from 9');
check(Jobs::membershipsDue($day, "$day 15:00:00") === false, 'once a day');
$db->query("SELECT GET_LOCK('kocourt_jobs', 0)");
$other = new PDO('mysql:host=' . getenv('DB_HOST') . ';port=' . getenv('DB_PORT') . ";dbname=$name", getenv('DB_USER'), getenv('DB_PASS'));
check(Jobs::run($other, "$day 16:00:00") === null, 'one run at a time: a second one, while the first holds the lock, does nothing');
$db->query("SELECT RELEASE_LOCK('kocourt_jobs')");
$done = Jobs::run($db, "$day 18:20:00");
check(is_array($done) && isset($done['reminders']['owner_marks'], $done['payments']), 'a run sends the reminders and checks payments');
check($done['reminders']['owner_marks'] === 1, 'including "who came?" for the 6 PM booking');

$db->exec("DELETE FROM bookings WHERE court_id = $place");
$db->exec("DELETE FROM user_notifications WHERE user_id = $owner");
$db->exec("DELETE FROM courts WHERE id = $place");
ob_end_flush();
if ($failed) { fwrite(STDERR, "$failed failed\n"); exit(1); }
echo "all passed\n";
