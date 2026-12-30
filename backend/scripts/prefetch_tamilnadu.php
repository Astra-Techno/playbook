<?php
/**
 * The one-time fetch of Google places for Tamil Nadu: every kind of business for every town in
 * PlacesController::TN_TOWNS, stored for good (the same as admin "GET /admin/prefetch-tamilnadu").
 *
 * Run from the backend directory:
 *   php scripts/prefetch_tamilnadu.php
 *
 * About 96 Google calls a town. A town and section already fetched is never fetched again, so a
 * run stopped by the monthly limit (GOOGLE_PLACES_MONTHLY_LIMIT, 6,000 by default) carries on the
 * next time it is run, and a run after Tamil Nadu is complete makes no call.
 */
// Command line only: a web request must never seed, migrate or spend API quota.
if (PHP_SAPI !== 'cli') { http_response_code(403); exit("Command line only.\n"); }

require_once __DIR__ . '/../config/database.php';
require_once __DIR__ . '/../src/Controllers/PlacesController.php';

(new PlacesController())->fetchTamilNadu(function (string $line) { echo $line; });
