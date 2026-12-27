<?php

require_once __DIR__ . '/../src/BusinessCategory.php';
require_once __DIR__ . '/../src/VenuePublicationPolicy.php';
require_once __DIR__ . '/../src/Controllers/ExploreController.php';
require_once __DIR__ . '/../src/Controllers/PlacesController.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

// Sivakasi to Virudhunagar is about 22 km; Sivakasi to Chennai about 470 km.
$sivakasi = [9.4533, 77.8024];
$virudhunagar = ['lat' => 9.5850, 'lng' => 77.9579];
$chennai = ['lat' => 13.0827, 'lng' => 80.2707];
$d = ExploreController::km($sivakasi[0], $sivakasi[1], $virudhunagar['lat'], $virudhunagar['lng']);
check($d > 18 && $d < 26, 'distances are in kilometres');
check(ExploreController::near($sivakasi[0], $sivakasi[1], $virudhunagar, 50), 'a town 22 km away is near');
check(!ExploreController::near($sivakasi[0], $sivakasi[1], $virudhunagar, 15), '… but not for a service that travels 15 km');
check(!ExploreController::near($sivakasi[0], $sivakasi[1], $chennai, 50), 'another city is not near');
check(ExploreController::near(null, null, $chennai, 50) && ExploreController::near($sivakasi[0], $sivakasi[1], ['lat' => null, 'lng' => null], 50), 'without a location on either side, everything counts');

// The menu: every sector of the registry has a place in the order, sports first.
check(ExploreController::ORDER[0] === 'sports' && ExploreController::ORDER[1] === 'venues' && ExploreController::ORDER[2] === 'events', 'sports, then halls, then wedding services');
check(!array_diff(array_keys(BusinessCategory::SECTORS), ExploreController::ORDER), 'every sector has a place in the menu');
check(BusinessCategory::byEnquiry('hall') && BusinessCategory::byEnquiry('caterer') && !BusinessCategory::byEnquiry('sports') && !BusinessCategory::byEnquiry(null), 'halls and services take enquiries; courts do not');

// Home's rows: a few from each section, the best liked first.
$rows = [];
foreach (['beauty', 'beauty', 'beauty', 'home', 'sports', 'home', 'home'] as $n => $section) $rows[] = ['id' => $n, 'section' => $section];
$few = ExploreController::fewEach($rows, 4);
check(array_column($few, 'id') === [0, 1, 3, 4], 'at most two from one section, in order, up to the row size');
check(array_column(ExploreController::takeTurns($rows), 'id') === [0, 3, 4, 1, 5, 2, 6], 'sections take turns, each in its own order');
check(ExploreController::takeTurns([]) === [], 'no rows, no turns');
check(ExploreController::score(['rating' => 4.8, 'reviews' => 12]) > ExploreController::score(['rating' => 5.0, 'reviews' => 1]), 'many good reviews beat one perfect one');
check(ExploreController::score(['rating' => null, 'reviews' => 0]) === 0.0, 'a place with no reviews scores nothing');

// Google Maps searches per section: every kind is a real one, of that section.
$wrong = [];
foreach (PlacesController::SECTION_SEARCHES as $section => $kinds) {
    foreach ($kinds as $kind => $query) {
        if ((BusinessCategory::ALL[$kind]['sector'] ?? null) !== $section || trim($query) === '') $wrong[] = "$section/$kind";
    }
}
check(!$wrong, 'every Google search is for a kind of its own section' . ($wrong ? ': ' . implode(', ', $wrong) : ''));
check(!array_diff(array_keys(PlacesController::SECTION_SEARCHES), ExploreController::ORDER) && !isset(PlacesController::SECTION_SEARCHES['sports']), 'every other section has its searches; sports keeps its own');
$found = [['type' => 'shuttle'], ['type' => 'hall'], ['type' => 'caterer'], ['type' => 'other'], ['type' => 'car_service'], ['type' => 'photographer']];
$types = fn(string $section) => array_column(PlacesController::inSection($found, $section), 'type');
check($types('sports') === ['shuttle', 'other'], 'the sports list leaves out halls and services');
check($types('venues') === ['hall'], 'halls go to Halls');
check($types('events') === ['caterer', 'photographer'], 'caterers and photographers go to Wedding services');
check($types('vehicles') === ['car_service'], 'a car service goes to Vehicles');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
