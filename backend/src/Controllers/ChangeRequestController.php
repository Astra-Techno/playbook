<?php

require_once __DIR__ . '/../AdminAccess.php';
require_once __DIR__ . '/../AdminLog.php';
require_once __DIR__ . '/../ChangeRequests.php';

/**
 * Changes to listed businesses, waiting for the Reservd team. The user always comes from the token.
 *
 *   GET  /admin/change-requests?status=       admin: pending (default), approved or rejected
 *   POST /admin/change-requests/:id/review    admin: {action: approve|reject, note}
 */
class ChangeRequestController
{
    public function admin(array $seg): void
    {
        header('Content-Type: application/json');
        $user = Auth::require();
        $db = Database::getConnection();
        try {
            if (!AdminAccess::allowed($user, $_SERVER['REQUEST_METHOD'] === 'GET' ? 'view' : 'businesses')) throw new DomainException('Not found', 404);
            $id = isset($seg[2]) && ctype_digit((string)$seg[2]) ? (int)$seg[2] : 0;
            if (!$id && $_SERVER['REQUEST_METHOD'] === 'GET') {
                echo json_encode(['requests' => ChangeRequests::queue($db, (string)($_GET['status'] ?? 'pending'))]);
                return;
            }
            if ($id && ($seg[3] ?? '') === 'review' && $_SERVER['REQUEST_METHOD'] === 'POST') {
                $b = json_decode((string)file_get_contents('php://input'), true) ?: [];
                $action = (string)($b['action'] ?? '');
                $note = trim((string)($b['note'] ?? ''));
                $r = match ($action) {
                    'approve' => ChangeRequests::approve($db, $id, $user),
                    'reject' => ChangeRequests::reject($db, $id, $user, $note),
                    default => throw new InvalidArgumentException('Approve or reject'),
                };
                AdminLog::write($db, $user, 'changes_' . $action, $r['court_id'], null, array_filter(['request' => $id, 'note' => $note]));
                echo json_encode([
                    'message' => $action === 'approve' ? 'Approved. The new details are live.' : 'Rejected. The business is told why.',
                    'request' => $r,
                ]);
                return;
            }
            throw new DomainException('Not found', 404);
        } catch (InvalidArgumentException $e) {
            http_response_code(422);
            echo json_encode(['message' => $e->getMessage()]);
        } catch (DomainException $e) {
            http_response_code(in_array($e->getCode(), [404, 405, 409], true) ? $e->getCode() : 400);
            echo json_encode(['message' => $e->getMessage()]);
        }
    }
}
