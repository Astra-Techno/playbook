<?php

// Booking assistant: how a sentence is read (dates, parts of the day, clock times, guests, functions,
// meals and the place's own services), in English and Tamil, and which free time is picked.

require_once __DIR__ . '/../src/BookingAssist.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$now = '2027-01-01 10:00:00'; // a Friday
$menu = [['id' => 1, 'name' => 'Haircut'], ['id' => 2, 'name' => 'Shave'], ['id' => 3, 'name' => 'Hair colour'], ['id' => 4, 'name' => 'Facial']];
$r = fn(string $text) => BookingAssist::read($text, $menu, $now);

// ── Dates ──────────────────────────────────────────────────────────────────
check($r('haircut today')['date'] === '2027-01-01', 'today');
check($r('haircut tomorrow evening')['date'] === '2027-01-02', 'tomorrow');
check($r('day after tomorrow')['date'] === '2027-01-03', 'the day after tomorrow, not tomorrow');
check($r('நாளைக்கு முடி வெட்ட வேண்டும்')['date'] === '2027-01-02', 'நாளைக்கு is tomorrow');
check($r('நாளை மறுநாள்')['date'] === '2027-01-03', 'நாளை மறுநாள் is the day after');
check($r('catering on 27 jan')['date'] === '2027-01-27', '27 jan');
check($r('27th January dinner')['date'] === '2027-01-27', '27th January');
check($r('jan 27')['date'] === '2027-01-27', 'jan 27');
check($r('27 ஜனவரி')['date'] === '2027-01-27', '27 ஜனவரி');
check($r('on 27/1')['date'] === '2027-01-27', '27/1 is day first');
check($r('on 15/12')['date'] === '2027-12-15', 'a date later this year');
check(BookingAssist::read('27 jan', [], '2027-03-10 10:00:00')['date'] === '2028-01-27', 'a day and month already passed this year is next year');
check($r('on 31 dec')['date'] === '2027-12-31', 'December this year');
check($r('saturday')['date'] === '2027-01-02', 'saturday is the next one');
check($r('friday')['date'] === '2027-01-01', 'friday said on a friday is today');
check($r('next friday')['date'] === '2027-01-08', 'next friday is a week on');
check($r('சனிக்கிழமை')['date'] === '2027-01-02', 'சனிக்கிழமை');
check($r('haircut')['date'] === null, 'no date said, none read');
check($r('5.30 pm haircut')['date'] === null, '5.30 is a time, not a date');

// ── Parts of the day and clock times ───────────────────────────────────────
check($r('haircut tomorrow evening')['part'] === 'evening', 'evening');
check($r('மாலை')['part'] === 'evening' && $r('காலையில்')['part'] === 'morning', 'Tamil parts of the day');
check($r('at 5:30 pm')['time'] === '17:30' && $r('at 5pm')['time'] === '17:00' && $r('11 am')['time'] === '11:00', 'am and pm');
check($r('at 17:30')['time'] === '17:30', '24-hour clock');
check($r('evening at 6')['time'] === '18:00', 'at 6 in the evening');
check($r('at 5')['time'] === '17:00', 'at 5 with no part is the evening');
check($r('at 10')['time'] === '10:00', 'at 10 is the morning');
check($r('மாலை 5 மணிக்கு')['time'] === '17:00', '5 மணிக்கு in the evening');
check($r('12 pm')['time'] === '12:00' && $r('12 am')['time'] === '00:00', 'noon and midnight');
check($r('haircut')['time'] === null, 'no time said');

// ── As soon as possible ────────────────────────────────────────────────────
check($r('plumber now')['asap'] && $r('urgent leak')['asap'] && $r('உடனே வரணும்')['asap'], 'now, urgent, உடனே');
check(!$r('tomorrow')['asap'] && !$r('known for years')['asap'], '"known" is not now');

// ── Guests, functions and meals ────────────────────────────────────────────
check($r('catering for 200 people')['guests'] === 200 && $r('200 பேருக்கு')['guests'] === 200, '200 people');
check($r('food for 150 on 27 jan')['guests'] === 150, 'for 150');
check($r('for 27 jan')['guests'] === null, '"for 27 jan" is a date, not 27 guests');
check($r('for 5 pm')['guests'] === null && $r('for 2 hours')['guests'] === null, 'not a time or hours');
check($r('wedding catering')['function'] === 'Wedding' && $r('கல்யாணம்')['function'] === 'Wedding', 'a wedding');
check($r('reception dinner on 26 jan')['function'] === 'Reception', 'a reception, even with dinner');
check($r('birthday party')['function'] === 'Birthday', 'a birthday party is a birthday');
check($r('housewarming')['function'] === 'Housewarming' && $r('கிரகப்பிரவேசம்')['function'] === 'Housewarming', 'a housewarming');
check($r('breakfast and lunch')['meals'] === ['breakfast', 'lunch'], 'two meals');
check($r('இரவு உணவு')['meals'] === ['dinner'] && $r('இரவு உணவு')['part'] === null, 'இரவு உணவு is dinner, and not also the night part');
check($r('dinner')['part'] === null, 'a meal alone sets no part of the day');

// ── The place's own services ───────────────────────────────────────────────
check($r('haircut and shave tomorrow')['services'] === [1, 2], 'two services by name');
check($r('hair cut please')['services'] === [1], 'hair cut as two words');
check($r('beard shaving')['services'] === [2], 'shaving is a shave');
check($r('முடி வெட்ட வேண்டும்')['services'] === [1], 'முடி வெட்ட is a haircut');
check($r('hair color')['services'] === [3], 'hair color spelt the American way');
check($r('facials')['services'] === [4], 'a plural');
check($r('pedicure')['services'] === [], 'not on the menu, nothing picked');
check(BookingAssist::read('oil change', [['id' => 9, 'name' => 'Oil change'], ['id' => 8, 'name' => 'Car wash']], $now)['services'] === [9], 'a garage menu');

// ── Picking a free time ────────────────────────────────────────────────────
$free = ['09:00', '09:30', '12:15', '16:00', '17:45', '19:30'];
check(BookingAssist::pickTime($free, null, 'evening') === '16:00', 'evening takes its first free time');
check(BookingAssist::pickTime($free, null, 'night') === '19:30', 'night');
check(BookingAssist::pickTime($free, null, null) === '09:00', 'nothing said takes the first free time');
check(BookingAssist::pickTime($free, '17:45', 'evening') === '17:45', 'the asked time when free');
check(BookingAssist::pickTime($free, '17:30', 'evening') === '17:45', 'else the next free within half an hour');
check(BookingAssist::pickTime($free, '20:00', null) === '19:30', 'or the one just before');
check(BookingAssist::pickTime($free, '14:00', null) === null, 'nothing near the asked time: none');
check(BookingAssist::pickTime(['09:00'], null, 'evening') === null, 'no free time that evening');
check(BookingAssist::mealsOfPart('evening') === ['dinner'] && BookingAssist::mealsOfPart(null) === [], 'a part of the day names a meal for caterers');

// ── Rate limit ─────────────────────────────────────────────────────────────
$dir = sys_get_temp_dir() . '/assist-test-' . bin2hex(random_bytes(4));
$ok = 0;
for ($i = 0; $i < BookingAssist::LIMIT; $i++) $ok += BookingAssist::allow('1.2.3.4', 1000, $dir) ? 1 : 0;
check($ok === BookingAssist::LIMIT, 'requests within the limit are allowed');
check(!BookingAssist::allow('1.2.3.4', 1001, $dir), 'one more in the window is refused');
check(BookingAssist::allow('5.6.7.8', 1001, $dir), 'another visitor is not affected');
check(BookingAssist::allow('1.2.3.4', 1000 + BookingAssist::WINDOW_SECONDS + 1, $dir), 'allowed again once the window has passed');
check(!array_filter(scandir($dir), fn($f) => str_contains($f, '1.2.3.4')), 'the address itself is not stored');
array_map('unlink', glob($dir . '/*'));
rmdir($dir);

if ($failed) { fwrite(STDERR, "$failed failed\n"); exit(1); }
echo "all passed\n";
