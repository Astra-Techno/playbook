<?php

// Onboarding plan section 6A acceptance test: bringing 35 ledger members over for a
// three-court venue. Synthetic data only; names are made up.
date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../src/MemberImport.php';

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

// ── Pure checks first ────────────────────────────────────────────────────────
check(MemberImport::planKey('Morning') === MemberImport::planKey('mrng') && MemberImport::planKey('Morning') === MemberImport::planKey(' morning. '), 'Morning, mrng and "morning." are one plan word');
check(MemberImport::planKey('Morning') !== MemberImport::planKey('Evening'), 'Morning and Evening stay apart');
check(MemberImport::planKey('காலை') === MemberImport::planKey(' காலை '), 'a Tamil plan word folds by spacing');
check(MemberImport::date('2027-01-04') === '2027-01-04' && MemberImport::date('4/1/2027') === '2027-01-04' && MemberImport::date('04-01-27') === '2027-01-04', 'ledger dates are read day first');
check(MemberImport::date('31/02/2027') === null && MemberImport::date('soon') === null, 'an impossible date is refused');

if (!in_array('sqlite', PDO::getAvailableDrivers(), true)) {
    echo "skip database checks: pdo_sqlite not installed\n";
    exit($failed ? 1 : 0);
}

function schema(PDO $db): void
{
    $db->exec('CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT, email TEXT, phone TEXT UNIQUE, role TEXT, placeholder_court_id INT, auth_token TEXT)');
    $db->exec("CREATE TABLE courts (id INTEGER PRIMARY KEY, owner_id INT, name TEXT, type TEXT, description TEXT, location TEXT, hourly_rate REAL,
        image_url TEXT, lat REAL, lng REAL, open_time TEXT, close_time TEXT, morning_peak_start TEXT, morning_peak_end TEXT,
        evening_peak_start TEXT, evening_peak_end TEXT, peak_members_only INT, amenities TEXT, landmark TEXT, contact_phone TEXT,
        pay_at_venue INT, publication_state TEXT, import_reminders_on INT DEFAULT 0)");
    $db->exec('CREATE TABLE sub_courts (id INTEGER PRIMARY KEY, court_id INT, name TEXT, hourly_rate REAL, sort_order INT, sport TEXT)');
    $db->exec('CREATE TABLE pricing_rules (id INTEGER PRIMARY KEY, court_id INT, sub_court_id INT, name TEXT, day_type TEXT, start_hour INT, end_hour INT, price REAL, priority INT)');
    $db->exec('CREATE TABLE plans (id INTEGER PRIMARY KEY, court_id INT, sub_court_id INT, name TEXT, description TEXT, slot_type TEXT, duration_days INT, price REAL, benefits TEXT, is_active INT)');
    $db->exec('CREATE TABLE places (id INTEGER PRIMARY KEY, court_id INT, status TEXT)');
    $db->exec("CREATE TABLE user_subscriptions (id INTEGER PRIMARY KEY, user_id INT, plan_id INT, court_id INT, slot_type TEXT, start_date TEXT, end_date TEXT,
        status TEXT, desk_amount REAL, desk_collected_at TEXT, frozen_from TEXT, source TEXT, import_row_id INT, reminders_paused INT DEFAULT 0,
        imported_paid_paise INT, imported_paid_on TEXT, agreed_paise INT)");
    $db->exec('CREATE TABLE member_visits (id INTEGER PRIMARY KEY, subscription_id INT, user_id INT, court_id INT, visit_date TEXT, visited_at TEXT)');
    $db->exec('CREATE TABLE notifications (id INTEGER PRIMARY KEY, user_id INT)');
    $db->exec('CREATE TABLE onboarding_agents (user_id INTEGER PRIMARY KEY, active INT, added_by INT, created_at TEXT)');
    $db->exec("CREATE TABLE onboarding_cases (id INTEGER PRIMARY KEY AUTOINCREMENT, source TEXT, place_id INT, assigned_user_id INT, intended_owner_phone TEXT,
        owner_id INT, court_id INT, lead_stage TEXT, draft_json TEXT, revision INT DEFAULT 1, next_follow_up_at TEXT, accepted_at TEXT,
        cancelled_at TEXT, created_by INT, created_at TEXT, updated_at TEXT)");
    $db->exec('CREATE TABLE onboarding_grants (id INTEGER PRIMARY KEY AUTOINCREMENT, case_id INT, user_id INT, permissions TEXT, granted_by INT, expires_at TEXT, revoked_at TEXT, created_at TEXT)');
    $db->exec('CREATE TABLE onboarding_events (id INTEGER PRIMARY KEY AUTOINCREMENT, case_id INT, actor_id INT, event TEXT, revision INT, changes TEXT, occurred_at TEXT)');
    $db->exec("CREATE TABLE import_batches (id INTEGER PRIMARY KEY AUTOINCREMENT, case_id INT, court_id INT, kind TEXT, status TEXT, revision INT, plan_map TEXT,
        summary TEXT, created_by INT, approved_by INT, committed_at TEXT, undone_at TEXT, created_at TEXT, updated_at TEXT, UNIQUE (case_id, kind))");
    $db->exec("CREATE TABLE import_rows (id INTEGER PRIMARY KEY AUTOINCREMENT, batch_id INT, row_no INT, data_json TEXT, fingerprint TEXT, result TEXT,
        reasons TEXT, target_type TEXT, target_id INT, UNIQUE (batch_id, row_no))");
    $db->exec("CREATE TABLE opening_balances (id INTEGER PRIMARY KEY AUTOINCREMENT, court_id INT, user_id INT, subscription_id INT, source_row_id INT UNIQUE,
        kind TEXT, amount_paise INT, method TEXT, collected_at TEXT, collected_by INT, as_of TEXT, reversal_of INT, created_at TEXT)");
}

$db = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
schema($db);
$db->exec("INSERT INTO users (id, name, email, phone, role) VALUES (2, 'Exec', 'e@x', '9000000002', 'user'), (4, 'Owner', 'o@x', '9876543210', 'user'),
    (50, 'Existing Player', 'p@x', '9111100050', 'user'), (51, 'Already Here', 'a@x', '9111100051', 'user')");
$db->exec("INSERT INTO onboarding_agents VALUES (2, 1, 1, '2026-12-01')");
$exec = ['id' => 2, 'role' => 'user', 'phone' => '9000000002'];
$owner = ['id' => 4, 'role' => 'user', 'phone' => '9876543210'];

$today = substr(OnboardingCase::now(), 0, 10);
$day = fn(int $n) => (new DateTimeImmutable($today))->modify(($n >= 0 ? '+' : '') . "$n days")->format('Y-m-d');

$case = OnboardingCase::create($db, $exec, ['owner_phone' => '9876543210', 'name' => 'Three Court Club']);
$save = function (string $step, $value) use ($db, $exec, &$case) {
    return $case = OnboardingCase::saveStep($db, $exec, (int)$case['id'], (int)$case['revision'], $step, $value, fn($v) => OnboardingSetup::validate($step, $v));
};
$save('schedule', ['sport' => 'badminton', 'courts' => 3, 'open' => '05:00', 'close' => '22:00', 'price_normal' => 500, 'price_peak' => 600]);
$save('plans', [
    ['client_id' => 'morning', 'name' => 'Morning', 'duration_days' => 30, 'price' => 1200],
    ['client_id' => 'evening', 'name' => 'Evening', 'duration_days' => 30, 'price' => 1500],
]);

// 35 ledger rows: 20 with phones, 15 without, two spellings of Morning, one member twice,
// one term ended 10 days ago, one ended 90 days ago, four owing money, one custom price.
$rows = [];
for ($i = 1; $i <= 20; $i++) {
    $rows[] = ['name' => "Member P$i", 'phone' => sprintf('92222%05d', $i), 'plan' => $i % 2 ? 'Morning' : 'Evening', 'paid_on' => $day(-5)];
}
$rows[0]['phone'] = '91111 00050';                 // already has a KoCourt account
$rows[1]['plan'] = 'mrng';                         // second spelling of Morning
$rows[2]['still_owes'] = '500';                    // owes money
$rows[3]['still_owes'] = '300';
$rows[4]['price'] = '1000';                        // pays a different price
$rows[5]['paid_on'] = '';
$rows[5]['ends_on'] = $day(1);                     // ends tomorrow
for ($i = 1; $i <= 15; $i++) {
    $rows[] = ['name' => "Member N$i", 'phone' => '', 'plan' => $i % 2 ? 'Morning' : 'Evening', 'paid_on' => $day(-10)];
}
$rows[20]['still_owes'] = '700';
$rows[21]['still_owes'] = '800';
$rows[22]['paid_on'] = '';
$rows[22]['ends_on'] = $day(-10);                  // ended 10 days ago: imported as expired
$rows[23]['paid_on'] = '';
$rows[23]['ends_on'] = $day(-90);                  // ended 90 days ago: set aside
$rows[34]['name'] = 'Member N1';                   // the same member twice
check(count($rows) === 35, '35 synthetic ledger rows');

$review = MemberImport::saveRows($db, $exec, (int)$case['id'], $rows);
$words = $review['plan_words'];
check(count($words) === 2, 'plan words are grouped into two decisions');
$morning = array_values(array_filter($words, fn($g) => in_array('Morning', $g['words'], true)))[0] ?? [];
check(in_array('mrng', $morning['words'] ?? [], true) && ($morning['members'] ?? 0) === 19, 'Morning and mrng are one decision for 19 members');
check(($morning['plan_client_id'] ?? null) === 'morning', 'the matching venue plan is offered first');
$review = MemberImport::savePlanMap($db, $exec, (int)$case['id'], ['Morning' => 'morning', 'Evening' => 'evening']);
$c = $review['counts'];
check($c['ready'] === 33 && $c['needs_fix'] === 1 && $c['set_aside'] === 1, "33 ready, 1 duplicate to decide, 1 old term set aside (got {$c['ready']}/{$c['needs_fix']}/{$c['set_aside']})");
check($c['ending_this_week'] === 1 && $c['owing'] === 4 && abs($c['total_owed'] - 2300) < 0.001, '1 ends this week; 4 owe ₹2,300 in total');
$dup = array_values(array_filter($review['rows'], fn($r) => $r['result'] === 'needs_fix'))[0];
check($dup['row_no'] === 35 && $dup['reasons'][0]['code'] === 'DUPLICATE_NAME' && str_contains($dup['reasons'][0]['en'], 'appears twice, keep both?'), 'the later Member N1 asks "appears twice, keep both?"');
check(str_contains($dup['reasons'][0]['ta'], 'இரண்டு முறை'), 'the reason reads in Tamil too');
$old = array_values(array_filter($review['rows'], fn($r) => $r['result'] === 'set_aside'))[0];
check($old['reasons'][0]['code'] === 'OLD_TERM', 'the term that ended 90 days ago stays in the ledger');

// The summary card refuses to confirm while a row needs a decision.
$summary = OnboardingSetup::summary(OnboardingCase::draft(OnboardingCase::load($db, (int)$case['id'])), $c);
check(!$summary['can_confirm'] && in_array('MEMBERS_NEED_FIX', $summary['missing'], true), 'the owner cannot confirm with a row still to decide');
$rows[34]['set_aside'] = true; // the executive sets the duplicate aside
$review = MemberImport::saveRows($db, $exec, (int)$case['id'], $rows);
check($review['counts']['needs_fix'] === 0 && $review['counts']['set_aside'] === 2, 'setting the duplicate aside clears it without losing the row');
check(failsWith(fn() => MemberImport::saveRows($db, $owner, (int)$case['id'], $rows)) === 'FORBIDDEN', 'the owner of an assisted setup confirms rather than types');

// ── The owner confirms ───────────────────────────────────────────────────────
$case = OnboardingCase::load($db, (int)$case['id']);
$materialize = function (PDO $pdo, array $c, int $o, int $court) {
    $setup = OnboardingSetup::materialize($pdo, $c, $o, $court);
    $setup['members'] = MemberImport::commit($pdo, $c, $o, $court, $setup['plans']);
    return $setup;
};
$result = OnboardingCase::accept($db, $owner, (int)$case['id'], (int)$case['revision'], $materialize);
$courtId = (int)$result['court_id'];
check($result['results']['members']['imported'] === 33, '33 members imported');
check((int)$db->query("SELECT COUNT(*) FROM user_subscriptions WHERE court_id = $courtId AND source = 'import'")->fetchColumn() === 33, '33 memberships with source import');
check((int)$db->query("SELECT COUNT(*) FROM users WHERE placeholder_court_id = $courtId")->fetchColumn() === 13, '13 name-only members (15 without a phone; the old term and the duplicate set aside)');
$existing = $db->query("SELECT COUNT(*) FROM user_subscriptions WHERE user_id = 50 AND court_id = $courtId")->fetchColumn();
check((int)$existing === 1 && (int)$db->query("SELECT COUNT(*) FROM users WHERE phone = '9111100050'")->fetchColumn() === 1, 'a member whose number already has an account joins it');
$expired = $db->query("SELECT status FROM user_subscriptions us JOIN users u ON u.id = us.user_id WHERE u.name = 'Member N3' AND us.court_id = $courtId")->fetchColumn();
check($expired === 'expired', 'the term that ended 10 days ago is imported as expired');
$custom = $db->query("SELECT agreed_paise FROM user_subscriptions us JOIN users u ON u.id = us.user_id WHERE u.name = 'Member P5'")->fetchColumn();
check((int)$custom === 100000, 'the custom price is kept for renewals');
$dates = $db->query("SELECT start_date, end_date FROM user_subscriptions us JOIN users u ON u.id = us.user_id WHERE u.name = 'Member P6'")->fetch();
check($dates['end_date'] === $day(1) && $dates['start_date'] === $day(-29), 'the ledger’s end date is kept; the start is worked out from the plan');

// Nothing counts as income, nobody is messaged.
$income = $db->query("SELECT COALESCE(SUM(desk_amount), 0) FROM user_subscriptions WHERE court_id = $courtId AND desk_amount IS NOT NULL")->fetchColumn();
$dues = $db->query("SELECT COALESCE(SUM(-amount_paise), 0) FROM opening_balances WHERE court_id = $courtId AND kind = 'collection' AND DATE(collected_at) = '$today'")->fetchColumn();
check((float)$income === 0.0 && (int)$dues === 0, "today's venue report shows ₹0 from imported memberships");
check((int)$db->query('SELECT COUNT(*) FROM notifications')->fetchColumn() === 0, 'no notification for any imported member');
$reminderSql = "SELECT COUNT(*) FROM user_subscriptions us JOIN users u ON u.id = us.user_id WHERE us.status = 'active' AND us.end_date IN (?, ?) AND " . MemberImport::REMINDER_FILTER;
$due = $db->prepare($reminderSql);
$due->execute([$today, $day(1)]);
check((int)$due->fetchColumn() === 0, 'the member ending tomorrow gets no reminder yet');
MemberImport::setReminders($db, $courtId, true);
$due->execute([$today, $day(1)]);
check((int)$due->fetchColumn() === 1, 'after the owner turns reminders on, the member ending tomorrow is included');
MemberImport::setReminders($db, $courtId, false);

// Dues: owes, collect, badge clears.
$p3 = (int)$db->query("SELECT id FROM users WHERE name = 'Member P3'")->fetchColumn();
check(MemberImport::owed($db, $courtId, $p3) === 50000, 'Member P3 owes ₹500');
check(failsWith(fn() => MemberImport::collect($db, $courtId, $p3, 60000, 'cash', 4)) === 'AMOUNT_INVALID', 'the desk cannot collect more than is owed');
MemberImport::collect($db, $courtId, $p3, 50000, 'cash', 4);
$dues = $db->query("SELECT COALESCE(SUM(-amount_paise), 0) FROM opening_balances WHERE court_id = $courtId AND kind = 'collection' AND DATE(collected_at) = '$today'")->fetchColumn();
check((int)$dues === 50000, "collecting ₹500 shows ₹500 in today's income");
check(MemberImport::owed($db, $courtId, $p3) === 0, 'the Owes badge clears');

// Add a phone to a name-only member whose number already has an account.
$n2 = (int)$db->query("SELECT id FROM users WHERE name = 'Member N2' AND placeholder_court_id = $courtId")->fetchColumn();
$n2sub = (int)$db->query("SELECT id FROM user_subscriptions WHERE user_id = $n2")->fetchColumn();
$db->exec("INSERT INTO member_visits (subscription_id, user_id, court_id, visit_date, visited_at) VALUES ($n2sub, $n2, $courtId, '$today', '$today 07:00:00')");
check(MemberImport::owed($db, $courtId, $n2) === 80000, 'Member N2 owes ₹800 before the phone is added');
$moved = MemberImport::addPhone($db, $courtId, $n2, '9111100051');
check($moved['merged'] === true && $moved['user_id'] === 51, 'the phone belongs to an existing account, so the member moves onto it');
check((int)$db->query("SELECT user_id FROM user_subscriptions WHERE id = $n2sub")->fetchColumn() === 51, 'the membership moves');
check((int)$db->query("SELECT COUNT(*) FROM member_visits WHERE user_id = 51")->fetchColumn() === 1 && MemberImport::owed($db, $courtId, 51) === 80000, 'visits and balance follow it');
check((int)$db->query("SELECT COUNT(*) FROM users WHERE id = $n2")->fetchColumn() === 0, 'the name-only row is retired');
$n4 = (int)$db->query("SELECT id FROM users WHERE name = 'Member N6'")->fetchColumn();
check(MemberImport::addPhone($db, $courtId, $n4, '9333300004')['merged'] === false && $db->query("SELECT phone FROM users WHERE id = $n4")->fetchColumn() === '9333300004', 'a new number simply fills in the phone');
check(failsWith(fn() => MemberImport::addPhone($db, $courtId + 1, $n4, '9333300004')) === 'NOT_FOUND', 'only this venue’s name-only members can get a phone this way');

// Confirming again changes nothing.
$again = OnboardingCase::accept($db, $owner, (int)$case['id'], (int)$case['revision'], $materialize);
check($again['already'] === true && (int)$db->query("SELECT COUNT(*) FROM user_subscriptions WHERE source = 'import'")->fetchColumn() === 33, 'confirming the same batch twice creates no second membership');
$replay = MemberImport::commit($db, OnboardingCase::load($db, (int)$case['id']), 4, $courtId, OnboardingSetup::materialize($db, OnboardingCase::load($db, (int)$case['id']), 4, $courtId)['plans']);
check($replay['imported'] === 0, 'a replayed commit imports no row twice');

// Undo within 24 hours: untouched members go, touched ones are listed.
$p8 = (int)$db->query("SELECT id FROM users WHERE name = 'Member P8'")->fetchColumn();
$p8sub = (int)$db->query("SELECT id FROM user_subscriptions WHERE user_id = $p8")->fetchColumn();
$db->exec("INSERT INTO member_visits (subscription_id, user_id, court_id, visit_date, visited_at) VALUES ($p8sub, $p8, $courtId, '$today', '$today 08:00:00')");
$dry = MemberImport::undo($db, $courtId, true);
check($dry['would_remove'] === 29 && count($dry['touched']) === 4, "a dry run lists what would go and what stays (got {$dry['would_remove']} and " . count($dry['touched']) . ')');
$whys = array_column($dry['touched'], 'why', 'name');
check(($whys['Member P8'] ?? '') === 'checked in' && ($whys['Member P3'] ?? '') === 'paid what they owed', 'the checked-in member and the one who paid are listed');
check(failsWith(fn() => MemberImport::undo($db, $courtId, false, $day(2) . ' 12:00:00')) === 'UNDO_EXPIRED', 'undo is refused after 24 hours');
$undo = MemberImport::undo($db, $courtId);
check($undo['removed'] === 29, 'undo removes every untouched member');
check((int)$db->query("SELECT COUNT(*) FROM user_subscriptions WHERE source = 'import'")->fetchColumn() === 4, 'the touched members stay');
check((int)$db->query("SELECT COUNT(*) FROM users WHERE id = 50")->fetchColumn() === 1, 'an account that existed before the import is never removed');
check((int)$db->query("SELECT COUNT(*) FROM users WHERE placeholder_court_id = $courtId")->fetchColumn() === 0, 'untouched name-only members are removed');

exit($failed ? 1 : 0);
