<?php

// BUG-020: the venue lock against a real MySQL server, with two connections.
// Runs when KOCOURT_TEST_MYSQL_HOST is set (CI starts MySQL); skips otherwise.
// Never point it at the live database: it creates and drops one probe table.
require_once __DIR__ . '/../src/SlotLock.php';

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

$host = getenv('KOCOURT_TEST_MYSQL_HOST');
if (!$host) {
    echo "skipped: set KOCOURT_TEST_MYSQL_HOST (and _PORT, _USER, _PASS, _DB) to run the MySQL lock test\n";
    exit(0);
}
$dsn = 'mysql:host=' . $host . ';port=' . (getenv('KOCOURT_TEST_MYSQL_PORT') ?: '3306') . ';dbname=' . (getenv('KOCOURT_TEST_MYSQL_DB') ?: 'kocourt_test') . ';charset=utf8mb4';
$connect = fn () => new PDO($dsn, getenv('KOCOURT_TEST_MYSQL_USER') ?: 'root', (string)getenv('KOCOURT_TEST_MYSQL_PASS'), [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);

$a = $connect();
$b = $connect();
$court = 900000 + random_int(1, 99999); // never a real venue id in a shared test database
$a->exec('CREATE TABLE IF NOT EXISTS slot_lock_probe (id INT AUTO_INCREMENT PRIMARY KEY, court_id INT NOT NULL) ENGINE=InnoDB');
$a->prepare('DELETE FROM slot_lock_probe WHERE court_id = ?')->execute([$court]);
$count = function (PDO $db) use ($court): int {
    $stmt = $db->prepare('SELECT COUNT(*) FROM slot_lock_probe WHERE court_id = ?');
    $stmt->execute([$court]);
    return (int)$stmt->fetchColumn();
};

try {
    // Contention
    check(SlotLock::hold($a, $court, 0), 'the first connection takes the venue lock');
    check(!SlotLock::hold($b, $court, 0), 'a second connection cannot take it while it is held');
    check(SlotLock::hold($b, $court + 1, 0), 'another venue has its own lock');
    SlotLock::release($b, $court + 1);

    // Why the lock must be held until commit (BUG-002)
    $a->beginTransaction();
    $a->prepare('INSERT INTO slot_lock_probe (court_id) VALUES (?)')->execute([$court]);
    check($count($b) === 0, 'an uncommitted booking is invisible to the other connection');
    check(!SlotLock::hold($b, $court, 0), 'so the other connection must still be kept out before commit');
    $a->commit();
    SlotLock::release($a, $court);
    check(SlotLock::hold($b, $court, 2), 'after commit and release the other connection gets the lock');
    check($count($b) === 1, 'and sees the committed booking');
    SlotLock::release($b, $court);

    // Rollback keeps the lock until it is released, and leaves nothing behind
    check(SlotLock::hold($a, $court, 0), 'the lock can be taken again');
    $a->beginTransaction();
    $a->prepare('INSERT INTO slot_lock_probe (court_id) VALUES (?)')->execute([$court]);
    $a->rollBack();
    check(!SlotLock::hold($b, $court, 0), 'a rollback does not release the venue lock');
    SlotLock::release($a, $court);
    check(SlotLock::hold($b, $court, 2), 'releasing after the rollback lets the other connection in');
    check($count($b) === 1, 'the rolled-back booking was never saved');
    SlotLock::release($b, $court);

    // A dropped connection frees the lock
    check(SlotLock::hold($a, $court, 0), 'the lock is held before the connection drops');
    $a = null;
    check(SlotLock::hold($b, $court, 5), 'a closed connection releases its lock');
    SlotLock::release($b, $court);
} finally {
    $b->prepare('DELETE FROM slot_lock_probe WHERE court_id = ?')->execute([$court]);
    if (!(int)$b->query('SELECT COUNT(*) FROM slot_lock_probe')->fetchColumn()) $b->exec('DROP TABLE slot_lock_probe');
}

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
