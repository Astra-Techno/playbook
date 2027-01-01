<?php

require_once __DIR__ . '/AdminLog.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';
require_once __DIR__ . '/SettlementMath.php';
require_once __DIR__ . '/PayoutRequest.php';
require_once __DIR__ . '/Controllers/EarningsController.php';

/**
 * The jobs of the old admin Tools page, now in the dashboard (docs/admin/DASHBOARD.md, PR 11):
 * ownership claims, owner payouts, demand for places not on Reservd, and the verified and
 * featured marks. Every change is logged.
 */
final class AdminTools
{
    public const CLAIM_STATES = ['pending', 'rejected', 'approved'];

    private static function note($text, string $what, int $min = 5): string
    {
        $t = trim((string)$text);
        if (mb_strlen($t) < $min) throw new InvalidArgumentException("Say why you are $what (at least $min letters)");
        if (mb_strlen($t) > 300) throw new InvalidArgumentException('Keep it under 300 letters');
        return $t;
    }

    // ── Ownership claims ─────────────────────────────────────────────────────

    /** Claims by state (pending first by default), with counts. */
    public static function claims(PDO $db, array $q): array
    {
        $status = in_array($q['status'] ?? '', [...self::CLAIM_STATES, 'all'], true) ? $q['status'] : 'pending';
        $where = $status === 'all' ? 'c.claim_status IS NOT NULL' : 'c.claim_status = ?';
        $s = $db->prepare("SELECT c.id, c.name, c.category, c.location, c.claim_status, c.claim_proof_url,
                c.claim_rejection_reason, c.created_at, c.owner_id, u.name AS owner_name, u.phone AS owner_phone
            FROM courts c JOIN users u ON u.id = c.owner_id
            WHERE $where
            ORDER BY FIELD(c.claim_status, 'pending', 'rejected', 'approved'), c.created_at DESC LIMIT 200");
        $s->execute($status === 'all' ? [] : [$status]);
        $counts = array_fill_keys(self::CLAIM_STATES, 0);
        foreach ($db->query('SELECT claim_status, COUNT(*) n FROM courts WHERE claim_status IS NOT NULL GROUP BY claim_status') as $r) {
            if (isset($counts[$r['claim_status']])) $counts[$r['claim_status']] = (int)$r['n'];
        }
        return ['claims' => $s->fetchAll(PDO::FETCH_ASSOC), 'counts' => $counts, 'status' => $status];
    }

    /** Approve or reject a pending claim. A rejection needs a reason, which the owner sees. */
    public static function decideClaim(PDO $db, array $admin, int $courtId, string $decision, $reason): array
    {
        if (!in_array($decision, ['approve', 'reject'], true)) throw new InvalidArgumentException('Approve or reject');
        $s = $db->prepare('SELECT id, name, owner_id, claim_status FROM courts WHERE id = ?');
        $s->execute([$courtId]);
        $c = $s->fetch(PDO::FETCH_ASSOC);
        if (!$c || $c['claim_status'] === null) throw new DomainException('Claim not found', 404);
        if ($c['claim_status'] !== 'pending') throw new InvalidArgumentException('This claim was decided already');
        if ($decision === 'approve') {
            $db->prepare("UPDATE courts SET claim_status = 'approved', claim_rejection_reason = NULL WHERE id = ?")->execute([$courtId]);
            $db->prepare("UPDATE places SET status = 'onboarded' WHERE court_id = ?")->execute([$courtId]);
            AdminLog::write($db, $admin, 'claim_approve', $courtId, (int)$c['owner_id']);
            $row = VenuePublicationPolicy::load($db, $courtId) ?? [];
            return ['id' => $courtId, 'claim_status' => 'approved', 'live' => VenuePublicationPolicy::visible($row)];
        }
        $why = self::note($reason, 'rejecting it');
        $db->prepare("UPDATE courts SET claim_status = 'rejected', claim_rejection_reason = ? WHERE id = ?")->execute([$why, $courtId]);
        // The place can be claimed again, by the right owner.
        $db->prepare("UPDATE places SET status = 'pending', court_id = NULL WHERE court_id = ?")->execute([$courtId]);
        AdminLog::write($db, $admin, 'claim_reject', $courtId, (int)$c['owner_id'], ['reason' => $why]);
        return ['id' => $courtId, 'claim_status' => 'rejected', 'live' => false];
    }

    // ── Owner payouts ────────────────────────────────────────────────────────

    /** What Reservd holds for one owner: earned online, paid out, still to pay, open request. */
    public static function balance(PDO $db, int $ownerId): array
    {
        $earned = (new EarningsController())->sumEarnings($db, $ownerId, null, null);
        $p = $db->prepare('SELECT COALESCE(SUM(amount), 0) FROM payouts WHERE owner_id = ?');
        $p->execute([$ownerId]);
        $paid = (float)$p->fetchColumn();
        $open = null;
        try {
            $r = $db->prepare("SELECT id, amount, note, created_at FROM payout_requests WHERE owner_id = ? AND status = 'requested' ORDER BY id DESC LIMIT 1");
            $r->execute([$ownerId]);
            $open = $r->fetch(PDO::FETCH_ASSOC) ?: null;
        } catch (PDOException $e) { /* no requests table yet */ }
        return ['earned' => round($earned, 2), 'paid_out' => round($paid, 2),
            'to_pay' => SettlementMath::notYetPaidOut($earned, $paid), 'request' => $open];
    }

    /**
     * Owners Reservd owes money, open requests first, then the largest amount. A search also
     * finds owners who are owed nothing.
     */
    public static function payouts(PDO $db, array $q): array
    {
        $search = trim((string)($q['q'] ?? ''));
        $sql = "SELECT DISTINCT u.id, u.name, u.phone FROM users u JOIN courts c ON c.owner_id = u.id WHERE 1 = 1";
        $args = [];
        if ($search !== '') { $sql .= ' AND (u.name LIKE ? OR u.phone LIKE ? OR c.name LIKE ?)'; $args = array_fill(0, 3, "%$search%"); }
        try { $s = $db->prepare($sql . ' LIMIT 300'); $s->execute($args); $owners = $s->fetchAll(PDO::FETCH_ASSOC); }
        catch (PDOException $e) { $owners = []; }
        $rows = [];
        foreach ($owners as $o) {
            $b = self::balance($db, (int)$o['id']);
            if ($b['to_pay'] <= 0 && !$b['request'] && $search === '') continue;
            $n = $db->prepare('SELECT GROUP_CONCAT(name ORDER BY id SEPARATOR ", ") FROM courts WHERE owner_id = ?');
            $n->execute([(int)$o['id']]);
            $rows[] = ['id' => (int)$o['id'], 'name' => $o['name'], 'phone' => $o['phone'], 'businesses' => (string)$n->fetchColumn()] + $b;
        }
        usort($rows, fn($a, $b) => [(int)!$a['request'], -$a['to_pay']] <=> [(int)!$b['request'], -$b['to_pay']]);
        $recent = [];
        try {
            $recent = $db->query('SELECT po.id, po.owner_id, po.amount, po.note, po.paid_at, u.name AS owner_name, r.name AS recorded_by_name
                FROM payouts po LEFT JOIN users u ON u.id = po.owner_id LEFT JOIN users r ON r.id = po.recorded_by
                ORDER BY po.id DESC LIMIT 20')->fetchAll(PDO::FETCH_ASSOC);
        } catch (PDOException $e) { /* older payouts table */ }
        return ['owners' => $rows, 'requests' => count(array_filter($rows, fn($r) => $r['request'])),
            'to_pay' => round(array_sum(array_column($rows, 'to_pay')), 2), 'recent' => $recent];
    }

    /**
     * Record a transfer already made to an owner (by bank or UPI, outside Reservd). It can't be
     * more than Reservd holds for them, and it answers their open request.
     */
    public static function recordPayout(PDO $db, array $admin, int $ownerId, array $body): array
    {
        $amount = round((float)($body['amount'] ?? 0), 2);
        $note = trim((string)($body['note'] ?? ''));
        if ($amount <= 0) throw new InvalidArgumentException('Enter an amount greater than zero');
        if (mb_strlen($note) < 3) throw new InvalidArgumentException('Say how it was paid, for example the UPI or bank reference');
        if (mb_strlen($note) > 200) throw new InvalidArgumentException('Keep the note under 200 letters');
        $u = $db->prepare('SELECT id FROM users WHERE id = ?');
        $u->execute([$ownerId]);
        if (!$u->fetchColumn()) throw new DomainException('Owner not found', 404);
        $before = self::balance($db, $ownerId);
        if ($amount > $before['to_pay'] + 0.001) {
            throw new InvalidArgumentException('That is more than Reservd holds for this owner (₹' . number_format($before['to_pay'], 2) . ')');
        }
        $db->prepare('INSERT INTO payouts (owner_id, amount, note, recorded_by) VALUES (?, ?, ?, ?)')
            ->execute([$ownerId, $amount, $note, (int)$admin['id']]);
        $id = (int)$db->lastInsertId();
        PayoutRequest::settleOpen($db, $ownerId);
        AdminLog::write($db, $admin, 'payout_record', null, $ownerId, ['amount' => $amount, 'note' => $note]);
        return ['id' => $id, 'amount' => $amount] + self::balance($db, $ownerId);
    }

    // ── Demand: places people asked for that are not on Reservd ──────────────

    public static function demand(PDO $db, array $q): array
    {
        $status = in_array($q['status'] ?? '', ['unregistered', 'contacted', 'all'], true) ? $q['status'] : 'all';
        $where = $status === 'all' ? "p.status IN ('unregistered', 'contacted')" : 'p.status = ?';
        $s = $db->prepare("SELECT p.id, p.name, p.type, p.address, p.phone, p.status, p.request_count, p.created_at, p.updated_at,
                (SELECT GROUP_CONCAT(CONCAT(u.name, ' ', u.phone) ORDER BY sr.created_at SEPARATOR '||')
                   FROM service_requests sr JOIN users u ON u.id = sr.user_id WHERE sr.place_id = p.id) AS asked_by
            FROM places p WHERE $where ORDER BY p.request_count DESC, p.created_at DESC LIMIT 200");
        $s->execute($status === 'all' ? [] : [$status]);
        $rows = array_map(function ($r) {
            $r['asked_by'] = $r['asked_by'] ? array_slice(explode('||', $r['asked_by']), 0, 10) : [];
            $r['request_count'] = (int)$r['request_count'];
            return $r;
        }, $s->fetchAll(PDO::FETCH_ASSOC));
        $counts = ['unregistered' => 0, 'contacted' => 0];
        foreach ($db->query("SELECT status, COUNT(*) n FROM places WHERE status IN ('unregistered', 'contacted') GROUP BY status") as $r) $counts[$r['status']] = (int)$r['n'];
        return ['places' => $rows, 'counts' => $counts, 'status' => $status];
    }

    public static function contacted(PDO $db, array $admin, int $placeId, $note): array
    {
        $s = $db->prepare('SELECT id, name, status FROM places WHERE id = ?');
        $s->execute([$placeId]);
        $p = $s->fetch(PDO::FETCH_ASSOC);
        if (!$p) throw new DomainException('Place not found', 404);
        if ($p['status'] !== 'unregistered') throw new InvalidArgumentException('This place was contacted already');
        $text = trim((string)$note);
        if (mb_strlen($text) > 300) throw new InvalidArgumentException('Keep it under 300 letters');
        $db->prepare("UPDATE places SET status = 'contacted', updated_at = NOW() WHERE id = ?")->execute([$placeId]);
        AdminLog::write($db, $admin, 'demand_contacted', null, null, array_filter(['place' => $p['name'], 'note' => $text]));
        return ['id' => $placeId, 'status' => 'contacted'];
    }

    // ── Verified and featured ────────────────────────────────────────────────

    /** Set the verified tick or the featured spot on a business. */
    public static function mark(PDO $db, array $admin, int $courtId, string $what, bool $on): array
    {
        $column = ['verified' => 'is_verified', 'featured' => 'is_featured'][$what] ?? null;
        if ($column === null) throw new InvalidArgumentException('Verified or featured');
        $s = $db->prepare("SELECT $column FROM courts WHERE id = ?");
        $s->execute([$courtId]);
        $was = $s->fetchColumn();
        if ($was === false) throw new DomainException('Business not found', 404);
        if ((bool)$was !== $on) {
            $db->prepare("UPDATE courts SET $column = ? WHERE id = ?")->execute([$on ? 1 : 0, $courtId]);
            $words = ['verified' => ['Marked the business as verified', 'Took away the verified tick'],
                'featured' => ['Featured the business', 'Took the business off the featured list']][$what][$on ? 0 : 1];
            AdminLog::write($db, $admin, "business_$what", $courtId, null, ['what' => $words]);
        }
        return ['id' => $courtId, $what => $on];
    }
}
