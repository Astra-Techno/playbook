<?php
// Router for `php -S` so tests can run the API without Apache/LiteSpeed.
//   php -S 0.0.0.0:8787 e2e-tests/local-server/router.php
// /api/* goes to the backend. With WEB_DIST set (a built frontend/dist), other
// paths serve the Vue app; otherwise they 404.
$backend = realpath(__DIR__ . '/../../backend');
$path = parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH);

if ($path === '/api' || strpos($path, '/api/') === 0) {
    chdir($backend);
    $_SERVER['SCRIPT_NAME'] = '/index.php'; // index.php strips dirname(SCRIPT_NAME) from the path
    require $backend . '/index.php';
    return;
}
if (strpos($path, '/uploads/') === 0) {
    $file = realpath($backend . $path);
    if ($file && strpos($file, $backend . '/uploads/') === 0 && is_file($file)) {
        header('Content-Type: ' . mime_content_type($file));
        readfile($file);
        return;
    }
}
$dist = getenv('WEB_DIST') ? realpath(getenv('WEB_DIST')) : false;
if (!$dist) { http_response_code(404); echo 'Not found'; return; }
$file = realpath($dist . $path);
if ($file && strpos($file, $dist) === 0 && is_file($file)) {
    $types = ['js' => 'application/javascript', 'css' => 'text/css', 'svg' => 'image/svg+xml', 'json' => 'application/json', 'webmanifest' => 'application/manifest+json', 'woff2' => 'font/woff2', 'html' => 'text/html'];
    header('Content-Type: ' . ($types[pathinfo($file, PATHINFO_EXTENSION)] ?? mime_content_type($file)));
    readfile($file);
    return;
}
header('Content-Type: text/html');
readfile($dist . '/index.html');
