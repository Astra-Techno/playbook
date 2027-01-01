<?php

require_once __DIR__ . '/../AdminAccess.php';

require_once __DIR__ . '/../AdminLog.php';
require_once __DIR__ . '/../LicenceCheck.php';
require_once __DIR__ . '/../VenuePublicationPolicy.php';

/**
 * Licence checks (docs/services/LICENCES.md). The user always comes from the token.
 *
 *   GET  /places/:id/licence           owner: what to send and where the check stands
 *   POST /places/:id/licence           owner, multipart: number, holder_name, issued_by, valid_until | no_end_date, file
 *   GET  /licences/:id/file            owner or admin: the certificate (private)
 *   GET  /admin/licences?status=       admin: waiting (default), approved, rejected or revoked
 *   POST /admin/licences/:id/review    admin: {action: approve|reject|revoke, reason, valid_until | no_end_date}
 */
class LicenceController
{
    public function forPlace(int $placeId): void
    {
        $this->run(function (PDO $db, array $user) use ($placeId) {
            $court = VenuePublicationPolicy::load($db, $placeId);
            // Only the owner sends a licence; staff don't see it.
            if (!$court || !$this->owns($court, $user)) throw new DomainException('Place not found', 404);
            if (!LicenceCheck::needed($court['category'] ?? null) && $_SERVER['REQUEST_METHOD'] === 'POST') throw new InvalidArgumentException('This kind of business needs no licence check');
            if ($_SERVER['REQUEST_METHOD'] === 'GET') return LicenceCheck::forOwner($db, $court);
            if ($_SERVER['REQUEST_METHOD'] !== 'POST') throw new DomainException('Method not allowed', 405);
            $out = LicenceCheck::submit($db, $court, $user, $_POST, $_FILES['file'] ?? null);
            http_response_code(201);
            return ['message' => 'Sent. Reservd checks it within two working days.'] + $out;
        });
    }

    public function file(int $id): void
    {
        $user = Auth::require();
        $db = Database::getConnection();
        $r = LicenceCheck::find($db, $id);
        $path = $r && ($this->owns(['owner_id' => $r['owner_id']], $user)) ? LicenceCheck::filePath($r) : null;
        if (!$path) {
            header('Content-Type: application/json');
            http_response_code(404);
            echo json_encode(['message' => 'Not found']);
            return;
        }
        header('Content-Type: ' . $r['file_type']);
        header('Content-Length: ' . filesize($path));
        header('Content-Disposition: inline; filename="licence-' . $id . '.' . pathinfo($path, PATHINFO_EXTENSION) . '"');
        header('Cache-Control: private, no-store');
        header('X-Content-Type-Options: nosniff');
        readfile($path);
    }

    public function admin(array $seg): void
    {
        $this->run(function (PDO $db, array $user) use ($seg) {
            if (!AdminAccess::allowed($user, $_SERVER['REQUEST_METHOD'] === 'GET' ? 'view' : 'businesses')) throw new DomainException('Not found', 404);
            $id = isset($seg[2]) && ctype_digit((string)$seg[2]) ? (int)$seg[2] : 0;
            if (!$id && $_SERVER['REQUEST_METHOD'] === 'GET') return ['licences' => LicenceCheck::queue($db, (string)($_GET['status'] ?? LicenceCheck::PENDING))];
            if ($id && ($seg[3] ?? '') === 'review' && $_SERVER['REQUEST_METHOD'] === 'POST') {
                $b = json_decode((string)file_get_contents('php://input'), true) ?: [];
                $action = (string)($b['action'] ?? '');
                $l = LicenceCheck::review($db, $id, $user, $action, $b);
                $court = $db->prepare('SELECT court_id FROM place_licences WHERE id = ?');
                $court->execute([$id]);
                AdminLog::write($db, $user, 'licence_' . $action, (int)$court->fetchColumn() ?: null, null,
                    array_filter(['licence' => $id, 'reason' => trim((string)($b['reason'] ?? ''))]));
                return ['message' => ['approve' => 'Approved. The business can now be found.', 'reject' => 'Rejected. The business is told why.', 'revoke' => 'Taken back. The business is hidden.'][$action], 'licence' => $l];
            }
            throw new DomainException('Not found', 404);
        });
    }

    private function owns(array $court, array $user): bool
    {
        return AdminAccess::allowed($user, 'businesses') || (int)($court['owner_id'] ?? 0) === (int)$user['id'];
    }

    private function run(callable $fn): void
    {
        header('Content-Type: application/json');
        $user = Auth::require();
        $db = Database::getConnection();
        try {
            echo json_encode($fn($db, $user));
        } catch (InvalidArgumentException $e) {
            http_response_code(422);
            echo json_encode(['message' => $e->getMessage()]);
        } catch (DomainException $e) {
            http_response_code(in_array($e->getCode(), [404, 405, 409], true) ? $e->getCode() : 400);
            echo json_encode(['message' => $e->getMessage()]);
        }
    }
}
