<?php

// Step 5, discovery and reminders (docs/discovery/DISCOVERY.md) against a real MySQL server:
// search with its filters and sorts, suggestions, trending, saved places, "Book again",
// "Tell me when it frees up", reminders before a booking and offers at saved places.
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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the discovery tests on MySQL\n";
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
require_once __DIR__ . '/../src/Discovery.php';
require_once __DIR__ . '/../src/SlotWatch.php';
require_once __DIR__ . '/../src/Reminders.php';
new PDO('mysql:host=' . getenv('DB_HOST') . ';port=' . getenv('DB_PORT') . ";dbname=$name", getenv('DB_USER'), getenv('DB_PASS'));
$db = Database::getConnection();
$files = glob(__DIR__ . '/../migrations/*.sql');
sort($files);
foreach ($files as $file) {
    foreach (array_filter(array_map('trim', explode(';', preg_replace('/--[^\n]*/', '', file_get_contents($file))))) as $statement) {
        try { $db->exec($statement); } catch (PDOException $e) { /* already applied */ }
    }
}
$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]);
// A word no other place in a reused database has, so search sees only this test's places. They are
// in Jaipur, where no other test puts places, and are removed at the end.
$tag = 'Dsq' . random_int(10000, 99999);
$owner = $user('Owner');
$place = fn(string $n, array $more) => $insert('courts', $more + ['owner_id' => $owner, 'name' => "$n $tag", 'location' => 'Anna Nagar', 'hourly_rate' => 400,
    'category' => 'badminton', 'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1, 'lat' => 26.91, 'lng' => 75.79]);
$smash = $place('Smash Arena', []);
$cheap = $place('Shuttle Zone', ['hourly_rate' => 250, 'lat' => 26.93, 'lng' => 75.81]);
$far = $place('Feather Club', ['hourly_rate' => 500, 'lat' => 27.03, 'lng' => 75.88, 'amenities' => '["Parking","Floodlights"]']);
$cricket = $place('Nets Point', ['category' => 'sports', 'type' => 'cricket', 'hourly_rate' => 600]);
$courtA = $insert('sub_courts', ['court_id' => $smash, 'name' => 'Court A']);
$courtB = $insert('sub_courts', ['court_id' => $smash, 'name' => 'Court B']);
$ravi = $user('Ravi');
$meena = $user('Meena');
$tomorrow = date('Y-m-d', strtotime('+1 day'));
$now = date('Y-m-d') . ' 15:20:00';
$ids = fn(array $r) => array_column($r['results'], 'id');
$book = fn(int $uid, int $court, ?int $space, string $start, int $hours = 1, string $status = 'confirmed') => $insert('bookings', ['user_id' => $uid, 'court_id' => $court,
    'sub_court_id' => $space, 'start_time' => $start, 'end_time' => date('Y-m-d H:i:s', strtotime($start) + $hours * 3600), 'type' => 'hourly',
    'total_price' => 400 * $hours, 'status' => $status, 'payment_status' => 'paid']);

// ── Search ──
$f = fn(array $q) => Discovery::filters($q + ['q' => $tag]);
$all = Discovery::search($db, $f([]), 26.91, 75.79, $now);
check($all['total'] === 4, 'search finds the four places with this word');
check($ids($all)[0] === $smash && end($all['results'])['id'] === $far, 'nearest first by default');
check($ids(Discovery::search($db, $f(['q' => "badminton courts near me $tag"]), 26.91, 75.79, $now)) === [$smash, $cheap, $far], '"badminton courts near me" finds the badminton places: filler words are ignored');
check(Discovery::search($db, $f(['q' => "nets point $tag"]), 26.91, 75.79, $now)['results'][0]['kind'] === 'Cricket', 'a result is called by its sport');
check($ids(Discovery::search($db, $f(['q' => "cricket $tag"]), 26.91, 75.79, $now)) === [$cricket], 'a sport stored as a type is found by its name');
check($ids(Discovery::search($db, $f(['q' => "பேட்மிண்டன் $tag"]), 26.91, 75.79, $now)) === [$smash, $cheap, $far], 'and by its Tamil name');
check(Discovery::search($db, $f(['q' => "ac $tag"]), 26.91, 75.79, $now)['total'] === 0, '"ac" does not match inside another word ("Arena", "Feather")');
check($ids(Discovery::search($db, $f(['sort' => 'cheap']), 26.91, 75.79, $now))[0] === $cheap, 'cheapest first');
check(!in_array($far, $ids(Discovery::search($db, $f(['km' => 5]), 26.91, 75.79, $now)), true), 'within 5 km leaves out the far one');
check($ids(Discovery::search($db, $f(['max_price' => 450, 'min_price' => 300]), 26.91, 75.79, $now)) === [$smash], 'a price range');
check($ids(Discovery::search($db, $f(['features' => 'parking,floodlights']), 26.91, 75.79, $now)) === [$far], 'extras: parking and floodlights');
check(Discovery::filters(['sort' => 'drop table', 'km' => '-3', 'section' => 'nope'])['sort'] === 'near' && Discovery::filters(['km' => '-3'])['km'] === null, 'unknown filter values are ignored, not errors');
$insert('reviews', ['court_id' => $far, 'user_id' => $ravi, 'rating' => 5, 'comment' => 'Great']);
$insert('reviews', ['court_id' => $cheap, 'user_id' => $ravi, 'rating' => 3, 'comment' => 'Ok']);
check($ids(Discovery::search($db, $f(['sort' => 'rating']), 26.91, 75.79, $now))[0] === $far, 'top rated first');
check($ids(Discovery::search($db, $f(['min_rating' => 4]), 26.91, 75.79, $now)) === [$far], '4+ stars');
$insert('offers', ['court_id' => $cheap, 'kind' => 'percent', 'value' => 20, 'days' => '1111111', 'starts_on' => date('Y-m-d'), 'audience' => 'everyone']);
$insert('offers', ['court_id' => $far, 'kind' => 'flat', 'value' => 50, 'days' => '1111111', 'starts_on' => date('Y-m-d'), 'audience' => 'code', 'code' => 'SECRET1']);
$withOffers = Discovery::search($db, $f(['offers' => '1']), 26.91, 75.79, $now);
check($ids($withOffers) === [$cheap] && $withOffers['results'][0]['offer']['badge'] === '20% OFF', 'has offers: only offers everyone can get, with the badge');
// Smash is full at 4 PM on both courts; 5 PM is free.
$book($meena, $smash, $courtA, date('Y-m-d') . ' 16:00:00');
$book($meena, $smash, $courtB, date('Y-m-d') . ' 16:00:00');
$r = Discovery::search($db, $f([]), 26.91, 75.79, $now)['results'];
check($r[0]['free'] === ['day' => 0, 'at' => '17:00'] && $r[1]['free']['at'] === '16:00', 'each place says its next free hour today: Smash 5 PM (4 PM is full), Shuttle Zone 4 PM');
check(Discovery::search($db, $f(['open_now' => '1']), 26.91, 75.79, date('Y-m-d') . ' 23:30:00')['total'] === 0, 'open now: nothing at 11:30 PM');
$soon = Discovery::search($db, $f(['sort' => 'soon']), 26.91, 75.79, $now);
check($ids($soon)[0] !== $smash, 'free soonest puts Smash (5 PM) after places free at 4 PM');

// ── Suggestions and trending ──
$s = Discovery::suggest($db, "smash arena $tag", 26.91, 75.79);
check(count($s['places']) === 1 && $s['places'][0]['id'] === $smash && $s['places'][0]['kind'] === 'Badminton', 'a suggestion for the place by name, called Badminton');
$s = Discovery::suggest($db, 'badm', 26.91, 75.79);
check(($s['kinds'][0]['key'] ?? '') === 'sport:badminton' && $s['kinds'][0]['count'] >= 3, 'a kind suggestion "Badminton" with how many are near');
check(Discovery::suggest($db, 'b', 26.91, 75.79) === ['kinds' => [], 'places' => []], 'one letter suggests nothing');
$t = Discovery::trending($db, 26.91, 75.79);
check(count($t) <= 5 && in_array('Badminton', array_column($t, 'label'), true), 'trending lists kinds by bookings this week; Badminton is there');
check(!in_array('Sports venue', array_column($t, 'label'), true), 'and calls sports by their sport, not "Sports venue"');

// ── Saved places ──
$insert('favorites', ['user_id' => $ravi, 'court_id' => $far]);
$insert('favorites', ['user_id' => $ravi, 'court_id' => $smash]);
$saved = Discovery::saved($db, $ravi, 26.91, 75.79, $now);
check(array_column($saved, 'id') === [$smash, $far] || array_column($saved, 'id') === [$far, $smash], 'saved places come back as cards');
check($saved[array_search($smash, array_column($saved, 'id'))]['free']['at'] === '17:00', 'with their free time today');

// ── Book again ──
// Ravi played at Smash on Court A at 7 PM on the same weekday for the last three weeks.
$weekday = date('Y-m-d', strtotime('+3 days'));
foreach ([1, 2, 3] as $w) $book($ravi, $smash, $courtA, date('Y-m-d', strtotime("$weekday -$w week")) . ' 19:00:00');
$again = Discovery::again($db, $ravi, $now);
check($again !== null && $again['court_id'] === $smash && $again['date'] === $weekday && $again['start'] === "$weekday 19:00:00", 'Book again: the same weekday and hour, next week');
check($again['sub_court_id'] === $courtA && $again['weeks'] === 3 && $again['price'] == 400, 'on the same court as last time, with the weeks and price');
$book($meena, $smash, $courtA, "$weekday 19:00:00");
$again = Discovery::again($db, $ravi, $now);
check($again['sub_court_id'] === $courtB, 'Court A taken: Court B instead');
$book($meena, $smash, $courtB, "$weekday 19:00:00");
check(Discovery::again($db, $ravi, $now) === null, 'both taken: no suggestion');
check(Discovery::again($db, $meena, $now) === null, 'no habit, no suggestion');

// ── Tell me when it frees up ──
check(refusal(fn() => SlotWatch::create($db, $meena, $smash, ['day' => date('Y-m-d', strtotime('-1 day')), 'start_hour' => 18, 'end_hour' => 19], $now)) === 'That day has passed', 'a past day cannot be watched');
check(refusal(fn() => SlotWatch::create($db, $meena, $smash, ['day' => $tomorrow, 'start_hour' => 18, 'end_hour' => 23], $now)) === 'Watch up to 4 hours at a time', 'at most 4 hours');
check(refusal(fn() => SlotWatch::create($db, $meena, $smash, ['day' => $tomorrow, 'start_hour' => 18, 'end_hour' => 19, 'sub_court_id' => 999999], $now)) === 'Pick a court', "another place's court is refused");
check(refusal(fn() => SlotWatch::create($db, $meena, 999999, ['day' => $tomorrow, 'start_hour' => 18, 'end_hour' => 19], $now)) === 'Place not found', 'an unknown place is refused');
// Tomorrow 6–7 PM is full; Ravi and Meena watch it, Meena only Court B.
$a = $book($ravi, $smash, $courtA, "$tomorrow 18:00:00");
$bk = $book($ravi, $smash, $courtB, "$tomorrow 18:00:00");
$w1 = SlotWatch::create($db, $meena, $smash, ['day' => $tomorrow, 'start_hour' => 18, 'end_hour' => 20], $now);
$w2 = SlotWatch::create($db, $owner, $smash, ['day' => $tomorrow, 'start_hour' => 18, 'end_hour' => 19, 'sub_court_id' => $courtB], $now);
check($w1['state'] === 'watching' && $w1['venue'] === "Smash Arena $tag", 'a watch starts');
check(count(SlotWatch::forUser($db, $meena, $now)) === 1, 'and is listed for its customer');
$count = fn(int $uid) => (int)$db->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = $uid AND type = 'slot_free'")->fetchColumn();
// Ravi cancels Court A.
$db->prepare("UPDATE bookings SET status = 'cancelled' WHERE id = ?")->execute([$a]);
$told = SlotWatch::released($db, $smash, $courtA, "$tomorrow 18:00:00", "$tomorrow 19:00:00", $ravi, $now);
check($told === 1 && $count($meena) === 1, 'Court A freed: Meena, watching any court, is told');
check($count($owner) === 0, 'the watcher of Court B only is not');
$msg = $db->query("SELECT title, body FROM user_notifications WHERE user_id = $meena AND type = 'slot_free'")->fetch(PDO::FETCH_ASSOC);
check($msg['title'] === "6 – 7 PM is free at Smash Arena $tag" && str_contains($msg['body'], 'Book before it goes'), 'the message says which hour and where');
check(SlotWatch::released($db, $smash, $courtA, "$tomorrow 18:00:00", "$tomorrow 19:00:00", $ravi, $now) === 0 && $count($meena) === 1, 'once told, a watch is over: no second message');
check(SlotWatch::forUser($db, $meena, $now)[0]['state'] === 'told', 'and shows as told');
$db->prepare("UPDATE bookings SET status = 'cancelled' WHERE id = ?")->execute([$bk]);
check(SlotWatch::released($db, $smash, $courtB, "$tomorrow 18:00:00", "$tomorrow 19:00:00", $owner, $now) === 0, 'whoever cancels is not told about their own slot');
check(SlotWatch::released($db, $smash, $courtB, "$tomorrow 18:00:00", "$tomorrow 19:00:00", $ravi, $now) === 1, 'Court B freed: its watcher is told');
check(SlotWatch::stop($db, $meena, $w1['id']) && !SlotWatch::stop($db, $ravi, $w2['id']), 'a customer can stop their own watch, not another');
$db->prepare('UPDATE users SET notify_watch = 0 WHERE id = ?')->execute([$meena]);
$c2 = $book($ravi, $cheap, null, "$tomorrow 20:00:00");
SlotWatch::create($db, $meena, $cheap, ['day' => $tomorrow, 'start_hour' => 20, 'end_hour' => 21], $now);
$db->prepare("UPDATE bookings SET status = 'cancelled' WHERE id = ?")->execute([$c2]);
SlotWatch::released($db, $cheap, null, "$tomorrow 20:00:00", "$tomorrow 21:00:00", $ravi, $now);
check($count($meena) === 1, 'turned off: no message');

// ── Reminders before a booking ──
check(Reminders::settings($db, $ravi)['reminder_minutes'] === 120, 'reminders start at 2 hours before');
check(refusal(fn() => Reminders::save($db, $ravi, ['reminder_minutes' => 45])) === 'Pick when to be reminded', 'only the times offered');
$rem = fn(int $uid) => (int)$db->query("SELECT COUNT(*) FROM user_notifications WHERE user_id = $uid AND type = 'booking_reminder'")->fetchColumn();
$day = date('Y-m-d', strtotime('+5 days'));
$first = $book($meena, $far, null, "$day 18:00:00");
$book($meena, $far, null, "$day 19:00:00");
Reminders::bookings($db, "$day 15:30:00");
check($rem($meena) === 0, '2.5 hours before: not yet');
Reminders::bookings($db, "$day 16:30:00");
check($rem($meena) === 1, '1.5 hours before: reminded, once for the two hours booked back to back');
Reminders::bookings($db, "$day 17:30:00");
check($rem($meena) === 1, 'and not again');
$text = $db->query("SELECT title, body FROM user_notifications WHERE user_id = $meena AND type = 'booking_reminder'")->fetch(PDO::FETCH_ASSOC);
check($text['title'] === 'Your booking is today at 6 PM' && str_contains($text['body'], "Feather Club $tag"), 'it says when and where');
Reminders::save($db, $ravi, ['reminder_minutes' => 0]);
$book($ravi, $far, null, "$day 21:00:00");
Reminders::bookings($db, "$day 20:30:00");
check($rem($ravi) === 0, 'turned off: no reminder');
Reminders::save($db, $ravi, ['reminder_minutes' => 1440, 'notify_offers' => false]);
$s = Reminders::settings($db, $ravi);
check($s['reminder_minutes'] === 1440 && $s['notify_offers'] === false && $s['notify_watch'] === true, 'choices are saved, and what was left out stays');

// ── Offers at saved places ──
$insert('favorites', ['user_id' => $meena, 'court_id' => $smash]);
$o = Offers::find($db, $insert('offers', ['court_id' => $smash, 'kind' => 'percent', 'value' => 10, 'days' => '1111111', 'starts_on' => date('Y-m-d'), 'audience' => 'everyone']));
check(Reminders::offerStarted($db, $o) === 1, 'a new offer: Meena, who saved the place, is told; Ravi turned these off');
check(Reminders::offerStarted($db, $o) === 0, 'once');
$code = Offers::find($db, $insert('offers', ['court_id' => $smash, 'kind' => 'flat', 'value' => 50, 'days' => '1111111', 'starts_on' => date('Y-m-d'), 'audience' => 'code', 'code' => 'VIP50']));
check(Reminders::offerStarted($db, $code) === 0, 'an offer with a code is not announced');

// Everyday words and a place's menu: "haircut" finds a salon, "wedding hall" a marriage hall.
$salon = ['name' => 'Style Zone', 'kind' => 'Salon', 'category' => 'salon', 'section' => 'beauty', 'location' => 'Bazaar St'];
$hall = ['name' => 'Sri Murugan Mahal', 'kind' => 'Marriage & party hall', 'category' => 'hall', 'section' => 'venues', 'location' => 'Sivakasi'];
check(Discovery::matches($salon, 'haircut', []), '"haircut" finds a salon');
check(Discovery::matches($salon, 'முடி வெட்டு', []), 'the Tamil word finds a salon too');
check(Discovery::matches($hall, 'wedding hall', []), '"wedding hall" finds a marriage hall');
check(!Discovery::matches($hall, 'haircut', []), '"haircut" does not find a hall');
check(Discovery::matches(['category' => 'clinic'] + $salon, 'threading', ['services' => 'Eyebrow threading']), 'a service on the menu is found');

// Leave the shared test database as it was: other tests count places and offers near them.
foreach ([$smash, $cheap, $far, $cricket] as $id) {
    foreach (['slot_watches', 'favorites', 'offers', 'bookings', 'reviews', 'sub_courts', 'user_notifications'] as $t) $db->prepare("DELETE FROM $t WHERE court_id = ?")->execute([$id]);
    $db->prepare('DELETE FROM courts WHERE id = ?')->execute([$id]);
}

ob_end_flush();
echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
