<?php

// India time for date()/strtotime(), matching the IST data and MySQL session time zone.
date_default_timezone_set('Asia/Kolkata');

// ── Error reporting (reads APP_DEBUG from .env) ───────────────────────────
// Errors show only where .env says APP_DEBUG=true (local copies and CI). A missing or
// different value keeps them hidden, so a server without the line never shows a trace.
$_debugEnv = @file_get_contents(__DIR__ . '/.env') ?: '';
$_debug    = (bool)preg_match('/^\s*APP_DEBUG\s*=\s*["\']?true["\']?\s*(#.*)?$/mi', $_debugEnv);

if ($_debug) {
    ini_set('display_errors', 1);
    ini_set('display_startup_errors', 1);
    error_reporting(E_ALL);
} else {
    ini_set('display_errors', 0);
    error_reporting(0);
}

// Global exception handler — always returns JSON, never raw HTML
set_exception_handler(function (Throwable $e) use ($_debug) {
    if (!headers_sent()) {
        http_response_code(500);
        header('Content-Type: application/json; charset=UTF-8');
    }
    // Never show users raw database or PHP errors; log them for us instead.
    error_log('[KoCourt] ' . get_class($e) . ': ' . $e->getMessage() . ' @ ' . $e->getFile() . ':' . $e->getLine());
    $payload = ['status' => 'error', 'message' => $_debug ? $e->getMessage() : 'Something went wrong. Please try again.'];
    if ($_debug) {
        $payload['exception'] = get_class($e);
        $payload['file']      = str_replace(__DIR__, '', $e->getFile());
        $payload['line']      = $e->getLine();
        $payload['trace']     = array_map(
            function ($f) {
                return (isset($f['file']) ? str_replace(__DIR__, '', $f['file']) : '') .
                       (isset($f['line']) ? ':' . $f['line'] : '') . ' ' .
                       (isset($f['class']) ? $f['class'] . '::' : '') .
                       (isset($f['function']) ? $f['function'] : '');
            },
            array_slice($e->getTrace(), 0, 8)
        );
    }
    echo json_encode($payload);
    exit();
});

// Convert fatal PHP errors to exceptions so they get caught above
register_shutdown_function(function () use ($_debug) {
    $err = error_get_last();
    if ($err && in_array($err['type'], [E_ERROR, E_PARSE, E_CORE_ERROR, E_COMPILE_ERROR])) {
        if (!headers_sent()) {
            http_response_code(500);
            header('Content-Type: application/json; charset=UTF-8');
        }
        error_log('[KoCourt] fatal: ' . $err['message'] . ' @ ' . $err['file'] . ':' . $err['line']);
        $payload = ['status' => 'error', 'message' => $_debug ? 'Fatal error: ' . $err['message'] : 'Something went wrong. Please try again.'];
        if ($_debug) {
            $payload['file'] = str_replace(__DIR__, '', $err['file']);
            $payload['line'] = $err['line'];
        }
        echo json_encode($payload);
    }
});

// Reminders and payment checks run here when the server has no cron: after the answer is
// sent, at most once every 5 minutes (src/Jobs.php). Registered second, so it runs after the
// fatal-error handler above.
register_shutdown_function(function () {
    if (!class_exists('Database')) return;
    require_once __DIR__ . '/src/Jobs.php';
    require_once __DIR__ . '/src/DayBooking.php';
    try {
        Jobs::afterResponse();
    } catch (Throwable $e) {
        error_log('[jobs] ' . $e->getMessage());
    }
});

// ─────────────────────────────────────────────────────────────────────────────

// Browser clients are limited to configured origins. Native clients have no
// Origin header and continue to use the API normally.
$origin = $_SERVER['HTTP_ORIGIN'] ?? '';
$allowedOrigins = array_values(array_filter(array_map('trim', explode(',', getenv('ALLOWED_ORIGINS') ?: 'https://www.kocourt.com,https://kocourt.com,http://localhost:5173'))));
if ($origin !== '' && in_array($origin, $allowedOrigins, true)) {
    header("Access-Control-Allow-Origin: $origin");
    header('Vary: Origin');
}
header("Content-Type: application/json; charset=UTF-8");
// The API is never framed or sniffed as another type, and does not say which PHP runs it.
header_remove('X-Powered-By');
header('X-Content-Type-Options: nosniff');
header('X-Frame-Options: DENY');
header('Referrer-Policy: strict-origin-when-cross-origin');
header("Cache-Control: no-store, no-cache, must-revalidate");
header("Pragma: no-cache");
header("Access-Control-Allow-Methods: OPTIONS,GET,POST,PUT,DELETE");
header("Access-Control-Max-Age: 3600");
header("Access-Control-Allow-Headers: Content-Type, Access-Control-Allow-Headers, Authorization, X-Authorization, X-Auth-Token, X-Requested-With, X-HTTP-Method-Override, Cache-Control");

// Method tunneling — LiteSpeed blocks DELETE/PUT at server level,
// so the frontend sends POST + X-HTTP-Method-Override header instead.
$methodOverride = $_SERVER['HTTP_X_HTTP_METHOD_OVERRIDE'] ?? '';
if ($methodOverride && in_array(strtoupper($methodOverride), ['DELETE', 'PUT', 'PATCH'])) {
    $_SERVER['REQUEST_METHOD'] = strtoupper($methodOverride);
}

if ($_SERVER['REQUEST_METHOD'] == 'OPTIONS') {
    if ($origin !== '' && !in_array($origin, $allowedOrigins, true)) {
        http_response_code(403);
        exit();
    }
    http_response_code(200);
    exit();
}

require_once __DIR__ . '/config/database.php';
require_once __DIR__ . '/src/Auth.php';
require_once __DIR__ . '/src/Notify.php';

$uri = parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH);

// Strip the script's directory prefix (e.g. /backend)
$base_dir = rtrim(dirname($_SERVER['SCRIPT_NAME']), '/\\');
if ($base_dir !== '' && strpos($uri, $base_dir) === 0) {
    $uri = substr($uri, strlen($base_dir));
}

// Also strip /api prefix — requests routed via root .htaccess RewriteRule ^api/(.*)$
// keep REQUEST_URI as /api/... so we need to remove that prefix here
if (strpos($uri, '/api/') === 0) {
    $uri = substr($uri, 4);
} elseif ($uri === '/api') {
    $uri = '/';
}

// Split into segments; $seg[0] = first path part (e.g. 'auth', 'courts')
$seg = array_values(array_filter(explode('/', $uri), 'strlen'));

// An admin changing a business through its owner's pages is written to the admin log.
require_once __DIR__ . '/src/AdminManage.php';
AdminManage::watch($seg);

if (($seg[0] ?? '') === 'admin' && ($seg[1] ?? '') === 'settings') {
    require_once __DIR__ . '/src/Controllers/SettingsController.php';
    (new SettingsController())->handle(); exit();
}

// Admin push check: where push notifications stop (key file, Google, devices); POST also sends a test push.
if (($seg[0] ?? '') === 'admin' && ($seg[1] ?? '') === 'push-check' && !isset($seg[2])) {
    require_once __DIR__ . '/src/Push.php';
    $admin = Auth::requireAdmin();
    $method = $_SERVER['REQUEST_METHOD'];
    header('Content-Type: application/json');
    if (!in_array($method, ['GET', 'POST'], true)) { http_response_code(405); echo json_encode(['message' => 'Method not allowed.']); exit(); }
    echo json_encode(Push::check(Database::getConnection(), (int)$admin['id'], $method === 'POST'));
    exit();
}

// Admin dashboard: overview, businesses and the admin log (docs/admin/DASHBOARD.md)
require_once __DIR__ . '/src/Controllers/AdminController.php';
if (AdminController::matches($seg)) {
    (new AdminController())->handle($seg); exit();
}

// The customer Home's banners and collections, set by admins
if (($seg[0] ?? '') === 'admin' && ($seg[1] ?? '') === 'home-cards') {
    require_once __DIR__ . '/src/Controllers/HomeCardController.php';
    (new HomeCardController())->handle($seg); exit();
}

// Changes to listed businesses wait for the KoCourt team
if (($seg[0] ?? '') === 'admin' && ($seg[1] ?? '') === 'change-requests') {
    require_once __DIR__ . '/src/Controllers/ChangeRequestController.php';
    (new ChangeRequestController())->admin($seg); exit();
}

// Licence checks: electricians and health care send a licence; admins approve it
if (($seg[0] ?? '') === 'admin' && ($seg[1] ?? '') === 'licences') {
    require_once __DIR__ . '/src/Controllers/LicenceController.php';
    (new LicenceController())->admin($seg); exit();
}
if (($seg[0] ?? '') === 'places' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && $seg[2] === 'licence' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/LicenceController.php';
    (new LicenceController())->forPlace((int)$seg[1]); exit();
}
if (($seg[0] ?? '') === 'licences' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && $seg[2] === 'file' && $_SERVER['REQUEST_METHOD'] === 'GET') {
    require_once __DIR__ . '/src/Controllers/LicenceController.php';
    (new LicenceController())->file((int)$seg[1]); exit();
}

if (($seg[0] ?? '') === 'admin' && ($seg[1] ?? '') === 'refund-requests') {
    require_once __DIR__ . '/src/Controllers/RefundController.php';
    (new RefundController())->admin($seg); exit();
}
// The customer app's Home: sections near the customer, and what is coming up for them
if (($seg[0] ?? '') === 'explore') {
    require_once __DIR__ . '/src/Controllers/ExploreController.php';
    (new ExploreController())->handle($seg); exit();
}
// Enquiries and quotes for places booked by the session
if (($seg[0] ?? '') === 'enquiries') {
    require_once __DIR__ . '/src/Controllers/EnquiryController.php';
    (new EnquiryController())->handle($seg); exit();
}
if (($seg[0] ?? '') === 'places' && isset($seg[1]) && ctype_digit((string)$seg[1]) && ($seg[2] ?? '') === 'enquiries' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/EnquiryController.php';
    (new EnquiryController())->forPlace((int)$seg[1]); exit();
}
// Appointments (salons, garages…): start times, booking, the business's day and menu
if (($seg[0] ?? '') === 'places' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && in_array($seg[2], ['slots', 'appointments', 'menu', 'tokens'], true)) {
    require_once __DIR__ . '/src/Controllers/AppointmentController.php';
    (new AppointmentController())->forPlace((int)$seg[1], $seg); exit();
}
if (($seg[0] ?? '') === 'appointments') {
    require_once __DIR__ . '/src/Controllers/AppointmentController.php';
    (new AppointmentController())->handle($seg); exit();
}
// Classes: batches, seats and monthly fees
if (($seg[0] ?? '') === 'places' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && in_array($seg[2], ['batches', 'fees', 'trials'], true)) {
    require_once __DIR__ . '/src/Controllers/ClassController.php';
    (new ClassController())->forPlace((int)$seg[1], $seg); exit();
}
if (($seg[0] ?? '') === 'batches') {
    require_once __DIR__ . '/src/Controllers/ClassController.php';
    (new ClassController())->batches($seg); exit();
}
if (in_array($seg[0] ?? '', ['students', 'classes', 'trials'], true)) {
    require_once __DIR__ . '/src/Controllers/ClassController.php';
    (new ClassController())->students($seg); exit();
}
// KoCourt for AI assistants (MCP): find places, menus, free times, prepare a booking to confirm
if (($seg[0] ?? '') === 'mcp' && !isset($seg[1])) {
    require_once __DIR__ . '/src/Controllers/McpController.php';
    (new McpController())->handle(); exit();
}
// Booking assistant: a sentence becomes a booking ready to confirm
if (($seg[0] ?? '') === 'places' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && $seg[2] === 'assist' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/AssistController.php';
    (new AssistController())->forPlace((int)$seg[1]); exit();
}
// Visits (home services): arrival windows, booking, the business's day
if (($seg[0] ?? '') === 'places' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && in_array($seg[2], ['windows', 'visits'], true)) {
    require_once __DIR__ . '/src/Controllers/VisitController.php';
    (new VisitController())->forPlace((int)$seg[1], $seg); exit();
}
if (($seg[0] ?? '') === 'visits') {
    require_once __DIR__ . '/src/Controllers/VisitController.php';
    (new VisitController())->handle($seg); exit();
}
// Trust and help: why trust a place, help chats, sample offers
if (($seg[0] ?? '') === 'help'
    || (($seg[0] ?? '') === 'places' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && $seg[2] === 'trust')
    || (($seg[0] ?? '') === 'admin' && ($seg[1] ?? '') === 'sample-offers')) {
    require_once __DIR__ . '/src/Controllers/TrustController.php';
    (new TrustController())->handle($seg); exit();
}
// Discovery and reminders: search, slots to watch, reminder choices
if (in_array($seg[0] ?? '', ['search', 'watches'], true)
    || (($seg[0] ?? '') === 'places' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && $seg[2] === 'watch')
    || (($seg[0] ?? '') === 'me' && ($seg[1] ?? '') === 'reminders')) {
    require_once __DIR__ . '/src/Controllers/DiscoveryController.php';
    (new DiscoveryController())->handle($seg); exit();
}
// Offers and loyalty: a business's offers, stamp cards, KoCourt points and invites
if (($seg[0] ?? '') === 'places' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && $seg[2] === 'offers') {
    require_once __DIR__ . '/src/Controllers/OfferController.php';
    (new OfferController())->forPlace((int)$seg[1], $seg); exit();
}
if (in_array($seg[0] ?? '', ['offers', 'rewards'], true)) {
    require_once __DIR__ . '/src/Controllers/OfferController.php';
    (new OfferController())->handle($seg); exit();
}
// The owner's side of a place booked by the session: setup, sessions, rates, diary
if (($seg[0] ?? '') === 'places' && isset($seg[1], $seg[2]) && ctype_digit((string)$seg[1]) && in_array($seg[2], ['setup', 'sessions', 'rates', 'diary', 'balances'], true)) {
    require_once __DIR__ . '/src/Controllers/PlaceSetupController.php';
    (new PlaceSetupController())->handle((int)$seg[1], $seg); exit();
}
// Places booked by the session (halls, farm houses, studios): one API for every kind of business
if (($seg[0] ?? '') === 'places') {
    require_once __DIR__ . '/src/Controllers/PlaceController.php';
    (new PlaceController())->handle($seg); exit();
}

// Venue onboarding: cases, setup, member import (plan PRs 2-4)
if (($seg[0] ?? '') === 'onboarding') {
    require_once __DIR__ . '/src/Controllers/OnboardingController.php';
    (new OnboardingController())->handle($seg); exit();
}
if (($seg[0] ?? '') === 'payments' && in_array($seg[1] ?? '', ['refund-webhook','refunds'], true)) {
    require_once __DIR__ . '/src/Controllers/RefundController.php';
    $controller = new RefundController();
    if ($seg[1] === 'refund-webhook' && $_SERVER['REQUEST_METHOD'] === 'POST') $controller->webhook();
    elseif ($seg[1] === 'refunds' && $_SERVER['REQUEST_METHOD'] === 'GET') $controller->mine();
    else http_response_code(405);
    exit();
}

// Test / DB status endpoint
if (isset($seg[0]) && $seg[0] === 'test') {
    $start = microtime(true);
    try {
        $db = Database::getConnection();

        // MySQL version
        $version = $db->query("SELECT VERSION() AS v")->fetchColumn();

        // Ping latency
        $db->query("SELECT 1");
        $latency = round((microtime(true) - $start) * 1000, 2);

        // Tables in current DB
        $tables = $db->query("SHOW TABLES")->fetchAll(PDO::FETCH_COLUMN);

        // Row counts per table
        $counts = [];
        foreach ($tables as $t) {
            $counts[$t] = (int)$db->query("SELECT COUNT(*) FROM `$t`")->fetchColumn();
        }

        echo json_encode([
            "status"       => "ok",
            "message"      => "Database connected successfully",
            "host"         => getenv('DB_HOST') ?: 'localhost',
            "port"         => getenv('DB_PORT') ?: '3306',
            "database"     => getenv('DB_NAME') ?: 'playbook',
            "mysql_version"=> $version,
            "latency_ms"   => $latency,
            "tables"       => $counts,
            "php_version"  => PHP_VERSION,
            "server_time"  => date('Y-m-d H:i:s'),
        ]);
    } catch (Exception $e) {
        http_response_code(500);
        echo json_encode([
            "status"  => "error",
            "message" => $e->getMessage(),
            "host"    => getenv('DB_HOST') ?: 'localhost',
            "port"    => getenv('DB_PORT') ?: '3306',
        ]);
    }
    exit();
}

// Upload Route
if (isset($seg[0]) && $seg[0] === 'upload') {
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        $file = $_FILES['image'] ?? null;
        if (!$file || $file['error'] !== UPLOAD_ERR_OK) {
            http_response_code(400);
            echo json_encode(['message' => 'No file or upload error.']);
            exit();
        }
        $finfo = finfo_open(FILEINFO_MIME_TYPE);
        $mime  = finfo_file($finfo, $file['tmp_name']);
        finfo_close($finfo);
        $allowed = ['image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp'];
        if (!array_key_exists($mime, $allowed)) {
            http_response_code(400);
            echo json_encode(['message' => 'Invalid file type. JPG, PNG, WebP only.']);
            exit();
        }
        if ($file['size'] > 5 * 1024 * 1024) {
            http_response_code(400);
            echo json_encode(['message' => 'File too large. Max 5 MB.']);
            exit();
        }
        $uploads_dir = __DIR__ . '/uploads/';
        if (!is_dir($uploads_dir)) {
            mkdir($uploads_dir, 0755, true);
        }
        $filename = 'court_' . bin2hex(random_bytes(8)) . '.' . $allowed[$mime];
        if (move_uploaded_file($file['tmp_name'], $uploads_dir . $filename)) {
            $protocol   = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off') ? 'https' : 'http';
            $script_dir = rtrim(dirname($_SERVER['SCRIPT_NAME']), '/\\');
            $url = $protocol . '://' . $_SERVER['HTTP_HOST'] . $script_dir . '/uploads/' . $filename;
            http_response_code(200);
            echo json_encode(['url' => $url]);
        } else {
            http_response_code(500);
            echo json_encode(['message' => 'Failed to save file.']);
        }
    } else {
        http_response_code(405);
        echo json_encode(['message' => 'Method not allowed.']);
    }
    exit();
}

// Payment Routes
if (isset($seg[0]) && $seg[0] === 'payments') {
    require_once __DIR__ . '/src/Controllers/PaymentController.php';
    $paymentController = new PaymentController();

    if (($seg[1] ?? '') === 'quote' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        Auth::require(); $paymentController->quote(); exit();
    }

    if (isset($seg[1]) && $seg[1] === 'config' && $_SERVER['REQUEST_METHOD'] === 'GET') {
        $paymentController->config();
        exit();
    }
    if (isset($seg[1]) && $seg[1] === 'create-order' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        Auth::require();
        $paymentController->createOrder();
        exit();
    }
    if (isset($seg[1]) && $seg[1] === 'verify' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        Auth::require();
        $paymentController->verify();
        exit();
    }
    if (isset($seg[1]) && $seg[1] === 'history' && $_SERVER['REQUEST_METHOD'] === 'GET') {
        Auth::require();
        $paymentController->history();
        exit();
    }
    http_response_code(404);
    echo json_encode(['message' => 'Payment endpoint not found']);
    exit();
}

// Auth Routes
if (isset($seg[0]) && $seg[0] === 'auth') {
    require_once __DIR__ . '/src/Controllers/AuthController.php';
    $authController = new AuthController();

    if (isset($seg[1]) && $seg[1] === 'send-otp' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        $authController->sendOtp(); exit();
    }
    if (isset($seg[1]) && $seg[1] === 'check-phone' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        $authController->checkPhone(); exit();
    }
    if (isset($seg[1]) && $seg[1] === 'verify-otp' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        $authController->verifyOtp(); exit();
    }
    if (isset($seg[1]) && $seg[1] === 'profile' && $_SERVER['REQUEST_METHOD'] === 'PUT') {
        Auth::require();
        $authController->updateProfile(); exit();
    }
    if (isset($seg[1]) && $seg[1] === 'profile' && $_SERVER['REQUEST_METHOD'] === 'GET') {
        Auth::require();
        $authController->getProfile(); exit();
    }
    if (isset($seg[1]) && $seg[1] === 'fcm-token' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        $authController->saveFcmToken(); exit();
    }
    // POST /auth/logout — end the session on the server too: the token stops working and this
    // phone stops getting the user's push notifications.
    if (($seg[1] ?? '') === 'logout' && !isset($seg[2]) && $_SERVER['REQUEST_METHOD'] === 'POST') {
        $authUser = Auth::require();
        $db = Database::getConnection();
        // This device only: the player stays signed in on their other phones.
        Auth::revokeCurrent($db, (int)$authUser['id']);
        // The app sends this phone's push token, so only this phone stops getting pushes.
        $out = json_decode((string)file_get_contents('php://input'), true);
        $pushToken = is_array($out) ? trim((string)($out['push_token'] ?? '')) : '';
        if ($pushToken !== '') Push::forget($db, (int)$authUser['id'], $pushToken);
        else $db->prepare('UPDATE users SET fcm_token = NULL WHERE id = ?')->execute([(int)$authUser['id']]);
        echo json_encode(['message' => 'Signed out']);
        exit();
    }
    // DELETE /auth/account — the signed-in player deletes their own account
    if (($seg[1] ?? '') === 'account' && !isset($seg[2]) && $_SERVER['REQUEST_METHOD'] === 'DELETE') {
        $authUser = Auth::require();
        require_once __DIR__ . '/src/AccountDeletion.php';
        $result = AccountDeletion::run(Database::getConnection(), (int)$authUser['id']);
        if (!$result['ok']) http_response_code(409);
        echo json_encode(['message' => $result['message']]);
        exit();
    }
}

// Venue onboarding routes on a venue (members' dues and phones, reminders, undo, go-public)
require_once __DIR__ . '/src/Controllers/VenueOnboardingController.php';
if (VenueOnboardingController::matches($seg)) {
    (new VenueOnboardingController())->handle($seg); exit();
}

// Court Routes
if (isset($seg[0]) && $seg[0] === 'courts') {
    require_once __DIR__ . '/src/Controllers/CourtController.php';
    $courtController = new CourtController();

    // GET /courts/occupancy
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'occupancy') {
        require_once __DIR__ . '/src/Controllers/CalendarController.php';
        Auth::require();
        (new CalendarController())->occupancy();
        exit();
    }

    // GET /courts/:id/calendar
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'calendar') {
        require_once __DIR__ . '/src/Controllers/CalendarController.php';
        (new CalendarController())->day((int)$seg[1]);
        exit();
    }
    // GET /courts/:id/customers
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'customers') {
        require_once __DIR__ . '/src/Controllers/CustomerDirectoryController.php';
        (new CustomerDirectoryController())->index((int)$seg[1]);
        exit();
    }
    // GET /courts/:id/coaching
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'coaching') {
        require_once __DIR__ . '/src/Controllers/CoachingController.php';
        (new CoachingController())->index((int)$seg[1]);
        exit();
    }
    // POST /courts/:id/coaching
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'coaching' && !isset($seg[3])) {
        require_once __DIR__ . '/src/Controllers/CoachingController.php';
        (new CoachingController())->create((int)$seg[1]);
        exit();
    }
    // GET /courts/:id/addons — public: rentable kit a player can add at checkout
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'addons' && !isset($seg[3])) {
        require_once __DIR__ . '/src/BookingAddons.php';
        require_once __DIR__ . '/src/VenuePublicationPolicy.php';
        $addonDb = Database::getConnection();
        $addonCourt = VenuePublicationPolicy::load($addonDb, (int)$seg[1]);
        if (!$addonCourt || (!VenuePublicationPolicy::visible($addonCourt) && !VenuePublicationPolicy::canPreview($addonDb, (int)$seg[1], Auth::user()))) {
            echo json_encode(['addons' => []]);
            exit();
        }
        $rows = BookingAddons::catalog($addonDb, (int)$seg[1]);
        echo json_encode(['addons' => array_map(fn ($r) => [
            'id' => (int)$r['id'], 'name' => $r['name'], 'rental_rupees' => (int)$r['rental_rupees'], 'deposit_rupees' => (int)$r['deposit_rupees'],
        ], $rows)]);
        exit();
    }
    // GET /courts/:id/equipment
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'equipment') {
        require_once __DIR__ . '/src/Controllers/EquipmentController.php';
        (new EquipmentController())->index((int)$seg[1]);
        exit();
    }
    // POST /courts/:id/equipment
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'equipment' && !isset($seg[3])) {
        require_once __DIR__ . '/src/Controllers/EquipmentController.php';
        (new EquipmentController())->create((int)$seg[1]);
        exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'report') {
        require_once __DIR__ . '/src/Controllers/VenueReportController.php';
        (new VenueReportController())->show((int)$seg[1]);
        exit();
    }
    // GET /courts/:id/regulars
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'regulars') {
        Auth::require(); // names of a venue's regular players: for signed-in players inviting a squad, not the public
        require_once __DIR__ . '/src/CustomerDirectory.php';
        $court_id    = (int)$seg[1];
        $exclude_uid = (int)($_GET['exclude_user'] ?? 0);
        $db   = Database::getConnection();
        $stmt = $db->prepare(
            "SELECT u.id, u.name, u.avatar_url, COUNT(b.id) AS booking_count
             FROM bookings b
             JOIN users u ON u.id = b.user_id
             WHERE b.court_id = ? AND b.status = 'confirmed'
               AND b.user_id != ?
               AND b.start_time >= DATE_SUB(NOW(), INTERVAL 90 DAY)
             GROUP BY u.id
             ORDER BY booking_count DESC
             LIMIT 12"
        );
        $stmt->execute([$court_id, $exclude_uid]);
        $players = array_map([CustomerDirectory::class, 'regular'], $stmt->fetchAll(PDO::FETCH_ASSOC));
        echo json_encode(['players' => $players]);
        exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1]) && !isset($seg[2])) { $courtController->show((int)$seg[1]); exit(); }
    // GET /courts/day-strip — each venue's free/taken/peak hours for one day
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'day-strip') {
        $courtController->dayStrip();
        exit();
    }
    // GET /courts/free-soon — first free hour per venue for the player home
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'free-soon') {
        $courtController->freeSoon();
        exit();
    }
    // GET /courts/available-at — before generic GET /courts
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'available-at') {
        $courtController->availableAt();
        exit();
    }
    // GET  /courts/claims — must run before generic GET /courts (index)
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'claims') {
        Auth::requireAdmin();
        $courtController->listClaims();
        exit();
    }
    // GET|POST /courts/:id/cancellation — before the catch-all GET index and generic POST create
    if (isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'cancellation' && !isset($seg[3]) && in_array($_SERVER['REQUEST_METHOD'], ['GET', 'POST'], true)) {
        require_once __DIR__ . '/src/Controllers/SettingsController.php';
        (new SettingsController())->venueCancellation((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { $courtController->index(); exit(); }
    // PUT  /courts/claims/:id/approve
    if ($_SERVER['REQUEST_METHOD'] === 'PUT'  && isset($seg[1]) && $seg[1] === 'claims' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'approve') { Auth::requireAdmin(); $courtController->approveClaim((int)$seg[2]); exit(); }
    // PUT  /courts/claims/:id/reject
    if ($_SERVER['REQUEST_METHOD'] === 'PUT'  && isset($seg[1]) && $seg[1] === 'claims' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'reject')  { Auth::requireAdmin(); $courtController->rejectClaim((int)$seg[2]); exit(); }
    // POST /courts/claim — must check before generic create
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'claim') { Auth::require(); $courtController->claim(); exit(); }
    // POST /courts/:id/availability — before generic POST create (create matches any POST)
    if (isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'availability' && !isset($seg[3]) && $_SERVER['REQUEST_METHOD'] === 'POST') {
        $courtController->setAvailability((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && !isset($seg[1])) { Auth::requireOwner(); $courtController->create(); exit(); }
    // PUT /courts/:id/verify  (before generic update)
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'verify') {
        Auth::requireAdmin(); $courtController->verify((int)$seg[1]); exit();
    }
    // PUT /courts/:id/featured
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'featured') {
        Auth::requireAdmin(); $courtController->toggleFeatured((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'PUT'    && isset($seg[1])) { Auth::requireOwner(); $courtController->update((int)$seg[1]); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1])) { Auth::requireOwner(); $courtController->delete((int)$seg[1]); exit(); }
}

// Plan Routes
if (isset($seg[0]) && $seg[0] === 'plans') {
    require_once __DIR__ . '/src/Controllers/PlanController.php';
    $planController = new PlanController();

    if ($_SERVER['REQUEST_METHOD'] === 'GET') {
        $planController->index();
        exit();
    }

    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'active' && !isset($seg[3])) {
        Auth::requireOwner();
        $planController->setActive((int)$seg[1]);
        exit();
    }

    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && is_numeric($seg[1]) && !isset($seg[2])) {
        Auth::requireOwner();
        $planController->update((int)$seg[1]);
        exit();
    }

    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        Auth::requireOwner();
        $planController->create();
        exit();
    }

    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1])) {
        Auth::requireOwner();
        $planController->delete((int)$seg[1]);
        exit();
    }
}

// Subscription Routes
if (isset($seg[0]) && $seg[0] === 'subscriptions') {
    require_once __DIR__ . '/src/Controllers/SubscriptionController.php';
    $subController = new SubscriptionController();

    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'members') { Auth::requireOwner(); $subController->members(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'desk' && !isset($seg[2])) { Auth::requireOwner(); $subController->desk(); exit(); }
    // Member door pass: the member's QR, and the venue's scan
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && ($seg[1] ?? '') === 'check-in-scan' && !isset($seg[2])) { $subController->scanCheckIn(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && ctype_digit((string)$seg[1]) && ($seg[2] ?? '') === 'check-in-code') { $subController->checkInCode((int)$seg[1]); exit(); }
    // Membership care at the desk: pause, resume, nudge
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && ctype_digit((string)$seg[1]) && in_array($seg[2] ?? '', ['freeze', 'unfreeze', 'remind'], true) && !isset($seg[3])) {
        $subController->{$seg[2]}((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { Auth::require(); $subController->index(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'renew') { Auth::require(); $subController->renew(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && !isset($seg[1])) { Auth::require(); $subController->create(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'cancel') {
        Auth::require(); $subController->cancel((int)$seg[1]); exit();
    }
}

// POST /alerts/refresh — one in-app arrival row per due booking. A repeat finds the same event key.
if (isset($seg[0]) && $seg[0] === 'alerts' && ($seg[1] ?? '') === 'refresh' && !isset($seg[2])) {
    require_once __DIR__ . '/src/Controllers/VenueAlertController.php';
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); (new VenueAlertController())->refresh(); exit(); }
}

// In-app Notifications Routes — /notifications/list, /notifications/:id/read, /notifications/read-all
if (isset($seg[0]) && $seg[0] === 'notifications') {
    require_once __DIR__ . '/src/Controllers/NotificationController.php';
    $notifCtrl = new NotificationController();
    // GET /notifications/list
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'list') { Auth::require(); $notifCtrl->list(); exit(); }
    // PUT /notifications/read-all
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && $seg[1] === 'read-all') { Auth::require(); $notifCtrl->markAllRead(); exit(); }
    // PUT /notifications/:id/read
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'read') { Auth::require(); $notifCtrl->markRead((int)$seg[1]); exit(); }
}

// Notifications Route — GET /notifications (subscription expiry alerts, legacy)
if (isset($seg[0]) && $seg[0] === 'notifications' && $_SERVER['REQUEST_METHOD'] === 'GET') {
    $authUser = Auth::require();
    $user_id  = (int)$authUser['id']; // always from token
    $db   = Database::getConnection();
    $stmt = $db->prepare(
        "SELECT us.id, us.end_date, us.status, p.name AS plan_name, c.id AS court_id, c.name AS court_name
         FROM user_subscriptions us
         JOIN plans p  ON us.plan_id  = p.id
         JOIN courts c ON us.court_id = c.id
         WHERE us.user_id = ? AND us.status = 'active'
           AND us.end_date BETWEEN CURDATE() AND DATE_ADD(CURDATE(), INTERVAL 7 DAY)
         ORDER BY us.end_date ASC"
    );
    $stmt->execute([$user_id]);
    $expiring = $stmt->fetchAll(PDO::FETCH_ASSOC);
    echo json_encode(['expiring_soon' => $expiring, 'count' => count($expiring)]);
    exit();
}

// Public events (runs, camps, trials, tournaments) players can find
if (isset($seg[0]) && $seg[0] === 'events' && $_SERVER['REQUEST_METHOD'] === 'GET') {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if (!isset($seg[1])) { $tournamentController->publicList(); exit(); }
    if ($seg[1] === 'mine' && !isset($seg[2])) { $tournamentController->publicMine(); exit(); }
    if (ctype_digit((string)$seg[1]) && !isset($seg[2])) { $tournamentController->publicShow((int)$seg[1]); exit(); }
}
// Admin approval of public events
if (isset($seg[0]) && $seg[0] === 'tournaments' && ($seg[1] ?? '') === 'pending-review' && !isset($seg[2]) && $_SERVER['REQUEST_METHOD'] === 'GET') {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    Auth::requireAdmin(); (new TournamentController())->pendingReview(); exit();
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && ctype_digit((string)$seg[1]) && ($seg[2] ?? '') === 'verify' && !isset($seg[3]) && $_SERVER['REQUEST_METHOD'] === 'POST') {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    Auth::requireAdmin(); (new TournamentController())->verify((int)$seg[1]); exit();
}

// Tournament drafts. Court time is still a blocked slot, added separately.
if (isset($seg[0]) && $seg[0] === 'tournaments' && !isset($seg[1])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { Auth::require(); $tournamentController->index(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->create(); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && ctype_digit((string)$seg[1]) && !isset($seg[2]) && $_SERVER['REQUEST_METHOD'] === 'PUT') {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    (new TournamentController())->update((int)$seg[1]);
    exit();
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'categories' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    $tournamentId = (int)$seg[1];
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { Auth::require(); $tournamentController->categories($tournamentId); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->addCategory($tournamentId); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'publish' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->publish((int)$seg[1]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'unpublish' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->unpublish((int)$seg[1]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'check-in' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->checkInByCode((int)$seg[1]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'export' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { Auth::require(); $tournamentController->export((int)$seg[1]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'announcements' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { Auth::require(); $tournamentController->announcements((int)$seg[1]); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->announce((int)$seg[1]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'categories' && isset($seg[3]) && is_numeric($seg[3]) && ($seg[4] ?? '') === 'bracket' && !isset($seg[5])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->buildBracket((int)$seg[1], (int)$seg[3]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'categories' && isset($seg[3]) && is_numeric($seg[3]) && ($seg[4] ?? '') === 'matches' && !isset($seg[5])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    $tournamentId = (int)$seg[1];
    $categoryId = (int)$seg[3];
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { Auth::require(); $tournamentController->matches($tournamentId, $categoryId); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->addMatch($tournamentId, $categoryId); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'categories' && isset($seg[3]) && is_numeric($seg[3]) && ($seg[4] ?? '') === 'matches' && isset($seg[5]) && is_numeric($seg[5]) && ($seg[6] ?? '') === 'result' && !isset($seg[7])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->recordResult((int)$seg[1], (int)$seg[3], (int)$seg[5]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'categories' && isset($seg[3]) && is_numeric($seg[3]) && ($seg[4] ?? '') === 'registrations' && !isset($seg[5])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    $tournamentId = (int)$seg[1];
    $categoryId = (int)$seg[3];
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { Auth::require(); $tournamentController->registrations($tournamentId, $categoryId); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->register($tournamentId, $categoryId); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'categories' && isset($seg[3]) && is_numeric($seg[3]) && ($seg[4] ?? '') === 'registrations' && isset($seg[5]) && is_numeric($seg[5]) && ($seg[6] ?? '') === 'check-in' && !isset($seg[7])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->checkIn((int)$seg[1], (int)$seg[3], (int)$seg[5]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'tournaments' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'categories' && isset($seg[3]) && is_numeric($seg[3]) && ($seg[4] ?? '') === 'registrations' && isset($seg[5]) && is_numeric($seg[5]) && in_array(($seg[6] ?? ''), ['approve', 'reject'], true) && !isset($seg[7])) {
    require_once __DIR__ . '/src/Controllers/TournamentController.php';
    $tournamentController = new TournamentController();
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $tournamentController->review((int)$seg[1], (int)$seg[3], (int)$seg[5], (string)$seg[6]); exit(); }
}

// Booking Routes
if (isset($seg[0]) && $seg[0] === 'bookings') {
    require_once __DIR__ . '/src/Controllers/BookingController.php';
    $bookingController = new BookingController();

    // GET /bookings/busy-days?court_id=X&month=YYYY-MM  (before generic index)
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'busy-days') {
        $bookingController->busyDays(); exit();
    }
    // POST /bookings/recurring
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'recurring') {
        Auth::require(); $bookingController->createRecurring(); exit();
    }
    // QR check-in: pass code for the player, scan for venue staff (before generic routes)
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'check-in-code' && !isset($seg[3])) {
        $bookingController->checkInCode((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && ($seg[1] ?? '') === 'check-in-scan' && !isset($seg[2])) {
        $bookingController->scanCheckIn(); exit();
    }
    // POST /bookings/:id/collect — the desk records a pay-at-venue booking as paid
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && ctype_digit((string)$seg[1]) && ($seg[2] ?? '') === 'collect' && !isset($seg[3])) {
        $bookingController->collect((int)$seg[1]); exit();
    }
    // GET /bookings/:id  — single booking detail (before generic index)
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1])) {
        Auth::require(); $bookingController->show((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && is_numeric($seg[1])) {
        Auth::require(); $bookingController->reschedule((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'attendance') {
        Auth::require(); $bookingController->attendance((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && !isset($seg[1])) {
        $slotLookup = isset($_GET['court_id'], $_GET['date'])
            && !isset($_GET['user_id']) && !isset($_GET['owner_id']) && !isset($_GET['staff_id']);
        if (!$slotLookup) {
            Auth::require();
        }
        $bookingController->index();
        exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $bookingController->create(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1])) {
        Auth::require(); $bookingController->cancel((int)$seg[1]); exit();
    }
}

// Earnings Routes
if (isset($seg[0]) && $seg[0] === 'earnings') {
    require_once __DIR__ . '/src/Controllers/EarningsController.php';
    $earningsController = new EarningsController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'ledger') {
        Auth::requireOwner(); $earningsController->ledger(); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'venue') {
        Auth::requireOwner(); $earningsController->venue(); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'export') {
        Auth::requireOwner(); $earningsController->export(); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { Auth::requireOwner(); $earningsController->index(); exit(); }
}

// Owner asks for a manual transfer. This does not record a payout.
if (isset($seg[0]) && $seg[0] === 'payout-requests') {
    require_once __DIR__ . '/src/Controllers/EarningsController.php';
    $payoutRequests = new EarningsController();
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::requireOwner(); $payoutRequests->requestPayout(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET')  { Auth::requireOwner(); $payoutRequests->listPayoutRequests(); exit(); }
}

// Payouts Routes (admin records manual transfers)
if (isset($seg[0]) && $seg[0] === 'payouts') {
    require_once __DIR__ . '/src/Controllers/EarningsController.php';
    $earningsController = new EarningsController();
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::requireAdmin(); $earningsController->createPayout(); exit(); }
}

// Review Routes
if (isset($seg[0]) && $seg[0] === 'reviews') {
    require_once __DIR__ . '/src/Controllers/ReviewController.php';
    $reviewController = new ReviewController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET')  { $reviewController->index();  exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $reviewController->create(); exit(); }
    // PUT /reviews/:id/reply
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'reply') {
        Auth::requireOwner(); $reviewController->reply((int)$seg[1]); exit();
    }
    // PUT /reviews/:id and DELETE /reviews/:id — the author changes or removes their review
    if (in_array($_SERVER['REQUEST_METHOD'], ['PUT', 'DELETE'], true) && isset($seg[1]) && ctype_digit((string)$seg[1]) && !isset($seg[2])) {
        $_SERVER['REQUEST_METHOD'] === 'PUT' ? $reviewController->update((int)$seg[1]) : $reviewController->destroy((int)$seg[1]);
        exit();
    }
}

// Favorites Routes
if (isset($seg[0]) && $seg[0] === 'favorites') {
    require_once __DIR__ . '/src/Controllers/FavoriteController.php';
    $favController = new FavoriteController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && !empty($_GET['full'])) {
        // Saved places as cards, with their offer and free time today.
        $favUser = Auth::require();
        require_once __DIR__ . '/src/Discovery.php';
        require_once __DIR__ . '/src/DayBooking.php';
        $c = fn($k) => isset($_GET[$k]) && is_numeric($_GET[$k]) ? (float)$_GET[$k] : null;
        echo json_encode(['places' => Discovery::saved(Database::getConnection(), (int)$favUser['id'], $c('lat'), $c('lng'), DayBooking::now())]);
        exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'GET')  { Auth::require(); $favController->index();  exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $favController->toggle(); exit(); }
}

// Posts Routes
if (isset($seg[0]) && $seg[0] === 'posts') {
    require_once __DIR__ . '/src/Controllers/PostController.php';
    $postController = new PostController();

    if ($_SERVER['REQUEST_METHOD'] === 'GET' && !isset($seg[1])) { $postController->index(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1])) { $postController->show((int)$seg[1]); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST'  && !isset($seg[1])) { Auth::require(); $postController->create(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1]) && !isset($seg[2])) { Auth::require(); $postController->delete((int)$seg[1]); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST'  && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'like') {
        Auth::require(); $postController->like((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'POST'  && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'report' && !isset($seg[3])) {
        $postController->report((int)$seg[1]); exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'POST'  && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'comment') {
        Auth::require(); $postController->addComment((int)$seg[1]); exit();
    }
}

// Google Place Photo proxy — GET /place-photo?ref=places/xxx/photos/yyy
if (isset($seg[0]) && $seg[0] === 'place-photo') {
    $ref    = $_GET['ref'] ?? '';
    $apiKey = getenv('GOOGLE_PLACES_API_KEY') ?: '';
    if (!$ref || !$apiKey) { http_response_code(400); exit(); }

    $url = 'https://places.googleapis.com/v1/' . $ref . '/media?maxWidthPx=800&skipHttpRedirect=true&key=' . $apiKey;
    $ch  = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT        => 10,
        CURLOPT_SSL_VERIFYPEER => true,
        CURLOPT_USERAGENT      => 'KoCourt/1.0',
    ]);
    $resp     = curl_exec($ch);
    $httpCode = curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);

    if ($httpCode === 200 && $resp) {
        $data     = json_decode($resp, true);
        $photoUri = $data['photoUri'] ?? null;
        if ($photoUri) {
            // Cache header so browser doesn't re-fetch on every load
            header('Cache-Control: public, max-age=2592000'); // 30 days
            header('Location: ' . $photoUri, true, 302);
            exit();
        }
    }
    // Fallback: redirect to a generic sports image
    header('Location: https://images.unsplash.com/photo-1535131749006-b7f58c99034b?w=800&q=80', true, 302);
    exit();
}

// Debug: GET /nearby-places/test?lat=&lng= — tests MapmyIndia + Overpass connectivity
if (isset($seg[0], $seg[1]) && $seg[0] === 'nearby-places' && $seg[1] === 'test') {
    $lat       = (float)($_GET['lat'] ?? 12.9716);
    $lng       = (float)($_GET['lng'] ?? 77.5946);
    $clientId  = getenv('MAPMYINDIA_CLIENT_ID')     ?: '';
    $clientSec = getenv('MAPMYINDIA_CLIENT_SECRET') ?: '';
    $result    = ['mmi' => null, 'overpass' => null];

    if ($clientId && $clientSec) {
        $ch = curl_init('https://outpost.mapmyindia.com/api/security/oauth/token');
        curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER=>true,CURLOPT_POST=>true,CURLOPT_POSTFIELDS=>http_build_query(['grant_type'=>'client_credentials','client_id'=>$clientId,'client_secret'=>$clientSec]),CURLOPT_TIMEOUT=>10]);
        $tokenResp = curl_exec($ch); $tokenCode = curl_getinfo($ch, CURLINFO_HTTP_CODE); curl_close($ch);
        $tokenData = json_decode($tokenResp, true);
        $token = $tokenData['access_token'] ?? null;
        if ($token) {
            $url = 'https://atlas.mapmyindia.com/api/places/nearby/json?keywords=' . urlencode('Badminton Court;Cricket Ground;Sports Complex;Gymnasium;Turf') . '&refLocation=' . $lat . ',' . $lng . '&radius=10000';
            $ch2 = curl_init($url);
            curl_setopt_array($ch2, [CURLOPT_RETURNTRANSFER=>true,CURLOPT_TIMEOUT=>10,CURLOPT_HTTPHEADER=>['Authorization: Bearer '.$token]]);
            $mmiResp = curl_exec($ch2); $mmiCode = curl_getinfo($ch2, CURLINFO_HTTP_CODE); curl_close($ch2);
            $mmiData = json_decode($mmiResp, true);
            $result['mmi'] = ['http_code'=>$mmiCode,'count'=>count($mmiData['suggestedLocations'] ?? []),'preview'=>array_slice($mmiData['suggestedLocations'] ?? [], 0, 5)];
        } else {
            $result['mmi'] = ['error'=>'Token fetch failed','http_code'=>$tokenCode,'raw'=>substr($tokenResp,0,200)];
        }
    } else {
        $result['mmi'] = ['error'=>'MAPMYINDIA credentials not set in .env'];
    }

    $query = '[out:json][timeout:15];(node["name"~"sports|court|ground|gym|badminton|cricket",i](around:10000,'.$lat.','.$lng.'););out center 5;';
    $ch3 = curl_init('https://overpass-api.de/api/interpreter');
    curl_setopt_array($ch3, [CURLOPT_RETURNTRANSFER=>true,CURLOPT_POST=>true,CURLOPT_POSTFIELDS=>'data='.urlencode($query),CURLOPT_TIMEOUT=>15,CURLOPT_USERAGENT=>'KoCourt/1.0']);
    $ovResp = curl_exec($ch3); $ovCode = curl_getinfo($ch3, CURLINFO_HTTP_CODE); curl_close($ch3);
    $ovData = json_decode($ovResp, true);
    $result['overpass'] = ['http_code'=>$ovCode,'count'=>count($ovData['elements'] ?? []),'preview'=>array_slice($ovData['elements'] ?? [], 0, 3)];

    echo json_encode($result, JSON_PRETTY_PRINT);
    exit();
}

// Ghost Listings — GET /nearby-places?lat=&lng=&user_id=
if (isset($seg[0]) && $seg[0] === 'nearby-places' && $_SERVER['REQUEST_METHOD'] === 'GET') {
    require_once __DIR__ . '/src/Controllers/PlacesController.php';
    (new PlacesController())->nearby();
    exit();
}

// Service Requests — POST /service-requests
if (isset($seg[0]) && $seg[0] === 'service-requests' && $_SERVER['REQUEST_METHOD'] === 'POST') {
    Auth::require();
    require_once __DIR__ . '/src/Controllers/PlacesController.php';
    (new PlacesController())->requestService();
    exit();
}

// Blocked Slots Routes
if (isset($seg[0]) && $seg[0] === 'blocked-slots') {
    require_once __DIR__ . '/src/Controllers/BlockController.php';
    $bc2 = new BlockController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET')                      { $bc2->index();              exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST')                     { Auth::require(); $bc2->create();             exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1])) { Auth::require(); $bc2->delete((int)$seg[1]); exit(); }
}

// Sub-Courts Routes
if (isset($seg[0]) && $seg[0] === 'sub-courts') {
    require_once __DIR__ . '/src/Controllers/SubCourtController.php';
    $scc = new SubCourtController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && is_numeric($seg[1])) { $scc->show((int)$seg[1]); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET')                      { $scc->index();              exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST')                     { Auth::requireOwner(); $scc->create();             exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'PUT'    && isset($seg[1])) { Auth::requireOwner(); $scc->update((int)$seg[1]); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1])) { Auth::requireOwner(); $scc->delete((int)$seg[1]); exit(); }
}

// Pricing Rules Routes
if (isset($seg[0]) && $seg[0] === 'pricing-rules') {
    require_once __DIR__ . '/src/Controllers/PricingController.php';
    $prc = new PricingController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'calculate-day') { $prc->calculateDay(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'calculate') { $prc->calculate(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET')                      { $prc->index();              exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST')                     { Auth::requireOwner(); $prc->create();             exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1])) { Auth::requireOwner(); $prc->delete((int)$seg[1]); exit(); }
}

// Match Requests Routes
if (isset($seg[0]) && $seg[0] === 'match-requests') {
    require_once __DIR__ . '/src/Controllers/MatchController.php';
    $mrc = new MatchController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET')                                                               { $mrc->index();             exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && !isset($seg[1]))                                           { Auth::require(); $mrc->create();            exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST'   && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'join')  { Auth::require(); $mrc->join((int)$seg[1]);  exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'leave') { Auth::require(); $mrc->leave((int)$seg[1]); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1]))                                          { Auth::require(); $mrc->cancel((int)$seg[1]);exit(); }
}

// Analytics Routes
if (isset($seg[0]) && $seg[0] === 'analytics') {
    require_once __DIR__ . '/src/Controllers/AnalyticsController.php';
    $anc = new AnalyticsController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET') { Auth::requireOwner(); $anc->index(); exit(); }
}

// Coaching class routes
// The desk marks a class fee paid
if (isset($seg[0]) && $seg[0] === 'coaching-sessions' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'enrollments' && isset($seg[3]) && is_numeric($seg[3]) && ($seg[4] ?? '') === 'paid' && !isset($seg[5]) && $_SERVER['REQUEST_METHOD'] === 'POST') {
    require_once __DIR__ . '/src/Controllers/CoachingController.php';
    (new CoachingController())->paid((int)$seg[1], (int)$seg[3]); exit();
}
// Players: browse upcoming classes, join or leave one
if (isset($seg[0]) && $seg[0] === 'coaching' && !isset($seg[1]) && $_SERVER['REQUEST_METHOD'] === 'GET') {
    require_once __DIR__ . '/src/Controllers/CoachingController.php';
    (new CoachingController())->publicList(); exit();
}
if (isset($seg[0]) && $seg[0] === 'coaching-sessions' && isset($seg[1]) && is_numeric($seg[1]) && in_array($seg[2] ?? '', ['join', 'leave'], true) && !isset($seg[3]) && $_SERVER['REQUEST_METHOD'] === 'POST') {
    require_once __DIR__ . '/src/Controllers/CoachingController.php';
    $coaching = new CoachingController();
    $seg[2] === 'join' ? $coaching->join((int)$seg[1]) : $coaching->leave((int)$seg[1]);
    exit();
}
if (isset($seg[0]) && $seg[0] === 'coaching-sessions' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'cancel' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/CoachingController.php';
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); (new CoachingController())->cancel((int)$seg[1]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'coaching-sessions' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'enrollments' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/CoachingController.php';
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); (new CoachingController())->enroll((int)$seg[1]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'coaching-sessions' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'enrollments' && isset($seg[3]) && is_numeric($seg[3]) && ($seg[4] ?? '') === 'attendance' && !isset($seg[5])) {
    require_once __DIR__ . '/src/Controllers/CoachingController.php';
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); (new CoachingController())->mark((int)$seg[1], (int)$seg[3]); exit(); }
}

// Equipment rental routes. These do not create a booking or a payment.
if (isset($seg[0]) && $seg[0] === 'equipment' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'rentals' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/EquipmentController.php';
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); (new EquipmentController())->lend((int)$seg[1]); exit(); }
}
if (isset($seg[0]) && $seg[0] === 'equipment-rentals' && isset($seg[1]) && is_numeric($seg[1]) && ($seg[2] ?? '') === 'return' && !isset($seg[3])) {
    require_once __DIR__ . '/src/Controllers/EquipmentController.php';
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); (new EquipmentController())->giveBack((int)$seg[1]); exit(); }
}

// Court Staff Routes
if (isset($seg[0]) && $seg[0] === 'court-staff') {
    require_once __DIR__ . '/src/Controllers/StaffController.php';
    $sc = new StaffController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'my-courts') { Auth::require(); $sc->myCourts(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET')                                               { Auth::requireOwner(); $sc->list();              exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && is_numeric($seg[1]) && isset($seg[2]) && $seg[2] === 'role') {
        Auth::requireOwner();
        $sc->setRole((int)$seg[1]);
        exit();
    }
    if ($_SERVER['REQUEST_METHOD'] === 'POST')                                              { Auth::requireOwner(); $sc->add();               exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1]))                          { Auth::requireOwner(); $sc->remove((int)$seg[1]); exit(); }
}

// Vendor Profile Routes (owner payout settings)
if (isset($seg[0]) && $seg[0] === 'vendor') {
    require_once __DIR__ . '/src/Controllers/VendorController.php';
    $vc = new VendorController();
    if (isset($seg[1]) && $seg[1] === 'profile' && $_SERVER['REQUEST_METHOD'] === 'GET')  { $vc->profile(); exit(); }
    if (isset($seg[1]) && $seg[1] === 'profile' && $_SERVER['REQUEST_METHOD'] === 'POST') { $vc->save();    exit(); }
}

// Admin Routes
if (isset($seg[0]) && $seg[0] === 'admin') {
    // GET /admin/user-reports — players reported from chat
    if (($seg[1] ?? '') === 'user-reports' && !isset($seg[2]) && $_SERVER['REQUEST_METHOD'] === 'GET') {
        require_once __DIR__ . '/src/Controllers/UserBlockController.php';
        (new UserBlockController())->adminIndex(); exit();
    }
    require_once __DIR__ . '/src/Controllers/PlacesController.php';
    $pc = new PlacesController();
    // GET /admin/demand
    if (isset($seg[1]) && $seg[1] === 'demand' && $_SERVER['REQUEST_METHOD'] === 'GET') {
        Auth::requireAdmin(); $pc->adminDemand(); exit();
    }
    // GET /admin/prefetch-tamilnadu
    if (isset($seg[1]) && $seg[1] === 'prefetch-tamilnadu' && $_SERVER['REQUEST_METHOD'] === 'GET') {
        Auth::requireAdmin(); $pc->prefetchTamilnadu(); exit();
    }
    // PUT /admin/places/:id/contact
    if (isset($seg[1]) && $seg[1] === 'places' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'contact' && $_SERVER['REQUEST_METHOD'] === 'PUT') {
        Auth::requireAdmin(); $pc->adminContact((int)$seg[2]); exit();
    }
    // GET /admin/users
    if (isset($seg[1]) && $seg[1] === 'users' && $_SERVER['REQUEST_METHOD'] === 'GET' && !isset($seg[2])) {
        Auth::requireAdmin();
        $db     = Database::getConnection();
        $search = $_GET['search'] ?? '';
        if ($search) {
            // Name-only members from a ledger import are venue records, not accounts: left out.
            $stmt = $db->prepare("SELECT id, name, phone, role, avatar_url, created_at FROM users WHERE placeholder_court_id IS NULL AND (name LIKE ? OR phone LIKE ?) ORDER BY created_at DESC LIMIT 200");
            $stmt->execute(["%$search%", "%$search%"]);
        } else {
            $stmt = $db->prepare("SELECT id, name, phone, role, avatar_url, created_at FROM users WHERE placeholder_court_id IS NULL ORDER BY created_at DESC LIMIT 200");
            $stmt->execute();
        }
        echo json_encode(['users' => $stmt->fetchAll(PDO::FETCH_ASSOC)]); exit();
    }
    // PUT /admin/users/:id/role  { role: 'user'|'admin' }
    if (isset($seg[1]) && $seg[1] === 'users' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'role' && $_SERVER['REQUEST_METHOD'] === 'PUT') {
        $admin = Auth::requireAdmin();
        $db   = Database::getConnection();
        $data = json_decode(file_get_contents('php://input'));
        $role = $data->role ?? '';
        if (!in_array($role, ['user', 'admin'])) {
            http_response_code(400); echo json_encode(['message' => 'Invalid role. Must be user or admin.']); exit();
        }
        // The same checks and admin log as the dashboard's Admin team page: nobody changes their
        // own access, the last full admin stays, a blocked account gets no access.
        require_once __DIR__ . '/src/AdminUsers.php';
        try {
            AdminUsers::setAccess($db, $admin, (int)$seg[2], $role, []);
        } catch (InvalidArgumentException | DomainException $e) {
            http_response_code($e->getCode() === 404 ? 404 : 400); echo json_encode(['message' => $e->getMessage()]); exit();
        }
        echo json_encode(['message' => 'Role updated', 'role' => $role]); exit();
    }
    // PUT /admin/payouts/:id  { amount, note? }  — record a payout to a court owner
    if (isset($seg[1]) && $seg[1] === 'payouts' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        Auth::requireAdmin();
        $db   = Database::getConnection();
        $data = json_decode(file_get_contents('php://input'));
        $owner_id = (int)($data->owner_id ?? 0);
        $amount   = (float)($data->amount ?? 0);
        $note     = trim($data->note ?? '');
        if (!$owner_id || $amount <= 0) { http_response_code(400); echo json_encode(['message' => 'owner_id and amount required']); exit(); }
        // Ensure payouts table exists
        $db->exec("CREATE TABLE IF NOT EXISTS payouts (
            id INT AUTO_INCREMENT PRIMARY KEY, owner_id INT NOT NULL,
            amount DECIMAL(10,2) NOT NULL, note VARCHAR(255) DEFAULT NULL,
            recorded_by INT NOT NULL, created_at DATETIME DEFAULT CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        $adminUser = Auth::user();
        $db->prepare("INSERT INTO payouts (owner_id, amount, note, recorded_by) VALUES (?,?,?,?)")
           ->execute([$owner_id, $amount, $note ?: null, (int)$adminUser['id']]);
        $payoutId = (int)$db->lastInsertId();
        require_once __DIR__ . '/src/PayoutRequest.php';
        PayoutRequest::settleOpen($db, $owner_id);
        echo json_encode(['message' => 'Payout recorded', 'id' => $payoutId]); exit();
    }
    // GET /admin/config — list all config key-value pairs
    if (isset($seg[1]) && $seg[1] === 'config' && $_SERVER['REQUEST_METHOD'] === 'GET' && !isset($seg[2])) {
        Auth::requireAdmin();
        $db = Database::getConnection();
        $stmt = $db->query("SELECT `key`, `value`, updated_at FROM config ORDER BY `key`");
        echo json_encode(['config' => $stmt->fetchAll(PDO::FETCH_ASSOC)]); exit();
    }
    // PUT /admin/config  { key, value }  — set a config value
    if (isset($seg[1]) && $seg[1] === 'config' && $_SERVER['REQUEST_METHOD'] === 'PUT') {
        Auth::requireAdmin();
        $db   = Database::getConnection();
        $data = json_decode(file_get_contents('php://input'));
        $key  = trim($data->key ?? '');
        $val  = $data->value ?? '';
        if (str_starts_with($key, 'commerce_policy') || $key === 'platform_commission_pct') {
            http_response_code(422); echo json_encode(['message' => 'Use Commercial Settings to change this policy']); exit();
        }
        if (!$key) { http_response_code(400); echo json_encode(['message' => 'key is required']); exit(); }
        $db->prepare("INSERT INTO config (`key`, `value`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)")
           ->execute([$key, $val]);
        echo json_encode(['message' => 'Config saved', 'key' => $key]); exit();
    }
    // DELETE /admin/config/:key — delete a config entry
    if (isset($seg[1]) && $seg[1] === 'config' && isset($seg[2]) && $_SERVER['REQUEST_METHOD'] === 'DELETE') {
        Auth::requireAdmin();
        $db = Database::getConnection();
        if (str_starts_with($seg[2], 'commerce_policy') || $seg[2] === 'platform_commission_pct') {
            http_response_code(422); echo json_encode(['message' => 'Commercial policy cannot be deleted here']); exit();
        }
        $db->prepare("DELETE FROM config WHERE `key` = ?")->execute([$seg[2]]);
        echo json_encode(['message' => 'Config deleted']); exit();
    }
    // POST /admin/builds/trigger  { workflow: 'build'|'ios', inputs?: {} }
    if (isset($seg[1]) && $seg[1] === 'builds' && isset($seg[2]) && $seg[2] === 'trigger' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        Auth::requireAdmin();
        $data = json_decode(file_get_contents('php://input'));
        $workflow = $data->workflow ?? 'build';
        $inputs = (array)($data->inputs ?? []);
        $repo = $_ENV['GITHUB_REPO'] ?? 'Astra-Techno/playbook';
        $branch = $_ENV['GITHUB_BRANCH'] ?? 'main';
        $token = $_ENV['GITHUB_TOKEN'] ?? '';
        if (!$token) { http_response_code(400); echo json_encode(['message' => 'GITHUB_TOKEN not configured in .env']); exit(); }
        $workflowFiles = ['ios' => 'ios.yml', 'agents' => 'agents.yml', 'build' => 'build.yml'];
        $workflowFile = $workflowFiles[$workflow] ?? 'build.yml';
        $url = "https://api.github.com/repos/{$repo}/actions/workflows/{$workflowFile}/dispatches";
        $body = json_encode(['ref' => $branch, 'inputs' => (object)$inputs]);
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_POST => true,
            CURLOPT_POSTFIELDS => $body,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_HTTPHEADER => [
                'Accept: application/vnd.github.v3+json',
                "Authorization: Bearer {$token}",
                'Content-Type: application/json',
                'User-Agent: KoCourt-Admin/1.0',
            ],
        ]);
        $response = curl_exec($ch);
        $httpCode = curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);
        if ($httpCode === 204) {
            echo json_encode(['message' => "Workflow {$workflowFile} triggered", 'workflow' => $workflowFile]); exit();
        }
        http_response_code($httpCode ?: 500);
        echo json_encode(['message' => 'GitHub API error', 'status' => $httpCode, 'response' => json_decode($response)]); exit();
    }
    // GET /admin/builds/status — get recent workflow runs
    if (isset($seg[1]) && $seg[1] === 'builds' && isset($seg[2]) && $seg[2] === 'status' && $_SERVER['REQUEST_METHOD'] === 'GET') {
        Auth::requireAdmin();
        $repo = $_ENV['GITHUB_REPO'] ?? 'Astra-Techno/playbook';
        $token = $_ENV['GITHUB_TOKEN'] ?? '';
        if (!$token) { http_response_code(400); echo json_encode(['message' => 'GITHUB_TOKEN not configured']); exit(); }
        $workflow = $_GET['workflow'] ?? '';
        $url = "https://api.github.com/repos/{$repo}/actions/runs?per_page=5";
        if ($workflow) $url .= "&event=workflow_dispatch";
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_HTTPHEADER => [
                'Accept: application/vnd.github.v3+json',
                "Authorization: Bearer {$token}",
                'User-Agent: KoCourt-Admin/1.0',
            ],
        ]);
        $response = curl_exec($ch);
        curl_close($ch);
        $data = json_decode($response, true);
        $runs = array_map(function($r) {
            return [
                'id' => $r['id'],
                'name' => $r['name'],
                'status' => $r['status'],
                'conclusion' => $r['conclusion'],
                'created_at' => $r['created_at'],
                'updated_at' => $r['updated_at'],
                'html_url' => $r['html_url'],
                'event' => $r['event'],
            ];
        }, $data['workflow_runs'] ?? []);
        echo json_encode(['runs' => $runs]); exit();
    }
    // POST /admin/test-results — store agent test results (no auth — called from CI)
    if (isset($seg[1]) && $seg[1] === 'test-results' && $_SERVER['REQUEST_METHOD'] === 'POST') {
        $db = Database::getConnection();
        $db->exec("CREATE TABLE IF NOT EXISTS test_results (
            id INT AUTO_INCREMENT PRIMARY KEY,
            passed INT DEFAULT 0,
            failed INT DEFAULT 0,
            total INT DEFAULT 0,
            summary TEXT,
            run_url VARCHAR(500),
            trigger_type VARCHAR(50),
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        )");
        $input = json_decode(file_get_contents('php://input'), true) ?: [];
        // Anyone can call this, and the admin page links run_url: keep only a GitHub
        // Actions run link (never javascript: or another site) and bounded text.
        $runUrl = (string)($input['run_url'] ?? '');
        if (!preg_match('#^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/actions/runs/\d+$#', $runUrl)) $runUrl = '';
        $trigger = in_array($input['trigger'] ?? '', ['schedule', 'workflow_dispatch', 'push', 'manual'], true) ? $input['trigger'] : 'manual';
        $count = fn($v) => max(0, min(100000, (int)$v));
        $stmt = $db->prepare("INSERT INTO test_results (passed, failed, total, summary, run_url, trigger_type) VALUES (?, ?, ?, ?, ?, ?)");
        $stmt->execute([
            $count($input['passed'] ?? 0),
            $count($input['failed'] ?? 0),
            $count($input['total'] ?? 0),
            mb_substr((string)($input['summary'] ?? ''), 0, 300),
            $runUrl,
            $trigger,
        ]);
        // Keep only last 100 results
        $db->exec("DELETE FROM test_results WHERE id NOT IN (SELECT id FROM (SELECT id FROM test_results ORDER BY id DESC LIMIT 100) t)");
        echo json_encode(['status' => 'ok']); exit();
    }

    // GET /admin/test-results — get recent test results
    if (isset($seg[1]) && $seg[1] === 'test-results' && $_SERVER['REQUEST_METHOD'] === 'GET') {
        Auth::requireAdmin();
        $db = Database::getConnection();
        try {
            $stmt = $db->query("SELECT * FROM test_results ORDER BY id DESC LIMIT 20");
            echo json_encode(['results' => $stmt->fetchAll(PDO::FETCH_ASSOC)]); exit();
        } catch (PDOException $e) {
            echo json_encode(['results' => []]); exit();
        }
    }

    http_response_code(404); echo json_encode(['message' => 'Admin endpoint not found']); exit();
}

// User Notifications — GET /user-notifications
if (isset($seg[0]) && $seg[0] === 'user-notifications') {
    $authUser = Auth::require();
    $uid      = (int)$authUser['id']; // always from token
    $db = Database::getConnection();
    // Ensure table exists
    $db->exec("
        CREATE TABLE IF NOT EXISTS user_notifications (
            id INT AUTO_INCREMENT PRIMARY KEY,
            user_id INT NOT NULL, type VARCHAR(50) NOT NULL,
            title VARCHAR(255) NOT NULL, body TEXT, court_id INT DEFAULT NULL,
            read_at DATETIME DEFAULT NULL, created_at DATETIME DEFAULT CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ");

    if ($_SERVER['REQUEST_METHOD'] === 'GET') {
        $stmt = $db->prepare(
            "SELECT n.*, c.name AS court_name FROM user_notifications n
             LEFT JOIN courts c ON c.id = n.court_id
             WHERE n.user_id = ? ORDER BY n.created_at DESC LIMIT 20"
        );
        $stmt->execute([$uid]);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
        echo json_encode(['notifications' => $rows]);
        exit();
    }

    // PUT /user-notifications/:id/read
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'read') {
        // Only mark your own notifications as read
        $db->prepare("UPDATE user_notifications SET read_at = NOW() WHERE id = ? AND user_id = ?")->execute([(int)$seg[1], $uid]);
        echo json_encode(['success' => true]);
        exit();
    }
    exit();
}

// Tag Search — GET /tag-search?q=&type=users|courts|all
if (isset($seg[0]) && $seg[0] === 'tag-search' && $_SERVER['REQUEST_METHOD'] === 'GET') {
    $q    = '%' . trim($_GET['q'] ?? '') . '%';
    $type = $_GET['type'] ?? 'all';
    $db   = Database::getConnection();
    $out  = [];
    if ($type === 'users' || $type === 'all') {
        $s = $db->prepare("SELECT id, name, avatar_url, 'user' AS kind FROM users WHERE name LIKE ? AND placeholder_court_id IS NULL LIMIT 6");
        $s->execute([$q]);
        $out = array_merge($out, $s->fetchAll(PDO::FETCH_ASSOC));
    }
    if ($type === 'courts' || $type === 'all') {
        require_once __DIR__ . '/src/VenuePublicationPolicy.php';
        $s = $db->prepare("SELECT c.id, c.name, c.type AS subtype, c.image_url, 'court' AS kind FROM courts c WHERE c.name LIKE ? AND " . VenuePublicationPolicy::visibleSql('c') . " LIMIT 6");
        $s->execute([$q]);
        $out = array_merge($out, $s->fetchAll(PDO::FETCH_ASSOC));
    }
    echo json_encode(['results' => $out]);
    exit();
}

// ── Court Regulars  GET /courts/:id/regulars?exclude_user=X ──────────────────
if (isset($seg[0]) && $seg[0] === 'courts' && isset($seg[1]) && isset($seg[2]) && $seg[2] === 'regulars' && $_SERVER['REQUEST_METHOD'] === 'GET') {
    require_once __DIR__ . '/src/CustomerDirectory.php';
    $court_id    = (int)$seg[1];
    $exclude_uid = (int)($_GET['exclude_user'] ?? 0);
    $db   = Database::getConnection();
    $stmt = $db->prepare(
        "SELECT u.id, u.name, u.avatar_url, COUNT(b.id) AS booking_count
         FROM bookings b
         JOIN users u ON u.id = b.user_id
         WHERE b.court_id = ? AND b.status = 'confirmed'
           AND b.user_id != ?
           AND b.start_time >= DATE_SUB(NOW(), INTERVAL 90 DAY)
         GROUP BY u.id
         ORDER BY booking_count DESC
         LIMIT 12"
    );
    $stmt->execute([$court_id, $exclude_uid]);
    $players = array_map([CustomerDirectory::class, 'regular'], $stmt->fetchAll(PDO::FETCH_ASSOC));
    echo json_encode(['players' => $players]);
    exit();
}

// ── User search by phone  GET /users/search?phone=X ──────────────────────────
if (isset($seg[0]) && $seg[0] === 'users' && isset($seg[1]) && $seg[1] === 'search' && $_SERVER['REQUEST_METHOD'] === 'GET') {
    // Signed-in only, and tolerant of +91 / spaces / leading 0 like the staff lookup.
    Auth::require();
    require_once __DIR__ . '/src/AccountLookup.php';
    $phone = trim($_GET['phone'] ?? '');
    if (!$phone) { echo json_encode(['user' => null]); exit(); }
    $user = AccountLookup::byPhone(Database::getConnection(), $phone);
    echo json_encode(['user' => $user]);
    exit();
}

// ── Your crew  GET /players/crew ──────────────────────────────────────────────
// People you played with in the last 180 days (names and avatars only) and a
// rebook suggestion for your latest game with a squad. Only your own games count.
if (isset($seg[0]) && $seg[0] === 'players' && ($seg[1] ?? '') === 'crew' && !isset($seg[2]) && $_SERVER['REQUEST_METHOD'] === 'GET') {
    $authUser = Auth::require();
    $me = (int)$authUser['id'];
    require_once __DIR__ . '/src/PlayerCrew.php';
    $db = Database::getConnection();
    $now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
    try {
        $since = (new DateTimeImmutable($now))->modify('-180 days')->format('Y-m-d H:i:s');
        [$bookings, $playersByBooking, $people] = PlayerCrew::load($db, $me, $since);
        echo json_encode(PlayerCrew::build($bookings, $playersByBooking, $people, $me, $now));
    } catch (PDOException $e) {
        // booking_players is created on first squad add; before that nobody has a crew.
        echo json_encode(['mates' => [], 'rebook' => null]);
    }
    exit();
}

// ── Player card stats  GET /players/stats ─────────────────────────────────────
// This year: bookings of every kind and the places they were at, reviews written; plus the
// sports numbers (hours, games, show-up rate, squad mates, top sports) for the Play pages.
if (isset($seg[0]) && $seg[0] === 'players' && ($seg[1] ?? '') === 'stats' && !isset($seg[2]) && $_SERVER['REQUEST_METHOD'] === 'GET') {
    $authUser = Auth::require();
    $me = (int)$authUser['id'];
    require_once __DIR__ . '/src/PlayerCrew.php';
    require_once __DIR__ . '/src/PlayerStats.php';
    $db = Database::getConnection();
    $now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
    $since = substr($now, 0, 4) . '-01-01 00:00:00';
    try {
        [$bookings, $playersByBooking, $people] = PlayerCrew::load($db, $me, $since);
    } catch (PDOException $e) {
        $bookings = []; $playersByBooking = []; $people = []; // no squads table yet
    }
    $stats = PlayerStats::compute($bookings, $now);
    $stats['squad_mates'] = count(PlayerCrew::build($bookings, $playersByBooking, $people, $me, $now)['mates']);
    try {
        $r = $db->prepare('SELECT COUNT(*) FROM reviews WHERE user_id = ?');
        $r->execute([$me]);
        $stats['reviews'] = (int)$r->fetchColumn();
    } catch (PDOException $e) {
        $stats['reviews'] = 0;
    }
    $stats['since'] = substr($since, 0, 10);
    echo json_encode($stats);
    exit();
}

// ── Booking Players  POST/GET /booking-players ────────────────────────────────
if (isset($seg[0]) && $seg[0] === 'booking-players') {
    $db = Database::getConnection();
    // Auto-create table
    $db->exec("CREATE TABLE IF NOT EXISTS booking_players (
        id            INT AUTO_INCREMENT PRIMARY KEY,
        booking_id    INT NOT NULL,
        user_id       INT NOT NULL,
        invited_by    INT NOT NULL,
        created_at    DATETIME DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY uniq_bp (booking_id, user_id),
        FOREIGN KEY (booking_id) REFERENCES bookings(id) ON DELETE CASCADE,
        FOREIGN KEY (user_id)    REFERENCES users(id)    ON DELETE CASCADE,
        FOREIGN KEY (invited_by) REFERENCES users(id)    ON DELETE CASCADE
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci");

    require_once __DIR__ . '/src/BookingSquad.php';
    // Split pay (track who owes): the booker marks who paid them back.
    if (!$db->query("SHOW COLUMNS FROM booking_players LIKE 'paid'")->fetch()) {
        $db->exec('ALTER TABLE booking_players ADD COLUMN paid TINYINT(1) NOT NULL DEFAULT 0');
    }

    // PUT /booking-players/paid  { booking_id, user_id, paid }   — booker only
    // POST /booking-players/remind  { booking_id, user_id }      — booker only, once a day per player
    if (in_array($seg[1] ?? '', ['paid', 'remind'], true)) {
        $authUser = Auth::require();
        $uid  = (int)$authUser['id'];
        $body = json_decode(file_get_contents('php://input'), true) ?? [];
        $bid  = (int)($body['booking_id'] ?? 0);
        $pid  = (int)($body['user_id'] ?? 0);
        $squadBooking = BookingSquad::booking($db, $bid);
        if (!$squadBooking) { http_response_code(404); echo json_encode(['message' => 'Booking not found']); exit(); }
        if (!BookingSquad::canInvite($squadBooking, $uid, (string)$authUser['role'])) {
            http_response_code(403); echo json_encode(['message' => 'Only the person who booked can do this']); exit();
        }
        $member = $db->prepare('SELECT paid FROM booking_players WHERE booking_id = ? AND user_id = ?');
        $member->execute([$bid, $pid]);
        $row = $member->fetch(PDO::FETCH_ASSOC);
        if (!$row) { http_response_code(404); echo json_encode(['message' => 'Not in this squad']); exit(); }

        if ($seg[1] === 'paid' && $_SERVER['REQUEST_METHOD'] === 'PUT') {
            $paid = !empty($body['paid']) ? 1 : 0;
            $db->prepare('UPDATE booking_players SET paid = ? WHERE booking_id = ? AND user_id = ?')->execute([$paid, $bid, $pid]);
            echo json_encode(['paid' => (bool)$paid]);
            exit();
        }
        if ($seg[1] === 'remind' && $_SERVER['REQUEST_METHOD'] === 'POST') {
            if ((int)$row['paid'] === 1) { http_response_code(409); echo json_encode(['message' => 'Already marked paid']); exit(); }
            $info = $db->prepare('SELECT b.start_time, b.total_price, c.id AS court_id, c.name AS court_name, u.name AS booker_name,
                                         (SELECT COUNT(*) FROM booking_players bp WHERE bp.booking_id = b.id) AS squad
                                  FROM bookings b JOIN courts c ON c.id = b.court_id JOIN users u ON u.id = b.user_id WHERE b.id = ?');
            $info->execute([$bid]);
            $g = $info->fetch(PDO::FETCH_ASSOC);
            $msg = BookingSquad::reminder((string)$g['booker_name'], (string)$g['court_name'], (string)$g['start_time'], BookingSquad::share((float)$g['total_price'], (int)$g['squad']));
            $today = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d');
            // One reminder per player per day.
            require_once __DIR__ . '/src/Notify.php';
            $sent = Notify::once($db, $pid, 'squad_payment', $msg['title'], $msg['body'], (int)$g['court_id'], "owe:$bid:$today", ['booking_id' => (string)$bid]);
            echo json_encode(['sent' => $sent, 'message' => $sent ? 'Reminder sent' : 'Already reminded today']);
            exit();
        }
        http_response_code(405); echo json_encode(['message' => 'Method not allowed']); exit();
    }

    // GET /booking-players?booking_id=X
    if ($_SERVER['REQUEST_METHOD'] === 'GET') {
        $authUser = Auth::require();
        $uid  = (int)$authUser['id'];
        $bid  = (int)($_GET['booking_id'] ?? 0);
        $squadBooking = BookingSquad::booking($db, $bid);
        if (!$squadBooking) { http_response_code(404); echo json_encode(['message' => 'Booking not found']); exit(); }
        $isPlayer = $db->prepare('SELECT 1 FROM booking_players WHERE booking_id = ? AND user_id = ?');
        $isPlayer->execute([$bid, $uid]);
        $isStaff = $db->prepare('SELECT 1 FROM court_staff WHERE court_id = ? AND user_id = ?');
        $isStaff->execute([(int)$squadBooking['court_id'], $uid]);
        if (!BookingSquad::canView($squadBooking, $uid, (string)$authUser['role'], (bool)$isPlayer->fetchColumn(), (bool)$isStaff->fetchColumn())) {
            http_response_code(403); echo json_encode(['message' => 'Not your booking']); exit();
        }
        // No phone numbers: squad mates see names only.
        $stmt = $db->prepare(
            "SELECT u.id, u.name, u.avatar_url, bp.paid
             FROM booking_players bp JOIN users u ON u.id = bp.user_id
             WHERE bp.booking_id = ?"
        );
        $stmt->execute([$bid]);
        $players = $stmt->fetchAll(PDO::FETCH_ASSOC);
        // Who has paid the booker back is between the booker and each player.
        $isBooker = (int)$squadBooking['user_id'] === $uid;
        foreach ($players as &$p) {
            $p['paid'] = (bool)$p['paid'];
            if (!$isBooker && (int)$p['id'] !== $uid) unset($p['paid']);
        }
        unset($p);
        // Open spots posted to Matches from this pass (match_requests.booking_id), if any.
        $openMatch = null;
        try {
            require_once __DIR__ . '/src/MatchRoster.php';
            $m = $db->prepare("SELECT mr.id, mr.players_needed, mr.status, (SELECT COUNT(*) FROM match_participants mp WHERE mp.match_id = mr.id) AS participants
                               FROM match_requests mr WHERE mr.booking_id = ? AND mr.status IN ('open','full') ORDER BY mr.id DESC LIMIT 1");
            $m->execute([$bid]);
            if ($row = $m->fetch(PDO::FETCH_ASSOC)) {
                $openMatch = ['id' => (int)$row['id'], 'players_needed' => (int)$row['players_needed'], 'status' => $row['status'],
                              'spots_left' => MatchRoster::spotsLeft((int)$row['players_needed'], (int)$row['participants'])];
            }
        } catch (PDOException $e) {
            // match tables or booking_id not created yet: no open spots.
        }
        echo json_encode(['players' => $players, 'open_match' => $openMatch]);
        exit();
    }

    // POST /booking-players  { booking_id, user_ids:[] }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        $authUser   = Auth::require();
        $invited_by = (int)$authUser['id']; // always from token
        $body       = json_decode(file_get_contents('php://input'), true) ?? [];
        $booking_id = (int)($body['booking_id'] ?? 0);
        $user_ids   = array_filter(array_map('intval', $body['user_ids'] ?? []));

        if (!$booking_id || empty($user_ids)) {
            http_response_code(400); echo json_encode(['message' => 'booking_id and user_ids required']); exit();
        }
        $squadBooking = BookingSquad::booking($db, $booking_id);
        if (!$squadBooking) { http_response_code(404); echo json_encode(['message' => 'Booking not found']); exit(); }
        if (!BookingSquad::canInvite($squadBooking, $invited_by, (string)$authUser['role'])) {
            http_response_code(403); echo json_encode(['message' => 'Only the person who booked can add players']); exit();
        }

        // Fetch booking + court info for notification body
        $bStmt = $db->prepare(
            "SELECT b.start_time, c.name AS court_name, c.id AS court_id, u.name AS inviter_name
             FROM bookings b
             JOIN courts c ON c.id = b.court_id
             JOIN users  u ON u.id = ?
             WHERE b.id = ? LIMIT 1"
        );
        $bStmt->execute([$invited_by, $booking_id]);
        $info = $bStmt->fetch(PDO::FETCH_ASSOC);
        if (!$info) { http_response_code(404); echo json_encode(['message' => 'Booking not found']); exit(); }

        $dt    = new DateTime($info['start_time']);
        $date  = $dt->format('D, d M');
        $time  = $dt->format('h:i A');
        $title = $info['inviter_name'] . ' added you to a game!';
        $body_text = 'Join the session at ' . $info['court_name'] . ' on ' . $date . ' at ' . $time;

        $ins  = $db->prepare("INSERT IGNORE INTO booking_players (booking_id, user_id, invited_by) VALUES (?,?,?)");
        require_once __DIR__ . '/src/Notify.php';
        $added = 0;
        foreach ($user_ids as $uid) {
            if ($uid === $invited_by) continue;   // don't add yourself
            $ins->execute([$booking_id, $uid, $invited_by]);
            if ($ins->rowCount()) {
                // booking_id lets the list row open the game's pass, like the push does.
                Notify::row($db, $uid, 'booking_invite', $title, $body_text, $info['court_id'] ? (int)$info['court_id'] : null, ['booking_id' => $booking_id]);
                Push::sendToUser($uid, $title, $body_text,
                    ['type' => 'booking_invite', 'booking_id' => (string)$booking_id]);
                $added++;
            }
        }
        echo json_encode(['added' => $added]);
        exit();
    }
    exit();
}

// Court Photos Routes
if (isset($seg[0]) && $seg[0] === 'court-photos') {
    require_once __DIR__ . '/src/Controllers/CourtPhotoController.php';
    $photoCtrl = new CourtPhotoController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET')    { $photoCtrl->index();           exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST')   { Auth::require(); $photoCtrl->create();          exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1])) { Auth::require(); $photoCtrl->delete((int)$seg[1]); exit(); }
}

// Slot Chat Routes (group messaging for same-slot players)
if (isset($seg[0]) && $seg[0] === 'slot-chat') {
    require_once __DIR__ . '/src/Controllers/SlotChatController.php';
    $slotChat = new SlotChatController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'messages')   { $slotChat->messages();  exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'members')    { $slotChat->members();   exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'my-groups')  { $slotChat->myGroups();  exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'messages')  { $slotChat->send();      exit(); }
}

// Chat Routes (WhatsApp-style groups + DMs)
if (isset($seg[0]) && $seg[0] === 'chat') {
    require_once __DIR__ . '/src/Controllers/ChatGroupController.php';
    require_once __DIR__ . '/src/Controllers/ChatMessageController.php';
    $chatGrp = new ChatGroupController();
    $chatMsg = new ChatMessageController();

    // Block, unblock and report another player.
    if (($seg[1] ?? '') === 'blocks' || ($seg[1] ?? '') === 'reports') {
        require_once __DIR__ . '/src/Controllers/UserBlockController.php';
        $blocks = new UserBlockController();
        $method = $_SERVER['REQUEST_METHOD'];
        if ($seg[1] === 'blocks' && !isset($seg[2]) && $method === 'GET') { $blocks->index(); exit(); }
        if ($seg[1] === 'blocks' && !isset($seg[2]) && $method === 'POST') { $blocks->block(); exit(); }
        if ($seg[1] === 'blocks' && isset($seg[2]) && !isset($seg[3]) && $method === 'DELETE') { $blocks->unblock((int)$seg[2]); exit(); }
        if ($seg[1] === 'reports' && !isset($seg[2]) && $method === 'POST') { $blocks->report(); exit(); }
    }
    // GET /chat/groups — list user's groups
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'groups' && !isset($seg[2])) {
        $chatGrp->index(); exit();
    }
    // POST /chat/groups — create group/DM
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'groups' && !isset($seg[2])) {
        $chatGrp->create(); exit();
    }
    // GET /chat/groups/:id — group detail + members
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && !isset($seg[3])) {
        $chatGrp->show((int)$seg[2]); exit();
    }
    // PUT /chat/groups/:id — update group info
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && !isset($seg[3])) {
        $chatGrp->update((int)$seg[2]); exit();
    }
    // DELETE /chat/groups/:id — delete group
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && !isset($seg[3])) {
        $chatGrp->delete((int)$seg[2]); exit();
    }
    // POST /chat/groups/:id/members — add members
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'members') {
        $chatGrp->addMembers((int)$seg[2]); exit();
    }
    // DELETE /chat/groups/:id/members/:userId — remove member / leave
    if ($_SERVER['REQUEST_METHOD'] === 'DELETE' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'members' && isset($seg[4])) {
        $chatGrp->removeMember((int)$seg[2], (int)$seg[4]); exit();
    }
    // PUT /chat/groups/:id/mute — toggle mute
    if ($_SERVER['REQUEST_METHOD'] === 'PUT' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'mute') {
        $chatGrp->toggleMute((int)$seg[2]); exit();
    }
    // GET /chat/groups/:id/messages — list messages
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'messages') {
        $chatMsg->index((int)$seg[2]); exit();
    }
    // POST /chat/groups/:id/messages — send message
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'messages') {
        $chatMsg->create((int)$seg[2]); exit();
    }
    // POST /chat/groups/:id/read — mark read
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'read') {
        $chatMsg->markRead((int)$seg[2]); exit();
    }
    // GET /chat/groups/:id/read-status — read receipts
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'groups' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'read-status') {
        $chatMsg->readStatus((int)$seg[2]); exit();
    }
    // POST /chat/messages/:id/reactions — toggle reaction
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($seg[1]) && $seg[1] === 'messages' && isset($seg[2]) && isset($seg[3]) && $seg[3] === 'reactions') {
        $chatMsg->toggleReaction((int)$seg[2]); exit();
    }
    // GET /chat/unread-count — total unread across all groups
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'unread-count') {
        $chatMsg->totalUnread(); exit();
    }
    // GET /chat/users/search?q= — search users for member picker
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'users' && isset($seg[2]) && $seg[2] === 'search') {
        $chatGrp->searchUsers(); exit();
    }
    // GET /chat/can-message/:userId — check if current user can message target user
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'can-message' && isset($seg[2])) {
        $chatGrp->canMessage((int)$seg[2]); exit();
    }
}

// Legacy Messages Routes
if (isset($seg[0]) && $seg[0] === 'messages') {
    require_once __DIR__ . '/src/Controllers/MessageController.php';
    $msgCtrl = new MessageController();
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'threads')      { Auth::require(); $msgCtrl->threads();     exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET' && isset($seg[1]) && $seg[1] === 'unread-count') { Auth::require(); $msgCtrl->unreadCount(); exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'GET')  { Auth::require(); $msgCtrl->index();  exit(); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') { Auth::require(); $msgCtrl->create(); exit(); }
}

// Anything unmatched is a 404, so a wrong path never looks like success to the apps.
if ($seg) {
    http_response_code(404);
    echo json_encode(["message" => "Not found"]);
    exit();
}
echo json_encode(["message" => "Welcome to Playbook API"]);
