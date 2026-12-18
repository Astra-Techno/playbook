<?php
// Builds a throwaway test database: schema, SQL migrations, seed data, and the
// accounts the Maestro flows and E2E suites log in with (demo OTP 1234).
// Reads DB_* from backend/.env. Refuses to touch a database not named *test*
// unless ALLOW_ANY_DB=1, so it cannot be pointed at production by accident.
$backend = realpath(__DIR__ . '/../../backend');
require_once $backend . '/config/database.php';

$dbName = getenv('DB_NAME') ?: '';
if (stripos($dbName, 'test') === false && getenv('ALLOW_ANY_DB') !== '1') {
    fwrite(STDERR, "Refusing: DB_NAME '$dbName' does not contain 'test'.\n");
    exit(1);
}
$db = Database::getConnection(); // runs config/database.php migrate()

// The SQL files deploy.php applies on the live server.
$harmless = [1050, 1060, 1061, 1091];
$files = glob($backend . '/migrations/*.sql');
sort($files);
foreach ($files as $file) {
    $sql = preg_replace('/--[^\n]*/', '', file_get_contents($file));
    foreach (array_filter(array_map('trim', explode(';', $sql))) as $statement) {
        try { $db->exec($statement); }
        catch (PDOException $e) {
            $code = (int)($e->errorInfo[1] ?? 0);
            if (!in_array($code, $harmless, true)) echo 'note: ' . basename($file) . ": [$code] " . substr($e->getMessage(), 0, 120) . "\n";
        }
    }
}

ob_start();
require $backend . '/seed.php';
ob_end_clean();

// Venue owner used by maestro/owner and e2e-tests (admin, owns courts 1, 2, 5, 6).
$db->prepare("INSERT IGNORE INTO users (name, phone, role, created_at) VALUES ('Mathavan', '9994439081', 'admin', NOW())")->execute();
$ownerId = (int)$db->query("SELECT id FROM users WHERE phone = '9994439081'")->fetchColumn();
$db->prepare('UPDATE courts SET owner_id = ? WHERE id IN (1, 2, 5, 6)')->execute([$ownerId]);
$db->exec("UPDATE courts SET name = 'HAP Sports Trust' WHERE id = 1");
if (!(int)$db->query('SELECT COUNT(*) FROM sub_courts WHERE court_id = 1')->fetchColumn()) {
    $db->exec("INSERT INTO sub_courts (court_id, name, hourly_rate, sort_order) VALUES (1, 'Court A', 300, 1), (1, 'Court B', 300, 2)");
}

$courts = (int)$db->query('SELECT COUNT(*) FROM courts')->fetchColumn();
$users = (int)$db->query('SELECT COUNT(*) FROM users')->fetchColumn();
echo "Test database ready: $courts courts, $users users, owner #$ownerId.\n";
