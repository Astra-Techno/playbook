<?php

// Onboarding plan PR 1: new venues start private, and one shared rule decides what the
// public can see and book. Synthetic data only.
date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../src/VenuePublicationPolicy.php';
require_once __DIR__ . '/../src/VenuePublicationSchema.php';
require_once __DIR__ . '/../src/CommerceCheckout.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$P = VenuePublicationPolicy::class;

// ── The rule itself ──────────────────────────────────────────────────────────
check($P::visible([]), 'a venue from before publication states counts as live');
check($P::visible(['publication_state' => null, 'claim_status' => null]), 'NULL state is legacy live');
foreach (['draft', 'pending_review', 'changes_requested', 'approved', 'suspended'] as $state) {
    check(!$P::visible(['publication_state' => $state]), "$state is private");
    check(!$P::bookable(['publication_state' => $state, 'accepting_bookings' => 1]), "$state cannot be booked even with the pause switch on");
}
check(!$P::visible(['publication_state' => 'bogus']), 'an unknown state stays private');
check($P::visible(['publication_state' => 'live', 'claim_status' => 'approved']), 'live with an approved claim is visible');
check(!$P::visible(['publication_state' => 'live', 'claim_status' => 'pending']), 'a pending claim stays hidden');
check(!$P::visible(['publication_state' => 'live', 'claim_status' => 'rejected']), 'a rejected claim stays hidden');
check(!$P::visible(['publication_state' => 'live', 'suspended_at' => '2026-12-01 10:00:00']), 'a suspended venue is hidden');
check($P::visible(['publication_state' => 'live', 'accepting_bookings' => 0]), 'a paused live venue keeps its page');
check(!$P::bookable(['publication_state' => 'live', 'accepting_bookings' => 0]), 'a paused live venue takes no new bookings');
check($P::bookable(['publication_state' => 'live', 'accepting_bookings' => 1]), 'a live, open venue is bookable');
check($P::closedMessage(['publication_state' => 'draft']) === 'Venue not found', 'a draft reads as not found to players');
check(str_contains($P::closedMessage(['publication_state' => 'live', 'accepting_bookings' => 0]), 'not taking new bookings'), 'a paused venue says it is closed to new bookings');

// ── Feature flag ─────────────────────────────────────────────────────────────
putenv('ONBOARDING_PRIVATE_DRAFTS');
check($P::initialState() === 'draft', 'new venues start private by default');
putenv('ONBOARDING_PRIVATE_DRAFTS=0');
check($P::initialState() === 'live', 'ONBOARDING_PRIVATE_DRAFTS=0 restores the old public start');
putenv('ONBOARDING_PRIVATE_DRAFTS=1');
check($P::initialState() === 'draft', 'ONBOARDING_PRIVATE_DRAFTS=1 keeps the private start');
putenv('ONBOARDING_PRIVATE_DRAFTS');

if (!in_array('sqlite', PDO::getAvailableDrivers(), true)) {
    echo "skip database checks: pdo_sqlite not installed\n";
    exit($failed ? 1 : 0);
}

// ── Migration keeps today's listing exactly as it was ────────────────────────
$db = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
$db->exec("CREATE TABLE courts (id INTEGER PRIMARY KEY, owner_id INT, name TEXT, category TEXT NULL, licence_until TEXT NULL, open_time TEXT, close_time TEXT, claim_status TEXT NULL, accepting_bookings INT NOT NULL DEFAULT 1)");
$db->exec('CREATE TABLE court_staff (court_id INT, user_id INT, role TEXT)');
$legacy = [
    // id, owner, claim, accepting
    [1, 10, null, 1],        // ordinary listed venue
    [2, 10, 'approved', 1],  // approved claim
    [3, 11, 'pending', 1],   // claim under review
    [4, 11, 'rejected', 1],  // rejected claim
    [5, 12, null, 0],        // paused by owner
];
$ins = $db->prepare("INSERT INTO courts (id, owner_id, name, open_time, close_time, claim_status, accepting_bookings) VALUES (?, ?, ?, '06:00:00', '22:00:00', ?, ?)");
foreach ($legacy as [$id, $owner, $claim, $open]) $ins->execute([$id, $owner, "Venue $id", $claim, $open]);
$oldRule = "(c.claim_status IS NULL OR c.claim_status = 'approved') AND c.accepting_bookings = 1";
$before = array_map('intval', $db->query("SELECT c.id FROM courts c WHERE $oldRule ORDER BY c.id")->fetchAll(PDO::FETCH_COLUMN));

VenuePublicationSchema::ensure($db);
VenuePublicationSchema::ensure($db); // safe to run again
$states = $db->query('SELECT id, publication_state FROM courts ORDER BY id')->fetchAll(PDO::FETCH_KEY_PAIR);
check(count(array_filter($states, fn($s) => $s === 'live')) === 5, 'every existing venue is classified live by the migration');
$after = array_map('intval', $db->query('SELECT c.id FROM courts c WHERE ' . $P::bookableSql('c') . ' ORDER BY c.id')->fetchAll(PDO::FETCH_COLUMN));
check($before === $after && $after === [1, 2], 'public listings are unchanged by the migration (pending, rejected and paused stay out)');
$cols = array_column($db->query('PRAGMA table_info(courts)')->fetchAll(), 'name');
check(!array_diff(['publication_state', 'approved_revision', 'published_at', 'suspended_at'], $cols), 'the publication columns exist');

// ── New drafts are absent from every public read ─────────────────────────────
$db->exec("INSERT INTO courts (id, owner_id, name, open_time, close_time, claim_status, accepting_bookings, publication_state) VALUES (6, 13, 'New draft', '06:00:00', '22:00:00', NULL, 1, 'draft')");
$db->exec("INSERT INTO courts (id, owner_id, name, open_time, close_time, claim_status, accepting_bookings, publication_state, suspended_at) VALUES (7, 13, 'Suspended', '06:00:00', '22:00:00', NULL, 1, 'live', '2026-12-01 10:00:00')");
VenuePublicationSchema::ensure($db); // a later version bump must not publish the draft
check($db->query('SELECT publication_state FROM courts WHERE id = 6')->fetchColumn() === 'draft', 'rerunning the migration leaves a draft private');
$listed = array_map('intval', $db->query('SELECT c.id FROM courts c WHERE ' . $P::bookableSql('c'))->fetchAll(PDO::FETCH_COLUMN));
check(!in_array(6, $listed, true) && !in_array(7, $listed, true), 'search and maps leave out the draft and the suspended venue');
check($P::filterIds($db, [6, 1, 7, 5, 2, 1]) === [1, 2], 'free-soon and day-strip ids keep only bookable venues, in order');
check($P::filterIds($db, [5, 6], false) === [5], 'a paused venue is still visible; a draft is not');
// The SQL and PHP forms agree for every row.
foreach ($db->query('SELECT * FROM courts')->fetchAll() as $row) {
    $inSql = in_array((int)$row['id'], $listed, true);
    check($inSql === $P::bookable($row), "venue {$row['id']}: SQL and PHP agree");
}

// ── Preview for the owner, staff and admin only ──────────────────────────────
$db->exec("INSERT INTO court_staff VALUES (6, 20, 'viewer')");
check($P::canPreview($db, 6, ['id' => 13, 'role' => 'owner']), 'the owner can preview their draft');
check($P::canPreview($db, 6, ['id' => 20, 'role' => 'user']), 'venue staff can preview the draft');
check($P::canPreview($db, 6, ['id' => 99, 'role' => 'admin']), 'an admin can preview any draft');
check(!$P::canPreview($db, 6, ['id' => 21, 'role' => 'user']), 'another player cannot preview it');
check(!$P::canPreview($db, 6, null), 'a signed-out visitor cannot preview it');
check(!$P::canPreview($db, 6, ['id' => 10, 'role' => 'owner']), 'another venue owner cannot preview it');

// ── Checkout: quote and order creation refuse private and paused venues ──────
$db->exec('CREATE TABLE config (`key` TEXT PRIMARY KEY, `value` TEXT)');
$db->exec("INSERT INTO config VALUES ('commerce_policy', '{\"checkout.enabled\":true}')");
$db->exec('CREATE TABLE plans (id INTEGER PRIMARY KEY, court_id INT, price REAL, duration_days INT, slot_type TEXT)');
$db->exec("INSERT INTO plans VALUES (1, 6, 1500, 30, 'unlimited'), (2, 1, 1500, 30, 'unlimited'), (3, 5, 1500, 30, 'unlimited')");
$quoteError = function (int $courtId, int $planId) use ($db): ?string {
    try { CommerceCheckout::quote($db, 'subscription', ['court_id' => $courtId, 'plan_id' => $planId]); return null; }
    catch (InvalidArgumentException $e) { return $e->getMessage(); }
};
check($quoteError(6, 1) === 'Venue not found', 'a draft venue cannot be quoted or ordered');
check(str_contains((string)$quoteError(5, 3), 'not taking new bookings'), 'a paused venue cannot be quoted or ordered');
check($quoteError(7, 1) === 'Venue not found', 'a suspended venue cannot be quoted or ordered');
$live = $quoteError(1, 2);
check($live === null, "a live venue can be quoted (got: " . var_export($live, true) . ")");

exit($failed ? 1 : 0);
