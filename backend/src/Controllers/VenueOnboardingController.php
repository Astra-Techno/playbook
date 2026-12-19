<?php

require_once __DIR__ . '/../OnboardingCase.php';
require_once __DIR__ . '/../MemberImport.php';
require_once __DIR__ . '/../StaffAccess.php';

/**
 * Venue routes that onboarding adds, registered before the generic /courts handlers.
 *
 * Members (plan PR 4):
 *   POST /courts/{id}/members/{user}/collect-due   { amount, method: cash|external_upi }   owner or manager
 *   POST /courts/{id}/members/{user}/phone         { phone }                               owner or manager
 *   POST /courts/{id}/member-reminders             { on: bool }                            owner
 *   GET  /courts/{id}/member-import/undo           dry run: what undo would remove         owner
 *   POST /courts/{id}/member-import/undo           undo within 24 hours                    owner
 */
class VenueOnboardingController
{
    /** True when this controller handled the request. */
    public static function matches(array $seg): bool
    {
        if (($seg[0] ?? '') !== 'courts' || !isset($seg[1]) || !ctype_digit((string)$seg[1])) return false;
        $a = $seg[2] ?? '';
        if ($a === 'members' && isset($seg[3]) && ctype_digit((string)$seg[3]) && in_array($seg[4] ?? '', ['collect-due', 'phone'], true) && !isset($seg[5])) return true;
        if ($a === 'member-reminders' && !isset($seg[3])) return true;
        if ($a === 'member-import' && ($seg[3] ?? '') === 'undo' && !isset($seg[4])) return true;
        return false;
    }

    public function handle(array $seg): void
    {
        $user = Auth::require();
        $db = Database::getConnection();
        $courtId = (int)$seg[1];
        $method = $_SERVER['REQUEST_METHOD'];
        try {
            $body = $this->body();
            $court = $db->prepare('SELECT id, owner_id FROM courts WHERE id = ?');
            $court->execute([$courtId]);
            $venue = $court->fetch(PDO::FETCH_ASSOC);
            if (!$venue) OnboardingCase::fail(404, 'NOT_FOUND', 'Venue not found.');
            $isOwner = (int)$venue['owner_id'] === (int)$user['id'] || ($user['role'] ?? '') === 'admin';

            if (($seg[2] ?? '') === 'members') {
                if ($method !== 'POST') OnboardingCase::fail(405, 'METHOD', 'Use POST.');
                if (!StaffAccess::canAtVenue($db, $courtId, $user, 'members')) OnboardingCase::fail(403, 'FORBIDDEN', 'Only the owner or a manager can do this.');
                $memberId = (int)$seg[3];
                if ($seg[4] === 'collect-due') {
                    $paise = (int)round((float)($body['amount'] ?? 0) * 100);
                    $this->json(MemberImport::collect($db, $courtId, $memberId, $paise, (string)($body['method'] ?? ''), (int)$user['id']));
                    return;
                }
                $this->json(MemberImport::addPhone($db, $courtId, $memberId, (string)($body['phone'] ?? '')));
                return;
            }
            if (!$isOwner) OnboardingCase::fail(403, 'FORBIDDEN', 'Only the venue owner can do this.');
            if (($seg[2] ?? '') === 'member-reminders' && $method === 'POST') {
                $on = !empty($body['on']);
                $count = MemberImport::setReminders($db, $courtId, $on);
                $this->json(['on' => $on, 'memberships' => $count]);
                return;
            }
            if (($seg[2] ?? '') === 'member-import') {
                if ($method === 'GET') {
                    $this->json(MemberImport::undo($db, $courtId, true));
                    return;
                }
                if ($method === 'POST') {
                    $this->json(MemberImport::undo($db, $courtId));
                    return;
                }
            }
            OnboardingCase::fail(404, 'NOT_FOUND', 'Not found.');
        } catch (OnboardingError $e) {
            http_response_code($e->status);
            $this->json(['code' => $e->errorCode, 'message' => $e->getMessage()]);
        } catch (JsonException $e) {
            http_response_code(422);
            $this->json(['code' => 'BAD_JSON', 'message' => 'The request could not be read.']);
        }
    }

    private function body(): array
    {
        $raw = file_get_contents('php://input');
        if ($raw === '' || $raw === false) return [];
        $data = json_decode($raw, true, 512, JSON_THROW_ON_ERROR);
        return is_array($data) ? $data : [];
    }

    private function json(array $data): void
    {
        echo json_encode($data, JSON_UNESCAPED_UNICODE);
    }
}
