<?php

// Licence checks against a real MySQL server: send, hidden until approved, approve, shown with the
// licence on its page, renewal, reject, revoke, expiry, change of kind, reminders and the file.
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
/** The message a call is refused with, or null when it went through. */
function refusal(callable $fn): ?string
{
    try { $fn(); return null; } catch (InvalidArgumentException | DomainException $e) { return $e->getMessage(); }
}
function call(object $target, string $method, mixed ...$args): mixed
{
    return (new ReflectionMethod($target, $method))->invoke($target, ...$args);
}

if (!getenv('KOCOURT_TEST_MYSQL_HOST')) {
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the licence tests on MySQL\n";
    exit(0);
}
$name = getenv('KOCOURT_TEST_MYSQL_DB') ?: 'kocourt_test';
if (stripos($name, 'test') === false) { fwrite(STDERR, "FAIL refusing a database not named *test*: $name\n"); exit(1); }
foreach (['HOST' => getenv('KOCOURT_TEST_MYSQL_HOST'), 'PORT' => getenv('KOCOURT_TEST_MYSQL_PORT') ?: '3306', 'NAME' => $name,
    'USER' => getenv('KOCOURT_TEST_MYSQL_USER') ?: 'root', 'PASS' => (string)getenv('KOCOURT_TEST_MYSQL_PASS')] as $key => $value) {
    putenv("DB_$key=$value");
}

ob_start(); // the controllers set response codes, which must come before any output
date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../config/database.php';
require_once __DIR__ . '/../src/Auth.php';
require_once __DIR__ . '/../src/Controllers/PaymentController.php';
require_once __DIR__ . '/../src/Controllers/BookingController.php';
require_once __DIR__ . '/../src/Controllers/EarningsController.php';
require_once __DIR__ . '/../src/PaymentReconcile.php';
require_once __DIR__ . '/../src/PlaceSetup.php';
require_once __DIR__ . '/../src/Enquiry.php';

// Database answers a failed connection with a message and exit code 0; connect once here so it fails the test.
new PDO('mysql:host=' . getenv('DB_HOST') . ';port=' . getenv('DB_PORT') . ";dbname=$name", getenv('DB_USER'), getenv('DB_PASS'));
$db = Database::getConnection();
// The SQL files deploy.php applies on the live server; some columns exist only there.
$files = glob(__DIR__ . '/../migrations/*.sql');
sort($files);
foreach ($files as $file) {
    foreach (array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', file_get_contents($file))))) as $statement) {
        try { $db->exec($statement); } catch (PDOException $e) { /* already applied by the API's own migration */ }
    }
}
require_once __DIR__ . '/../src/LicenceCheck.php';
require_once __DIR__ . '/../src/Controllers/PlaceController.php';
require_once __DIR__ . '/../src/Controllers/LicenceController.php';
require_once __DIR__ . '/../src/Visit.php';
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$admin = $user('KoCourt admin');
$admin['role'] = 'admin';
$dir = sys_get_temp_dir() . '/kocourt_licences_' . bin2hex(random_bytes(4));
putenv("LICENCE_DIR=$dir");
// Real bytes, so the type comes from the file, not its name.
$png = tempnam(sys_get_temp_dir(), 'lic');
file_put_contents($png, base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));
$pdf = tempnam(sys_get_temp_dir(), 'lic');
file_put_contents($pdf, "%PDF-1.4\n1 0 obj << /Type /Catalog >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF\n");
$html = tempnam(sys_get_temp_dir(), 'lic');
file_put_contents($html, '<html><script>alert(1)</script></html>');
$file = fn(string $p) => ['tmp_name' => $p, 'size' => filesize($p), 'error' => UPLOAD_ERR_OK];
$today = LicenceCheck::today();
$in = fn(int $days) => date('Y-m-d', strtotime("$today +$days days"));

$owner = $user('Electrician owner');
$id = $insert('courts', ['owner_id' => $owner['id'], 'name' => 'Bright Spark Electricals', 'location' => 'Sivakasi', 'hourly_rate' => 0, 'category' => 'sports', 'lat' => 9.45, 'lng' => 77.79,
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$court = function () use ($db, $id) { $s = $db->prepare('SELECT * FROM courts WHERE id = ?'); $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC); };
$listed = fn() => VenuePublicationPolicy::filterIds($db, [$id]) === [$id];

// ── Setup: an electrician is set up but hidden ─────────────────────────────
$setup = PlaceSetup::save($db, $court(), $owner, ['category' => 'electrician', 'per_window' => 1, 'open_time' => '09:00', 'close_time' => '19:00']);
Appointment::saveMenuItem($db, $court(), ['name' => 'Wiring check', 'minutes' => 60, 'price' => 300], null);
$setup = PlaceSetup::get($db, $court());
check($setup['ready'] === ['licence'] && $setup['licence']['state'] === 'none' && $setup['licence']['doc']['issued_by'] === 'Tamil Nadu Electrical Licensing Board', 'only the licence is missing; the form says what to send');
check(!VenuePublicationPolicy::visible($court()) && !$listed(), 'customers cannot find it, by page or by list');

// ── Sending ────────────────────────────────────────────────────────────────
$form = ['number' => 'EC 4471', 'holder_name' => 'S. Murugan', 'valid_until' => $in(200)];
check(str_contains((string)refusal(fn() => LicenceCheck::submit($db, $court(), $owner, $form, $file($html), false)), 'photo'), 'a web page pretending to be a photo is refused');
check(str_contains((string)refusal(fn() => LicenceCheck::submit($db, $court(), $owner, $form, null, false)), 'Add a photo'), 'the certificate is needed');
$first = LicenceCheck::submit($db, $court(), $owner, $form, $file($png), false);
check($first['state'] === 'pending' && $first['pending']['number'] === 'EC 4471' && $first['pending']['file_type'] === 'image/png', 'sent: waiting for review');
$second = LicenceCheck::submit($db, $court(), $owner, ['number' => 'EC 4472'] + $form, $file($pdf), false);
$firstId = $first['pending']['id'];
$secondId = $second['pending']['id'];
check($second['pending']['number'] === 'EC 4472' && LicenceCheck::find($db, $firstId)['status'] === 'replaced', 'sending again replaces the one waiting');
check(!$listed(), 'still hidden while waiting');
$path = LicenceCheck::filePath(LicenceCheck::find($db, $secondId));
check($path !== null && str_starts_with($path, $dir) && str_ends_with($path, '.pdf'), 'the certificate is kept in the private folder');
check(LicenceCheck::filePath(['file_name' => '../../config/database.php']) === null, 'a stored name cannot reach other files');

// ── Admin review ───────────────────────────────────────────────────────────
$queue = LicenceCheck::queue($db);
$row = array_values(array_filter($queue, fn($l) => $l['id'] === $secondId))[0] ?? null;
check($row && $row['place']['name'] === 'Bright Spark Electricals' && $row['owner']['name'] === 'Electrician owner' && $row['kind'] === 'Electrician' && $row['current_kind'], 'admins see it waiting, with the place, owner and what to check');
check(!array_filter($queue, fn($l) => $l['id'] === $firstId), 'the replaced one is not in the queue');
check(str_contains((string)refusal(fn() => LicenceCheck::review($db, $secondId, $admin, 'reject', ['reason' => ''])), 'Say what is wrong'), 'a rejection needs a reason');
check(str_contains((string)refusal(fn() => LicenceCheck::review($db, $secondId, $admin, 'revoke', ['reason' => 'x'])), 'Only an approved'), 'only an approved licence can be taken back');
check(str_contains((string)refusal(fn() => LicenceCheck::review($db, $secondId, $admin, 'delete', [])), 'Choose approve'), 'unknown actions are refused');
$l = LicenceCheck::review($db, $secondId, $admin, 'approve', ['valid_until' => $in(365)]);
check($l['status'] === 'approved' && $l['valid_until'] === $in(365), 'approved, with the end date corrected');
check($court()['licence_until'] === $in(365) && VenuePublicationPolicy::visible($court()) && $listed(), 'now customers can find it');
check(str_contains((string)refusal(fn() => LicenceCheck::review($db, $secondId, $admin, 'approve', [])), 'Only a licence waiting'), 'approving twice is refused');
$note = $db->prepare("SELECT title FROM user_notifications WHERE user_id = ? AND type = 'licence' ORDER BY id DESC LIMIT 1");
$note->execute([$owner['id']]);
check($note->fetchColumn() === 'Licence approved', 'the owner is told');

// ── What customers see ─────────────────────────────────────────────────────
$pc = new PlaceController();
$page = call($pc, 'show', $db, call($pc, 'place', $db, $id));
check(($page['place']['licence']['checked'] ?? false) && $page['place']['licence']['number'] === 'EC 4472' && !isset($page['place']['licence']['file_type']), 'the page shows the checked licence, not the file');
check(LicenceCheck::forOwner($db, $court())['state'] === 'approved' && PlaceSetup::get($db, $court())['ready'] === [], 'the business sees it approved and ready');

// ── Renewal keeps it shown ─────────────────────────────────────────────────
$renew = LicenceCheck::submit($db, $court(), $owner, ['number' => 'EC 4472', 'valid_until' => $in(900)] + $form, $file($png), false);
check($renew['state'] === 'pending' && $renew['approved']['valid_until'] === $in(365) && $listed(), 'a renewal waiting leaves the approved one in force');
$renewId = $renew['pending']['id'];
LicenceCheck::review($db, $renewId, $admin, 'reject', ['reason' => 'The photo is blurred.']);
$after = LicenceCheck::forOwner($db, $court());
check($after['state'] === 'approved' && $after['rejected']['reason'] === 'The photo is blurred.' && $listed(), 'a rejected renewal: the old one still holds, and the reason is shown');

// ── Revoke and expiry hide it ──────────────────────────────────────────────
LicenceCheck::review($db, $secondId, $admin, 'revoke', ['reason' => 'The licence was cancelled by the board.']);
check($court()['licence_until'] === null && !$listed() && !VenuePublicationPolicy::visible($court()), 'taken back: hidden at once');
check(call($pc, 'place', $db, $id) === null, 'its page is gone for customers');
$third = LicenceCheck::submit($db, $court(), $owner, ['valid_until' => $in(20)] + $form, $file($png), false);
LicenceCheck::review($db, $third['pending']['id'], $admin, 'approve', []);
check($listed() && LicenceCheck::forOwner($db, $court())['state'] === 'expiring', 'approved again; ending within a month');
check(LicenceCheck::cleared($court(), $in(20)), 'shown up to its last day');
check(!LicenceCheck::cleared($court(), $in(21)), 'hidden the day after it ends');

// ── Reminders ──────────────────────────────────────────────────────────────
$sent = LicenceCheck::reminders($db, $today);
$again = LicenceCheck::reminders($db, $today);
$week = LicenceCheck::reminders($db, $in(14));
$gone = LicenceCheck::reminders($db, $in(21));
check($sent >= 1 && $again === 0 && $week >= 1 && $gone >= 1, 'reminded a month and a week ahead, and on running out; each once');
$note->execute([$owner['id']]);
check($note->fetchColumn() === 'Licence ran out', 'the last one says it ran out');

// ── A change of kind ───────────────────────────────────────────────────────
// The business type is fixed once listed; the KoCourt team changes it.
$kocourt = ['id' => $owner['id'], 'name' => 'KoCourt team', 'role' => 'admin'];
PlaceSetup::save($db, $court(), $kocourt, ['category' => 'plumber', 'per_window' => 1]);
check($court()['licence_until'] === null && VenuePublicationPolicy::visible($court()), 'as a plumber it needs no licence');
PlaceSetup::save($db, $court(), $kocourt, ['category' => 'electrician', 'per_window' => 1]);
check($court()['licence_until'] === $in(20) && $listed(), 'back as an electrician, its approved licence counts again');
PlaceSetup::save($db, $court(), $kocourt, ['category' => 'pest_control', 'per_window' => 1]);
check(!$listed() && LicenceCheck::forOwner($db, $court())['state'] === 'none', 'an electrician licence does not cover pest control');
$pest = LicenceCheck::submit($db, $court(), $owner, $form, $file($png), false);
PlaceSetup::save($db, $court(), $kocourt, ['category' => 'electrician', 'per_window' => 1]);
check(str_contains((string)refusal(fn() => LicenceCheck::review($db, $pest['pending']['id'], $admin, 'approve', [])), 'changed its kind'), 'a licence sent for another kind cannot be approved');

// ── Who can do what (controller rules) ─────────────────────────────────────
$stranger = $user('Someone else');
$lc = new LicenceController();
check(!call($lc, 'owns', $court(), $stranger) && call($lc, 'owns', $court(), $owner) && call($lc, 'owns', $court(), $admin), 'only the owner and admins can open the licence');

foreach ([$png, $pdf, $html] as $f) @unlink($f);
array_map('unlink', glob("$dir/*") ?: []);
@rmdir($dir);
echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
