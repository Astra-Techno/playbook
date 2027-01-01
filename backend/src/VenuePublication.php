<?php

require_once __DIR__ . '/Push.php';

require_once __DIR__ . '/AdminAccess.php';

require_once __DIR__ . '/AdminLog.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';
require_once __DIR__ . '/OnboardingCase.php';

/**
 * Review and going public (plan PR 5).
 *
 *   draft ──submit──▶ pending_review ──admin approves──▶ approved ──owner: Start taking bookings──▶ live
 *                          │                                                         ▲
 *                          └──admin asks for changes──▶ changes_requested ──submit──┘ (back to review)
 *
 * A setup confirmed by its owner is submitted at once, so the admin check happens in the
 * background during the desk-only first week. Only the owner presses Start taking bookings,
 * and only for the venue exactly as approved: if the owner, the map pin, the address, the name
 * or the courts changed since, it goes back for review. A live venue keeps its ordinary pause
 * switch. An admin can suspend a venue (hidden, no new bookings) and restore it.
 */
final class VenuePublication
{
    public static function load(PDO $db, int $courtId): array
    {
        $court = VenuePublicationPolicy::load($db, $courtId);
        if (!$court) OnboardingCase::fail(404, 'NOT_FOUND', 'Venue not found.');
        return $court;
    }

    /** What is ready and what is missing before the venue can go public. */
    public static function readiness(PDO $db, array $court): array
    {
        $checks = [];
        $add = function (string $code, bool $ok, string $message) use (&$checks) {
            $checks[] = ['code' => $code, 'ok' => $ok, 'message' => $message];
        };
        $add('OWNER', !empty($court['owner_id']), 'The owner has confirmed the venue.');
        $hasPin = is_numeric($court['lat'] ?? null) && is_numeric($court['lng'] ?? null) && ((float)$court['lat'] !== 0.0 || (float)$court['lng'] !== 0.0);
        $add('LOCATION', $hasPin, 'Players can find the venue on the map.');
        $add('PRICE', (float)($court['hourly_rate'] ?? 0) > 0, 'An hourly price is set.');
        $open = substr((string)($court['open_time'] ?? ''), 0, 5);
        $close = substr((string)($court['close_time'] ?? ''), 0, 5);
        $hoursOk = preg_match('/^\d\d:\d\d$/', $open) && preg_match('/^\d\d:\d\d$/', $close) && ($close === '00:00' || $close > $open);
        $add('HOURS', (bool)$hoursOk, 'Opening hours are set.');
        $payAtVenue = (int)($court['pay_at_venue'] ?? 0) === 1;
        $online = false;
        try {
            require_once __DIR__ . '/CommerceSettings.php';
            $online = (bool)(CommerceSettings::load($db, (int)$court['id'])['checkout.enabled'] ?? false);
        } catch (Throwable $e) {
        }
        $add('PAYMENT', $payAtVenue || $online, 'Players have a way to pay (at the desk or online).');
        $claim = $court['claim_status'] ?? null;
        $add('CLAIM', $claim === null || $claim === '' || $claim === 'approved', 'Any claim on the venue is approved.');
        return $checks;
    }

    public static function ready(array $checks): bool
    {
        foreach ($checks as $c) if (!$c['ok']) return false;
        return true;
    }

    /** What the identity of the venue looks like now; approval covers exactly this. */
    public static function fingerprint(PDO $db, array $court): string
    {
        $spaces = $db->prepare('SELECT id FROM sub_courts WHERE court_id = ? ORDER BY id');
        $spaces->execute([(int)$court['id']]);
        return hash('sha256', json_encode([
            (int)$court['owner_id'],
            trim((string)$court['name']),
            trim((string)($court['location'] ?? '')),
            $court['lat'] === null ? null : round((float)$court['lat'], 5),
            $court['lng'] === null ? null : round((float)$court['lng'], 5),
            array_map('intval', $spaces->fetchAll(PDO::FETCH_COLUMN)),
        ]));
    }

    /** The owner's status card: state, checks and which button to show. */
    public static function status(PDO $db, array $court, ?string $today = null): array
    {
        $state = VenuePublicationPolicy::state($court);
        $checks = self::readiness($db, $court);
        $changed = $state === VenuePublicationPolicy::APPROVED && !empty($court['approved_fingerprint']) && !hash_equals((string)$court['approved_fingerprint'], self::fingerprint($db, $court));
        $since = $court['setup_confirmed_at'] ?? $court['created_at'] ?? null;
        $day = null;
        if ($since) {
            $today ??= substr(OnboardingCase::now(), 0, 10);
            $day = (int)(new DateTimeImmutable(substr((string)$since, 0, 10)))->diff(new DateTimeImmutable($today))->days + 1;
        }
        return [
            'state' => $state,
            'is_public' => VenuePublicationPolicy::visible($court),
            'bookable' => VenuePublicationPolicy::bookable($court),
            'suspended' => !empty($court['suspended_at']),
            'checks' => $checks,
            'ready' => self::ready($checks),
            'review_note' => $court['review_note'] ?? null,
            'changed_since_approval' => $changed,
            'can_submit' => in_array($state, [VenuePublicationPolicy::DRAFT, VenuePublicationPolicy::CHANGES_REQUESTED], true) && self::ready($checks),
            'can_publish' => $state === VenuePublicationPolicy::APPROVED && !$changed && self::ready($checks) && empty($court['suspended_at']),
            'published_at' => $court['published_at'] ?? null,
            'first_week_day' => $state === VenuePublicationPolicy::LIVE ? null : $day,
        ];
    }

    private static function assertOwner(array $court, array $user): void
    {
        if ((int)$court['owner_id'] !== (int)$user['id'] && !AdminAccess::allowed($user, 'businesses')) {
            OnboardingCase::fail(403, 'FORBIDDEN', 'Only the venue owner can do this.');
        }
    }

    private static function move(PDO $db, int $courtId, array $from, string $to, array $extra = []): void
    {
        $sets = ['publication_state = ?'];
        $vals = [$to];
        foreach ($extra as $col => $val) {
            $sets[] = "$col = ?";
            $vals[] = $val;
        }
        $marks = implode(',', array_fill(0, count($from), '?'));
        $stmt = $db->prepare('UPDATE courts SET ' . implode(', ', $sets) . " WHERE id = ? AND publication_state IN ($marks)");
        $stmt->execute(array_merge($vals, [$courtId], $from));
        if ($stmt->rowCount() !== 1) OnboardingCase::fail(409, 'STATE_CHANGED', 'The venue’s status just changed. Reload and try again.');
    }

    /** Owner (or the onboarding confirm) asks KoCourt to check the venue. */
    public static function submit(PDO $db, array $user, int $courtId): array
    {
        $court = self::load($db, $courtId);
        self::assertOwner($court, $user);
        $state = VenuePublicationPolicy::state($court);
        if ($state === VenuePublicationPolicy::PENDING_REVIEW) return self::status($db, $court);
        if (!in_array($state, [VenuePublicationPolicy::DRAFT, VenuePublicationPolicy::CHANGES_REQUESTED, VenuePublicationPolicy::APPROVED], true)) {
            OnboardingCase::fail(409, 'NOT_A_DRAFT', 'This venue is already public.');
        }
        $checks = self::readiness($db, $court);
        if (!self::ready($checks)) {
            $missing = array_column(array_filter($checks, fn($c) => !$c['ok']), 'message');
            OnboardingCase::fail(422, 'NOT_READY', 'Finish these first: ' . implode(' ', $missing));
        }
        self::move($db, $courtId, [$state], VenuePublicationPolicy::PENDING_REVIEW, ['review_note' => null, 'approved_fingerprint' => null]);
        return self::status($db, self::load($db, $courtId));
    }

    /**
     * Right after the owner confirms a setup: start the first week's clock and, when nothing is
     * missing, send the venue for KoCourt's check so approval happens in the background.
     */
    public static function afterSetupConfirmed(PDO $db, int $courtId): string
    {
        $db->prepare('UPDATE courts SET setup_confirmed_at = ? WHERE id = ?')->execute([OnboardingCase::now(), $courtId]);
        $court = self::load($db, $courtId);
        if (VenuePublicationPolicy::state($court) !== VenuePublicationPolicy::DRAFT || !self::ready(self::readiness($db, $court))) {
            return VenuePublicationPolicy::state($court);
        }
        $db->prepare("UPDATE courts SET publication_state = 'pending_review' WHERE id = ? AND publication_state = 'draft'")->execute([$courtId]);
        return VenuePublicationPolicy::PENDING_REVIEW;
    }

    /** Admin: approve, ask for changes (with a reason), suspend or restore. */
    public static function review(PDO $db, array $admin, int $courtId, string $action, string $note = ''): array
    {
        if (!AdminAccess::allowed($admin, 'businesses')) OnboardingCase::fail(403, 'FORBIDDEN', 'Admins only.');
        $court = self::load($db, $courtId);
        $note = OnboardingCase::cut(trim($note), 500);
        $now = OnboardingCase::now();
        switch ($action) {
            case 'approve':
                $checks = self::readiness($db, $court);
                if (!self::ready($checks)) OnboardingCase::fail(422, 'NOT_READY', 'This venue is missing something the owner has to fix first.');
                self::move($db, $courtId, [VenuePublicationPolicy::PENDING_REVIEW], VenuePublicationPolicy::APPROVED, [
                    'approved_fingerprint' => self::fingerprint($db, $court),
                    'approved_revision' => (int)($court['approved_revision'] ?? 0) + 1,
                    'review_note' => $note === '' ? null : $note,
                ]);
                break;
            case 'request_changes':
                if ($note === '') OnboardingCase::fail(422, 'REASON_REQUIRED', 'Say what the owner needs to change.');
                self::move($db, $courtId, [VenuePublicationPolicy::PENDING_REVIEW, VenuePublicationPolicy::APPROVED], VenuePublicationPolicy::CHANGES_REQUESTED, ['review_note' => $note]);
                break;
            case 'suspend':
                if ($note === '') OnboardingCase::fail(422, 'REASON_REQUIRED', 'Say why the venue is suspended.');
                $db->prepare('UPDATE courts SET suspended_at = ?, review_note = ? WHERE id = ?')->execute([$now, $note, $courtId]);
                break;
            case 'restore':
                $db->prepare('UPDATE courts SET suspended_at = NULL WHERE id = ?')->execute([$courtId]);
                break;
            default:
                OnboardingCase::fail(422, 'ACTION_INVALID', 'Unknown review action.');
        }
        AdminLog::write($db, $admin, 'venue_' . $action, $courtId, null, $note === '' ? [] : ['note' => $note]);
        return self::status($db, self::load($db, $courtId));
    }

    /**
     * Owner: Start taking bookings. Only the exact approved venue goes public; one that changed
     * since approval goes back for review instead.
     */
    public static function publish(PDO $db, array $user, int $courtId): array
    {
        $court = self::load($db, $courtId);
        self::assertOwner($court, $user);
        $state = VenuePublicationPolicy::state($court);
        if ($state === VenuePublicationPolicy::LIVE) return ['status' => self::status($db, $court), 'notified' => 0];
        if ($state !== VenuePublicationPolicy::APPROVED) OnboardingCase::fail(409, 'NOT_APPROVED', 'KoCourt has not finished checking this venue yet.');
        if (!empty($court['suspended_at'])) OnboardingCase::fail(409, 'SUSPENDED', 'This venue is suspended. Contact KoCourt.');
        if (!self::ready(self::readiness($db, $court))) OnboardingCase::fail(422, 'NOT_READY', 'Something the venue needs is missing. Check the list on this screen.');
        if (empty($court['approved_fingerprint']) || !hash_equals((string)$court['approved_fingerprint'], self::fingerprint($db, $court))) {
            self::move($db, $courtId, [VenuePublicationPolicy::APPROVED], VenuePublicationPolicy::PENDING_REVIEW, ['approved_fingerprint' => null]);
            OnboardingCase::fail(409, 'CHANGED_SINCE_APPROVAL', 'The venue’s name, address, map pin or courts changed after KoCourt checked it, so it has gone back for a quick check.');
        }
        $now = OnboardingCase::now();
        self::move($db, $courtId, [VenuePublicationPolicy::APPROVED], VenuePublicationPolicy::LIVE, ['published_at' => $now, 'accepting_bookings' => 1]);
        return ['status' => self::status($db, self::load($db, $courtId)), 'notified' => self::tellInterestedPlayers($db, $courtId, (string)$court['name'])];
    }

    /**
     * Players who asked for this venue on KoCourt hear that it is live, once, now that it is
     * bookable (a private draft never tells them).
     */
    private static function tellInterestedPlayers(PDO $db, int $courtId, string $name): int
    {
        try {
            $place = $db->prepare('SELECT id FROM places WHERE court_id = ? LIMIT 1');
            $place->execute([$courtId]);
            $placeId = $place->fetchColumn();
            if (!$placeId) return 0;
            $db->prepare("UPDATE places SET status = 'onboarded' WHERE id = ?")->execute([(int)$placeId]);
            $users = $db->prepare('SELECT DISTINCT user_id FROM service_requests WHERE place_id = ?');
            $users->execute([(int)$placeId]);
            $ins = $db->prepare("INSERT INTO user_notifications (user_id, type, title, body, court_id) VALUES (?, 'venue_live', ?, ?, ?)");
            $n = 0;
            foreach ($users->fetchAll(PDO::FETCH_COLUMN) as $uid) {
                $ins->execute([(int)$uid, 'A venue you requested is now on KoCourt!', "$name is now available for booking.", $courtId]);
                Push::sendToUser((int)$uid, "$name is now on KoCourt", 'The place you asked for can be booked now.', ['type' => 'venue_live', 'app' => 'customer', 'court_id' => (string)$courtId]);
                $n++;
            }
            return $n;
        } catch (PDOException $e) {
            return 0; // no places or notifications table on this install
        }
    }

    /** Admin queue: venues waiting for a check, oldest first. */
    public static function queue(PDO $db): array
    {
        $stmt = $db->query("SELECT c.*, u.name AS owner_name, u.phone AS owner_phone FROM courts c JOIN users u ON u.id = c.owner_id
                            WHERE c.publication_state IN ('pending_review', 'changes_requested', 'approved') OR c.suspended_at IS NOT NULL
                            ORDER BY FIELD(c.publication_state, 'pending_review', 'approved', 'changes_requested'), c.id");
        $out = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $c) {
            $out[] = [
                'id' => (int)$c['id'], 'name' => $c['name'], 'location' => $c['location'], 'owner_name' => $c['owner_name'], 'owner_phone' => $c['owner_phone'],
                'status' => self::status($db, $c),
            ];
        }
        return $out;
    }
}
