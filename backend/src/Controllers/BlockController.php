<?php

require_once __DIR__ . '/../StaffAccess.php';

class BlockController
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
            CREATE TABLE IF NOT EXISTS blocked_slots (
                id          INT AUTO_INCREMENT PRIMARY KEY,
                court_id    INT NOT NULL,
                start_time  DATETIME NOT NULL,
                end_time    DATETIME NOT NULL,
                reason      VARCHAR(255) DEFAULT NULL,
                blocked_by  INT NOT NULL,
                created_at  DATETIME DEFAULT CURRENT_TIMESTAMP,
                INDEX idx_court_date (court_id, start_time)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
        ");
        try { $this->db->exec("ALTER TABLE blocked_slots ADD COLUMN sub_court_id INT DEFAULT NULL"); } catch (Exception $e) {}
        try { $this->db->exec("ALTER TABLE blocked_slots ADD COLUMN block_kind VARCHAR(32) NOT NULL DEFAULT 'other'"); } catch (Exception $e) {}
        try { $this->db->exec("ALTER TABLE blocked_slots ADD COLUMN repeat_annually TINYINT(1) NOT NULL DEFAULT 0"); } catch (Exception $e) {}
        try { $this->db->exec("ALTER TABLE blocked_slots ADD COLUMN tournament_id INT NULL DEFAULT NULL"); } catch (Exception $e) {}
        try { $this->db->exec("ALTER TABLE blocked_slots ADD INDEX idx_block_tournament (tournament_id)"); } catch (Exception $e) {}
    }

    private static function normalizeBlockKind($raw): string
    {
        $k = strtolower(trim((string)$raw));
        $allowed = ['maintenance', 'holiday', 'private_event', 'tournament', 'coaching', 'other'];
        return in_array($k, $allowed, true) ? $k : 'other';
    }

    // GET /blocked-slots?court_id=X[&sub_court_id=Y][&date=YYYY-MM-DD]
    public function index(): void
    {
        $court_id     = (int)($_GET['court_id'] ?? 0);
        $sub_court_id = isset($_GET['sub_court_id']) ? (int)$_GET['sub_court_id'] : null;
        $date         = $_GET['date'] ?? '';
        if (!$court_id) { http_response_code(400); echo json_encode(['message' => 'court_id required']); return; }

        // Omit sub_court_id → all blocks for this court (owner calendar + player UI merge client-side).
        // With sub_court_id → venue-wide (NULL) + that space only.
        if ($sub_court_id !== null) {
            $spaceFilter = ' AND (sub_court_id IS NULL OR sub_court_id = ?)';
            $params      = [$court_id, $sub_court_id];
        } else {
            $spaceFilter = '';
            $params      = [$court_id];
        }

        if ($date) {
            $stmt = $this->db->prepare("
                SELECT * FROM blocked_slots
                WHERE court_id = ?{$spaceFilter}
                  AND (
                    DATE(start_time) = ?
                    OR (
                      COALESCE(repeat_annually, 0) = 1
                      AND DATE_FORMAT(start_time, '%m-%d') = DATE_FORMAT(?, '%m-%d')
                    )
                  )
                ORDER BY start_time, sub_court_id
            ");
            $stmt->execute(array_merge($params, [$date, $date]));
        } else {
            $stmt = $this->db->prepare("
                SELECT * FROM blocked_slots
                WHERE court_id = ?{$spaceFilter}
                  AND (end_time >= NOW() OR COALESCE(repeat_annually, 0) = 1)
                ORDER BY start_time, sub_court_id LIMIT 200
            ");
            $stmt->execute($params);
        }
        require_once __DIR__ . '/../ScheduleRules.php';
        $blocks = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $row) {
            $repeat = (int)($row['repeat_annually'] ?? 0) === 1;
            [$appliesStart, $appliesEnd] = ScheduleRules::appliesWindow(
                (string)$row['start_time'],
                (string)$row['end_time'],
                $repeat,
                $date !== '' ? $date : null
            );
            $row['applies_start'] = $appliesStart;
            $row['applies_end'] = $appliesEnd;
            $blocks[] = $row;
        }
        echo json_encode(['blocks' => $blocks]);
    }

    // POST /blocked-slots  { court_id, sub_court_id?, date, hours: [6,7,8], reason? }
    // OR  { court_id, sub_court_id?, start_time, end_time, reason? }  for range block
    public function create(): void
    {
        $authUser     = Auth::require();
        $blocked_by   = (int)$authUser['id'];
        $data         = json_decode(file_get_contents('php://input'));
        $court_id     = (int)($data->court_id  ?? 0);
        $sub_court_id = isset($data->sub_court_id) && $data->sub_court_id !== '' ? (int)$data->sub_court_id : null;
        $reason       = trim($data->reason ?? '');
        $block_kind   = self::normalizeBlockKind($data->block_kind ?? 'other');
        $repeat_yearly = !empty($data->repeat_annually) ? 1 : 0;

        if (!$court_id) {
            http_response_code(400); echo json_encode(['message' => 'court_id required']); return;
        }

        if (!StaffAccess::canAtVenue($this->db, (int)$court_id, $authUser, 'blocks')) {
            http_response_code(403); echo json_encode(['message' => 'Forbidden']); return;
        }

        // Bookings inside the closure would leave players arriving at a closed venue with a valid pass.
        // The owner sees them first and either cancels them (full refund, player told) or keeps them.
        $windows = self::requestedWindows($data);
        if ($windows === null) {
            http_response_code(400); echo json_encode(['message' => 'Provide date+hours or start_time+end_time']); return;
        }
        if (empty($data->bookings_ack)) {
            $affected = $this->bookingsInside($court_id, $sub_court_id, $windows);
            if ($affected) {
                $n = count($affected);
                http_response_code(409);
                echo json_encode([
                    'code' => 'bookings_affected',
                    'needs_confirmation' => true,
                    'message' => $n === 1 ? '1 booking falls inside this closure.' : "{$n} bookings fall inside this closure.",
                    'bookings' => $affected,
                ]);
                return;
            }
        }

        $created = [];

        // Block individual hours on a date
        if (!empty($data->date) && !empty($data->hours) && is_array($data->hours)) {
            $ins = $this->db->prepare("
                INSERT IGNORE INTO blocked_slots (court_id, sub_court_id, start_time, end_time, reason, blocked_by, block_kind, repeat_annually)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ");
            foreach ($data->hours as $hour) {
                $h = (int)$hour;
                if ($h < 0 || $h > 23) {
                    http_response_code(400);
                    echo json_encode(['message' => 'Each blocked hour must be from 0 to 23.']);
                    return;
                }
                $st = $data->date . ' ' . str_pad((string)$h, 2, '0', STR_PAD_LEFT) . ':00:00';
                $et = date('Y-m-d H:i:s', strtotime($st) + 3600);
                $ins->execute([$court_id, $sub_court_id, $st, $et, $reason, $blocked_by, $block_kind, $repeat_yearly]);
                $created[] = ['start_time' => $st, 'end_time' => $et];
            }
        } elseif (!empty($data->start_time) && !empty($data->end_time)) {
            // Block a continuous range
            $ins = $this->db->prepare("
                INSERT INTO blocked_slots (court_id, sub_court_id, start_time, end_time, reason, blocked_by, block_kind, repeat_annually)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ");
            $ins->execute([$court_id, $sub_court_id, $data->start_time, $data->end_time, $reason, $blocked_by, $block_kind, $repeat_yearly]);
            $created[] = ['start_time' => $data->start_time, 'end_time' => $data->end_time];
        } else {
            http_response_code(400); echo json_encode(['message' => 'Provide date+hours or start_time+end_time']); return;
        }

        http_response_code(201);
        echo json_encode(['message' => 'Slots blocked', 'created' => count($created)]);
    }

    /** @return list<array{0:string,1:string}>|null the [start, end) windows asked for, or null when the body has neither form */
    private static function requestedWindows(object|null $data): ?array
    {
        if (!$data) return null;
        if (!empty($data->date) && !empty($data->hours) && is_array($data->hours)) {
            $out = [];
            foreach ($data->hours as $hour) {
                $h = (int)$hour;
                if ($h < 0 || $h > 23) continue; // create() rejects these with its own message
                $st = $data->date . ' ' . str_pad((string)$h, 2, '0', STR_PAD_LEFT) . ':00:00';
                $out[] = [$st, date('Y-m-d H:i:s', strtotime($st) + 3600)];
            }
            return $out;
        }
        if (!empty($data->start_time) && !empty($data->end_time)) {
            return [[(string)$data->start_time, (string)$data->end_time]];
        }
        return null;
    }

    /** Live bookings that overlap any window. A space closure hits that space and whole-venue bookings. */
    private function bookingsInside(int $courtId, ?int $subCourtId, array $windows): array
    {
        if (!$windows) return [];
        $space = $subCourtId === null ? '' : ' AND (b.sub_court_id = ? OR b.sub_court_id IS NULL)';
        $stmt = $this->db->prepare("
            SELECT b.id, b.start_time, b.end_time, b.sub_court_id, b.payment_status,
                   COALESCE(NULLIF(TRIM(b.guest_name), ''), u.name, 'Player') AS player,
                   sc.name AS space_name
            FROM bookings b
            LEFT JOIN users u ON u.id = b.user_id
            LEFT JOIN sub_courts sc ON sc.id = b.sub_court_id
            WHERE b.court_id = ? AND b.status <> 'cancelled' AND b.start_time < ? AND b.end_time > ?
              AND b.start_time > NOW(){$space}
        ");
        $found = [];
        foreach ($windows as [$start, $end]) {
            $stmt->execute(array_merge([$courtId, $end, $start], $subCourtId === null ? [] : [$subCourtId]));
            foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $row) {
                $row['id'] = (int)$row['id'];
                $found[$row['id']] = $row;
            }
        }
        ksort($found);
        return array_values($found);
    }

    // DELETE /blocked-slots/:id
    public function delete(int $id): void
    {
        $authUser = Auth::require();

        // Same rule as create: the owner or a manager at this venue may reopen any closure,
        // not just the ones they made; staff who were removed lose it.
        $chk = $this->db->prepare("SELECT court_id FROM blocked_slots WHERE id = ?");
        $chk->execute([$id]);
        $courtId = $chk->fetchColumn();
        if ($courtId === false) { http_response_code(404); echo json_encode(['message' => 'This closure was already removed.']); return; }
        if (!StaffAccess::canAtVenue($this->db, (int)$courtId, $authUser, 'blocks')) {
            http_response_code(403); echo json_encode(['message' => 'Forbidden']); return;
        }

        $this->db->prepare("DELETE FROM blocked_slots WHERE id = ?")->execute([$id]);
        echo json_encode(['message' => 'Block removed']);
    }
}
