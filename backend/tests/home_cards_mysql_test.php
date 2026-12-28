<?php

// The customer Home's banners, collections, trending and top rated against a real MySQL server:
// built-in cards until an admin adds some, adding, changing, hiding, dates, removing, checks on
// what is sent, who may change them, collection counts near the customer, and the week's bookings.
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
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the Home card tests on MySQL\n";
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
require_once __DIR__ . '/../src/HomeCards.php';
require_once __DIR__ . '/../src/Controllers/ExploreController.php';
require_once __DIR__ . '/../src/Controllers/HomeCardController.php';
require_once __DIR__ . '/../src/PlaceSummary.php';

$insert = function (string $table, array $row) use ($db): int {
    $db->prepare("INSERT INTO $table (" . implode(', ', array_keys($row)) . ') VALUES (' . implode(', ', array_fill(0, count($row), '?')) . ')')->execute(array_values($row));
    return (int)$db->lastInsertId();
};
$user = fn(string $n) => ['id' => $insert('users', ['name' => $n, 'phone' => '9' . random_int(100000000, 999999999)]), 'name' => $n, 'role' => 'user'];
$db->exec('DELETE FROM home_cards');
$today = '2027-01-15';

// ── Built-in cards until an admin adds some ────────────────────────────────
$live = HomeCards::live($db, $today);
check(count($live['banner']) === 3 && $live['banner'][0]['section'] === 'venues' && $live['banner'][0]['id'] === null, 'with no cards added, Home shows the three built-in banners');
check(count($live['collection']) === 4 && $live['collection'][3]['tone'] === 'wine', 'and the four built-in collections');
check($live['banner'][0]['title_ta'] !== null && $live['banner'][0]['cta'] === 'See dates', 'built-in banners carry Tamil and a button');

// ── Adding, ordering, hiding and dates ─────────────────────────────────────
$a = HomeCards::create($db, ['place' => 'banner', 'title' => 'Pongal offers', 'line' => 'Book a hall for Pongal', 'badge' => 'PONGAL', 'cta' => 'See halls', 'section' => 'venues', 'tone' => 'bronze', 'sort_order' => 2, 'active' => true]);
$b = HomeCards::create($db, ['place' => 'banner', 'title' => 'Night cricket', 'section' => 'sports', 'kind' => '', 'tone' => 'navy', 'sort_order' => 1, 'active' => true, 'ends_on' => '2027-01-10']);
$c = HomeCards::create($db, ['place' => 'banner', 'title' => 'Bridal makeup', 'section' => 'beauty', 'art' => 'beauty', 'tone' => 'wine', 'sort_order' => 0, 'active' => true, 'starts_on' => '2027-01-14', 'ends_on' => '2027-01-20']);
$d = HomeCards::create($db, ['place' => 'banner', 'title' => 'Hidden one', 'section' => 'home', 'tone' => 'blue', 'active' => false]);
check($a['id'] > 0 && $a['art'] === 'venues' && $a['active'] === true && $a['kind'] === null, 'a banner is added; its picture defaults to its section');
$live = HomeCards::live($db, $today);
check(array_column($live['banner'], 'title') === ['Bridal makeup', 'Pongal offers'], 'Home shows the admin banners in order, without hidden or ended ones, and no built-in banners');
check(count($live['collection']) === 4 && $live['collection'][0]['id'] === null, 'collections stay built-in while no admin collection exists');
check(array_column(HomeCards::live($db, '2027-01-09')['banner'], 'title') === ['Night cricket', 'Pongal offers'], 'a banner shows only between its first and last day');
check(count(HomeCards::all($db)) === 4, 'the admin page lists every banner, hidden and ended too');
$u = HomeCards::update($db, $d['id'], ['place' => 'banner', 'title' => 'Shown now', 'section' => 'home', 'tone' => 'green', 'sort_order' => 5, 'active' => true]);
check($u['title'] === 'Shown now' && $u['tone'] === 'green' && end(HomeCards::live($db, $today)['banner'])['title'] === 'Shown now', 'a banner is changed and shown');
HomeCards::delete($db, $u['id']);
check(count(HomeCards::all($db)) === 3, 'a banner is removed');
foreach ([$a, $b, $c] as $x) HomeCards::update($db, $x['id'], ['place' => 'banner', 'title' => $x['title'], 'section' => $x['section'], 'tone' => $x['tone'], 'active' => false]);
check(HomeCards::live($db, $today)['banner'] === [], 'with every admin banner hidden, Home shows none (the built-in ones do not come back)');

// ── What is refused ────────────────────────────────────────────────────────
check(refusal(fn() => HomeCards::create($db, ['place' => 'popup', 'title' => 'x', 'section' => 'venues'])) === 'Choose banner or collection.', 'an unknown place is refused');
check(refusal(fn() => HomeCards::create($db, ['place' => 'banner', 'title' => ' ', 'section' => 'venues'])) === 'Give the card a title.', 'a card needs a title');
check(refusal(fn() => HomeCards::create($db, ['place' => 'banner', 'title' => 'x', 'section' => 'casino'])) === 'Choose which section the card opens.', 'an unknown section is refused');
check(refusal(fn() => HomeCards::create($db, ['place' => 'banner', 'title' => 'x', 'section' => 'beauty', 'kind' => 'marriage_hall'])) === 'That kind of business is not in the section chosen.', 'a kind from another section is refused');
check(refusal(fn() => HomeCards::create($db, ['place' => 'banner', 'title' => 'x', 'section' => 'venues', 'tone' => 'red'])) === 'Choose one of the card colours.', 'an unknown colour is refused');
check(refusal(fn() => HomeCards::create($db, ['place' => 'banner', 'title' => str_repeat('a', 81), 'section' => 'venues'])) === 'Title can be at most 80 letters.', 'a long title is refused');
check(refusal(fn() => HomeCards::create($db, ['place' => 'banner', 'title' => 'x', 'section' => 'venues', 'starts_on' => '15/01/2027'])) === 'Dates are written 2027-01-31.', 'a date in another form is refused');
check(refusal(fn() => HomeCards::create($db, ['place' => 'banner', 'title' => 'x', 'section' => 'venues', 'starts_on' => '2027-02-01', 'ends_on' => '2027-01-01'])) === 'The last day is before the first day.', 'an end before the start is refused');
check(refusal(fn() => HomeCards::update($db, 999999, ['place' => 'banner', 'title' => 'x', 'section' => 'venues'])) === 'Not found', 'changing a card that does not exist is refused');

// ── Who may change them ────────────────────────────────────────────────────
$call = function (array $who, string $method, array $seg, array $body = []) {
    $token = bin2hex(random_bytes(32));
    $db = Database::getConnection();
    $db->prepare('UPDATE users SET auth_token = ?, role = ? WHERE id = ?')->execute([$token, $who['role'], $who['id']]);
    $_SERVER['REQUEST_METHOD'] = $method;
    $_SERVER['HTTP_AUTHORIZATION'] = "Bearer $token";
    (new ReflectionProperty(Auth::class, 'resolved'))->setValue(null, null); // a new request
    http_response_code(200);
    ob_start();
    (new HomeCardController())->handle($seg);
    $out = json_decode((string)ob_get_clean(), true);
    return [http_response_code(), $out];
};
$someone = $user('Customer');
$admin = $user('Admin');
$admin['role'] = 'admin';
[$code] = $call($someone, 'GET', ['admin', 'home-cards']);
check($code === 404, 'a customer cannot see the Home cards admin page');
[$code, $out] = $call($admin, 'GET', ['admin', 'home-cards']);
check($code === 200 && count($out['cards']) === 3 && in_array('wine', $out['tones'], true), 'an admin lists the cards with the colours to choose from');

// ── Collections count places near the customer; trending and top rated ─────
$lat = 11.0168 + random_int(0, 1000) / 1000; $lng = 69.5 + random_int(0, 1000) / 1000; // out at sea: only these places are near
// Places from other tests can count as near (those with no map point); only this test's places are checked.
foreach ($db->query("SELECT id FROM courts WHERE location = 'Home cards test'")->fetchAll(PDO::FETCH_COLUMN) as $old) {
    foreach (['reviews', 'bookings'] as $t) $db->prepare("DELETE FROM $t WHERE court_id = ?")->execute([$old]);
    $db->prepare('DELETE FROM courts WHERE id = ?')->execute([$old]);
}
$owner = $user('Owner');
$court = fn(string $n, string $cat, float $rate) => $insert('courts', ['owner_id' => $owner['id'], 'name' => $n, 'location' => 'Home cards test', 'hourly_rate' => $rate, 'category' => $cat, 'lat' => $lat, 'lng' => $lng,
    'open_time' => '06:00:00', 'close_time' => '23:00:00', 'publication_state' => 'live', 'accepting_bookings' => 1]);
$turfA = $court('Turf A', 'sports', 500);
$turfB = $court('Turf B', 'sports', 600);
$turfC = $court('Turf C', 'sports', 700);
$booker = $user('Booker');
$now = date('Y-m-d H:i:s');
$book = function (int $courtId, string $created, string $status = 'confirmed', ?string $group = null) use ($insert, $booker) {
    return $insert('bookings', ['user_id' => $booker['id'], 'court_id' => $courtId, 'start_time' => date('Y-m-d H:00:00', strtotime('+1 day')), 'end_time' => date('Y-m-d H:00:00', strtotime('+1 day +1 hour')),
        'type' => 'hourly', 'total_price' => 500, 'status' => $status, 'created_at' => $created, 'booking_group' => $group]);
};
$b1 = $book($turfA, $now); $book($turfA, $now); $book($turfA, $now, 'cancelled');
$book($turfB, $now); $book($turfB, date('Y-m-d H:i:s', strtotime('-10 days')));
$book($turfC, $now, 'confirmed', 'g1'); $book($turfC, $now, 'confirmed', 'g1'); $book($turfC, $now, 'confirmed', 'g1');
$review = fn(int $courtId, int $rating) => $insert('reviews', ['court_id' => $courtId, 'user_id' => $booker['id'], 'booking_id' => $book($courtId, '2020-01-01 10:00:00'), 'rating' => $rating]);
$review($turfB, 5); $review($turfB, 5); $review($turfB, 4);
$review($turfA, 3);

$home = ExploreController::home($db, $lat, $lng, $now);
$mine = fn(array $rows) => array_values(array_filter($rows, fn($r) => in_array($r['id'], [$turfA, $turfB, $turfC], true)));
$all = $mine(ExploreController::candidates($db, $lat, $lng));
check(array_column(ExploreController::trending($all), 'id') === [$turfA, $turfB], 'trending: most booked this week first, then better liked; at most two from one section');
check(array_column($all, 'booked_week', 'id') === [$turfA => 2, $turfB => 1, $turfC => 1] && count($home['trending']) <= 8, 'booked this week: cancelled and older bookings do not count; a booking of several days counts once');
check(array_column(ExploreController::topRated($all), 'id') === [$turfB, $turfA] && count($home['top_rated']) <= 5, 'top rated: better liked first, only places with reviews');
$tb = array_values(array_filter($all, fn($r) => $r['id'] === $turfB))[0];
check($tb['rating'] === 4.7 && $tb['reviews'] === 3, 'top rated carries the rating and how many reviewed');
check($home['banners'] === [] && count($home['collections']) === 4, 'Home sends the live banners and collections');
$sports = array_values(array_filter($home['collections'], fn($c) => $c['section'] === 'sports'))[0];
$venues = array_values(array_filter($home['collections'], fn($c) => $c['section'] === 'venues'))[0];
$far = ExploreController::home($db, $lat, $lng + 5, $now); // 500 km away: the three turfs are not near
$farSports = array_values(array_filter($far['collections'], fn($c) => $c['section'] === 'sports'))[0];
check($sports['count'] - $farSports['count'] === 3, 'a collection counts the places near the customer in its section');

// ── The summary at the top of a business page ──────────────────────────────
$db->prepare('UPDATE reviews SET comment = ?, created_at = ? WHERE court_id = ? AND rating = 4')->execute(['  Lights were good.  ', '2026-03-01 10:00:00', $turfB]);
$db->prepare('UPDATE users SET name = ? WHERE id = ?')->execute(['meena   sundaram', $booker['id']]);
$sum = PlaceSummary::of($db, $turfB, $now);
check($sum['rating'] === 4.7 && $sum['reviews'] === 3 && $sum['stars'] === [2, 1, 0, 0, 0], 'summary: rating, how many reviewed and the bars from 5 stars down');
check($sum['latest'] === ['name' => 'meena S.', 'rating' => 4, 'comment' => 'Lights were good.', 'date' => '2026-03-01'], 'summary: the newest written review, with a short name');
// Turf B: one booking now and one 10 days ago count; the 3 review bookings from 2020 do not.
check($sum['booked_month'] === 2, 'summary: bookings in the last 30 days, not cancelled');
$empty = PlaceSummary::of($db, $turfC, $now);
check($empty['rating'] === null && $empty['reviews'] === 0 && $empty['latest'] === null && $empty['booked_month'] === 1, 'summary: no reviews, and a booking of several days counts once');
check(PlaceSummary::shortName('Ravi') === 'Ravi' && PlaceSummary::shortName('  ') === 'Customer' && PlaceSummary::shortName('K. S. Arun') === 'K. A.', 'short names');

$db->exec('DELETE FROM home_cards'); // Home goes back to the built-in cards
echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
