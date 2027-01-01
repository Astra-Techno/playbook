<?php

require_once __DIR__ . '/../StaffAccess.php';
require_once __DIR__ . '/../AccountLookup.php';
require_once __DIR__ . '/../Models/User.php';

class StaffController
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
            CREATE TABLE IF NOT EXISTS court_staff (
                id         INT AUTO_INCREMENT PRIMARY KEY,
                court_id   INT NOT NULL,
                user_id    INT NOT NULL,
                added_by   INT NOT NULL,
                role       ENUM('manager','viewer') DEFAULT 'manager',
                created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
                UNIQUE KEY uq_court_user (court_id, user_id)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
        ");
    }

    // GET /court-staff?court_id=X
    public function list(): void
    {
        $authUser = Auth::require();
        $owner_id = (int)$authUser['id'];
        $court_id = (int)($_GET['court_id'] ?? 0);

        if (!$court_id) {
            http_response_code(400);
            echo json_encode(['message' => 'court_id required']);
            return;
        }

        // Verify ownership
        $chk = $this->db->prepare("SELECT id FROM courts WHERE id = ? AND owner_id = ?");
        $chk->execute([$court_id, $owner_id]);
        if (!$chk->fetch()) {
            http_response_code(403); echo json_encode(['message' => 'Forbidden']); return;
        }

        $stmt = $this->db->prepare("
            SELECT cs.id, cs.role, cs.created_at,
                   u.id AS user_id, u.name, u.phone, u.avatar_url
            FROM court_staff cs
            JOIN users u ON u.id = cs.user_id
            WHERE cs.court_id = ?
            ORDER BY cs.created_at ASC
        ");
        $stmt->execute([$court_id]);
        echo json_encode(['staff' => $stmt->fetchAll(PDO::FETCH_ASSOC)]);
    }

    // POST /court-staff  { court_id, phone, name?, role? } — name creates the account when the number is new
    public function add(): void
    {
        $authUser = Auth::require();
        $owner_id = (int)$authUser['id'];
        $data     = json_decode(file_get_contents('php://input'));
        $court_id = (int)($data->court_id ?? 0);
        $phone    = trim((string)($data->phone ?? ''));
        $rawRole  = trim((string)($data->role ?? ''));
        $role     = $rawRole === '' ? StaffAccess::MANAGER : StaffAccess::role($rawRole);

        if (!$court_id || $phone === '') {
            http_response_code(400);
            echo json_encode(['message' => 'court_id and phone required']);
            return;
        }
        if (AccountLookup::normalize($phone) === '') {
            http_response_code(400);
            echo json_encode(['message' => 'Enter a 10-digit Indian mobile number']);
            return;
        }
        if ($role === null) {
            http_response_code(400);
            echo json_encode(['message' => 'Role must be manager or viewer']);
            return;
        }

        // Verify ownership
        $chk = $this->db->prepare("SELECT id FROM courts WHERE id = ? AND owner_id = ?");
        $chk->execute([$court_id, $owner_id]);
        if (!$chk->fetch()) {
            http_response_code(403); echo json_encode(['message' => 'Forbidden']); return;
        }

        $user = AccountLookup::byPhone($this->db, $phone);
        if (!$user) {
            // New to KoCourt: create the account here. They sign in later with this number and an OTP.
            $name = trim((string)($data->name ?? ''));
            if ($name === '' || mb_strlen($name) > 100) {
                http_response_code(422);
                echo json_encode(['message' => "Enter the staff member's name"]);
                return;
            }
            $account = new User();
            $account->name  = $name;
            $account->phone = AccountLookup::normalize($phone); // login looks up the bare 10 digits
            $account->role  = 'user';
            try {
                $created = $account->create();
            } catch (PDOException $e) {
                $created = false;
            }
            $user = $created ? AccountLookup::byPhone($this->db, $phone) : null;
            if (!$user) {
                http_response_code(500);
                echo json_encode(['message' => 'Could not create the staff account']);
                return;
            }
        }

        if ((int)$user['id'] === $owner_id) {
            http_response_code(400);
            echo json_encode(['message' => 'You cannot add yourself as staff']);
            return;
        }

        try {
            $ins = $this->db->prepare("
                INSERT INTO court_staff (court_id, user_id, added_by, role) VALUES (?, ?, ?, ?)
            ");
            $ins->execute([$court_id, $user['id'], $owner_id, $role]);
            $newId = (int)$this->db->lastInsertId();

            echo json_encode([
                'message' => "{$user['name']} added as {$role}",
                'staff'   => [
                    'id'         => $newId,
                    'user_id'    => $user['id'],
                    'name'       => $user['name'],
                    'phone'      => $user['phone'],
                    'avatar_url' => $user['avatar_url'],
                    'role'       => $role,
                ],
            ]);
        } catch (PDOException $e) {
            if ($e->getCode() === '23000') {
                http_response_code(409);
                echo json_encode(['message' => "{$user['name']} is already staff for this court"]);
            } else {
                http_response_code(500);
                echo json_encode(['message' => 'Failed to add staff']);
            }
        }
    }

    // POST /court-staff/:id/role  { role }
    public function setRole(int $id): void
    {
        $authUser = Auth::require();
        $owner_id = (int)$authUser['id'];
        $data = json_decode(file_get_contents('php://input'));
        $role = StaffAccess::role($data->role ?? null);
        if ($role === null) {
            http_response_code(400);
            echo json_encode(['message' => 'Role must be manager or viewer']);
            return;
        }
        $chk = $this->db->prepare("
            SELECT cs.id FROM court_staff cs
            JOIN courts c ON c.id = cs.court_id
            WHERE cs.id = ? AND c.owner_id = ?
        ");
        $chk->execute([$id, $owner_id]);
        if (!$chk->fetch()) {
            http_response_code(403);
            echo json_encode(['message' => 'Forbidden']);
            return;
        }
        $this->db->prepare('UPDATE court_staff SET role = ? WHERE id = ?')->execute([$role, $id]);
        echo json_encode(['message' => 'Role updated', 'role' => $role]);
    }

    // DELETE /court-staff/:id
    public function remove(int $id): void
    {
        $authUser = Auth::require();
        $owner_id = (int)$authUser['id'];

        // Verify the record belongs to a court owned by this owner
        $chk = $this->db->prepare("
            SELECT cs.id FROM court_staff cs
            JOIN courts c ON c.id = cs.court_id
            WHERE cs.id = ? AND c.owner_id = ?
        ");
        $chk->execute([$id, $owner_id]);
        if (!$chk->fetch()) {
            http_response_code(403); echo json_encode(['message' => 'Forbidden']); return;
        }

        $this->db->prepare("DELETE FROM court_staff WHERE id = ?")->execute([$id]);
        echo json_encode(['message' => 'Staff member removed']);
    }

    // GET /court-staff/my-courts
    // Returns courts + minimal court data where this user is staff
    public function myCourts(): void
    {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];

        $stmt = $this->db->prepare("
            SELECT cs.id AS staff_id, cs.role,
                   c.id, c.name, c.type, c.location, c.image_url, c.hourly_rate, c.owner_id,
                   u.name AS owner_name, u.phone AS owner_phone
            FROM court_staff cs
            JOIN courts c ON c.id = cs.court_id
            JOIN users  u ON u.id = c.owner_id
            WHERE cs.user_id = ?
            ORDER BY cs.created_at ASC
        ");
        $stmt->execute([$user_id]);
        echo json_encode(['courts' => $stmt->fetchAll(PDO::FETCH_ASSOC)]);
    }
}
