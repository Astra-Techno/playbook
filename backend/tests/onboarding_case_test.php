<?php

// Onboarding plan PR 2: cases, executive grants, in-person handover by the owner's own
// verified phone, and the audit trail. Synthetic data only.
date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../src/OnboardingCase.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
/** The error code a call fails with, or null when it succeeds. */
function failsWith(callable $fn): ?string
{
    try { $fn(); return null; } catch (OnboardingError $e) { return $e->errorCode; }
}

if (!in_array('sqlite', PDO::getAvailableDrivers(), true)) {
    echo "skip: pdo_sqlite not installed\n";
    exit(0);
}

/** Lets a test slip another phone's acceptance in between the case read and the lock. */
class RacingPdo extends PDO
{
    public ?Closure $beforeLock = null;
    public function prepare(string $query, array $options = []): PDOStatement|false
    {
        if ($this->beforeLock && str_starts_with($query, 'UPDATE onboarding_cases SET accepted_at')) {
            $race = $this->beforeLock;
            $this->beforeLock = null;
            $race($this);
        }
        return parent::prepare($query, $options);
    }
}

function freshDb(): RacingPdo
{
    $db = new RacingPdo('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
    $db->exec('CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT, phone TEXT, role TEXT)');
    $db->exec("CREATE TABLE courts (id INTEGER PRIMARY KEY, owner_id INT, name TEXT, type TEXT, description TEXT, location TEXT, hourly_rate REAL,
        image_url TEXT, lat REAL, lng REAL, open_time TEXT, close_time TEXT, morning_peak_start TEXT, morning_peak_end TEXT,
        evening_peak_start TEXT, evening_peak_end TEXT, peak_members_only INT, amenities TEXT, landmark TEXT, contact_phone TEXT,
        pay_at_venue INT, publication_state TEXT, claim_status TEXT, accepting_bookings INT DEFAULT 1)");
    $db->exec('CREATE TABLE places (id INTEGER PRIMARY KEY, name TEXT, address TEXT, lat REAL, lng REAL, type TEXT, photo_reference TEXT, court_id INT, status TEXT)');
    $db->exec('CREATE TABLE onboarding_agents (user_id INTEGER PRIMARY KEY, active INT, added_by INT, created_at TEXT)');
    $db->exec("CREATE TABLE onboarding_cases (id INTEGER PRIMARY KEY AUTOINCREMENT, source TEXT, place_id INT, assigned_user_id INT, intended_owner_phone TEXT,
        owner_id INT, court_id INT, lead_stage TEXT, draft_json TEXT, revision INT DEFAULT 1, next_follow_up_at TEXT, accepted_at TEXT,
        cancelled_at TEXT, created_by INT, created_at TEXT, updated_at TEXT)");
    $db->exec('CREATE TABLE onboarding_grants (id INTEGER PRIMARY KEY AUTOINCREMENT, case_id INT, user_id INT, permissions TEXT, granted_by INT, expires_at TEXT, revoked_at TEXT, created_at TEXT)');
    $db->exec('CREATE TABLE onboarding_events (id INTEGER PRIMARY KEY AUTOINCREMENT, case_id INT, actor_id INT, event TEXT, revision INT, changes TEXT, occurred_at TEXT)');
    $db->exec("INSERT INTO users VALUES (1, 'Admin', '9000000001', 'admin'), (2, 'Exec A', '9000000002', 'user'), (3, 'Exec B', '9000000003', 'user'),
        (4, 'Owner', '9876543210', 'user'), (5, 'Stranger', '9000000005', 'user'), (6, 'Other owner', '9000000006', 'user')");
    $db->exec("INSERT INTO onboarding_agents VALUES (2, 1, 1, '2026-12-01'), (3, 1, 1, '2026-12-01')");
    $db->exec("INSERT INTO places VALUES (40, 'Sivakasi Shuttle Club', 'Main Rd, Sivakasi', 9.45, 77.8, 'badminton', '', NULL, 'unregistered'),
        (41, 'Taken Arena', 'Bypass Rd', 9.46, 77.81, 'turf', '', 77, 'onboarded')");
    return $db;
}

$users = [
    'admin' => ['id' => 1, 'role' => 'admin', 'phone' => '9000000001'],
    'execA' => ['id' => 2, 'role' => 'user', 'phone' => '9000000002'],
    'execB' => ['id' => 3, 'role' => 'user', 'phone' => '9000000003'],
    'owner' => ['id' => 4, 'role' => 'user', 'phone' => '+91 98765 43210'],
    'stranger' => ['id' => 5, 'role' => 'user', 'phone' => '9000000005'],
    'other' => ['id' => 6, 'role' => 'user', 'phone' => '9000000006'],
];
['admin' => $admin, 'execA' => $execA, 'execB' => $execB, 'owner' => $owner, 'stranger' => $stranger, 'other' => $other] = $users;

// ── Create and scope ─────────────────────────────────────────────────────────
$db = freshDb();
$case = OnboardingCase::create($db, $execA, ['owner_phone' => '98765 43210', 'place_id' => 40]);
check($case['intended_owner_phone'] === '9876543210', 'the owner number is stored as 10 digits');
check(OnboardingCase::draft($case)['venue']['name'] === 'Sivakasi Shuttle Club', 'name and pin come pre-filled from the Places list');
check(OnboardingCase::roleFor($db, $case, $execA) === 'executive', 'the executive who started it can work on it');
check(OnboardingCase::roleFor($db, $case, $owner) === 'owner', 'the owner (matching phone) can see it');
check(OnboardingCase::roleFor($db, $case, $admin) === 'admin', 'an admin can see it');
check(OnboardingCase::roleFor($db, $case, $execB) === null, 'another executive cannot see it');
check(failsWith(fn() => OnboardingCase::loadFor($db, (int)$case['id'], $stranger)) === 'NOT_FOUND', 'a stranger gets not found');
$again = OnboardingCase::create($db, $execA, ['owner_phone' => '9876543210', 'place_id' => 40]);
check((int)$again['id'] === (int)$case['id'], 'a double tap on Create returns the same case');
check(failsWith(fn() => OnboardingCase::create($db, $execA, ['owner_phone' => '98765'])) === 'OWNER_PHONE_INVALID', 'a short owner number is refused');
check(failsWith(fn() => OnboardingCase::create($db, $execA, ['owner_phone' => '9111111111', 'place_id' => 41])) === 'VENUE_ALREADY_ON_KOCOURT', 'a venue already on KoCourt cannot get a new case');
$self = OnboardingCase::create($db, $other, ['name' => 'My own turf']);
check($self['source'] === 'self' && $self['intended_owner_phone'] === '9000000006', 'an owner can start a self-service setup for their own number');
check(count(OnboardingCase::listFor($db, $execA)) === 1 && count(OnboardingCase::listFor($db, $admin)) === 2, 'lists stay inside each person’s scope');
check(count(OnboardingCase::waitingFor($db, $owner)) === 1, 'the owner sees the case waiting for their number');

// ── Saving with revisions ────────────────────────────────────────────────────
$rev = (int)$case['revision'];
$saved = OnboardingCase::saveStep($db, $execA, (int)$case['id'], $rev, 'schedule', ['courts' => 3]);
check((int)$saved['revision'] === $rev + 1 && OnboardingCase::draft($saved)['schedule']['courts'] === 3, 'a step saves and bumps the revision');
check(failsWith(fn() => OnboardingCase::saveStep($db, $execA, (int)$case['id'], $rev, 'schedule', ['courts' => 4])) === 'STALE_REVISION', 'a stale save is refused with 409');
check(failsWith(fn() => OnboardingCase::saveStep($db, $stranger, (int)$case['id'], $rev + 1, 'schedule', [])) === 'NOT_FOUND', 'a stranger cannot save');
check(failsWith(fn() => OnboardingCase::saveStep($db, $execA, (int)$case['id'], $rev + 1, 'Bad-Step', [])) === 'STEP_INVALID', 'an unknown step name is refused');

// ── Grants: reassignment, removal and expiry ─────────────────────────────────
OnboardingCase::assign($db, $admin, (int)$case['id'], 3);
$case = OnboardingCase::load($db, (int)$case['id']);
check(OnboardingCase::roleFor($db, $case, $execB) === 'executive', 'the newly assigned executive gets access');
check(OnboardingCase::roleFor($db, $case, $execA) === null, 'reassignment revokes the earlier executive');
check(failsWith(fn() => OnboardingCase::assign($db, $execB, (int)$case['id'], 2)) === 'FORBIDDEN', 'only an admin can assign');
check(failsWith(fn() => OnboardingCase::assign($db, $admin, (int)$case['id'], 5)) === 'NOT_AN_EXECUTIVE', 'a case can only go to an executive');
$db->exec('UPDATE onboarding_agents SET active = 0 WHERE user_id = 3');
check(OnboardingCase::roleFor($db, $case, $execB) === null, 'a removed executive loses access');
$db->exec('UPDATE onboarding_agents SET active = 1 WHERE user_id = 3');
check(OnboardingCase::roleFor($db, $case, $execB, '2030-01-01 00:00:00') === null, 'an expired grant gives no access');

// ── Handover: wrong number, stale summary, race, success ─────────────────────
$rev = (int)$case['revision'];
check(failsWith(fn() => OnboardingCase::accept($db, $stranger, (int)$case['id'], $rev)) === 'WRONG_OWNER', 'a different phone cannot confirm the venue');
check(failsWith(fn() => OnboardingCase::accept($db, $owner, (int)$case['id'], $rev - 1)) === 'STALE_REVISION', 'confirming an old summary is refused');
$db->beforeLock = function (PDO $pdo) use ($case) {
    $pdo->exec("UPDATE onboarding_cases SET accepted_at = '2026-12-19 10:00:00', owner_id = 6 WHERE id = " . (int)$case['id']);
};
check(failsWith(fn() => OnboardingCase::accept($db, $owner, (int)$case['id'], $rev)) === 'ALREADY_ACCEPTED', 'if another acceptance lands first, the second changes nothing');
check((int)$db->query('SELECT COUNT(*) FROM courts')->fetchColumn() === 0, 'the losing acceptance created no venue');
$db->exec('UPDATE onboarding_cases SET accepted_at = NULL, owner_id = NULL WHERE id = ' . (int)$case['id']);

$result = OnboardingCase::accept($db, $owner, (int)$case['id'], $rev);
$court = $db->query('SELECT * FROM courts WHERE id = ' . (int)$result['court_id'])->fetch();
check($court && (int)$court['owner_id'] === 4, 'the venue is created under the verified owner');
check($court['publication_state'] === 'draft', 'the new venue starts private');
check((int)$court['pay_at_venue'] === 1, 'players can pay at the desk once it goes public');
check($db->query('SELECT court_id FROM places WHERE id = 40')->fetchColumn() == $result['court_id'], 'the Places entry links to the new venue');
$case = OnboardingCase::load($db, (int)$case['id']);
check(OnboardingCase::roleFor($db, $case, $execB) === null, 'executive access ends at acceptance');
check(OnboardingCase::roleFor($db, $case, $owner) === 'owner', 'the owner keeps access');
check((int)$db->query('SELECT COUNT(*) FROM onboarding_grants WHERE revoked_at IS NULL')->fetchColumn() === 0, 'every grant is revoked');
$twice = OnboardingCase::accept($db, $owner, (int)$case['id'], $rev);
check($twice['already'] === true && (int)$db->query('SELECT COUNT(*) FROM courts')->fetchColumn() === 1, 'a second tap creates no second venue');
check(failsWith(fn() => OnboardingCase::accept($db, $other, (int)$case['id'], $rev)) === 'NOT_FOUND', 'a second owner cannot take an accepted case');
check(failsWith(fn() => OnboardingCase::saveStep($db, $admin, (int)$case['id'], (int)$case['revision'], 'schedule', [])) === 'ALREADY_ACCEPTED', 'an accepted case is read-only');

// ── A venue that gets an owner while the case is open ────────────────────────
$db = freshDb();
$case = OnboardingCase::create($db, $execA, ['owner_phone' => '9876543210', 'place_id' => 40]);
$db->exec('UPDATE places SET court_id = 99 WHERE id = 40'); // someone claimed it meanwhile
check(failsWith(fn() => OnboardingCase::accept($db, $owner, (int)$case['id'], (int)$case['revision'])) === 'VENUE_ALREADY_ON_KOCOURT', 'a case cannot attach to a venue that already has an owner');
check((int)$db->query('SELECT COUNT(*) FROM courts')->fetchColumn() === 0, 'nothing was created');

// ── Wrong number corrected by an admin ───────────────────────────────────────
$db = freshDb();
$case = OnboardingCase::create($db, $execA, ['owner_phone' => '9000000005', 'name' => 'Typo Arena']);
check(failsWith(fn() => OnboardingCase::correctOwnerPhone($db, $execA, (int)$case['id'], '9876543210')) === 'FORBIDDEN', 'an executive cannot change the owner number');
$case = OnboardingCase::correctOwnerPhone($db, $admin, (int)$case['id'], '98765-43210');
check(failsWith(fn() => OnboardingCase::accept($db, $stranger, (int)$case['id'], (int)$case['revision'])) === 'WRONG_OWNER', 'the old number can no longer confirm');
check(OnboardingCase::accept($db, $owner, (int)$case['id'], (int)$case['revision'])['already'] === false, 'the corrected owner can confirm');
$events = $db->query('SELECT event, changes FROM onboarding_events ORDER BY id')->fetchAll();
check(array_column($events, 'event') === ['created', 'owner_phone_corrected', 'accepted'], 'every step is in the audit trail');
check(!str_contains(implode(' ', array_column($events, 'changes')), '9876543210'), 'the audit trail never stores a full phone number');

// ── What the owner's screen shows ────────────────────────────────────────────
$db = freshDb();
$case = OnboardingCase::create($db, $execA, ['owner_phone' => '9876543210', 'name' => 'Arena']);
check(OnboardingCase::present($db, $case, $owner)['owner_phone'] === '******3210', 'the owner sees their number masked');
check(OnboardingCase::present($db, $case, $execA)['owner_phone'] === '9876543210', 'the executive sees the number they typed');
$cancelled = OnboardingCase::cancel($db, $execA, (int)$case['id']);
check(!empty($cancelled['cancelled_at']) && failsWith(fn() => OnboardingCase::accept($db, $owner, (int)$case['id'], (int)$cancelled['revision'])) === 'CANCELLED', 'a cancelled setup cannot be confirmed');

exit($failed ? 1 : 0);
