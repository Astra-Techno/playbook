<?php

/**
 * KoCourt points (docs/offers/OFFERS.md). KoCourt pays for them, never the business:
 * - 2 points for every ₹10 paid online (EARN_PER_10).
 * - 100 points are worth ₹10, so a point is 10 paise (PAISE).
 * - Points pay only toward KoCourt's own fee in a booking, so the business still gets its full share
 *   and refunds stay within what was paid.
 * - Invite a friend: both get 1,000 points (₹100) when the friend's first booking is paid.
 * A refund takes back the points earned on the part refunded, and gives back points used on
 * the part of the fee refunded. Every change is one ledger row, made once (user, reason, ref).
 */
class Points
{
    public const EARN_PER_10 = 2;
    public const PAISE = 10;
    public const INVITE = 1000;
    /** Paid bookings in the last 12 months for each level. */
    public const TIERS = [['Member', 'உறுப்பினர்', 0], ['Silver', 'சில்வர்', 5], ['Gold', 'கோல்டு', 15]];

    public static function balance(PDO $db, int $userId): int
    {
        $s = $db->prepare('SELECT COALESCE(SUM(delta), 0) FROM point_ledger WHERE user_id = ?');
        $s->execute([$userId]);
        return (int)$s->fetchColumn();
    }

    /** Points for a payment of $paise. */
    public static function earnFor(int $paise): int
    {
        return intdiv(max(0, $paise), 1000) * self::EARN_PER_10;
    }

    private static function add(PDO $db, int $userId, int $delta, string $reason, int $ref): void
    {
        if ($delta === 0) return;
        $driver = $db->getAttribute(PDO::ATTR_DRIVER_NAME);
        $sql = $driver === 'mysql' ? 'INSERT IGNORE INTO' : 'INSERT OR IGNORE INTO';
        $db->prepare("$sql point_ledger (user_id, delta, reason, ref, created_at) VALUES (?, ?, ?, ?, ?)")
            ->execute([$userId, $delta, $reason, $ref, date('Y-m-d H:i:s')]);
    }

    private static function sum(PDO $db, int $userId, string $reason, ?int $ref = null): int
    {
        $s = $db->prepare('SELECT COALESCE(SUM(delta), 0) FROM point_ledger WHERE user_id = ? AND reason = ?' . ($ref !== null ? ' AND ref = ?' : ''));
        $s->execute($ref !== null ? [$userId, $reason, $ref] : [$userId, $reason]);
        return (int)$s->fetchColumn();
    }

    /**
     * Points a checkout may use: all the customer has, up to KoCourt's fee in it, in whole points.
     * Returns [points, paise].
     */
    public static function usable(PDO $db, int $userId, int $feePaise): array
    {
        $points = min(max(0, self::balance($db, $userId)), intdiv(max(0, $feePaise), self::PAISE));
        return [$points, $points * self::PAISE];
    }

    /** The fee after points pay $paise of it; tax shrinks in proportion. */
    public static function feeAfter(array $fee, int $paise): array
    {
        $total = (int)$fee['total'];
        $left = max(0, $total - $paise);
        $tax = $total > 0 ? (int)round((int)$fee['tax'] * $left / $total) : 0;
        return ['base' => $left - $tax, 'tax' => $tax, 'total' => $left];
    }

    /** A payment was marked paid (inside its transaction): use, earn, and the invite reward. */
    public static function settled(PDO $db, array $payment): void
    {
        if (($payment['type'] ?? '') === 'tournament') return;
        $userId = (int)$payment['user_id'];
        $paymentId = (int)$payment['id'];
        $snapshot = json_decode($payment['commerce_snapshot'] ?? 'null', true) ?: [];
        $used = (int)($snapshot['points']['used'] ?? 0);
        if ($used > 0) self::add($db, $userId, -$used, 'redeem', $paymentId);
        self::add($db, $userId, self::earnFor((int)round((float)$payment['amount'] * 100)), 'earn', $paymentId);
        $s = $db->prepare('SELECT inviter_id FROM invites WHERE invitee_id = ? AND rewarded_at IS NULL');
        $s->execute([$userId]);
        $inviter = $s->fetchColumn();
        if ($inviter !== false) {
            $db->prepare('UPDATE invites SET rewarded_at = ? WHERE invitee_id = ?')->execute([date('Y-m-d H:i:s'), $userId]);
            self::add($db, $userId, self::INVITE, 'invited', $userId);
            self::add($db, (int)$inviter, self::INVITE, 'invite', $userId);
        }
    }

    /**
     * A refund was reserved (inside its transaction). Takes back the points earned on the share
     * refunded so far and gives back the points used on the share of the fee refunded so far.
     */
    public static function refunded(PDO $db, int $paymentId, int $refundId): void
    {
        $s = $db->prepare('SELECT user_id, amount, type, commerce_snapshot FROM payments WHERE id = ?');
        $s->execute([$paymentId]);
        $p = $s->fetch(PDO::FETCH_ASSOC);
        if (!$p || $p['type'] === 'tournament') return;
        $userId = (int)$p['user_id'];
        $paid = (int)round((float)$p['amount'] * 100);
        $snapshot = json_decode($p['commerce_snapshot'] ?? 'null', true) ?: [];
        $r = $db->prepare('SELECT COALESCE(SUM(amount_paise), 0) total, COALESCE(SUM(fee_paise), 0) fee FROM refund_requests WHERE payment_id = ?');
        $r->execute([$paymentId]);
        $done = $r->fetch(PDO::FETCH_ASSOC);
        $earned = self::sum($db, $userId, 'earn', $paymentId);
        if ($earned > 0 && $paid > 0) {
            $target = (int)round($earned * min(1, (int)$done['total'] / $paid));
            $already = -self::takenBack($db, $userId, 'unearn', $paymentId);
            self::add($db, $userId, -max(0, $target - $already), 'unearn', $refundId);
        }
        $used = (int)($snapshot['points']['used'] ?? 0);
        $fee = (int)($snapshot['price']['fee']['total'] ?? 0);
        if ($used > 0) {
            // All of the fee refunded (or a fee of nothing left after points): every point comes back.
            $share = $fee > 0 ? min(1, (int)$done['fee'] / $fee) : ((int)$done['total'] >= $paid ? 1 : 0);
            $target = (int)round($used * $share);
            $already = self::takenBack($db, $userId, 'return', $paymentId);
            self::add($db, $userId, max(0, $target - $already), 'return', $refundId);
        }
    }

    /** Sum of a refund reason's rows for one payment (refund ids map back through refund_requests). */
    private static function takenBack(PDO $db, int $userId, string $reason, int $paymentId): int
    {
        $s = $db->prepare('SELECT COALESCE(SUM(l.delta), 0) FROM point_ledger l JOIN refund_requests r ON r.id = l.ref WHERE l.user_id = ? AND l.reason = ? AND r.payment_id = ?');
        $s->execute([$userId, $reason, $paymentId]);
        return (int)$s->fetchColumn();
    }

    /** The customer's level from paid bookings in the last 12 months, and how far the next one is. */
    public static function tier(PDO $db, int $userId, string $today): array
    {
        $s = $db->prepare("SELECT COUNT(*) FROM payments WHERE user_id = ? AND status = 'paid' AND type <> 'tournament' AND created_at >= ?");
        $s->execute([$userId, date('Y-m-d', strtotime("$today -365 days"))]);
        $n = (int)$s->fetchColumn();
        $at = self::TIERS[0];
        $next = null;
        foreach (self::TIERS as $t) {
            if ($n >= $t[2]) $at = $t;
            elseif ($next === null) $next = $t;
        }
        return ['name' => $at[0], 'name_ta' => $at[1], 'bookings' => $n,
            'next' => $next ? ['name' => $next[0], 'name_ta' => $next[1], 'more' => $next[2] - $n, 'at' => $next[2]] : null,
            'from' => $at[2]];
    }

    /** The customer's invite code: up to four letters of their name and their id ("RAVI42"). */
    public static function inviteCode(int $userId, ?string $name): string
    {
        $letters = strtoupper(substr(preg_replace('/[^A-Za-z]/', '', (string)$name), 0, 4)) ?: 'KC';
        return $letters . $userId;
    }

    /** The user a code names, or null. */
    public static function inviterOf(PDO $db, string $code): ?int
    {
        $code = strtoupper(trim($code));
        if (!preg_match('/^([A-Z]{2,4})(\d{1,10})$/', $code, $m)) return null;
        $s = $db->prepare('SELECT id, name FROM users WHERE id = ?');
        $s->execute([(int)$m[2]]);
        $u = $s->fetch(PDO::FETCH_ASSOC);
        return $u && self::inviteCode((int)$u['id'], $u['name']) === $code ? (int)$u['id'] : null;
    }

    /** A new customer enters a friend's code; throws InvalidArgumentException with a message to show. */
    public static function acceptInvite(PDO $db, int $userId, string $code): int
    {
        $inviter = self::inviterOf($db, $code);
        if ($inviter === null) throw new InvalidArgumentException('That code was not found');
        if ($inviter === $userId) throw new InvalidArgumentException('That is your own code');
        $s = $db->prepare('SELECT 1 FROM invites WHERE invitee_id = ?');
        $s->execute([$userId]);
        if ($s->fetchColumn()) throw new InvalidArgumentException('You have already used an invite code');
        $s = $db->prepare("SELECT 1 FROM payments WHERE user_id = ? AND status IN ('paid', 'refund_pending') LIMIT 1");
        $s->execute([$userId]);
        if ($s->fetchColumn()) throw new InvalidArgumentException('Invite codes are for your first booking');
        $db->prepare('INSERT INTO invites (invitee_id, inviter_id, created_at) VALUES (?, ?, ?)')->execute([$userId, $inviter, date('Y-m-d H:i:s')]);
        return $inviter;
    }

    /** Recent changes for the Rewards page. */
    public static function history(PDO $db, int $userId, int $limit = 20): array
    {
        $s = $db->prepare('SELECT delta, reason, created_at FROM point_ledger WHERE user_id = ? ORDER BY id DESC LIMIT ' . max(1, min(50, $limit)));
        $s->execute([$userId]);
        $label = ['earn' => ['Booking', 'முன்பதிவு'], 'redeem' => ['Used at checkout', 'செலுத்தும்போது பயன்படுத்தியது'],
            'unearn' => ['Refunded booking', 'பணம் திரும்பிய முன்பதிவு'], 'return' => ['Given back after a refund', 'பணம் திரும்பியதால் மீண்டும் வழங்கியது'],
            'invite' => ['A friend joined', 'நண்பர் சேர்ந்தார்'], 'invited' => ['Invite reward', 'அழைப்பு பரிசு']];
        return array_map(fn($r) => ['points' => (int)$r['delta'], 'what' => $label[$r['reason']][0] ?? $r['reason'],
            'what_ta' => $label[$r['reason']][1] ?? $r['reason'], 'at' => $r['created_at']], $s->fetchAll(PDO::FETCH_ASSOC));
    }
}
