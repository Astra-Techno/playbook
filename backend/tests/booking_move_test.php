<?php

// BUG-004 to BUG-007: moving a booking keeps its length, opening hours,
// members-only peak hours and its rented kit.
require_once __DIR__ . '/../src/BookingMove.php';
require_once __DIR__ . '/../src/BookingAddons.php';
require_once __DIR__ . '/../src/CommerceCheckout.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) {
        echo "ok  $message\n";
        return;
    }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

// BUG-004: 6-7 PM cannot become 6-9 PM at the one-hour price.
check(BookingMove::lengthProblem('2026-12-20 18:00:00', '2026-12-20 19:00:00', '2026-12-20 18:00:00', '2026-12-20 21:00:00') !== null, 'a one-hour booking cannot grow to three hours');
check(str_contains((string)BookingMove::lengthProblem('2026-12-20 18:00:00', '2026-12-20 19:00:00', '2026-12-21 18:00:00', '2026-12-21 18:30:00'), '1 hour'), 'the message names the booked length');
check(BookingMove::lengthProblem('2026-12-20 18:00:00', '2026-12-20 20:00:00', '2026-12-21 07:00:00', '2026-12-21 09:00:00') === null, 'a two-hour booking moves as two hours');
check(BookingMove::lengthProblem('2026-12-20 23:00:00', '2026-12-21 00:00:00', '2026-12-22 23:00:00', '2026-12-23 00:00:00') === null, 'an 11 PM to midnight booking moves to another night');
check(str_contains((string)BookingMove::lengthProblem('2026-12-20 18:00:00', '2026-12-20 19:30:00', '2026-12-20 18:00:00', '2026-12-20 19:00:00'), '90 minutes'), 'a 90-minute booking cannot shrink');

// BUG-005: a player moving their own booking gets the peak check; the venue decides for itself.
check(BookingMove::peakCheckApplies(false, false), 'a player moving their own booking into peak hours is checked');
check(!BookingMove::peakCheckApplies(false, true), 'the venue moving a booking is its own decision');
check(!BookingMove::peakCheckApplies(true, false), 'a walk-in is not held to members-only hours');

// BUG-006: the opening-hours rule for new bookings applies to moves.
$court = ['open_time' => '06:00:00', 'close_time' => '22:00:00'];
$closed = false;
try { CommerceCheckout::validateOpenHours($court, '2026-12-21 21:00:00', '2026-12-21 23:00:00'); }
catch (InvalidArgumentException $e) { $closed = true; }
check($closed, 'a move that ends after closing is refused');
$open = true;
try { CommerceCheckout::validateOpenHours($court, '2026-12-21 20:00:00', '2026-12-21 22:00:00'); }
catch (InvalidArgumentException $e) { $open = false; }
check($open, 'a move that ends at closing time is allowed');

// BUG-007: the kit moves with the booking, or the move is refused.
check(BookingAddons::shiftWindow('2026-12-20 18:00:00', '2026-12-20 19:00:00', 86400 + 3600) === ['start' => '2026-12-21 19:00:00', 'end' => '2026-12-21 20:00:00'], 'a rental window shifts with its booking');
check(BookingAddons::shiftWindow('2026-12-21 18:00:00', '2026-12-21 19:00:00', -3600) === ['start' => '2026-12-21 17:00:00', 'end' => '2026-12-21 18:00:00'], 'a rental window can move earlier');

$db = new PDO('sqlite::memory:', null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
$db->exec('CREATE TABLE bookings (id INTEGER PRIMARY KEY, status TEXT)');
$db->exec('CREATE TABLE equipment_items (id INTEGER PRIMARY KEY, court_id INT, quantity_on_hand INT)');
$db->exec('CREATE TABLE equipment_rentals (id INTEGER PRIMARY KEY, item_id INT, booking_id INT, quantity INT, state TEXT, reserved_start TEXT, reserved_end TEXT)');
$db->exec("INSERT INTO equipment_items VALUES (1, 4, 1)"); // one racket
$db->exec("INSERT INTO bookings VALUES (10, 'confirmed'), (11, 'confirmed')");
$db->exec("INSERT INTO equipment_rentals VALUES (1, 1, 10, 1, 'reserved', '2026-12-20 18:00:00', '2026-12-20 19:00:00')");
$db->exec("INSERT INTO equipment_rentals VALUES (2, 1, 11, 1, 'reserved', '2026-12-21 18:00:00', '2026-12-21 19:00:00')");

check(BookingAddons::free($db, 4, '2026-12-20 18:00:00', '2026-12-20 19:00:00', 10) === [1 => 1], "a booking's own kit is not counted against its move");
check(!BookingAddons::moveWithBooking($db, 4, 10, 86400), 'the move is refused when the racket is rented to someone else at the new time');
$still = $db->query('SELECT reserved_start FROM equipment_rentals WHERE id = 1')->fetchColumn();
check($still === '2026-12-20 18:00:00', 'a refused move leaves the rental where it was');
check(BookingAddons::moveWithBooking($db, 4, 10, 2 * 3600), 'the move goes through when the racket is free');
$moved = $db->query('SELECT reserved_start, reserved_end FROM equipment_rentals WHERE id = 1')->fetch(PDO::FETCH_ASSOC);
check($moved === ['reserved_start' => '2026-12-20 20:00:00', 'reserved_end' => '2026-12-20 21:00:00'], 'the rental now covers the new time');
check(BookingAddons::free($db, 4, '2026-12-20 18:00:00', '2026-12-20 19:00:00') === [1 => 1], 'the old time frees the racket');
check(BookingAddons::moveWithBooking($db, 4, 99, 3600), 'a booking without kit moves freely');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
