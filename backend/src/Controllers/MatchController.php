<?php

require_once __DIR__ . '/../MatchRoster.php';
require_once __DIR__ . '/../Notify.php';

class MatchController
{
    private PDO $db;

    public function __construct()
    {
        $this->db = Database::getConnection();
        $this->ensureTable();
    }

    private function ensureTable(): void
    {
        $this->db->exec("
            CREATE TABLE IF NOT EXISTS match_requests (
                id             INT AUTO_INCREMENT PRIMARY KEY,
                court_id       INT NOT NULL,
                user_id        INT NOT NULL,
                title          VARCHAR(150) NOT NULL,
                sport          VARCHAR(50)  DEFAULT NULL,
                date           DATE         NOT NULL,
                start_time     TIME         NOT NULL,
                end_time       TIME         NOT NULL,
                players_needed TINYINT      DEFAULT 1,
                notes          TEXT         DEFAULT NULL,
                status         ENUM('open','full','cancelled') DEFAULT 'open',
                created_at     DATETIME     DEFAULT CURRENT_TIMESTAMP,
                INDEX idx_court_date (court_id, date),
                INDEX idx_user (user_id)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
        ");
        $this->db->exec("
            CREATE TABLE IF NOT EXISTS match_participants (
                id         INT AUTO_INCREMENT PRIMARY KEY,
                match_id   INT NOT NULL,
                user_id    INT NOT NULL,
                joined_at  DATETIME DEFAULT CURRENT_TIMESTAMP,
                UNIQUE KEY uq_match_user (match_id, user_id)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
        ");
        // Matchday phase 2: open spots posted from a booking pass.
        if (!$this->db->query("SHOW COLUMNS FROM match_requests LIKE 'booking_id'")->fetch()) {
            $this->db->exec('ALTER TABLE match_requests ADD COLUMN booking_id INT NULL DEFAULT NULL, ADD INDEX idx_match_booking (booking_id)');
        }
    }

    // GET /match-requests?court_id=X  or no params = all open (global discovery)
    public function index(): void
    {
        $court_id = (int)($_GET['court_id'] ?? 0);
        $authUser = Auth::user();
        $user_id  = (!$court_id && $authUser) ? (int)$authUser['id'] : 0;

        if ($court_id) {
            $stmt = $this->db->prepare("
                SELECT mr.*, mr.user_id AS created_by, mr.players_needed AS slots_needed,
                       CONCAT(mr.date, ' ', mr.start_time) AS play_time,
                       u.name AS creator_name, u.avatar_url AS creator_avatar,
                       c.name AS court_name, c.location AS court_location,
                       (SELECT COUNT(*) FROM match_participants mp WHERE mp.match_id = mr.id) AS joined_count
                FROM match_requests mr
                JOIN users u ON u.id = mr.user_id
                JOIN courts c ON c.id = mr.court_id
                WHERE mr.court_id = ? AND mr.status != 'cancelled' AND mr.date >= CURDATE()
                ORDER BY mr.date, mr.start_time
            ");
            $stmt->execute([$court_id]);
        } elseif ($user_id) {
            // Show all open/full matches (for discovery) + user's own past matches
            $stmt = $this->db->prepare("
                SELECT mr.*, mr.user_id AS created_by, mr.players_needed AS slots_needed,
                       CONCAT(mr.date, ' ', mr.start_time) AS play_time,
                       u.name AS creator_name, u.avatar_url AS creator_avatar,
                       c.name AS court_name, c.location AS court_location,
                       (SELECT COUNT(*) FROM match_participants mp WHERE mp.match_id = mr.id) AS joined_count
                FROM match_requests mr
                JOIN users u ON u.id = mr.user_id
                JOIN courts c ON c.id = mr.court_id
                WHERE mr.status != 'cancelled'
                  AND (mr.date >= CURDATE()
                       OR mr.user_id = ?
                       OR mr.id IN (SELECT match_id FROM match_participants WHERE user_id = ?))
                ORDER BY mr.date DESC, mr.start_time DESC
                LIMIT 100
            ");
            $stmt->execute([$user_id, $user_id]);
        } else {
            // Global discovery — all open requests (public)
            $stmt = $this->db->prepare("
                SELECT mr.*, mr.user_id AS created_by, mr.players_needed AS slots_needed,
                       CONCAT(mr.date, ' ', mr.start_time) AS play_time,
                       u.name AS creator_name, u.avatar_url AS creator_avatar,
                       c.name AS court_name, c.location AS court_location,
                       (SELECT COUNT(*) FROM match_participants mp WHERE mp.match_id = mr.id) AS joined_count
                FROM match_requests mr
                JOIN users u ON u.id = mr.user_id
                JOIN courts c ON c.id = mr.court_id
                WHERE mr.status != 'cancelled' AND mr.date >= CURDATE()
                ORDER BY mr.date, mr.start_time
                LIMIT 100
            ");
            $stmt->execute();
        }

        $requests = $stmt->fetchAll(PDO::FETCH_ASSOC);

        // Attach participants list + add user_id to each participant for isMember checks
        foreach ($requests as &$r) {
            $pStmt = $this->db->prepare("
                SELECT u.id AS user_id, u.name, u.avatar_url FROM match_participants mp
                JOIN users u ON u.id = mp.user_id WHERE mp.match_id = ?
            ");
            $pStmt->execute([$r['id']]);
            $r['participants'] = $pStmt->fetchAll(PDO::FETCH_ASSOC);
            // players_needed is extra seats. The host is already in participants.
            $taken = count($r['participants']);
            if ((int)($r['joined_count'] ?? 0) > $taken) $taken = (int)$r['joined_count'];
            $r['spots_left'] = MatchRoster::spotsLeft((int)$r['players_needed'], $taken);
            if ($r['status'] === 'open' && $r['spots_left'] === 0) {
                $r['status'] = 'full';
            }
        }

        echo json_encode(['requests' => $requests]);
    }

    // POST /match-requests
    // Accepts both formats:
    //   { court_id, sport, play_time:"YYYY-MM-DD HH:MM:SS", slots_needed, notes }  (MatchSheet)
    //   { court_id, title, sport, date, start_time, end_time, players_needed, notes }  (legacy)
    public function create(): void
    {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $data = json_decode(file_get_contents('php://input'));

        // Open spots from a booking pass: venue, time and sport come from the booking.
        if (!empty($data->booking_id)) {
            $this->createFromBooking((int)$data->booking_id, $user_id, (int)($data->players_needed ?? $data->slots_needed ?? 1), trim($data->notes ?? '') ?: null);
            return;
        }

        if (empty($data->court_id)) {
            http_response_code(400); echo json_encode(['message' => 'court_id required']); return;
        }
        // The list joins courts, so a game at an unknown venue would save but never show.
        $court = $this->db->prepare('SELECT type FROM courts WHERE id = ?');
        $court->execute([(int)$data->court_id]);
        $venueType = $court->fetchColumn();
        if ($venueType === false) {
            http_response_code(404); echo json_encode(['message' => 'Venue not found']); return;
        }
        // A football game at a badminton-only venue can't be played: the sport must be one the venue offers.
        $requestedSport = self::sportKey((string)($data->sport ?? ''));
        if ($requestedSport !== '') {
            $offered = [self::sportKey((string)$venueType)];
            $spaces = $this->db->prepare('SELECT DISTINCT sport FROM sub_courts WHERE court_id = ? AND sport IS NOT NULL AND sport <> ""');
            $spaces->execute([(int)$data->court_id]);
            foreach ($spaces->fetchAll(PDO::FETCH_COLUMN) as $s) $offered[] = self::sportKey((string)$s);
            if (!in_array($requestedSport, $offered, true)) {
                http_response_code(422); echo json_encode(['message' => 'This venue does not offer that sport. Pick another venue or sport.']); return;
            }
            $data->sport = $requestedSport;
        }

        // Resolve date + start_time + end_time from either format
        if (!empty($data->play_time)) {
            // A bare time ("18:00") goes with the date that was sent, not today.
            $playTime   = (string)$data->play_time;
            if (!empty($data->date) && preg_match('/^\d{1,2}:\d{2}(:\d{2})?$/', trim($playTime))) {
                $playTime = $data->date . ' ' . trim($playTime);
            }
            $ts         = strtotime($playTime);
            $date       = date('Y-m-d', $ts);
            $start_time = date('H:i:s', $ts);
            $end_time   = date('H:i:s', $ts + 3600); // default 1h duration
        } else {
            $date       = $data->date       ?? '';
            $start_time = $data->start_time ?? '';
            $end_time   = $data->end_time   ?? date('H:i:s', strtotime($data->start_time ?? '00:00:00') + 3600);
        }

        // Resolve players_needed from either field name
        $slots_needed = (int)($data->slots_needed ?? $data->players_needed ?? 2);
        $title        = trim($data->title ?? '') ?: 'Looking for players';
        $sport        = trim($data->sport ?? '') ?: null;

        if (!$date || !$start_time) {
            http_response_code(400); echo json_encode(['message' => 'date/play_time required']); return;
        }
        if ("$date $start_time" <= (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s')) {
            http_response_code(422); echo json_encode(['message' => 'Pick a start time that has not passed yet.']); return;
        }
        if (empty($data->play_time) && $end_time <= $start_time) { // play_time adds 1h and may roll past midnight
            http_response_code(422); echo json_encode(['message' => 'The game must end after it starts.']); return;
        }

        $ins = $this->db->prepare("
            INSERT INTO match_requests (court_id, user_id, title, sport, date, start_time, end_time, players_needed, notes)
            VALUES (?,?,?,?,?,?,?,?,?)
        ");
        $ins->execute([
            (int)$data->court_id, $user_id,
            $title, $sport, $date, $start_time, $end_time,
            $slots_needed,
            trim($data->notes ?? '') ?: null,
        ]);
        $newId = (int)$this->db->lastInsertId();

        // Creator auto-joins
        try {
            $this->db->prepare("INSERT INTO match_participants (match_id, user_id) VALUES (?,?)")
                     ->execute([$newId, $user_id]);
        } catch (Exception $e) {}

        http_response_code(201);
        echo json_encode(['message' => 'Match request created', 'id' => $newId]);
    }

    // POST /match-requests/:id/join
    public function join(int $id): void
    {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];

        $mr = $this->db->prepare("SELECT * FROM match_requests WHERE id=? AND status='open'");
        $mr->execute([$id]);
        $match = $mr->fetch(PDO::FETCH_ASSOC);
        if (!$match) { http_response_code(404); echo json_encode(['message' => 'Match not found or not open']); return; }
        if ("{$match['date']} {$match['start_time']}" <= (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s')) {
            http_response_code(422); echo json_encode(['message' => 'This game has already started.']); return;
        }

        $already = $this->db->prepare("SELECT id FROM match_participants WHERE match_id=? AND user_id=?");
        $already->execute([$id, $user_id]);
        if ($already->fetch()) { http_response_code(409); echo json_encode(['message' => 'Already joined']); return; }

        $cnt = $this->db->prepare("SELECT COUNT(*) FROM match_participants WHERE match_id=?");
        $cnt->execute([$id]);
        $currentCount = (int)$cnt->fetchColumn();
        if (MatchRoster::isFull((int)$match['players_needed'], $currentCount)) {
            http_response_code(409); echo json_encode(['message' => 'Match is already full']); return;
        }

        $this->db->prepare("INSERT INTO match_participants (match_id, user_id) VALUES (?,?)")->execute([$id, $user_id]);
        $this->syncSquad($match, $user_id, true);

        if (MatchRoster::isFull((int)$match['players_needed'], $currentCount + 1)) {
            $this->db->prepare("UPDATE match_requests SET status='full' WHERE id=?")->execute([$id]);
        }

        // Tell the host. Once per player per game, so leaving and rejoining does not spam them.
        $hostId = (int)$match['user_id'];
        if ($hostId > 0 && $hostId !== $user_id) {
            $notice = MatchRoster::joinNotice((string)($authUser['name'] ?? ''), (string)($match['title'] ?: $match['sport']), (int)$match['players_needed'], $currentCount + 1);
            try {
                Notify::once($this->db, $hostId, 'match_join', $notice['title'], $notice['body'], $match['court_id'] ? (int)$match['court_id'] : null, "match-join:$id:$user_id", ['match_id' => (string)$id]);
            } catch (Throwable $e) {
                // The join is saved; a failed notice must not undo it.
            }
        }

        echo json_encode(['message' => 'Joined successfully']);
    }

    /** One key per sport, matching the venue types ('shuttle', 'turf', ...). */
    private static function sportKey(string $sport): string
    {
        $k = strtolower(trim($sport));
        $aliases = ['badminton' => 'shuttle', 'football' => 'turf', 'soccer' => 'turf', 'futsal' => 'turf'];
        return $aliases[$k] ?? $k;
    }

    private function createFromBooking(int $bookingId, int $userId, int $spots, ?string $notes): void
    {
        require_once __DIR__ . '/../SquadMatch.php';
        $b = $this->db->prepare('SELECT b.id, b.user_id, b.court_id, b.status, b.start_time, b.end_time, c.name AS court_name, c.type AS court_type FROM bookings b JOIN courts c ON c.id = b.court_id WHERE b.id = ?');
        $b->execute([$bookingId]);
        $now = (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
        $plan = SquadMatch::fromBooking($b->fetch(PDO::FETCH_ASSOC) ?: null, $userId, $spots, $now);
        if (!$plan['ok']) {
            http_response_code($plan['http']); echo json_encode(['message' => $plan['message']]); return;
        }
        $f = $plan['fields'];
        // One live post per booking: asking again updates how many are needed.
        $existing = $this->db->prepare("SELECT id FROM match_requests WHERE booking_id = ? AND status IN ('open','full') ORDER BY id DESC LIMIT 1");
        $existing->execute([$bookingId]);
        $id = (int)$existing->fetchColumn();
        if ($id > 0) {
            $this->db->prepare("UPDATE match_requests SET players_needed = ?, title = ?, status = 'open' WHERE id = ?")->execute([$f['players_needed'], $f['title'], $id]);
            echo json_encode(['message' => 'Open spots updated', 'id' => $id]);
            return;
        }
        $ins = $this->db->prepare('INSERT INTO match_requests (court_id, user_id, title, sport, date, start_time, end_time, players_needed, notes, booking_id) VALUES (?,?,?,?,?,?,?,?,?,?)');
        $ins->execute([$f['court_id'], $userId, $f['title'], $f['sport'], $f['date'], $f['start_time'], $f['end_time'], $f['players_needed'], $notes, $f['booking_id']]);
        $id = (int)$this->db->lastInsertId();
        try {
            $this->db->prepare('INSERT INTO match_participants (match_id, user_id) VALUES (?,?)')->execute([$id, $userId]);
        } catch (Exception $e) {}
        http_response_code(201);
        echo json_encode(['message' => 'Posted to Matches', 'id' => $id]);
    }

    /** Joining or leaving a match linked to a booking keeps the booking's squad in step. */
    private function syncSquad(array $match, int $userId, bool $joined): void
    {
        if (empty($match['booking_id'])) return;
        try {
            if ($joined) {
                $this->db->prepare('INSERT IGNORE INTO booking_players (booking_id, user_id, invited_by) VALUES (?,?,?)')
                    ->execute([(int)$match['booking_id'], $userId, (int)$match['user_id']]);
            } else {
                $this->db->prepare('DELETE FROM booking_players WHERE booking_id = ? AND user_id = ?')->execute([(int)$match['booking_id'], $userId]);
            }
        } catch (PDOException $e) {
            // booking_players is created on the first squad add; the match itself still works.
        }
    }

    // DELETE /match-requests/:id
    public function cancel(int $id): void
    {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $chk      = $this->db->prepare("SELECT id FROM match_requests WHERE id=? AND user_id=?");
        $chk->execute([$id, $user_id]);
        if (!$chk->fetch()) { http_response_code(403); echo json_encode(['message' => 'Forbidden']); return; }
        $this->db->prepare("UPDATE match_requests SET status='cancelled' WHERE id=?")->execute([$id]);
        echo json_encode(['message' => 'Cancelled']);
    }

    // DELETE /match-requests/:id/leave
    public function leave(int $id): void
    {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $mr = $this->db->prepare('SELECT * FROM match_requests WHERE id = ?');
        $mr->execute([$id]);
        $match = $mr->fetch(PDO::FETCH_ASSOC);
        $del = $this->db->prepare("DELETE FROM match_participants WHERE match_id=? AND user_id=?");
        $del->execute([$id, $user_id]);
        if ($del->rowCount() === 0) {
            http_response_code(404); echo json_encode(['message' => 'You are not in this game.']); return;
        }
        // The host never leaves their own booking's squad through Matches.
        if ($match && (int)$match['user_id'] !== $user_id) $this->syncSquad($match, $user_id, false);
        // Re-open if was full (only when a seat really freed up)
        $this->db->prepare("UPDATE match_requests SET status='open' WHERE id=? AND status='full'")->execute([$id]);
        echo json_encode(['message' => 'Left match']);
    }
}
