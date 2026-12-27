<?php

require_once __DIR__ . '/AdminAccess.php';

require_once __DIR__ . '/AdminLog.php';

/**
 * Admins manage any business through the owner's own pages (docs/admin/DASHBOARD.md, PR 9).
 * The owner calls already let a full admin in; this class writes each change an admin makes
 * to a business they don't own or work at into the admin log, once the change has succeeded.
 */
final class AdminManage
{
    /** What a change on an owner page is, in words for the log, by its route. */
    public static function words(array $seg, string $method = 'POST'): ?string
    {
        $a = $seg[0] ?? '';
        $b = $seg[2] ?? '';
        if ($a === 'places' && ($seg[1] ?? '') === 'installments') return 'Recorded a balance as paid';
        if ($a === 'places') {
            $last = $seg[4] ?? '';
            return [
                'setup' => 'Changed the setup', 'sessions' => 'Changed a session', 'rates' => 'Changed a special-date price',
                'diary' => $last === 'cancel' ? 'Removed a diary booking' : 'Added a diary booking', 'menu' => 'Changed the menu',
                'batches' => 'Added a batch', 'appointments' => 'Added an appointment', 'visits' => 'Added a visit', 'licence' => 'Sent a licence',
            ][$b] ?? null;
        }
        if ($a === 'courts' && isset($seg[1]) && ctype_digit((string)$seg[1]) && !isset($seg[2])) return 'Changed the business details';
        if ($a === 'blocked-slots') return 'Blocked or opened dates';
        if ($a === 'bookings' && isset($seg[1]) && ctype_digit((string)$seg[1])) {
            if (!isset($seg[2])) return ['DELETE' => 'Cancelled a booking', 'PUT' => 'Changed a booking'][$method] ?? null;
            return ['collect' => 'Recorded a booking as paid', 'attendance' => 'Marked who came'][$seg[2]] ?? null;
        }
        if ($a === 'enquiries') return ['quote' => 'Sent a quote', 'decline' => 'Declined an enquiry'][$b] ?? null;
        if ($a === 'appointments') return ['mark' => 'Marked an appointment', 'cancel' => 'Cancelled an appointment'][$b] ?? null;
        if ($a === 'visits') return ['mark' => 'Marked a visit', 'cancel' => 'Cancelled a visit'][$b] ?? null;
        if ($a === 'batches') return $b === 'students' ? 'Added a student' : ($b === '' ? 'Changed a batch' : null);
        if ($a === 'students') return ['paid' => 'Marked a fee paid', 'leave' => 'Removed a student'][$b] ?? null;
        return null;
    }

    /** The business a change on an owner page belongs to, or null. */
    public static function courtFor(PDO $db, array $seg, array $body): ?int
    {
        $a = $seg[0] ?? '';
        $id = isset($seg[1]) && ctype_digit((string)$seg[1]) ? (int)$seg[1] : null;
        $lookup = function (string $sql, ?int $key) use ($db): ?int {
            if ($key === null) return null;
            $s = $db->prepare($sql);
            $s->execute([$key]);
            $v = $s->fetchColumn();
            return $v === false || $v === null ? null : (int)$v;
        };
        if ($a === 'places' && ($seg[1] ?? '') === 'installments') {
            $i = isset($seg[2]) && ctype_digit((string)$seg[2]) ? (int)$seg[2] : null;
            return $lookup('SELECT b.court_id FROM booking_installments i JOIN bookings b ON b.booking_group = i.booking_group WHERE i.id = ? LIMIT 1', $i);
        }
        if ($a === 'places' || $a === 'courts') return $id;
        if ($a === 'blocked-slots') {
            if ($id !== null) return $lookup('SELECT court_id FROM blocked_slots WHERE id = ?', $id);
            return isset($body['court_id']) && is_numeric($body['court_id']) ? (int)$body['court_id'] : null;
        }
        return match ($a) {
            'enquiries' => $lookup('SELECT court_id FROM hall_enquiries WHERE id = ?', $id),
            'bookings', 'appointments', 'visits' => $lookup('SELECT court_id FROM bookings WHERE id = ?', $id),
            'batches' => $lookup('SELECT court_id FROM class_batches WHERE id = ?', $id),
            'students' => $lookup('SELECT b.court_id FROM class_students s JOIN class_batches b ON b.id = s.batch_id WHERE s.id = ?', $id),
            default => null,
        };
    }

    /** Whether this user is a full admin acting on a business that isn't theirs. */
    public static function actingAsAdmin(PDO $db, array $user, int $courtId): bool
    {
        if (!in_array($user['role'] ?? '', ['admin', AdminAccess::STAFF_ROLE], true)) return false;
        $s = $db->prepare('SELECT owner_id FROM courts WHERE id = ?');
        $s->execute([$courtId]);
        $owner = $s->fetchColumn();
        if ($owner === false || (int)$owner === (int)$user['id']) return false;
        try {
            $s = $db->prepare('SELECT 1 FROM court_staff WHERE court_id = ? AND user_id = ?');
            $s->execute([$courtId, (int)$user['id']]);
            if ($s->fetchColumn()) return false;
        } catch (PDOException $e) {
            // No staff table: only the owner counts as the business's own.
        }
        return true;
    }

    /**
     * Called once per request, before routing. For a change (not a read) to a business by an
     * admin who isn't its owner or staff, the log is written after the reply, if it succeeded.
     * The court is looked up first: a cancel or a removal can change what the lookup finds.
     */
    public static function watch(array $seg): void
    {
        $method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
        if (!in_array($method, ['POST', 'PUT', 'PATCH', 'DELETE'], true)) return;
        $words = self::words($seg, $method);
        if ($words === null) return;
        try {
            $user = Auth::user();
            if (!$user || !in_array($user['role'] ?? '', ['admin', AdminAccess::STAFF_ROLE], true)) return;
            $db = Database::getConnection();
            $raw = file_get_contents('php://input') ?: '';
            $body = json_decode($raw, true);
            $courtId = self::courtFor($db, $seg, is_array($body) ? $body : []);
            if ($courtId === null || !self::actingAsAdmin($db, $user, $courtId)) return;
        } catch (Throwable $e) {
            return; // the log never stops the change itself
        }
        $path = implode('/', array_map('strval', $seg));
        register_shutdown_function(function () use ($db, $user, $courtId, $words, $path) {
            $code = http_response_code();
            if (!is_int($code) || $code < 200 || $code >= 300) return;
            try { AdminLog::write($db, $user, 'business_change', $courtId, null, ['what' => $words, 'path' => mb_substr($path, 0, 120)]); }
            catch (Throwable $e) { /* the change is done; a lost log line is logged by PHP */ error_log('admin log: ' . $e->getMessage()); }
        });
    }
}
