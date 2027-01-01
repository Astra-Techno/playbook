<?php

require_once __DIR__ . '/../../config/database.php';

class CourtPhotoController {

    // GET /api/court-photos?court_id=X
    public function index() {
        $court_id = (int)($_GET['court_id'] ?? 0);
        if (!$court_id) {
            http_response_code(400);
            echo json_encode(['message' => 'court_id required']);
            return;
        }
        $db   = Database::getConnection();
        // A photo waiting for KoCourt's approval shows only to the owner, marked as waiting.
        $viewer = Auth::user();
        $own = $db->prepare('SELECT owner_id FROM courts WHERE id = ?');
        $own->execute([$court_id]);
        $isOwner = $viewer && (int)$own->fetchColumn() === (int)$viewer['id'];
        $stmt = $db->prepare(
            "SELECT id, url, sort_order, pending FROM court_photos WHERE court_id = ?" . ($isOwner ? '' : ' AND pending = 0') . " ORDER BY sort_order ASC, id ASC"
        );
        $stmt->execute([$court_id]);
        http_response_code(200);
        $rows = array_map(fn($r) => ['id' => (int)$r['id'], 'url' => $r['url'], 'sort_order' => (int)$r['sort_order'], 'pending' => (bool)$r['pending']], $stmt->fetchAll(PDO::FETCH_ASSOC));
        echo json_encode(['photos' => $rows]);
    }

    // POST /api/court-photos  { court_id, url, sort_order? }
    public function create() {
        $authUser = Auth::require();
        $owner_id = (int)$authUser['id'];
        $data     = json_decode(file_get_contents('php://input'));
        $court_id = (int)($data->court_id ?? 0);
        $url      = trim($data->url ?? '');
        $sort     = (int)($data->sort_order ?? 0);

        if (!$court_id || !$url) {
            http_response_code(400);
            echo json_encode(['message' => 'court_id and url required']);
            return;
        }

        $db  = Database::getConnection();
        // Verify ownership
        $chk = $db->prepare("SELECT * FROM courts WHERE id=? AND owner_id=?");
        $chk->execute([$court_id, $owner_id]);
        $court = $chk->fetch(PDO::FETCH_ASSOC);
        if (!$court) {
            http_response_code(403);
            echo json_encode(['message' => 'Not authorised']);
            return;
        }

        // Once the business is listed, a new photo shows after KoCourt approves it.
        require_once __DIR__ . '/../ChangeRequests.php';
        $waits = ChangeRequests::needed($court);
        $stmt = $db->prepare(
            "INSERT INTO court_photos (court_id, url, sort_order, pending) VALUES (?,?,?,?)"
        );
        $stmt->execute([$court_id, $url, $sort, $waits ? 1 : 0]);
        $newId = (int)$db->lastInsertId();
        if ($waits) ChangeRequests::forPhoto($db, $court, $owner_id);
        http_response_code(201);
        echo json_encode(['message' => $waits ? 'Photo added. It shows once KoCourt approves it.' : 'Photo added.', 'id' => $newId, 'pending' => $waits]);
    }

    // DELETE /api/court-photos/:id
    public function delete($id) {
        $authUser = Auth::require();
        $owner_id = (int)$authUser['id'];
        if (!$id) {
            http_response_code(400);
            echo json_encode(['message' => 'photo id required']);
            return;
        }
        $db  = Database::getConnection();
        // Verify ownership via join
        $chk = $db->prepare(
            "SELECT cp.id FROM court_photos cp JOIN courts c ON c.id = cp.court_id WHERE cp.id=? AND c.owner_id=?"
        );
        $chk->execute([$id, $owner_id]);
        if (!$chk->fetch()) {
            http_response_code(403);
            echo json_encode(['message' => 'Not authorised']);
            return;
        }
        $court = $db->prepare('SELECT court_id FROM court_photos WHERE id = ?');
        $court->execute([$id]);
        $courtId = (int)$court->fetchColumn();
        $db->prepare("DELETE FROM court_photos WHERE id=?")->execute([$id]);
        require_once __DIR__ . '/../ChangeRequests.php';
        ChangeRequests::tidy($db, $courtId);
        http_response_code(200);
        echo json_encode(['message' => 'Photo deleted.']);
    }
}
