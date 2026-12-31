<?php

require_once __DIR__ . '/../src/BusinessCategory.php';
require_once __DIR__ . '/../src/Models/Court.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

// The photo on a card: what is stored, as a link the apps can load.
check(Court::photoUrl(null) === null && Court::photoUrl('') === null && Court::photoUrl('  ') === null, 'no photo stored is no photo');
check(Court::photoUrl('https://cdn.example.com/hall.jpg') === 'https://cdn.example.com/hall.jpg', 'a full link stays as it is');
check(Court::photoUrl('places/ChIJ1/photos/AU_2') === '/api/place-photo?ref=places%2FChIJ1%2Fphotos%2FAU_2', 'a Google Maps photo goes through the photo proxy');

$_SERVER['HTTP_HOST'] = 'www.kocourt.com';
$_SERVER['HTTPS'] = 'on';
$_SERVER['SCRIPT_NAME'] = '/backend/index.php';
check(Court::photoUrl('http://localhost/playbook/backend/uploads/a1.jpg') === 'https://www.kocourt.com/backend/uploads/a1.jpg', 'an upload saved with a local host gets this server');

// The cover on a place's page follows the same rule as the cards.
$gallery = ['https://cdn.example.com/own1.jpg', 'https://cdn.example.com/own2.jpg'];
check(Court::coverOf('places/ChIJ9/photos/AU_7', $gallery) === 'https://cdn.example.com/own1.jpg', 'a Google Maps photo never comes before the business\'s own gallery');
check(Court::coverOf('/api/place-photo?ref=places%2FChIJ9%2Fphotos%2FAU_7', $gallery) === 'https://cdn.example.com/own1.jpg', 'nor does its proxy link');
check(Court::coverOf('https://cdn.example.com/cover.jpg', $gallery) === 'https://cdn.example.com/cover.jpg', 'the business\'s own cover comes first');
check(Court::coverOf('places/ChIJ9/photos/AU_7', []) === '/api/place-photo?ref=places%2FChIJ9%2Fphotos%2FAU_7', 'with no photos of its own, the Google Maps photo shows');
check(Court::coverOf(null, $gallery) === 'https://cdn.example.com/own1.jpg' && Court::coverOf('', []) === null, 'no cover: the gallery, or nothing');

// The SQL picks the cover, then the gallery, then the Google Maps photo, for the alias given.
$sql = Court::photoSql('c');
$cover = strpos($sql, 'c.image_url');
$gallery = strpos($sql, 'court_photos');
$google = strpos($sql, 'photo_reference');
check($cover !== false && $gallery !== false && $google !== false && $cover < $gallery && $gallery < $google, 'cover first, then the gallery, then Google Maps');
check(!str_contains(Court::photoSql("c; DROP"), 'DROP'), 'the alias cannot carry SQL');

// A Google Maps cover never hides the business's own gallery: it comes after it.
check(str_contains($sql, "NOT LIKE 'places/%'") && strpos($sql, 'NULLIF(c.image_url') > $gallery, 'a Google Maps cover comes after the gallery');
check(Court::isMapsPhoto('places/ChIJ1/photos/AU_2') && Court::isMapsPhoto('/api/place-photo?ref=places%2FX'), 'a Google Maps photo is known, stored or as its proxy link');
check(!Court::isMapsPhoto('https://cdn.example.com/hall.jpg') && !Court::isMapsPhoto(''), 'an uploaded photo is not a Google Maps one');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
