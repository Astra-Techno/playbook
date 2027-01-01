<?php

// The admin dashboard against a real MySQL server: the Overview numbers (this month against the
// same days last month, the last 30 days, per section, the queues) and the Businesses list
// (search, section, kind and status filters with their counts, sorting, pages) and the log.
// Runs when KOCOURT_TEST_MYSQL_HOST is set (CI starts MySQL); skips otherwise.
// Other tests share the database, so this one works in June 2031 with names starting "Zq".

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

if (!getenv('KOCOURT_TEST_MYSQL_HOST')) {
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the admin dashboard tests on MySQL\n";
    exit(0);
}
$name = getenv('KOCOURT_TEST_MYSQL_DB') ?: 'kocourt_test';
if (stripos($name, 'test') === false) { fwrite(STDERR, "FAIL refusing a database not named *test*: $name\n"); exit(1); }
foreach (['HOST' => getenv('KOCOURT_TEST_MYSQL_HOST'), 'PORT' => getenv('KOCOURT_TEST_MYSQL_PORT') ?: '3306', 'NAME' => $name,
    'USER' => getenv('KOCOURT_TEST_MYSQL_USER') ?: 'root', 'PASS' => (string)getenv('KOCOURT_TEST_MYSQL_PASS')] as $key => $value) {
    putenv("DB_$key=$value");
}

date_default_timezone_set('Asia/Kolkata');
require_once __DIR__ . '/../config/database.php';
// Database answers a failed connection with a message and exit code 0; connect once here so it fails the test.
new PDO('mysql:host=' . getenv('DB_HOST') . ';port=' . getenv('DB_PORT') . ";dbname=$name", getenv('DB_USER'), getenv('DB_PASS'));
$db = Database::getConnection();
$files = glob(__DIR__ . '/../migrations/*.sql');
sort($files);
foreach ($files as $file) {
    foreach (array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', file_get_contents($file))))) as $statement) {
        try { $db->exec($statement); } catch (PDOException $e) { /* already applied by the API's own migration */ }
    }
}
require_once __DIR__ . '/../src/AdminDashboard.php';
require_once __DIR__ . '/../src/AdminLog.php';
require_once __DIR__ . '/../src/VenuePublication.php';

$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
// Start clean: an earlier run's rows in 2031 would be counted twice.
$db->exec("DELETE FROM bookings WHERE created_at >= '2031-01-01'");
$db->exec("DELETE FROM payments WHERE created_at >= '2031-01-01'");
$db->exec("DELETE FROM users WHERE created_at >= '2031-01-01'");
$db->exec("DELETE FROM courts WHERE created_at >= '2031-01-01' OR name LIKE 'Zq %'");

$owner = $insert('users', ['name' => 'Zq Owner', 'phone' => '8' . random_int(100000000, 999999999), 'created_at' => '2031-05-03 10:00:00']);
$admin = ['id' => $insert('users', ['name' => 'Zq Admin', 'phone' => '8' . random_int(100000000, 999999999), 'role' => 'admin', 'created_at' => '2031-06-02 09:00:00']), 'role' => 'admin'];
$insert('users', ['name' => 'Zq Customer', 'phone' => '8' . random_int(100000000, 999999999), 'created_at' => '2031-06-15 08:00:00']);
$court = fn(string $n, string $kind, array $more = []) => $insert('courts', $more + ['owner_id' => $owner, 'name' => $n, 'location' => 'Zq Town',
    'hourly_rate' => 0, 'category' => $kind, 'lat' => 9.45, 'lng' => 77.79, 'publication_state' => 'live', 'accepting_bookings' => 1, 'created_at' => '2031-06-01 10:00:00']);
$hall = $court('Zq Lakshmi Mahal', 'hall');
$arena = $court('Zq Smash Arena', 'sports', ['created_at' => '2031-05-10 10:00:00']);
$spark = $court('Zq Bright Spark', 'electrician');                                  // no licence yet
$salon = $court('Zq Glow Salon', 'salon', ['publication_state' => 'pending_review']);
$hidden = $court('Zq Hidden Hall', 'hall', ['suspended_at' => '2031-06-10 10:00:00']);

$booking = fn(int $courtId, string $at, float $price, string $status = 'confirmed') => $insert('bookings', ['user_id' => $owner, 'court_id' => $courtId,
    'start_time' => $at, 'end_time' => $at, 'type' => 'hourly', 'total_price' => $price, 'status' => $status, 'created_at' => $at]);
$booking($hall, '2031-06-15 11:00:00', 50000);       // today
$booking($hall, '2031-06-04 11:00:00', 30000);       // this month
$booking($arena, '2031-06-05 18:00:00', 500);
$booking($arena, '2031-06-06 18:00:00', 500, 'cancelled'); // not counted
$booking($arena, '2031-05-12 18:00:00', 500);        // last month, within the same days
$booking($arena, '2031-05-16 18:00:00', 500);        // last month, after day 15: not compared, and before the 30 days
$pay = fn(float $amount, string $at, string $status = 'paid') => $insert('payments', ['user_id' => $owner, 'cf_order_id' => 'zq_' . bin2hex(random_bytes(5)),
    'amount' => $amount, 'type' => 'booking', 'status' => $status, 'created_at' => $at]);
$pay(20000, '2031-06-15 11:05:00');
$pay(500, '2031-06-05 18:05:00');
$pay(9999, '2031-06-07 18:05:00', 'failed');         // not money in
$pay(400, '2031-05-14 18:05:00');

$o = AdminDashboard::overview($db, '2031-06-15');
$k = $o['kpis'];
check($k['bookings'] === ['today' => 1, 'month' => 3, 'last_month' => 1], 'bookings today, this month and the same days last month leave out cancelled ones: ' . json_encode($k['bookings']));
check($k['money'] == ['today' => 20000, 'month' => 20500, 'last_month' => 400], 'money in counts paid payments only: ' . json_encode($k['money']));
check($k['new_users'] === ['today' => 1, 'month' => 2, 'last_month' => 1], 'new users are counted by when they signed up: ' . json_encode($k['new_users']));
check($k['new_businesses']['month'] === 4 && $k['new_businesses']['last_month'] === 1, 'new businesses this month and last');
check($o['compare'] === ['from' => '2031-05-01', 'to' => '2031-05-15'], 'this month is compared with the same days of last month');
check(count($o['daily']) === 30 && $o['daily'][29]['date'] === '2031-06-15' && $o['daily'][0]['date'] === '2031-05-17', 'the chart covers the last 30 days up to today');
$day = array_column($o['daily'], null, 'date');
check($day['2031-06-15']['bookings'] === 1 && $day['2031-06-15']['money'] == 20000 && $day['2031-06-10']['bookings'] === 0, 'each day has its bookings and money, empty days as zero');
check(!isset($day['2031-05-16']) && $day['2031-06-06']['bookings'] === 0, 'older days and cancelled bookings are not in the chart');
$sections = array_column($o['sections'], null, 'key');
check(array_keys($sections) === array_keys(BusinessCategory::SECTORS), 'every section is listed, in menu order');
check($sections['venues']['bookings'] === 2 && $sections['venues']['value'] == 80000, 'the halls section has this month\'s two hall bookings and their value');
check($sections['sports']['bookings'] === 1, 'the sports section counts its own bookings only');
$queues = array_column($o['attention'], 'count', 'key');
check(isset($queues['licences'], $queues['reviews'], $queues['refunds'], $queues['claims'], $queues['reports'], $queues['payouts']) && $queues['reviews'] >= 1,
    'the queues waiting for Reservd are counted, the salon waiting for review among them');

// The Businesses list.
$list = fn(array $q) => AdminDashboard::businesses($db, $q + ['q' => 'Zq'], '2031-06-15');
$all = $list([]);
check($all['total'] === 5, 'searching finds the five test businesses');
$st = array_column($all['businesses'], 'status', 'name');
check($st === ['Zq Hidden Hall' => 'suspended', 'Zq Glow Salon' => 'pending_review', 'Zq Bright Spark' => 'licence', 'Zq Smash Arena' => 'live', 'Zq Lakshmi Mahal' => 'live'],
    'each business shows where it stands, newest first: ' . json_encode($st));
$row = array_column($all['businesses'], null, 'name')['Zq Lakshmi Mahal'];
check($row['kind_label'] === BusinessCategory::label('hall') && $row['section'] === 'venues' && $row['owner_name'] === 'Zq Owner' && $row['bookings_30d'] === 2,
    'a row has the kind, section, owner and bookings of the last 30 days');
check(!array_column($all['businesses'], null, 'name')['Zq Hidden Hall']['visible'] && $row['visible'], 'hidden and live businesses say whether customers can see them');
check(array_column($list(['section' => 'venues'])['businesses'], 'name') === ['Zq Hidden Hall', 'Zq Lakshmi Mahal'], 'filtering by section');
check(array_column($list(['kind' => 'electrician'])['businesses'], 'name') === ['Zq Bright Spark'], 'filtering by kind');
check($list(['kind' => 'not_a_kind'])['total'] === 0, 'an unknown kind finds nothing');
$licence = $list(['status' => 'licence']);
check(array_column($licence['businesses'], 'name') === ['Zq Bright Spark'], 'filtering by status');
$counts = array_column($licence['statuses'], 'count', 'key');
check($counts['live'] === 2 && $counts['suspended'] === 1 && $counts['licence'] === 1, 'status counts ignore the status filter, so every chip shows its number');
check(array_column($licence['sections'], 'count', 'key')['repairs'] + array_column($licence['sections'], 'count', 'key')['home'] === 1, 'section counts follow the status filter');
check(array_column($list(['sort' => 'bookings'])['businesses'], 'name')[0] === 'Zq Lakshmi Mahal', 'sorting by bookings puts the busiest first');
check(array_column($list(['sort' => 'name'])['businesses'], 'name')[0] === 'Zq Bright Spark', 'sorting by name');
$p2 = $list(['per_page' => 2, 'page' => 2]);
check($p2['pages'] === 3 && $p2['page'] === 2 && count($p2['businesses']) === 2 && $p2['businesses'][0]['name'] === 'Zq Bright Spark', 'pages of results');
check($list(['per_page' => 2, 'page' => 9])['page'] === 3, 'a page past the end shows the last page');
// Another business whose owner's phone holds the same digits must not come first.
$digits = $insert('courts', ['owner_id' => $insert('users', ['name' => 'Zq Digits', 'phone' => "99$spark" . random_int(1000, 9999), 'created_at' => '2031-06-03 10:00:00']),
    'name' => 'Zq Digits Arena', 'location' => 'Zq Town', 'hourly_rate' => 0, 'category' => 'sports', 'publication_state' => 'live', 'created_at' => '2031-06-03 10:00:00']);
check(AdminDashboard::businesses($db, ['q' => (string)$spark], '2031-06-15')['businesses'][0]['id'] === $spark, 'a search for a business number puts that business first');
$db->exec("DELETE FROM courts WHERE id = $digits");
check(AdminDashboard::businesses($db, ['q' => 'Zq%'], '2031-06-15')['total'] === 0, 'a % in the search is a plain character');

// Hiding and showing are logged, and the log reads back with words.
VenuePublication::review($db, $admin, $arena, 'suspend', 'Zq owner asked to pause');
VenuePublication::review($db, $admin, $arena, 'restore');
$log = AdminLog::recent($db, $arena);
check(array_column($log, 'action') === ['venue_restore', 'venue_suspend'], 'the business log lists hide and show, newest first');
check($log[1]['words'] === 'Hid the business' && $log[1]['admin_name'] === 'Zq Admin' && $log[1]['court_name'] === 'Zq Smash Arena' && $log[1]['detail'] === ['note' => 'Zq owner asked to pause'],
    'each entry says who, which business, what and why');
check(AdminLog::recent($db, null, 1)[0]['action'] === 'venue_restore', 'the whole log starts with the latest change');

// An admin managing a business through its own pages: which business a change is for, and
// whether it is someone else's (the owner and the business's staff are not logged).
require_once __DIR__ . '/../src/AdminManage.php';
check(AdminManage::courtFor($db, ['places', (string)$hall, 'setup'], []) === $hall, 'a change under /places/:id is for that business');
check(AdminManage::courtFor($db, ['blocked-slots'], ['court_id' => $salon]) === $salon, 'a new block names its business in the body');
$batch = $insert('class_batches', ['court_id' => $salon, 'name' => 'Zq Batch', 'weekdays' => '1', 'start_time' => '17:00', 'end_time' => '18:00', 'seats' => 5, 'fee_paise' => 0, 'mode' => 'place', 'status' => 'open']);
check(AdminManage::courtFor($db, ['batches', (string)$batch], []) === $salon, 'a batch change is for the business running the batch');
check(AdminManage::courtFor($db, ['batches', '999999999'], []) === null, 'nothing is logged for a batch that is not there');
check(AdminManage::actingAsAdmin($db, $admin, $hall), 'an admin changing a business of another owner is logged');
$own = $court('Zq Admin Own', 'hall', ['owner_id' => $admin['id']]);
check(!AdminManage::actingAsAdmin($db, $admin, $own), 'an admin changing their own business is not');
check(!AdminManage::actingAsAdmin($db, ['id' => $owner, 'role' => 'user'], $hall), 'an owner is never logged as an admin');
AdminLog::write($db, $admin, 'business_change', $hall, null, ['what' => 'Changed a session', 'path' => "places/$hall/sessions"]);
check(AdminLog::recent($db, $hall, 1)[0]['words'] === 'Changed a session', 'the log says what was changed through the owner pages');
$db->exec("DELETE FROM class_batches WHERE id = $batch");
$db->exec("DELETE FROM admin_log WHERE court_id = $own");

// Money: an admin refunds part of a payment, a cancel afterwards refunds only what is left.
require_once __DIR__ . '/../src/AdminMoney.php';
$snap = json_encode(['price' => ['venue' => ['total' => 50000], 'fee' => ['total' => 2000]], 'gateway' => ['mode' => 'demo', 'environment' => 'sandbox']]);
$customer = $insert('users', ['name' => 'Zq Payer', 'phone' => '8' . random_int(100000000, 999999999), 'created_at' => '2031-06-10 09:00:00']);
$pay = $insert('payments', ['user_id' => $customer, 'cf_order_id' => 'demo_zq_' . random_int(1000, 9999), 'amount' => 520, 'type' => 'booking', 'status' => 'paid', 'commerce_snapshot' => $snap, 'created_at' => '2031-06-10 09:00:00']);
$paidBooking = $insert('bookings', ['user_id' => $customer, 'court_id' => $arena, 'start_time' => '2031-07-01 18:00:00', 'end_time' => '2031-07-01 19:00:00', 'type' => 'hourly',
    'total_price' => 520, 'status' => 'confirmed', 'payment_status' => 'paid', 'payment_id' => $pay, 'commerce_snapshot' => $snap, 'created_at' => '2031-06-10 09:00:00']);
$p = AdminMoney::payment($db, $pay);
check($p['refundable'] === ['total' => 520, 'venue' => 500, 'fee' => 20, 'why' => null], 'a paid payment can be refunded in full, by part');
$refused = function (callable $fn): string { try { $fn(); return ''; } catch (InvalidArgumentException $e) { return $e->getMessage(); } };
check(str_contains($refused(fn() => AdminMoney::refund($db, $admin, $pay, ['amount' => 600, 'reason' => 'Zq too much'])), 'At most'), 'an admin cannot refund more than was paid');
check(str_contains($refused(fn() => AdminMoney::refund($db, $admin, $pay, ['amount' => 10, 'reason' => 'no'])), 'Say why'), 'an admin refund needs a reason');
$r = AdminMoney::refund($db, $admin, $pay, ['amount' => 100.5, 'reason' => 'Zq lights failed']);
check($r['status'] === 'simulated' && $r['amount'] === 100.5 && $r['venue_paise'] === 10050 && $r['fee_paise'] === 0, 'a test payment refund is pretend, from the venue part first');
check(AdminLog::recent($db, $arena, 1)[0]['action'] === 'refund_sent', 'the refund is in the admin log');
$db->beginTransaction();
$rest = (new RefundService($db))->enqueueLeft($pay, $paidBooking, 'cancel:' . $paidBooking, 'cancellation', 50000, 2000, (int)$admin['id']);
$db->commit();
check((int)$rest['venue_paise'] === 39950 && (int)$rest['fee_paise'] === 2000, 'a cancel after it refunds only what is left');
$db->beginTransaction();
$again = (new RefundService($db))->enqueueLeft($pay, $paidBooking, 'cancel:' . $paidBooking, 'cancellation', 50000, 2000, (int)$admin['id']);
$none = (new RefundService($db))->enqueueLeft($pay, $paidBooking, 'zq-other:' . $pay, 'cancellation', 100, 0, (int)$admin['id']);
$db->commit();
check((int)$again['id'] === (int)$rest['id'] && $none === null, 'the same cancel again gives the same refund; nothing more is left for another');
check(AdminMoney::payment($db, $pay)['refundable']['why'] === 'all_refunded', 'the payment then reads as refunded in full');
check(AdminMoney::booking($db, $paidBooking)['payments'][0]['id'] === $pay, 'a booking shows its payment');
check(AdminMoney::bookings($db, ['q' => (string)$paidBooking, 'when' => 'all'], '2031-06-20 00:00:00')['total'] === 1, 'a booking id finds that booking alone');
$db->exec("DELETE FROM refund_events WHERE refund_request_id IN (SELECT id FROM refund_requests WHERE payment_id = $pay)");
$db->exec("DELETE FROM refund_requests WHERE payment_id = $pay");
$db->exec("DELETE FROM user_notifications WHERE user_id = $customer");

// Users, reports and the admin team (PR 10).
require_once __DIR__ . '/../src/AdminUsers.php';
require_once __DIR__ . '/../src/UserBlocks.php';
UserBlocks::ensureTables($db);
$refusedWith = function (callable $fn): string { try { $fn(); return ''; } catch (InvalidArgumentException $e) { return $e->getMessage(); } };
$bad = $insert('users', ['name' => 'Zq Rude', 'phone' => '8' . random_int(100000000, 999999999), 'created_at' => '2031-06-11 09:00:00']);
$db->prepare('INSERT INTO user_sessions (user_id, token, created_at) VALUES (?, ?, NOW())')->execute([$bad, bin2hex(random_bytes(32))]);
check(str_contains($refusedWith(fn() => AdminUsers::block($db, $admin, $bad, 'no')), 'Say why'), 'blocking needs a reason');
check(str_contains($refusedWith(fn() => AdminUsers::block($db, $admin, (int)$admin['id'], 'Zq testing self')), 'own account'), 'an admin cannot block themselves');
$u = AdminUsers::block($db, $admin, $bad, 'Zq abuse in chat');
$s = $db->prepare('SELECT COUNT(*) FROM user_sessions WHERE user_id = ?'); $s->execute([$bad]);
check($u['blocked'] && $u['suspended_reason'] === 'Zq abuse in chat' && (int)$s->fetchColumn() === 0, 'a blocked account is signed out everywhere');
check(AdminUsers::list($db, ['filter' => 'blocked', 'q' => 'Zq Rude'])['total'] === 1, 'the blocked list finds it');
check(str_contains($refusedWith(fn() => AdminUsers::setAccess($db, $admin, $bad, 'admin_staff', ['users'])), 'Unblock'), 'a blocked account cannot be given admin access');
AdminUsers::unblock($db, $admin, $bad, 'Zq said sorry');
check(!AdminUsers::one($db, $bad)['blocked'], 'unblocking lets it sign in again');

$reporter = $insert('users', ['name' => 'Zq Reporter', 'phone' => '8' . random_int(100000000, 999999999), 'created_at' => '2031-06-11 09:00:00']);
$report = $insert('user_reports', ['reporter_id' => $reporter, 'reported_id' => $bad, 'reason' => 'abuse', 'details' => 'Zq rude words', 'status' => 'open', 'created_at' => '2031-06-11 10:00:00']);
$closed = AdminUsers::handle($db, $admin, $report, 'block', 'Zq confirmed in chat');
check($closed['status'] === 'actioned' && $closed['reported_blocked'] && $closed['handled_note'] === 'Zq confirmed in chat', 'closing a report with block blocks the reported account');
check(str_contains($refusedWith(fn() => AdminUsers::handle($db, $admin, $report, 'dismiss', 'Zq again here')), 'closed already'), 'a closed report stays closed');
check(array_column(AdminLog::search($db, ['user_id' => (string)$bad])['log'], 'action') === ['report_block', 'user_unblock', 'user_block'], 'the log lists what was done to the account, newest first');

$helper = $insert('users', ['name' => 'Zq Helper', 'phone' => '8' . random_int(100000000, 999999999), 'created_at' => '2031-06-11 09:00:00']);
$h = AdminUsers::setAccess($db, $admin, $helper, 'admin_staff', ['bookings', 'staff', 'nonsense']);
check($h['role'] === 'admin_staff' && $h['permissions'] === ['view', 'bookings'], 'admin staff get only what they were given; adding staff is for full admins');
check(AdminAccess::allowed(['id' => $helper, 'role' => 'admin_staff'], 'bookings') && !AdminAccess::allowed(['id' => $helper, 'role' => 'admin_staff'], 'businesses'),
    'their permissions apply where only the signed-in user is known');
check(str_contains($refusedWith(fn() => AdminUsers::block($db, $admin, $helper, 'Zq testing staff')), 'admin access first'), 'admin staff lose access before they can be blocked');
check(str_contains($refusedWith(fn() => AdminUsers::setAccess($db, ['id' => $helper, 'role' => 'admin'], $helper, 'admin', [])), 'own access'), 'nobody changes their own access');
AdminUsers::setAccess($db, $admin, $helper, 'user', []);
check(AdminUsers::one($db, $helper)['role'] === 'user' && AdminLog::search($db, ['user_id' => (string)$helper, 'limit' => 1])['log'][0]['action'] === 'staff_remove', 'taking access away is logged');
$admins = (int)$db->query("SELECT COUNT(*) FROM users WHERE role = 'admin'")->fetchColumn();
if ($admins === 1) check(str_contains($refusedWith(fn() => AdminUsers::setAccess($db, ['id' => $helper, 'role' => 'admin'], (int)$admin['id'], 'user', [])), 'at least one'), 'the last full admin cannot be removed');
$page = AdminLog::search($db, [], 2);
check(count($page['log']) === 2 && $page['next_before'] !== null && AdminLog::search($db, ['before_id' => (string)$page['next_before']], 2)['log'][0]['id'] < $page['next_before'], 'the log comes in pages');
$db->exec("DELETE FROM user_reports WHERE reported_id = $bad");
$db->exec("DELETE FROM admin_log WHERE user_id IN ($bad, $helper)");
AdminAccess::forget();

// Claims, payouts, demand and the verified and featured marks (PR 11).
require_once __DIR__ . '/../src/AdminTools.php';
$claimer = $insert('users', ['name' => 'Zq Claimer', 'phone' => '8' . random_int(100000000, 999999999), 'created_at' => '2031-06-11 09:00:00']);
$claimed = $court('Zq Claimed Hall', 'marriage_hall', ['owner_id' => $claimer, 'claim_status' => 'pending']);
check(str_contains($refusedWith(fn() => AdminTools::decideClaim($db, $admin, $claimed, 'reject', 'no')), 'Say why'), 'rejecting a claim needs a reason');
check(AdminTools::claims($db, ['status' => 'pending'])['counts']['pending'] >= 1, 'pending claims are counted');
check(AdminTools::decideClaim($db, $admin, $claimed, 'approve', '')['claim_status'] === 'approved', 'a claim can be approved');
check(str_contains($refusedWith(fn() => AdminTools::decideClaim($db, $admin, $claimed, 'reject', 'Zq changed mind')), 'decided already'), 'a decided claim stays decided');

$b = AdminTools::balance($db, $claimer);
check($b['to_pay'] == 0 && $b['request'] === null, 'a new owner is owed nothing');
check(str_contains($refusedWith(fn() => AdminTools::recordPayout($db, $admin, $claimer, ['amount' => 10, 'note' => 'UPI zq'])), 'more than Reservd holds'), 'a payout cannot be more than Reservd holds');
check(str_contains($refusedWith(fn() => AdminTools::recordPayout($db, $admin, $claimer, ['amount' => 0, 'note' => 'UPI zq'])), 'greater than zero'), 'a payout needs an amount');

check(AdminTools::mark($db, $admin, $claimed, 'featured', true)['featured'] === true, 'a business can be featured');
$f = $db->prepare('SELECT is_featured FROM courts WHERE id = ?'); $f->execute([$claimed]);
check((int)$f->fetchColumn() === 1, 'featured is saved');
AdminTools::mark($db, $admin, $claimed, 'featured', true);
check(array_column(AdminLog::search($db, ['court_id' => (string)$claimed])['log'], 'action') === ['business_featured', 'claim_approve'], 'only real changes are logged');
check(AdminLog::search($db, ['court_id' => (string)$claimed, 'limit' => 1])['log'][0]['words'] === 'Featured the business', 'the log says what changed');
check(str_contains($refusedWith(fn() => AdminTools::mark($db, $admin, $claimed, 'hidden', true)), 'Verified or featured'), 'only the two marks can be set');

$place = $insert('places', ['google_place_id' => 'zq-' . bin2hex(random_bytes(6)), 'name' => 'Zq Asked Gym', 'type' => 'gym', 'status' => 'unregistered', 'request_count' => 3, 'created_at' => '2031-06-11 09:00:00']);
check(in_array($place, array_map('intval', array_column(AdminTools::demand($db, ['status' => 'unregistered'])['places'], 'id')), true), 'places people asked for are listed');
check(AdminTools::contacted($db, $admin, $place, 'Zq will join')['status'] === 'contacted', 'a place can be marked contacted');
check(str_contains($refusedWith(fn() => AdminTools::contacted($db, $admin, $place, '')), 'contacted already'), 'only once');
$db->exec("DELETE FROM places WHERE id = $place");
$db->exec("DELETE FROM admin_log WHERE court_id = $claimed OR user_id = $claimer OR action = 'demand_contacted'");
$db->exec("DELETE FROM courts WHERE id = $claimed");

// Leave nothing behind for the other tests or a local copy.
$db->exec("DELETE FROM admin_log WHERE court_id IN ($hall, $arena, $spark, $salon, $hidden)");
$db->exec("DELETE FROM bookings WHERE created_at >= '2031-01-01'");
$db->exec("DELETE FROM payments WHERE created_at >= '2031-01-01'");
$db->exec("DELETE FROM courts WHERE created_at >= '2031-01-01' OR name LIKE 'Zq %'");
$db->exec("DELETE FROM users WHERE created_at >= '2031-01-01' OR name LIKE 'Zq %'");
exit($failed ? 1 : 0);
