<?php

require_once __DIR__ . '/AccountLookup.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';

/**
 * Onboarding cases (plan PR 2). A case holds a venue's setup before its owner has
 * accepted it, so nobody gets temporary ownership of a real venue.
 *
 * Who can act:
 *   admin            every case; assigns executives; corrects a wrong owner number
 *   executive        cases with an active grant (created by them or assigned by an admin);
 *                    access ends when the owner accepts, or when the grant is revoked or expires
 *   intended owner   the signed-in user whose phone matches the case; sees and confirms it
 *
 * In-person handover (pilot): the owner signs in on their own phone with the number the
 * executive entered. OTP has proved the phone, so a matching number is the handover. No links.
 *
 * All writes check the case revision and return 409 on a stale one. Every change is logged
 * in onboarding_events (append only). Plain PDO, so the logic runs on MySQL and in tests on SQLite.
 */
final class OnboardingCase
{
    public const GRANT_DAYS = 14;
    public const STAGES = ['draft', 'ready', 'accepted', 'cancelled'];

    /** Thrown for a refused action; $status is the HTTP status the API returns. */
    public static function fail(int $status, string $code, string $message): never
    {
        throw new OnboardingError($status, $code, $message);
    }

    public static function now(): string
    {
        return (new DateTimeImmutable('now', new DateTimeZone('Asia/Kolkata')))->format('Y-m-d H:i:s');
    }

    // ── Who is who ──────────────────────────────────────────────────────────

    public static function isAdmin(?array $user): bool
    {
        return ($user['role'] ?? '') === 'admin';
    }

    /** An onboarding executive: an admin, or a user an admin added as an agent. */
    public static function isAgent(PDO $db, ?array $user): bool
    {
        if (!$user || empty($user['id'])) return false;
        if (self::isAdmin($user)) return true;
        try {
            $stmt = $db->prepare('SELECT active FROM onboarding_agents WHERE user_id = ?');
            $stmt->execute([(int)$user['id']]);
            return (int)$stmt->fetchColumn() === 1;
        } catch (PDOException $e) {
            return false;
        }
    }

    public static function setAgent(PDO $db, array $admin, string $phone, bool $active): array
    {
        if (!self::isAdmin($admin)) self::fail(403, 'FORBIDDEN', 'Only an admin can add executives.');
        $user = AccountLookup::byPhone($db, $phone);
        if (!$user) self::fail(404, 'NO_ACCOUNT', 'That number has no KoCourt account yet. Ask them to sign in once first.');
        $exists = $db->prepare('SELECT 1 FROM onboarding_agents WHERE user_id = ?');
        $exists->execute([(int)$user['id']]);
        if ($exists->fetchColumn()) {
            $db->prepare('UPDATE onboarding_agents SET active = ? WHERE user_id = ?')->execute([$active ? 1 : 0, (int)$user['id']]);
        } else {
            $db->prepare('INSERT INTO onboarding_agents (user_id, active, added_by, created_at) VALUES (?, ?, ?, ?)')
               ->execute([(int)$user['id'], $active ? 1 : 0, (int)$admin['id'], self::now()]);
        }
        if (!$active) {
            // A removed executive loses every open grant at once.
            $db->prepare('UPDATE onboarding_grants SET revoked_at = ? WHERE user_id = ? AND revoked_at IS NULL')
               ->execute([self::now(), (int)$user['id']]);
        }
        return ['user_id' => (int)$user['id'], 'name' => $user['name'] ?? '', 'active' => $active];
    }

    private static function phoneOf(array $user): string
    {
        return AccountLookup::normalize((string)($user['phone'] ?? ''));
    }

    public static function hasGrant(PDO $db, int $caseId, int $userId, ?string $now = null): bool
    {
        $stmt = $db->prepare('SELECT 1 FROM onboarding_grants WHERE case_id = ? AND user_id = ? AND revoked_at IS NULL AND expires_at > ?');
        $stmt->execute([$caseId, $userId, $now ?? self::now()]);
        return (bool)$stmt->fetchColumn();
    }

    /** owner | executive | admin | null (no access). */
    public static function roleFor(PDO $db, array $case, ?array $user, ?string $now = null): ?string
    {
        if (!$user || empty($user['id'])) return null;
        if (self::isAdmin($user)) return 'admin';
        $uid = (int)$user['id'];
        if (!empty($case['owner_id']) && (int)$case['owner_id'] === $uid) return 'owner';
        $phone = self::phoneOf($user);
        if (empty($case['accepted_at']) && empty($case['cancelled_at']) && $phone !== '' && $phone === (string)$case['intended_owner_phone']) {
            return 'owner';
        }
        // Executive access ends at acceptance.
        if (empty($case['accepted_at']) && empty($case['cancelled_at']) && self::isAgent($db, $user) && self::hasGrant($db, (int)$case['id'], $uid, $now)) {
            return 'executive';
        }
        return null;
    }

    public static function load(PDO $db, int $id): ?array
    {
        $stmt = $db->prepare('SELECT * FROM onboarding_cases WHERE id = ?');
        $stmt->execute([$id]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);
        return $row ?: null;
    }

    /** The case if the user may see it; 404 otherwise (never says a case exists). */
    public static function loadFor(PDO $db, int $id, ?array $user): array
    {
        $case = self::load($db, $id);
        if (!$case || self::roleFor($db, $case, $user) === null) self::fail(404, 'NOT_FOUND', 'Setup not found.');
        return $case;
    }

    // ── Create, list, save ──────────────────────────────────────────────────

    /**
     * $data: owner_phone (required unless self-service), place_id (optional, pre-fills from
     * the Places list), name (optional). An executive's case is granted to them at once.
     * A signed-in owner may start a self-service case for their own number.
     */
    public static function create(PDO $db, array $user, array $data): array
    {
        $agent = self::isAgent($db, $user);
        $source = $agent ? 'assisted' : 'self';
        $phone = $agent ? AccountLookup::normalize((string)($data['owner_phone'] ?? '')) : self::phoneOf($user);
        if ($phone === '') self::fail(422, 'OWNER_PHONE_INVALID', $agent ? 'Enter the owner’s 10-digit mobile number.' : 'Your account has no mobile number.');

        $draft = ['venue' => []];
        $placeId = isset($data['place_id']) && (int)$data['place_id'] > 0 ? (int)$data['place_id'] : null;
        if ($placeId !== null) {
            $place = self::place($db, $placeId);
            if (!$place) self::fail(404, 'PLACE_NOT_FOUND', 'That venue is not in the nearby list.');
            if (!empty($place['court_id'])) {
                self::fail(409, 'VENUE_ALREADY_ON_KOCOURT', 'This venue is already on KoCourt. Ask an admin to check who runs it.');
            }
            $draft['venue'] = array_filter([
                'name'     => $place['name'] ?? null,
                'location' => $place['address'] ?? null,
                'lat'      => isset($place['lat']) ? (float)$place['lat'] : null,
                'lng'      => isset($place['lng']) ? (float)$place['lng'] : null,
                'sport'    => $place['type'] ?? null,
                'image_url'=> $place['photo_reference'] ?? null,
            ], fn($v) => $v !== null && $v !== '');
        }
        $name = trim((string)($data['name'] ?? ''));
        if ($name !== '') $draft['venue']['name'] = self::cut($name, 120);

        // One open case per owner number and place keeps a double tap from making two.
        $dup = $db->prepare("SELECT id FROM onboarding_cases WHERE intended_owner_phone = ? AND accepted_at IS NULL AND cancelled_at IS NULL"
            . ($placeId !== null ? ' AND place_id = ?' : ' AND place_id IS NULL'));
        $dup->execute($placeId !== null ? [$phone, $placeId] : [$phone]);
        $existing = $dup->fetchColumn();
        if ($existing) {
            $case = self::load($db, (int)$existing);
            if (self::roleFor($db, $case, $user) !== null) return $case;
            self::fail(409, 'CASE_EXISTS', 'A setup for this owner is already open. Ask an admin to assign it to you.');
        }

        $now = self::now();
        $db->prepare('INSERT INTO onboarding_cases (source, place_id, assigned_user_id, intended_owner_phone, lead_stage, draft_json, revision, created_by, created_at, updated_at)
                      VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ?)')
           ->execute([$source, $placeId, $agent ? (int)$user['id'] : null, $phone, 'draft', json_encode($draft, JSON_UNESCAPED_UNICODE), (int)$user['id'], $now, $now]);
        $id = (int)$db->lastInsertId();
        if ($agent && !self::isAdmin($user)) self::grant($db, $id, (int)$user['id'], (int)$user['id'], $now);
        self::event($db, $id, (int)$user['id'], 'created', 1, ['source' => $source, 'place_id' => $placeId]);
        return self::load($db, $id);
    }

    /** Cases the user can work on: an admin sees all, an executive their granted ones, an owner theirs. */
    public static function listFor(PDO $db, array $user, array $filters = []): array
    {
        $params = [];
        if (self::isAdmin($user)) {
            $sql = 'SELECT c.* FROM onboarding_cases c WHERE 1 = 1';
        } else {
            $sql = 'SELECT c.* FROM onboarding_cases c WHERE (c.owner_id = ? OR (c.intended_owner_phone = ? AND c.accepted_at IS NULL AND c.cancelled_at IS NULL)';
            $params[] = (int)$user['id'];
            $params[] = self::phoneOf($user) ?: '-';
            if (self::isAgent($db, $user)) {
                $sql .= ' OR (c.accepted_at IS NULL AND c.cancelled_at IS NULL AND EXISTS (SELECT 1 FROM onboarding_grants g WHERE g.case_id = c.id AND g.user_id = ? AND g.revoked_at IS NULL AND g.expires_at > ?))';
                $params[] = (int)$user['id'];
                $params[] = self::now();
            }
            $sql .= ')';
        }
        if (!empty($filters['stage']) && in_array($filters['stage'], self::STAGES, true)) {
            $sql .= ' AND c.lead_stage = ?';
            $params[] = $filters['stage'];
        }
        if (empty($filters['include_closed'])) $sql .= ' AND c.cancelled_at IS NULL';
        $limit = max(1, min(100, (int)($filters['limit'] ?? 50)));
        $offset = max(0, (int)($filters['offset'] ?? 0));
        $sql .= " ORDER BY c.updated_at DESC, c.id DESC LIMIT $limit OFFSET $offset";
        $stmt = $db->prepare($sql);
        $stmt->execute($params);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }

    /** Cases waiting for this signed-in user to confirm (their phone matches). */
    public static function waitingFor(PDO $db, array $user): array
    {
        $phone = self::phoneOf($user);
        if ($phone === '') return [];
        $stmt = $db->prepare('SELECT * FROM onboarding_cases WHERE intended_owner_phone = ? AND accepted_at IS NULL AND cancelled_at IS NULL ORDER BY id');
        $stmt->execute([$phone]);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }

    public static function draft(array $case): array
    {
        $draft = json_decode((string)($case['draft_json'] ?? ''), true);
        return is_array($draft) ? $draft : [];
    }

    /**
     * Saves one step of the draft. $step names a top-level key of the draft; $value replaces it.
     * $validate (optional) checks and normalizes $value before saving.
     * Returns the updated case. 409 when $expectedRevision is stale.
     */
    public static function saveStep(PDO $db, array $user, int $id, int $expectedRevision, string $step, $value, ?callable $validate = null): array
    {
        $case = self::loadFor($db, $id, $user);
        if (!empty($case['accepted_at'])) self::fail(409, 'ALREADY_ACCEPTED', 'The owner has already confirmed this venue. Change it from the venue screens.');
        if (!empty($case['cancelled_at'])) self::fail(409, 'CANCELLED', 'This setup was cancelled.');
        if (!preg_match('/^[a-z_]{2,30}$/', $step)) self::fail(422, 'STEP_INVALID', 'Unknown setup step.');
        if ($validate) $value = $validate($value, $case);
        $draft = self::draft($case);
        $draft[$step] = $value;
        $json = json_encode($draft, JSON_UNESCAPED_UNICODE);
        $stmt = $db->prepare('UPDATE onboarding_cases SET draft_json = ?, revision = revision + 1, updated_at = ? WHERE id = ? AND revision = ? AND accepted_at IS NULL AND cancelled_at IS NULL');
        $stmt->execute([$json, self::now(), $id, $expectedRevision]);
        if ($stmt->rowCount() !== 1) self::fail(409, 'STALE_REVISION', 'Someone else changed this setup. Reload it and try again.');
        self::event($db, $id, (int)$user['id'], 'saved:' . $step, $expectedRevision + 1, ['step' => $step]);
        return self::load($db, $id);
    }

    // ── Assignment and grants ───────────────────────────────────────────────

    public static function grant(PDO $db, int $caseId, int $userId, int $by, ?string $now = null): void
    {
        $now ??= self::now();
        $expires = (new DateTimeImmutable($now, new DateTimeZone('Asia/Kolkata')))->modify('+' . self::GRANT_DAYS . ' days')->format('Y-m-d H:i:s');
        $db->prepare('INSERT INTO onboarding_grants (case_id, user_id, permissions, granted_by, expires_at, created_at) VALUES (?, ?, ?, ?, ?, ?)')
           ->execute([$caseId, $userId, 'setup,members', $by, $expires, $now]);
    }

    /** Admin assigns or reassigns an executive. Earlier grants on the case are revoked. */
    public static function assign(PDO $db, array $admin, int $id, int $agentId): array
    {
        if (!self::isAdmin($admin)) self::fail(403, 'FORBIDDEN', 'Only an admin can assign a setup.');
        $case = self::load($db, $id);
        if (!$case) self::fail(404, 'NOT_FOUND', 'Setup not found.');
        if (!empty($case['accepted_at']) || !empty($case['cancelled_at'])) self::fail(409, 'CLOSED', 'This setup is already closed.');
        $agent = $db->prepare('SELECT id, role FROM users WHERE id = ?');
        $agent->execute([$agentId]);
        $agentRow = $agent->fetch(PDO::FETCH_ASSOC);
        if (!$agentRow || !self::isAgent($db, $agentRow)) self::fail(422, 'NOT_AN_EXECUTIVE', 'That person is not an onboarding executive.');
        $now = self::now();
        $db->prepare('UPDATE onboarding_grants SET revoked_at = ? WHERE case_id = ? AND revoked_at IS NULL')->execute([$now, $id]);
        self::grant($db, $id, $agentId, (int)$admin['id'], $now);
        $db->prepare('UPDATE onboarding_cases SET assigned_user_id = ?, updated_at = ? WHERE id = ?')->execute([$agentId, $now, $id]);
        self::event($db, $id, (int)$admin['id'], 'assigned', (int)$case['revision'], ['assigned_user_id' => $agentId]);
        return self::load($db, $id);
    }

    /** Admin corrects a wrong owner number before acceptance. */
    public static function correctOwnerPhone(PDO $db, array $admin, int $id, string $phone): array
    {
        if (!self::isAdmin($admin)) self::fail(403, 'FORBIDDEN', 'Only an admin can change the owner number.');
        $mobile = AccountLookup::normalize($phone);
        if ($mobile === '') self::fail(422, 'OWNER_PHONE_INVALID', 'Enter a 10-digit mobile number.');
        $stmt = $db->prepare('UPDATE onboarding_cases SET intended_owner_phone = ?, revision = revision + 1, updated_at = ? WHERE id = ? AND accepted_at IS NULL AND cancelled_at IS NULL');
        $stmt->execute([$mobile, self::now(), $id]);
        if ($stmt->rowCount() !== 1) self::fail(409, 'CLOSED', 'This setup is already closed.');
        self::event($db, $id, (int)$admin['id'], 'owner_phone_corrected', 0, ['phone' => '******' . substr($mobile, -4)]);
        return self::load($db, $id);
    }

    public static function cancel(PDO $db, array $user, int $id): array
    {
        $case = self::loadFor($db, $id, $user);
        $role = self::roleFor($db, $case, $user);
        if (!in_array($role, ['admin', 'executive'], true) && !($role === 'owner' && $case['source'] === 'self')) {
            self::fail(403, 'FORBIDDEN', 'Only the KoCourt team can cancel this setup.');
        }
        $now = self::now();
        $stmt = $db->prepare("UPDATE onboarding_cases SET cancelled_at = ?, lead_stage = 'cancelled', updated_at = ? WHERE id = ? AND accepted_at IS NULL AND cancelled_at IS NULL");
        $stmt->execute([$now, $now, $id]);
        if ($stmt->rowCount() !== 1) self::fail(409, 'CLOSED', 'This setup is already closed.');
        $db->prepare('UPDATE onboarding_grants SET revoked_at = ? WHERE case_id = ? AND revoked_at IS NULL')->execute([$now, $id]);
        self::event($db, $id, (int)$user['id'], 'cancelled', (int)$case['revision'], []);
        return self::load($db, $id);
    }

    // ── Acceptance ──────────────────────────────────────────────────────────

    /**
     * The owner confirms the summary. Checks the phone and revision, then in one transaction:
     * locks the case, creates the private venue under the verified owner (and whatever the
     * $materialize callback adds: courts, prices, plans, members), revokes executive access.
     * A second tap, a second phone or a stale summary changes nothing.
     *
     * @param callable|null $materialize fn(PDO $db, array $case, int $ownerId, int $courtId): array extra results
     */
    public static function accept(PDO $db, array $user, int $id, int $expectedRevision, ?callable $materialize = null): array
    {
        $case = self::load($db, $id);
        if (!$case) self::fail(404, 'NOT_FOUND', 'Setup not found.');
        if (!empty($case['accepted_at'])) {
            if ((int)$case['owner_id'] === (int)$user['id']) {
                return ['case' => $case, 'court_id' => (int)$case['court_id'], 'already' => true];
            }
            self::fail(404, 'NOT_FOUND', 'Setup not found.');
        }
        if (!empty($case['cancelled_at'])) self::fail(409, 'CANCELLED', 'This setup was cancelled.');
        $phone = self::phoneOf($user);
        if ($phone === '' || $phone !== (string)$case['intended_owner_phone']) {
            // Wrong number: say only that this account cannot confirm it.
            self::fail(403, 'WRONG_OWNER', 'This setup is for a different phone number. Sign in with the owner’s number, or ask the KoCourt team to correct it.');
        }
        if ((int)$case['revision'] !== $expectedRevision) self::fail(409, 'STALE_REVISION', 'The setup changed while you were reading it. Check the summary again.');

        $draft = self::draft($case);
        $venue = $draft['venue'] ?? [];
        if (trim((string)($venue['name'] ?? '')) === '') self::fail(422, 'SETUP_INCOMPLETE', 'The venue has no name yet.');
        if (!empty($case['place_id'])) {
            $place = self::place($db, (int)$case['place_id']);
            if ($place && !empty($place['court_id'])) {
                self::fail(409, 'VENUE_ALREADY_ON_KOCOURT', 'This venue is already on KoCourt with an owner. The KoCourt team will check it.');
            }
        }

        $now = self::now();
        $db->beginTransaction();
        try {
            // The lock: only one acceptance can move the case from open to accepted.
            $lock = $db->prepare("UPDATE onboarding_cases SET accepted_at = ?, owner_id = ?, lead_stage = 'accepted', updated_at = ? WHERE id = ? AND revision = ? AND accepted_at IS NULL AND cancelled_at IS NULL");
            $lock->execute([$now, (int)$user['id'], $now, $id, $expectedRevision]);
            if ($lock->rowCount() !== 1) {
                $db->rollBack();
                self::fail(409, 'ALREADY_ACCEPTED', 'This setup was just confirmed or changed. Reload it.');
            }
            $courtId = self::createCourt($db, $venue, (int)$user['id']);
            $db->prepare('UPDATE onboarding_cases SET court_id = ? WHERE id = ?')->execute([$courtId, $id]);
            if (!empty($case['place_id'])) {
                $db->prepare("UPDATE places SET court_id = ?, status = 'contacted' WHERE id = ? AND court_id IS NULL")->execute([$courtId, (int)$case['place_id']]);
            }
            $extra = $materialize ? $materialize($db, $case, (int)$user['id'], $courtId) : [];
            $db->prepare('UPDATE onboarding_grants SET revoked_at = ? WHERE case_id = ? AND revoked_at IS NULL')->execute([$now, $id]);
            self::event($db, $id, (int)$user['id'], 'accepted', $expectedRevision, ['court_id' => $courtId]);
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        }
        return ['case' => self::load($db, $id), 'court_id' => $courtId, 'already' => false] + ['results' => $extra];
    }

    /** Creates the private venue row. Owner and state always come from here, never the draft. */
    private static function createCourt(PDO $db, array $venue, int $ownerId): int
    {
        $open = self::time($venue['open'] ?? null, '06:00:00');
        $close = self::time($venue['close'] ?? null, '22:00:00');
        $rate = (float)($venue['price_normal'] ?? $venue['hourly_rate'] ?? 0);
        $phone = AccountLookup::normalize((string)($venue['contact_phone'] ?? ''));
        $db->prepare('INSERT INTO courts (owner_id, name, type, description, location, hourly_rate, image_url, lat, lng, open_time, close_time,
                          morning_peak_start, morning_peak_end, evening_peak_start, evening_peak_end, peak_members_only, amenities,
                          landmark, contact_phone, pay_at_venue, publication_state)
                      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, NULL, ?, ?, ?, ?)')
           ->execute([
               $ownerId,
               self::cut(trim((string)$venue['name']), 120),
               self::sport($venue['sport'] ?? null),
               trim((string)($venue['description'] ?? '')),
               trim((string)($venue['location'] ?? '')),
               $rate > 0 ? $rate : 0,
               (string)($venue['image_url'] ?? ''),
               isset($venue['lat']) && $venue['lat'] !== '' ? (float)$venue['lat'] : null,
               isset($venue['lng']) && $venue['lng'] !== '' ? (float)$venue['lng'] : null,
               $open, $close,
               '05:00:00', '09:00:00',
               self::time($venue['evening_start'] ?? null, '17:00:00'),
               self::time($venue['evening_end'] ?? null, '21:00:00'),
               ($l = trim((string)($venue['landmark'] ?? ''))) === '' ? null : self::cut($l, 160),
               $phone === '' ? null : $phone,
               1, // desk-only first week: players who later book can pay at the venue
               VenuePublicationPolicy::DRAFT,
           ]);
        return (int)$db->lastInsertId();
    }

    /** At most $n characters, multibyte-safe without mbstring (shared hosting may lack it). */
    public static function cut(string $s, int $n): string
    {
        return preg_replace('/^(.{' . $n . '}).+$/us', '$1', $s) ?? $s;
    }

    public static function time($value, string $fallback): string
    {
        if (is_string($value) && preg_match('/^([01]?\d|2[0-3]):([0-5]\d)(:00)?$/', trim($value), $m)) {
            return sprintf('%02d:%02d:00', (int)$m[1], (int)$m[2]);
        }
        if ($value === '24:00' || $value === '00:00') return '00:00:00';
        return $fallback;
    }

    public static function sport($value): string
    {
        $s = strtolower(trim((string)$value));
        return preg_match('/^[a-z_ ]{2,30}$/', $s) ? $s : 'other';
    }

    private static function place(PDO $db, int $placeId): ?array
    {
        try {
            $stmt = $db->prepare('SELECT * FROM places WHERE id = ?');
            $stmt->execute([$placeId]);
            $row = $stmt->fetch(PDO::FETCH_ASSOC);
            return $row ?: null;
        } catch (PDOException $e) {
            return null;
        }
    }

    /** Append-only audit. Changes are redacted to field names and ids, never phones or member names. */
    public static function event(PDO $db, int $caseId, int $actorId, string $event, int $revision, array $changes): void
    {
        $db->prepare('INSERT INTO onboarding_events (case_id, actor_id, event, revision, changes, occurred_at) VALUES (?, ?, ?, ?, ?, ?)')
           ->execute([$caseId, $actorId, self::cut($event, 60), $revision, json_encode($changes, JSON_UNESCAPED_UNICODE), self::now()]);
    }

    /** What a client gets: no other people's phone numbers, the owner's masked for executives. */
    public static function present(PDO $db, array $case, ?array $user): array
    {
        $role = self::roleFor($db, $case, $user);
        $phone = (string)$case['intended_owner_phone'];
        return [
            'id'          => (int)$case['id'],
            'source'      => $case['source'],
            'stage'       => $case['lead_stage'],
            'revision'    => (int)$case['revision'],
            'place_id'    => $case['place_id'] !== null ? (int)$case['place_id'] : null,
            'court_id'    => $case['court_id'] !== null ? (int)$case['court_id'] : null,
            'owner_phone' => $role === 'admin' || $role === 'executive' ? $phone : '******' . substr($phone, -4),
            'accepted'    => !empty($case['accepted_at']),
            'cancelled'   => !empty($case['cancelled_at']),
            'your_role'   => $role,
            'draft'       => self::draft($case),
            'updated_at'  => $case['updated_at'],
        ];
    }
}

final class OnboardingError extends RuntimeException
{
    public function __construct(public readonly int $status, public readonly string $errorCode, string $message)
    {
        parent::__construct($message);
    }
}
