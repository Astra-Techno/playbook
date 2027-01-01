<?php

/**
 * A player deleting their own account (Play Store requires it in-app).
 * Bookings, payments and reviews are kept for the venues' accounts, so the user row
 * is anonymised rather than removed: name, phone, email, photo, profile and sign-in go.
 */
class AccountDeletion
{
    /** Why the account cannot be deleted yet, or null when it can. */
    public static function blockReason(int $ownedVenues, int $upcomingBookings, int $activeMemberships, int $paidEventEntries = 0): ?string
    {
        if ($ownedVenues > 0) {
            return 'This account runs a venue. Contact support to close it.';
        }
        if ($upcomingBookings > 0) {
            return 'Cancel your upcoming bookings first.';
        }
        if ($activeMemberships > 0) {
            return 'You have an active membership. Cancel it first.';
        }
        if ($paidEventEntries > 0) {
            return 'You have a paid event entry coming up. Contact the organiser or support to close the account.';
        }
        return null;
    }

    /** @return array{ok: bool, message: string} */
    public static function run(PDO $db, int $userId): array
    {
        $zone = new DateTimeZone('Asia/Kolkata');
        $now = (new DateTimeImmutable('now', $zone))->format('Y-m-d H:i:s');
        $today = substr($now, 0, 10);

        $reason = self::blockReason(
            self::count($db, 'SELECT COUNT(*) FROM courts WHERE owner_id = ?', [$userId]),
            self::count($db, "SELECT COUNT(*) FROM bookings WHERE user_id = ? AND status IN ('confirmed','pending') AND end_time > ?", [$userId, $now]),
            self::count($db, "SELECT COUNT(*) FROM user_subscriptions WHERE user_id = ? AND status = 'active' AND end_date >= ?", [$userId, $today]),
            self::count($db, "SELECT COUNT(*) FROM tournament_registrations r JOIN tournament_categories c ON c.id = r.category_id
                              JOIN tournaments t ON t.id = c.tournament_id
                              WHERE r.captain_user_id = ? AND r.state <> 'cancelled' AND r.payment_id IS NOT NULL
                                AND COALESCE(t.end_time, t.start_time) > ?", [$userId, $now])
        );
        if ($reason !== null) {
            return ['ok' => false, 'message' => $reason];
        }

        $db->beginTransaction();
        try {
            $db->prepare("UPDATE users SET name = 'Deleted player', phone = NULL, email = NULL, password = NULL, avatar_url = NULL,
                          bio = NULL, skill_level = NULL, sport_preferences = NULL, auth_token = NULL, fcm_token = NULL WHERE id = ?")
                ->execute([$userId]);
            // Signed out on every device.
            self::optional($db, "DELETE FROM user_sessions WHERE user_id = ?", [$userId]);
            self::optional($db, "DELETE FROM push_devices WHERE user_id = ?", [$userId]);
            // Games still to come: drop out of them and call off the ones they host.
            self::optional($db, "DELETE mp FROM match_participants mp JOIN match_requests mr ON mr.id = mp.match_id
                                 WHERE mp.user_id = ? AND CONCAT(mr.date, ' ', mr.start_time) > ?", [$userId, $now]);
            self::optional($db, "UPDATE match_requests SET status = 'cancelled' WHERE user_id = ? AND status IN ('open','full')
                                 AND CONCAT(date, ' ', start_time) > ?", [$userId, $now]);
            // Seats in events and classes still to come go back to other players.
            self::optional($db, "UPDATE tournament_registrations r JOIN tournament_categories c ON c.id = r.category_id
                                 JOIN tournaments t ON t.id = c.tournament_id
                                 SET r.state = 'cancelled'
                                 WHERE r.captain_user_id = ? AND r.state <> 'cancelled' AND r.payment_id IS NULL
                                   AND COALESCE(t.end_time, t.start_time) > ?", [$userId, $now]);
            self::optional($db, "UPDATE coaching_enrollments e JOIN coaching_sessions s ON s.id = e.session_id
                                 SET e.state = 'cancelled'
                                 WHERE e.user_id = ? AND e.state = 'enrolled' AND s.start_time > ?", [$userId, $now]);
            self::optional($db, 'DELETE FROM user_notifications WHERE user_id = ?', [$userId]);
            $db->commit();
        } catch (Throwable $e) {
            $db->rollBack();
            return ['ok' => false, 'message' => 'Could not delete the account. Please try again.'];
        }
        return ['ok' => true, 'message' => 'Your account has been deleted.'];
    }

    private static function count(PDO $db, string $sql, array $params): int
    {
        try {
            $stmt = $db->prepare($sql);
            $stmt->execute($params);
            return (int)$stmt->fetchColumn();
        } catch (PDOException $e) {
            return 0; // table not created yet on this server: nothing to block on
        }
    }

    /** Clean-up in tables older servers may not have yet. */
    private static function optional(PDO $db, string $sql, array $params): void
    {
        try {
            $db->prepare($sql)->execute($params);
        } catch (PDOException $e) {
            if (!str_contains($e->getMessage(), "doesn't exist")) {
                throw $e;
            }
        }
    }
}
