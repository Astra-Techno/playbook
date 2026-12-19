<?php

require_once __DIR__ . '/../CoachingSession.php';
require_once __DIR__ . '/../Notify.php';
require_once __DIR__ . '/../StaffAccess.php';
require_once __DIR__ . '/../SlotLock.php';
require_once __DIR__ . '/../VenuePublicationPolicy.php';

class CoachingController
{
    public function index(int $courtId): void
    {
        $authUser = Auth::require();
        $db = Database::getConnection();
        $this->ensure($db);
        if (!$this->owns($db, $courtId, $authUser)) {
            return;
        }
        $stmt = $db->prepare('
            SELECT id, title, instructor_name, capacity, start_time, end_time, status, sub_court_id, fee
            FROM coaching_sessions
            WHERE court_id = ?
            ORDER BY start_time DESC
            LIMIT 50
        ');
        $stmt->execute([$courtId]);
        $sessions = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $ids = array_map(static fn ($row) => (int)$row['id'], $sessions);
        $enrolled = [];
        if ($ids) {
            $in = implode(',', $ids);
            $players = $db->query("
                SELECT id, session_id, display_name, user_id, state, attendance, fee_amount, paid_method
                FROM coaching_enrollments
                WHERE session_id IN ($in)
                ORDER BY id
            ");
            foreach ($players->fetchAll(PDO::FETCH_ASSOC) as $player) {
                $enrolled[(int)$player['session_id']][] = [
                    'id' => (int)$player['id'],
                    'display_name' => (string)$player['display_name'],
                    'user_id' => $player['user_id'] !== null ? (int)$player['user_id'] : null,
                    'state' => (string)$player['state'],
                    'attendance' => $player['attendance'],
                    'fee_amount' => (float)$player['fee_amount'],
                    'paid_method' => $player['paid_method'],
                ];
            }
        }
        $rows = [];
        foreach ($sessions as $session) {
            $session['enrollments'] = $enrolled[(int)$session['id']] ?? [];
            $rows[] = $session;
        }
        echo json_encode(['sessions' => $rows]);
    }

    public function create(int $courtId): void
    {
        $authUser = Auth::require();
        $userId = (int)$authUser['id'];
        $db = Database::getConnection();
        $this->ensure($db);
        if (!$this->owns($db, $courtId, $authUser)) {
            return;
        }
        $input = json_decode(file_get_contents('php://input'), true);
        if (!is_array($input)) {
            $input = [];
        }
        $spaceId = $this->whole($input['sub_court_id'] ?? null);
        if ($spaceId !== null && $spaceId > 0) {
            $space = $db->prepare('SELECT id FROM sub_courts WHERE id = ? AND court_id = ?');
            $space->execute([$spaceId, $courtId]);
            if (!$space->fetchColumn()) {
                http_response_code(404);
                echo json_encode(['message' => 'Space not found']);
                return;
            }
        } else {
            $spaceId = null;
        }
        if (!SlotLock::hold($db, $courtId)) {
            http_response_code(409);
            echo json_encode(['message' => 'This time is being booked. Try again.']);
            return;
        }
        try {
            require_once __DIR__ . '/../Models/Booking.php';
            $start = trim((string)($input['start_time'] ?? ''));
            $end = trim((string)($input['end_time'] ?? ''));
            if ($start !== '' && $start <= (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s')) {
                http_response_code(422);
                echo json_encode(['message' => 'Pick a start time that has not passed yet.']);
                return;
            }
            $slotFree = (new Booking())->isSlotAvailable($courtId, $start, $end, $spaceId);
            $plan = CoachingSession::plan(
                (string)($input['title'] ?? ''),
                (string)($input['instructor_name'] ?? ''),
                (int)($this->whole($input['capacity'] ?? null) ?? 0),
                $start,
                $end,
                $slotFree,
                (float)($input['fee'] ?? 0)
            );
            if (!$plan['ok']) {
                http_response_code(422);
                echo json_encode(['message' => $plan['message']]);
                return;
            }
            $db->beginTransaction();
            $ins = $db->prepare('
                INSERT INTO coaching_sessions
                    (court_id, sub_court_id, title, instructor_name, capacity, start_time, end_time, status, created_by, fee)
                VALUES (?, ?, ?, ?, ?, ?, ?, \'scheduled\', ?, ?)
            ');
            $ins->execute([$courtId, $spaceId, $plan['title'], $plan['instructor'], $plan['capacity'], $plan['start'], $plan['end'], $userId, $plan['fee']]);
            $sessionId = (int)$db->lastInsertId();
            $reason = function_exists('mb_substr') ? mb_substr($plan['title'], 0, 255) : substr($plan['title'], 0, 255);
            $block = $db->prepare('
                INSERT INTO blocked_slots
                    (court_id, sub_court_id, start_time, end_time, reason, blocked_by, block_kind, repeat_annually, coaching_session_id)
                VALUES (?, ?, ?, ?, ?, ?, \'coaching\', 0, ?)
            ');
            $block->execute([$courtId, $spaceId, $plan['start'], $plan['end'], $reason, $userId, $sessionId]);
            $db->commit();
            echo json_encode(['id' => $sessionId, 'status' => 'scheduled']);
        } catch (Throwable $e) {
            if ($db->inTransaction()) {
                $db->rollBack();
            }
            http_response_code(503);
            echo json_encode(['message' => 'The class could not be saved.']);
        } finally {
            SlotLock::release($db, $courtId);
        }
    }

    public function cancel(int $sessionId): void
    {
        $authUser = Auth::require();
        $db = Database::getConnection();
        $session = $this->session($db, $sessionId, $authUser);
        if ($session === null) {
            return;
        }
        if (!CoachingSession::canCancel((string)$session['status'])) {
            http_response_code(422);
            echo json_encode(['message' => 'Only a scheduled class can be cancelled.']);
            return;
        }
        $db->beginTransaction();
        $upd = $db->prepare("UPDATE coaching_sessions SET status = 'cancelled' WHERE id = ? AND status = 'scheduled'");
        $upd->execute([$sessionId]);
        if (!$upd->rowCount()) {
            $db->rollBack();
            http_response_code(409);
            echo json_encode(['message' => 'Only a scheduled class can be cancelled.']);
            return;
        }
        $db->prepare('DELETE FROM blocked_slots WHERE coaching_session_id = ?')->execute([$sessionId]);
        $db->commit();
        // Players who joined from the app would otherwise turn up to a cancelled class.
        $told = 0;
        try {
            $info = $db->prepare('SELECT s.title, s.start_time, c.name AS venue FROM coaching_sessions s JOIN courts c ON c.id = s.court_id WHERE s.id = ?');
            $info->execute([$sessionId]);
            $row = $info->fetch(PDO::FETCH_ASSOC) ?: [];
            $players = $db->prepare("SELECT DISTINCT user_id FROM coaching_enrollments WHERE session_id = ? AND user_id IS NOT NULL AND user_id > 0 AND state = 'enrolled'");
            $players->execute([$sessionId]);
            $when = !empty($row['start_time']) ? date('D j M, g:i A', strtotime($row['start_time'])) : '';
            foreach ($players->fetchAll(PDO::FETCH_COLUMN) as $uid) {
                if (Notify::once($db, (int)$uid, 'coaching', 'Class cancelled: ' . ($row['title'] ?? 'class'),
                    trim(($row['venue'] ?? '') . ($when !== '' ? " � $when" : '')) . ' was cancelled by the venue.',
                    (int)$session['court_id'], "class-cancel:$sessionId:$uid", ['session_id' => (string)$sessionId])) {
                    $told++;
                }
            }
        } catch (Throwable $e) {
            // The class is cancelled; a failed notice must not undo it.
        }
        echo json_encode(['status' => 'cancelled', 'message' => $told > 0 ? "Class cancelled. $told player(s) told." : 'Class cancelled.']);
    }

    // POST /coaching-sessions/:id/enrollments/:eid/paid { method: cash|external_upi } — the desk records a class fee
    public function paid(int $sessionId, int $enrollmentId): void
    {
        $authUser = Auth::require();
        $db = Database::getConnection();
        $this->ensure($db);
        $method = (string)((json_decode(file_get_contents('php://input'), true) ?: [])['method'] ?? '');
        if (!in_array($method, ['cash', 'external_upi'], true)) {
            http_response_code(422); echo json_encode(['message' => 'method must be cash or external_upi']); return;
        }
        if ($this->session($db, $sessionId, $authUser) === null) {
            return;
        }
        $upd = $db->prepare("UPDATE coaching_enrollments SET paid_method = ?, paid_at = NOW() WHERE id = ? AND session_id = ? AND fee_amount > 0 AND paid_method IS NULL");
        $upd->execute([$method, $enrollmentId, $sessionId]);
        if (!$upd->rowCount()) {
            http_response_code(409); echo json_encode(['message' => 'Only an unpaid entry with a fee can be marked paid.']); return;
        }
        echo json_encode(['message' => $method === 'cash' ? 'Marked paid in cash.' : 'Marked paid by UPI.']);
    }

    // GET /coaching[?court_id=] — public: upcoming classes at listed venues; "mine" when signed in
    public function publicList(): void
    {
        $db = Database::getConnection();
        $this->ensure($db);
        $viewer = Auth::user();
        $sql = "
            SELECT s.id, s.title, s.instructor_name, s.capacity, s.start_time, s.end_time, s.court_id, s.fee,
                   c.name AS venue_name, c.location AS venue_location, c.landmark,
                   COALESCE(sc.sport, c.type) AS sport, sc.name AS space_name,
                   (SELECT COUNT(*) FROM coaching_enrollments e WHERE e.session_id = s.id AND e.state = 'enrolled') AS taken
            FROM coaching_sessions s
            JOIN courts c ON c.id = s.court_id
            LEFT JOIN sub_courts sc ON sc.id = s.sub_court_id
            WHERE s.status = 'scheduled' AND s.start_time >= NOW()
              AND " . VenuePublicationPolicy::visibleSql('c');
        $params = [];
        $courtId = (int)($_GET['court_id'] ?? 0);
        if ($courtId > 0) {
            $sql .= ' AND s.court_id = ?';
            $params[] = $courtId;
        }
        $stmt = $db->prepare($sql . ' ORDER BY s.start_time ASC LIMIT 100');
        $stmt->execute($params);
        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $mine = [];
        if ($viewer && $rows) {
            $in = implode(',', array_map(static fn ($r) => (int)$r['id'], $rows));
            $own = $db->prepare("SELECT session_id FROM coaching_enrollments WHERE user_id = ? AND state = 'enrolled' AND session_id IN ($in)");
            $own->execute([(int)$viewer['id']]);
            $mine = array_map('intval', $own->fetchAll(PDO::FETCH_COLUMN));
        }
        foreach ($rows as &$row) {
            $row['joined'] = in_array((int)$row['id'], $mine, true);
        }
        echo json_encode(['sessions' => $rows]);
    }

    // POST /coaching-sessions/:id/join — a player takes a spot in a class
    public function join(int $sessionId): void
    {
        $authUser = Auth::require();
        $db = Database::getConnection();
        $this->ensure($db);
        $stmt = $db->prepare('SELECT s.id, s.title, s.status, s.capacity, s.court_id, s.start_time, s.fee, c.owner_id FROM coaching_sessions s JOIN courts c ON c.id = s.court_id WHERE s.id = ?');
        $stmt->execute([$sessionId]);
        $session = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$session) {
            http_response_code(404); echo json_encode(['message' => 'Class not found']); return;
        }
        if ((string)$session['start_time'] <= (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s')) {
            http_response_code(422); echo json_encode(['message' => 'This class has already started.']); return;
        }
        $db->beginTransaction();
        $takenStmt = $db->prepare("SELECT user_id FROM coaching_enrollments WHERE session_id = ? AND state = 'enrolled' FOR UPDATE");
        $takenStmt->execute([$sessionId]);
        $ids = [];
        $taken = 0;
        foreach ($takenStmt->fetchAll(PDO::FETCH_ASSOC) as $row) {
            $taken++;
            if ($row['user_id'] !== null && (int)$row['user_id'] > 0) {
                $ids[] = (int)$row['user_id'];
            }
        }
        // Same rules as the desk: scheduled, not full, not already in.
        $plan = CoachingSession::enroll((string)$session['status'], (int)$session['capacity'], $taken, (string)($authUser['name'] ?? 'Player'), (int)$authUser['id'], $ids);
        if (!$plan['ok']) {
            $db->rollBack();
            http_response_code(422); echo json_encode(['message' => $plan['message']]); return;
        }
        $db->prepare("INSERT INTO coaching_enrollments (session_id, user_id, display_name, state, fee_amount) VALUES (?, ?, ?, 'enrolled', ?)")
            ->execute([$sessionId, $plan['user_id'], $plan['name'], (float)$session['fee']]);
        $db->commit();
        try {
            Notify::once($db, (int)$session['owner_id'], 'coaching', "{$plan['name']} joined {$session['title']}",
                ($taken + 1) . ' of ' . (int)$session['capacity'] . ' spots taken.', (int)$session['court_id'],
                "class-join:$sessionId:{$authUser['id']}", ['session_id' => (string)$sessionId]);
        } catch (Throwable $e) {
            // The spot is saved; a failed notice must not undo it.
        }
        $fee = (float)$session['fee'];
        echo json_encode(['message' => $fee > 0 ? "You're in. Pay ₹" . rtrim(rtrim(number_format($fee, 2, '.', ''), '0'), '.') . ' at the class.' : "You're in.", 'state' => 'enrolled']);
    }

    // POST /coaching-sessions/:id/leave — a player gives their spot back
    public function leave(int $sessionId): void
    {
        $authUser = Auth::require();
        $db = Database::getConnection();
        $this->ensure($db);
        // Once the class starts the desk marks attendance and takes fees: no backing out then.
        $start = $db->prepare('SELECT start_time FROM coaching_sessions WHERE id = ?');
        $start->execute([$sessionId]);
        $startTime = (string)$start->fetchColumn();
        if ($startTime !== '' && $startTime <= (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s')) {
            http_response_code(422); echo json_encode(['message' => 'This class has already started.']); return;
        }
        $upd = $db->prepare("UPDATE coaching_enrollments SET state = 'cancelled' WHERE session_id = ? AND user_id = ? AND state = 'enrolled'");
        $upd->execute([$sessionId, (int)$authUser['id']]);
        if (!$upd->rowCount()) {
            http_response_code(409); echo json_encode(['message' => 'You are not in this class.']); return;
        }
        echo json_encode(['message' => 'Spot given back.']);
    }

    public function enroll(int $sessionId): void
    {
        $authUser = Auth::require();
        $db = Database::getConnection();
        $session = $this->session($db, $sessionId, $authUser);
        if ($session === null) {
            return;
        }
        $input = json_decode(file_get_contents('php://input'), true);
        if (!is_array($input)) {
            $input = [];
        }
        $takenStmt = $db->prepare("SELECT user_id FROM coaching_enrollments WHERE session_id = ? AND state = 'enrolled'");
        $takenStmt->execute([$sessionId]);
        $ids = [];
        $taken = 0;
        foreach ($takenStmt->fetchAll(PDO::FETCH_ASSOC) as $row) {
            $taken++;
            if ($row['user_id'] !== null && (int)$row['user_id'] > 0) {
                $ids[] = (int)$row['user_id'];
            }
        }
        $userId = $this->whole($input['user_id'] ?? null);
        $plan = CoachingSession::enroll((string)$session['status'], (int)$session['capacity'], $taken, (string)($input['display_name'] ?? ''), $userId, $ids);
        if (!$plan['ok']) {
            http_response_code(422);
            echo json_encode(['message' => $plan['message']]);
            return;
        }
        $ins = $db->prepare('INSERT INTO coaching_enrollments (session_id, user_id, display_name, state, fee_amount) VALUES (?, ?, ?, \'enrolled\', ?)');
        $ins->execute([$sessionId, $plan['user_id'], $plan['name'], (float)($session['fee'] ?? 0)]);
        echo json_encode(['id' => (int)$db->lastInsertId(), 'state' => 'enrolled']);
    }

    public function mark(int $sessionId, int $enrollmentId): void
    {
        $authUser = Auth::require();
        $db = Database::getConnection();
        $session = $this->session($db, $sessionId, $authUser);
        if ($session === null) {
            return;
        }
        $row = $db->prepare('SELECT id, state, attendance FROM coaching_enrollments WHERE id = ? AND session_id = ?');
        $row->execute([$enrollmentId, $sessionId]);
        $player = $row->fetch(PDO::FETCH_ASSOC);
        if (!$player) {
            http_response_code(404);
            echo json_encode(['message' => 'Player not found']);
            return;
        }
        $input = json_decode(file_get_contents('php://input'), true);
        if (!is_array($input)) {
            $input = [];
        }
        $plan = CoachingSession::attendance(
            (string)$session['status'],
            (string)$player['state'],
            $player['attendance'] !== null ? (string)$player['attendance'] : null,
            (string)($input['attendance'] ?? '')
        );
        if (!$plan['ok']) {
            http_response_code(422);
            echo json_encode(['message' => $plan['message']]);
            return;
        }
        $upd = $db->prepare('UPDATE coaching_enrollments SET attendance = ? WHERE id = ? AND attendance IS NULL');
        $upd->execute([$plan['attendance'], $enrollmentId]);
        if (!$upd->rowCount()) {
            http_response_code(409);
            echo json_encode(['message' => 'Attendance is already marked.']);
            return;
        }
        echo json_encode(['attendance' => $plan['attendance']]);
    }

    /** @param array<string,mixed> $authUser */
    private function owns(PDO $db, int $courtId, array $authUser): bool
    {
        $court = $db->prepare('SELECT id, owner_id FROM courts WHERE id = ?');
        $court->execute([$courtId]);
        $venue = $court->fetch(PDO::FETCH_ASSOC);
        if (!$venue) {
            http_response_code(404);
            echo json_encode(['message' => 'Venue not found']);
            return false;
        }
        if (!StaffAccess::canAtVenue($db, $courtId, $authUser, 'coaching')) {
            http_response_code(403);
            echo json_encode(['message' => 'Forbidden']);
            return false;
        }
        return true;
    }

    private function ensure(PDO $db): void
    {
        $db->exec("
            CREATE TABLE IF NOT EXISTS coaching_sessions (
                id INT AUTO_INCREMENT PRIMARY KEY,
                court_id INT NOT NULL,
                sub_court_id INT NULL,
                title VARCHAR(120) NOT NULL,
                instructor_name VARCHAR(80) NOT NULL,
                capacity INT NOT NULL,
                start_time DATETIME NOT NULL,
                end_time DATETIME NOT NULL,
                status VARCHAR(20) NOT NULL DEFAULT 'scheduled',
                created_by INT NOT NULL,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                INDEX idx_coaching_court (court_id, start_time)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
        ");
        $db->exec("
            CREATE TABLE IF NOT EXISTS coaching_enrollments (
                id INT AUTO_INCREMENT PRIMARY KEY,
                session_id INT NOT NULL,
                user_id INT NULL,
                display_name VARCHAR(80) NOT NULL,
                state VARCHAR(20) NOT NULL DEFAULT 'enrolled',
                attendance VARCHAR(20) NULL,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                INDEX idx_enrollment_session (session_id)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
        ");
        try {
            $db->exec("ALTER TABLE blocked_slots ADD COLUMN block_kind VARCHAR(32) NOT NULL DEFAULT 'other'");
        } catch (Throwable $e) {
        }
        try {
            $db->exec('ALTER TABLE blocked_slots ADD COLUMN coaching_session_id INT NULL DEFAULT NULL');
        } catch (Throwable $e) {
        }
    }

    /** @param array<string,mixed> $authUser
     *  @return array<string,mixed>|null
     */
    private function session(PDO $db, int $sessionId, array $authUser): ?array
    {
        $stmt = $db->prepare('SELECT id, court_id, status, capacity, fee FROM coaching_sessions WHERE id = ?');
        $stmt->execute([$sessionId]);
        $session = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$session) {
            http_response_code(404);
            echo json_encode(['message' => 'Class not found']);
            return null;
        }
        if (!$this->owns($db, (int)$session['court_id'], $authUser)) {
            return null;
        }
        return $session;
    }

    private function whole(mixed $value): ?int
    {
        if (is_int($value) && $value >= 0) {
            return $value;
        }
        if (is_string($value) && preg_match('/^\d+$/', $value) === 1) {
            return (int)$value;
        }
        return null;
    }
}
