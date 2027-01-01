<?php

// Changes to a listed business wait for the KoCourt team: the main details are held as a
// request while prices save at once; approve puts them live, reject keeps the old ones.
// The business type is fixed once set. Gallery photos added after listing wait too.
// Runs when KOCOURT_TEST_MYSQL_HOST is set (CI starts MySQL); skips otherwise.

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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the change request tests on MySQL\n";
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
require_once __DIR__ . '/../src/PlaceSetup.php';
new PDO('mysql:host=' . getenv('DB_HOST') . ';port=' . getenv('DB_PORT') . ";dbname=$name", getenv('DB_USER'), getenv('DB_PASS'));
$db = Database::getConnection();
$files = glob(__DIR__ . '/../migrations/*.sql');
sort($files);
foreach ($files as $file) {
    foreach (array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', file_get_contents($file))))) as $statement) {
        try { $db->exec($statement); } catch (PDOException $e) { /* already applied */ }
    }
}
require_once __DIR__ . '/../src/ChangeRequests.php';

$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$admin = $user('KoCourt admin');
$admin['role'] = 'admin';
$owner = $user('Caterer owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Vignesh Caterers', 'location' => 'Sivakasi', 'hourly_rate' => 100, 'category' => 'caterer', 'type' => 'other',
    'lat' => 9.45, 'lng' => 77.79, 'description' => 'Veg meals', 'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); };

check(ChangeRequests::needed($court()), 'a listed business needs approval for its main details');
check(!ChangeRequests::needed(['publication_state' => 'draft']) && !ChangeRequests::needed(['publication_state' => 'pending_review']), 'a business being set up or in its first review does not');

// ── An edit: the name and description wait, the price does not ─────────────
$data = (object)['name' => 'Vignesh Caterers & Events', 'location' => 'Sivakasi', 'lat' => 9.45, 'lng' => 77.79, 'description' => 'Veg and non-veg meals', 'hourly_rate' => '150', 'contact_phone' => ''];
$held = ChangeRequests::hold($db, $court(), $data, $owner['id']);
check($held !== null && $held['changes'] === ['name' => 'Vignesh Caterers & Events', 'description' => 'Veg and non-veg meals'], 'only what changed waits: the name and description');
check($held['before']['name'] === 'Vignesh Caterers', 'the request keeps the live value to compare');
check($data->name === 'Vignesh Caterers' && $data->description === 'Veg meals' && $data->hourly_rate === '150', 'the live name and description are saved back; the price goes through');

// ── A second edit joins the same request; sending a field back as live drops it ──
$data = (object)['name' => 'Vignesh Caterers & Events', 'description' => 'Veg meals', 'location' => 'Thiruthangal'];
$held = ChangeRequests::hold($db, $court(), $data, $owner['id']);
check(count(array_filter(ChangeRequests::queue($db), fn($r) => $r['court_id'] === $id)) === 1, 'one open request per business');
check($held['changes'] === ['name' => 'Vignesh Caterers & Events', 'location' => 'Thiruthangal'], 'the location joins; the description sent back as live drops out');

// ── The business type is fixed ───────────────────────────────────────────────
check(str_contains((string)refusal(fn() => PlaceSetup::save($db, $court(), $owner, ['category' => 'decorator'])), 'contact the KoCourt team'), 'the owner cannot change the business type');
$draft = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'New hall', 'location' => 'Sivakasi', 'hourly_rate' => 100, 'category' => 'sports', 'type' => 'other', 'publication_state' => 'draft']);
$d = $db->query("SELECT * FROM courts WHERE id = $draft")->fetch(PDO::FETCH_ASSOC);
check(!ChangeRequests::typeLocked($db, $d, 'caterer') && !ChangeRequests::typeLocked($db, ['publication_state' => 'draft', 'category' => 'caterer'] + $d, 'decorator'), 'a new business picks its type while it is being set up');
check(ChangeRequests::typeLocked($db, ['publication_state' => 'pending_review', 'category' => 'caterer'] + $d, 'decorator'), 'and cannot change it once sent for review');
check(!ChangeRequests::typeLocked($db, ['publication_state' => 'live'] + $d, 'caterer'), 'a listed business never set up (sports by default, nothing booked) may still pick');
$insert('sub_courts', ['court_id' => $draft, 'name' => 'Court 1']);
check(ChangeRequests::typeLocked($db, ['publication_state' => 'live'] + $d, 'caterer'), 'a sports venue with courts cannot change its type');

// ── A gallery photo waits ────────────────────────────────────────────────────
$insert('court_photos', ['court_id' => $id, 'url' => '/uploads/new.jpg', 'sort_order' => 0, 'pending' => 1]);
$pub = $db->prepare('SELECT COUNT(*) FROM court_photos WHERE court_id = ? AND pending = 0');
$pub->execute([$id]);
check((int)$pub->fetchColumn() === 0, 'customers do not see the waiting photo');
check(count(ChangeRequests::pending($db, $id)['photos']) === 1, 'the team sees it with the request');

// ── Approve ─────────────────────────────────────────────────────────────────
$rid = ChangeRequests::pending($db, $id)['id'];
check(str_contains((string)refusal(fn() => ChangeRequests::reject($db, $rid, $admin, ' ')), 'Say why'), 'a rejection needs a reason');
$done = ChangeRequests::approve($db, $rid, $admin);
$c = $court();
check($done['status'] === 'approved' && $c['name'] === 'Vignesh Caterers & Events' && $c['location'] === 'Thiruthangal' && $c['description'] === 'Veg meals', 'approved: the new name and location are live');
$pub->execute([$id]);
check((int)$pub->fetchColumn() === 1, 'and the photo shows');
check(ChangeRequests::pending($db, $id) === null, 'nothing waits after');
check(str_contains((string)refusal(fn() => ChangeRequests::approve($db, $rid, $admin)), 'already decided'), 'a decided request cannot be decided again');
$note = $db->prepare("SELECT COUNT(*) FROM user_notifications WHERE user_id = ? AND type = 'business_changes'");
$note->execute([$owner['id']]);
check((int)$note->fetchColumn() === 1, 'the owner is told');

// ── Reject ──────────────────────────────────────────────────────────────────
ChangeRequests::hold($db, $court(), (object)['name' => 'Cheap Caterers!!!'], $owner['id']);
$insert('court_photos', ['court_id' => $id, 'url' => '/uploads/bad.jpg', 'sort_order' => 1, 'pending' => 1]);
$rid = ChangeRequests::pending($db, $id)['id'];
$done = ChangeRequests::reject($db, $rid, $admin, 'Use your shop name');
check($done['status'] === 'rejected' && $done['note'] === 'Use your shop name' && $court()['name'] === 'Vignesh Caterers & Events', 'rejected: the live name stays');
$all = $db->prepare('SELECT COUNT(*) FROM court_photos WHERE court_id = ?');
$all->execute([$id]);
check((int)$all->fetchColumn() === 1, 'the waiting photo is removed');

// ── GST waits too ───────────────────────────────────────────────────────────
require_once __DIR__ . '/../src/CommerceSettings.php';
$gstNow = fn() => CommerceSettings::load($db, $id);
$before = (bool)$gstNow()['venue.gst_registered'];
PlaceSetup::save($db, $court(), $owner, ['category' => 'caterer', 'gst_registered' => true, 'gstin' => '33AAAAA0000A1Z9']);
check((bool)$gstNow()['venue.gst_registered'] === $before, 'a GST change does not apply at once');
$open = ChangeRequests::pending($db, $id);
check(($open['changes']['gstin'] ?? null) === '33AAAAA0000A1Z9' && ($open['changes']['gst_registered'] ?? null) === true, 'it waits for the team');
ChangeRequests::approve($db, $open['id'], $admin);
check((bool)$gstNow()['venue.gst_registered'] === true && $gstNow()['venue.gstin'] === '33AAAAA0000A1Z9', 'approved: the GST details are live');

// ── An empty request is tidied away ─────────────────────────────────────────
$pid = $insert('court_photos', ['court_id' => $id, 'url' => '/uploads/x.jpg', 'sort_order' => 2, 'pending' => 1]);
ChangeRequests::forPhoto($db, $court(), $owner['id']);
$db->prepare('DELETE FROM court_photos WHERE id = ?')->execute([$pid]);
ChangeRequests::tidy($db, $id);
check(ChangeRequests::pending($db, $id) === null, 'a request left with nothing to approve is dropped');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
