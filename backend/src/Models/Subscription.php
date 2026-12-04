<?php
require_once __DIR__ . '/../../config/database.php';

class Subscription {
    private $conn;
    private $table = "user_subscriptions";

    public function __construct() {
        $this->conn = Database::getConnection();
    }

    /**
     * Check if user has an active subscription for a court
     * that covers the given slot_type (morning/evening/full_day/unlimited).
     * Returns the subscription row or false.
     */
    public function getActive($user_id, $court_id, bool $includeUpcoming = false) {
        $today = date('Y-m-d');
        // Running today by default: a membership that starts later does not open peak hours yet.
        // Duplicate checks pass $includeUpcoming so a future-dated membership still counts.
        $stmt  = $this->conn->prepare(
            "SELECT us.*, p.name AS plan_name FROM {$this->table} us
             LEFT JOIN plans p ON p.id = us.plan_id
             WHERE us.user_id=? AND us.court_id=? AND us.status='active' AND (? OR us.start_date <= ?) AND us.end_date >= ?
             ORDER BY us.end_date DESC LIMIT 1"
        );
        $stmt->execute([$user_id, $court_id, $includeUpcoming ? 1 : 0, $today, $today]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: false;
    }

    /** Last day of the player's active memberships here (renewals included), or null. Optionally one plan only. */
    public function latestEnd(int $userId, int $courtId, ?int $planId = null): ?string {
        $sql = "SELECT MAX(end_date) FROM {$this->table} WHERE user_id=? AND court_id=? AND status='active' AND end_date >= ?";
        $args = [$userId, $courtId, date('Y-m-d')];
        if ($planId !== null) { $sql .= ' AND plan_id=?'; $args[] = $planId; }
        $stmt = $this->conn->prepare($sql);
        $stmt->execute($args);
        $end = $stmt->fetchColumn();
        return $end ? substr((string)$end, 0, 10) : null;
    }

    /** A renewal starts the day after the current membership ends (end_date is its last day), else today. */
    public static function startAfter(?string $latestEnd, string $today): string {
        if ($latestEnd === null || $latestEnd < $today) return $today;
        return date('Y-m-d', strtotime($latestEnd . ' +1 day'));
    }

    /**
     * The peak band ('morning'|'evening') this slot needs a membership for and the player lacks, else null.
     * @param array|null $subCourt sub_courts row or null
     */
    public static function peakBlocked(array $court, ?array $subCourt, string $startTime, int $userId): ?string {
        require_once __DIR__ . '/../PeakAccess.php';
        if (!$court || !PeakAccess::peakMembersOnlyApplies($court, $subCourt)) return null;
        $peakType = PeakAccess::getPeakType($startTime, $court);
        if ($peakType === null) return null;
        $active = (new self())->getActive($userId, (int)$court['id']);
        return $active && self::coversSlot($active['slot_type'], $peakType) ? null : $peakType;
    }

    /** Returns true when the subscription slot_type covers the requested peak type */
    public static function coversSlot($sub_slot_type, $requested) {
        if ($sub_slot_type === 'unlimited' || $sub_slot_type === 'full_day') return true;
        return $sub_slot_type === $requested;
    }

    public function create($user_id, $plan_id, $court_id, $slot_type, $duration_days, ?string $start = null) {
        $start = $start ?? date('Y-m-d');
        $end   = date('Y-m-d', strtotime("+{$duration_days} days", strtotime($start)));
        $stmt  = $this->conn->prepare(
            "INSERT INTO {$this->table}
             SET user_id=:uid, plan_id=:pid, court_id=:cid,
                 slot_type=:st, start_date=:sd, end_date=:ed, status='active'"
        );
        $stmt->bindParam(':uid', $user_id);
        $stmt->bindParam(':pid', $plan_id);
        $stmt->bindParam(':cid', $court_id);
        $stmt->bindParam(':st',  $slot_type);
        $stmt->bindParam(':sd',  $start);
        $stmt->bindParam(':ed',  $end);
        return $stmt->execute();
    }

    public function listByUser($user_id) {
        $stmt = $this->conn->prepare(
            "SELECT us.*, p.name as plan_name, p.slot_type, p.price AS plan_price, p.duration_days, c.name as court_name,
                    -- Past its end date it is over, even before anything marks it so.
                    CASE WHEN us.status = 'active' AND us.end_date < ? THEN 'expired' ELSE us.status END AS status,
                    CASE WHEN us.status = 'active' AND us.end_date >= ? THEN DATEDIFF(us.end_date, ?) END AS days_remaining
             FROM {$this->table} us
             JOIN plans p  ON us.plan_id  = p.id
             JOIN courts c ON us.court_id = c.id
             WHERE us.user_id=? ORDER BY us.created_at DESC"
        );
        $today = date('Y-m-d');
        $stmt->execute([$today, $today, $today, $user_id]);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }
}
