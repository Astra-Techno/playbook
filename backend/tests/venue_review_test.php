<?php

// Onboarding plan PR 5: admin review in the background, the owner's Start taking bookings,
// pausing, suspending. Synthetic data only.
date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../src/VenuePublication.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
function failsWith(callable $fn): ?string
{
    try { $fn(); return null; } catch (OnboardingError $e) { return $e->errorCode; }
}

if (!in_array('sqlite', PDO::getAvailableDrivers(), true)) {
    echo "skip: pdo_sqlite not installed\n";
    exit(0);
}

$db = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
$db->exec("CREATE TABLE courts (id INTEGER PRIMARY KEY, owner_id INT, name TEXT, location TEXT, lat REAL, lng REAL, hourly_rate REAL, open_time TEXT,
    close_time TEXT, pay_at_venue INT, claim_status TEXT, accepting_bookings INT DEFAULT 1, publication_state TEXT, approved_revision INT,
    published_at TEXT, suspended_at TEXT, review_note TEXT, approved_fingerprint TEXT, setup_confirmed_at TEXT, created_at TEXT)");
$db->exec('CREATE TABLE sub_courts (id INTEGER PRIMARY KEY, court_id INT, name TEXT)');
$db->exec('CREATE TABLE places (id INTEGER PRIMARY KEY, court_id INT, status TEXT)');
$db->exec('CREATE TABLE service_requests (id INTEGER PRIMARY KEY, place_id INT, user_id INT)');
$db->exec('CREATE TABLE user_notifications (id INTEGER PRIMARY KEY, user_id INT, type TEXT, title TEXT, body TEXT, court_id INT)');
$db->exec('CREATE TABLE admin_log (id INTEGER PRIMARY KEY, admin_id INT, action TEXT, court_id INT, user_id INT, detail TEXT, created_at TEXT)');
$db->exec("INSERT INTO courts (id, owner_id, name, location, lat, lng, hourly_rate, open_time, close_time, pay_at_venue, publication_state, created_at)
           VALUES (1, 4, 'Shuttle Club', 'Main Rd', 9.45, 77.8, 500, '05:00:00', '22:00:00', 1, 'draft', '2026-12-19 09:00:00'),
                  (2, 4, 'No Pin Arena', 'Bypass', NULL, NULL, 500, '06:00:00', '22:00:00', 1, 'draft', '2026-12-19 09:00:00')");
$db->exec("INSERT INTO sub_courts VALUES (10, 1, 'Court 1'), (11, 1, 'Court 2')");
$db->exec("INSERT INTO places VALUES (40, 1, 'contacted')");
$db->exec('INSERT INTO service_requests (place_id, user_id) VALUES (40, 70), (40, 71)');
$owner = ['id' => 4, 'role' => 'user'];
$admin = ['id' => 1, 'role' => 'admin'];
$other = ['id' => 5, 'role' => 'user'];
$row = fn(int $id) => VenuePublicationPolicy::load($db, $id);

// The owner's confirm sends a ready venue for review in the background.
check(VenuePublication::afterSetupConfirmed($db, 1) === 'pending_review', 'a confirmed, ready setup goes for KoCourt’s check');
check(VenuePublication::afterSetupConfirmed($db, 2) === 'draft', 'a setup without a map pin stays a draft');
// The confirm stamps today's date; pin it so the first-week count below doesn't depend on when the test runs.
$db->exec("UPDATE courts SET setup_confirmed_at = '2026-12-19 10:00:00' WHERE id = 1");
$status = VenuePublication::status($db, $row(2), '2026-12-19');
$missing = array_column(array_filter($status['checks'], fn($c) => !$c['ok']), 'code');
check($missing === ['LOCATION'] && !$status['can_submit'], 'the owner sees exactly what is missing');
check(VenuePublication::status($db, $row(1), '2026-12-21')['first_week_day'] === 3, 'the status card counts the first week (day 3)');
check(failsWith(fn() => VenuePublication::submit($db, $owner, 2)) === 'NOT_READY', 'a venue that is not ready cannot be sent for review');

// Only the owner, and only an approved venue.
check(failsWith(fn() => VenuePublication::publish($db, $owner, 1)) === 'NOT_APPROVED', 'Start taking bookings waits for KoCourt’s check');
check(!VenuePublicationPolicy::visible($row(1)), 'a venue under review is still private');
check(failsWith(fn() => VenuePublication::review($db, $owner, 1, 'approve')) === 'FORBIDDEN', 'an owner cannot approve their own venue');
check(failsWith(fn() => VenuePublication::review($db, $admin, 1, 'request_changes')) === 'REASON_REQUIRED', 'asking for changes needs a reason');
VenuePublication::review($db, $admin, 1, 'request_changes', 'The photo shows a different venue.');
check(VenuePublicationPolicy::state($row(1)) === 'changes_requested' && $row(1)['review_note'] === 'The photo shows a different venue.', 'the owner sees the reason');
VenuePublication::submit($db, $owner, 1);
$approved = VenuePublication::review($db, $admin, 1, 'approve');
check($approved['state'] === 'approved' && $approved['can_publish'], 'after approval the owner sees Start taking bookings');
check(!VenuePublicationPolicy::visible($row(1)), 'approval alone does not publish');
check(failsWith(fn() => VenuePublication::publish($db, $other, 1)) === 'FORBIDDEN', 'only the owner can start taking bookings');

// A change to the venue's identity after approval sends it back for a check.
$db->exec("INSERT INTO sub_courts VALUES (12, 1, 'Court 3')");
check(VenuePublication::status($db, $row(1))['changed_since_approval'] === true, 'the status card notices the venue changed since approval');
check(failsWith(fn() => VenuePublication::publish($db, $owner, 1)) === 'CHANGED_SINCE_APPROVAL', 'a changed venue does not go public');
check(VenuePublicationPolicy::state($row(1)) === 'pending_review', 'it goes back for review');
VenuePublication::review($db, $admin, 1, 'approve');

// Going public.
$db->exec('UPDATE courts SET accepting_bookings = 0 WHERE id = 1'); // the pause switch was off
$live = VenuePublication::publish($db, $owner, 1);
check($live['status']['state'] === 'live' && VenuePublicationPolicy::bookable($row(1)), 'the venue is live and bookable');
check($live['notified'] === 2 && (int)$db->query('SELECT COUNT(*) FROM user_notifications')->fetchColumn() === 2, 'players who asked for the venue hear it is live, once');
check($db->query('SELECT status FROM places WHERE id = 40')->fetchColumn() === 'onboarded', 'the Places entry is marked onboarded');
check(VenuePublication::publish($db, $owner, 1)['notified'] === 0, 'pressing again changes nothing and tells nobody twice');

// Pause, suspend, restore.
$db->exec('UPDATE courts SET accepting_bookings = 0 WHERE id = 1');
check(VenuePublicationPolicy::visible($row(1)) && !VenuePublicationPolicy::bookable($row(1)), 'pausing stops new public bookings and keeps the page');
$db->exec('UPDATE courts SET accepting_bookings = 1 WHERE id = 1');
check(failsWith(fn() => VenuePublication::review($db, $admin, 1, 'suspend')) === 'REASON_REQUIRED', 'a suspension needs a reason');
VenuePublication::review($db, $admin, 1, 'suspend', 'Owner dispute under review.');
check(!VenuePublicationPolicy::visible($row(1)), 'a suspended venue is hidden and closed');
VenuePublication::review($db, $admin, 1, 'restore');
check(VenuePublicationPolicy::bookable($row(1)), 'restoring brings back the live venue');

// Every review is in the admin log, with who did it and the reason; refused ones are not.
$log = $db->query('SELECT admin_id, action, court_id, detail FROM admin_log ORDER BY id')->fetchAll();
check(array_column($log, 'action') === ['venue_request_changes', 'venue_approve', 'venue_approve', 'venue_suspend', 'venue_restore'],
    'each review an admin made is logged, in order: ' . implode(', ', array_column($log, 'action')));
check($log && (int)$log[0]['admin_id'] === 1 && (int)$log[0]['court_id'] === 1, 'the log says which admin and which venue');
check(json_decode((string)$log[3]['detail'], true) === ['note' => 'Owner dispute under review.'], 'the reason for hiding a venue is kept');

exit($failed ? 1 : 0);
