<?php

require_once __DIR__ . '/LicenceCheck.php';

/**
 * Who may see and book a venue. One place for the rule, used by every public path:
 * search, maps, direct links, free-soon and day-strip results, plans, add-ons, coaching,
 * slot quotes, order creation and public booking writes.
 *
 * Separate fields stay separate (plan section 3):
 *   publication_state  setup review: draft, pending_review, changes_requested, approved, live, suspended
 *   claim_status       a claim on a scraped place: pending, approved, rejected (or NULL)
 *   accepting_bookings the owner's pause switch for a live venue
 *
 * A venue is visible when it is live (NULL means a venue from before publication states,
 * which counts as live), any claim on it is approved, and it is not suspended.
 * It is bookable when it is visible and the owner has not paused it.
 * A kind that needs a licence (electricians, health care) is visible only while its approved
 * licence is in date (LicenceCheck).
 * The pause switch can never publish a draft: it only matters once the venue is live.
 */
final class VenuePublicationPolicy
{
    public const DRAFT = 'draft';
    public const PENDING_REVIEW = 'pending_review';
    public const CHANGES_REQUESTED = 'changes_requested';
    public const APPROVED = 'approved';
    public const LIVE = 'live';
    public const SUSPENDED = 'suspended';

    public const STATES = [
        self::DRAFT, self::PENDING_REVIEW, self::CHANGES_REQUESTED,
        self::APPROVED, self::LIVE, self::SUSPENDED,
    ];

    /**
     * New venues start private unless ONBOARDING_PRIVATE_DRAFTS=0 in the environment.
     * Turning it off only changes where new venues start. Readers keep hiding drafts,
     * so switching it off never exposes a venue that was created private.
     */
    public static function privateDraftsEnabled(): bool
    {
        $flag = getenv('ONBOARDING_PRIVATE_DRAFTS');
        return $flag === false || $flag === '' || !in_array(strtolower(trim((string)$flag)), ['0', 'false', 'off', 'no'], true);
    }

    /** The state a newly created venue starts in. */
    public static function initialState(): string
    {
        return self::privateDraftsEnabled() ? self::DRAFT : self::LIVE;
    }

    public static function state(array $court): string
    {
        $state = $court['publication_state'] ?? null;
        if ($state === null || $state === '') return self::LIVE; // venues from before v43
        return in_array($state, self::STATES, true) ? $state : self::DRAFT; // unknown values stay private
    }

    /** Players can find the venue and open its page. */
    public static function visible(array $court): bool
    {
        if (self::state($court) !== self::LIVE) return false;
        $claim = $court['claim_status'] ?? null;
        if ($claim !== null && $claim !== '' && $claim !== 'approved') return false;
        if (!empty($court['suspended_at'])) return false;
        return LicenceCheck::cleared($court);
    }

    /** Players can quote, pay for or book a new slot or plan. */
    public static function bookable(array $court): bool
    {
        if (!self::visible($court)) return false;
        return !array_key_exists('accepting_bookings', $court) || (int)$court['accepting_bookings'] === 1;
    }

    /** SQL condition for visible venues. $alias is the courts table alias. */
    public static function visibleSql(string $alias = 'c'): string
    {
        $a = preg_replace('/[^A-Za-z0-9_]/', '', $alias) ?: 'c';
        return "(($a.publication_state IS NULL OR $a.publication_state = 'live')"
            . " AND ($a.claim_status IS NULL OR $a.claim_status = 'approved')"
            . " AND $a.suspended_at IS NULL AND " . LicenceCheck::clearedSql($a) . ')';
    }

    /** SQL condition for bookable venues (what public listings show). */
    public static function bookableSql(string $alias = 'c'): string
    {
        $a = preg_replace('/[^A-Za-z0-9_]/', '', $alias) ?: 'c';
        return '(' . self::visibleSql($a) . " AND $a.accepting_bookings = 1)";
    }

    /** The message a player sees when the venue cannot take a new booking. */
    public static function closedMessage(array $court): string
    {
        if (self::visible($court)) return 'This venue is not taking new bookings right now.';
        return 'Venue not found';
    }

    /**
     * Admin, the owner and the venue's staff can open a private venue's page read-only
     * (the authenticated preview). Everyone else gets "not found".
     */
    public static function canPreview(PDO $db, int $courtId, ?array $user): bool
    {
        if (!$user || empty($user['id'])) return false;
        if (($user['role'] ?? '') === 'admin') return true;
        $owner = $db->prepare('SELECT owner_id FROM courts WHERE id = ?');
        $owner->execute([$courtId]);
        $ownerId = $owner->fetchColumn();
        if ($ownerId === false) return false;
        if ((int)$ownerId === (int)$user['id']) return true;
        try {
            $staff = $db->prepare('SELECT 1 FROM court_staff WHERE court_id = ? AND user_id = ?');
            $staff->execute([$courtId, (int)$user['id']]);
            return (bool)$staff->fetchColumn();
        } catch (PDOException $e) {
            return false;
        }
    }

    /** Loads the fields the policy reads. Null when the venue does not exist. */
    public static function load(PDO $db, int $courtId): ?array
    {
        $stmt = $db->prepare('SELECT * FROM courts WHERE id = ?');
        $stmt->execute([$courtId]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);
        return $row ?: null;
    }

    /**
     * Keeps only the ids of visible (or bookable) venues, in the order given.
     * @param int[] $ids
     * @return int[]
     */
    public static function filterIds(PDO $db, array $ids, bool $bookable = true): array
    {
        $ids = array_values(array_unique(array_map('intval', $ids)));
        if (!$ids) return [];
        $marks = implode(',', array_fill(0, count($ids), '?'));
        $cond = $bookable ? self::bookableSql('c') : self::visibleSql('c');
        $stmt = $db->prepare("SELECT c.id FROM courts c WHERE c.id IN ($marks) AND $cond");
        $stmt->execute($ids);
        $ok = array_flip(array_map('intval', $stmt->fetchAll(PDO::FETCH_COLUMN)));
        return array_values(array_filter($ids, fn($id) => isset($ok[$id])));
    }
}
