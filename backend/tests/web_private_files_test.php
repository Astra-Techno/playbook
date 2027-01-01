<?php

// What the web server refuses: names starting with a dot, code and scripts. Reads the [F] rules
// of both .htaccess files the way mod_rewrite does.

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

/** @return list<string> the patterns a file refuses outright (rules with their own conditions are left out) */
function refusals(string $file): array
{
    $out = [];
    $conditional = false;
    foreach (file($file, FILE_IGNORE_NEW_LINES) as $line) {
        $line = trim($line);
        if (str_starts_with($line, 'RewriteCond')) { $conditional = true; continue; }
        if (!str_starts_with($line, 'RewriteRule')) continue;
        if (!$conditional && preg_match('/^RewriteRule\s+(\S+)\s+-\s+\[([^\]]*)\]/', $line, $m) && in_array('F', explode(',', $m[2]), true)) {
            $out[] = '~' . str_replace('~', '\~', $m[1]) . '~' . (in_array('NC', explode(',', $m[2]), true) ? 'i' : '');
        }
        $conditional = false;
    }
    return $out;
}
$refused = fn(string $file, string $path): bool => (bool)array_filter(refusals($file), fn($p) => preg_match($p, $path) === 1);

$backend = __DIR__ . '/../.htaccess';
foreach (['.env', '.env.example', '.env.bak', '.htaccess', '.git/config', 'uploads/.env', 'config/database.php', 'src/Auth.php', 'migrations/064_admin.sql', 'private/licences/lic.pdf', 'seed.php'] as $path) {
    check($refused($backend, $path), "backend/$path is refused");
}
foreach (['index.php', 'uploads/photo.jpg', 'uploads/venues/a.b.png', 'courts/12', 'auth/send-otp'] as $path) {
    check(!$refused($backend, $path), "backend/$path is served as before");
}
$root = __DIR__ . '/../../.htaccess';
if (is_file($root)) { // the server's own copy of backend/ may stand alone
    foreach (['.env', 'backend/.env', '.git/config', '.htaccess'] as $path) check($refused($root, $path), "/$path is refused");
    foreach (['index.html', 'assets/index-a1.js', 'api/courts', 'backend/uploads/photo.jpg', '.well-known/assetlinks.json', '.well-known/acme-challenge/x'] as $path) {
        check(!$refused($root, $path), "/$path is served as before");
    }
}

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
