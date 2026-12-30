<?php

/**
 * Urgent visits today and repeat visits (docs/services/VISITS.md §8).
 *
 * Urgent: a plumber, electrician, locksmith or towing service can take "as soon as possible"
 * jobs today, arriving within 60, 90 or 120 minutes, for an extra charge it sets (0 for none).
 * It is offered while the business is open with at least half an hour left, and takes room like
 * any visit.
 *
 * Repeat: an RO or pest-control business can offer a visit every 3 and/or 6 months. The customer
 * picks it when booking; a week before the next one is due they are reminded to book it, once,
 * unless they have booked there again since or stopped the repeat.
 */
final class VisitCare
{
    public const URGENT_MINUTES = [60, 90, 120];
    public const MAX_URGENT_FEE = 2000;
    public const REPEATS = [3, 6];
    public const REMIND_DAYS = 7;
    /** Urgent jobs need this long before closing. */
    public const URGENT_CLOSE_MARGIN = 30;

    /** The urgent and repeat parts of Business setup, only those the request sends. */
    public static function cleanSetup(array $b): array
    {
        $out = [];
        if (array_key_exists('urgent', $b)) {
            $u = $b['urgent'];
            if ($u === null || $u === false) {
                $out['urgent'] = null;
            } else {
                if (!is_array($u)) throw new InvalidArgumentException('Urgent jobs: say how soon you arrive');
                $m = $u['minutes'] ?? null;
                if (!is_numeric($m) || !in_array((int)$m, self::URGENT_MINUTES, true)) throw new InvalidArgumentException('Urgent jobs: arrive within 60, 90 or 120 minutes');
                $fee = $u['fee'] ?? 0;
                if (!is_numeric($fee) || (float)$fee < 0 || (float)$fee > self::MAX_URGENT_FEE) throw new InvalidArgumentException('The urgent charge is ₹0 to ₹' . self::MAX_URGENT_FEE);
                $out['urgent'] = ['minutes' => (int)$m, 'fee_paise' => (int)round((float)$fee * 100)];
            }
        }
        if (array_key_exists('repeat_months', $b)) {
            $r = $b['repeat_months'];
            if (!is_array($r)) throw new InvalidArgumentException('Repeat visits: every 3 or 6 months');
            $months = [];
            foreach ($r as $m) {
                if (!is_numeric($m) || !in_array((int)$m, self::REPEATS, true)) throw new InvalidArgumentException('Repeat visits: every 3 or 6 months');
                $months[(int)$m] = (int)$m;
            }
            ksort($months);
            $out['repeat_months'] = array_values($months);
        }
        return $out;
    }

    /** Store them (inside the caller's transaction). */
    public static function save(PDO $db, int $courtId, array $clean): void
    {
        if (array_key_exists('urgent', $clean)) {
            $u = $clean['urgent'];
            $db->prepare('UPDATE booking_profiles SET urgent_minutes = ?, urgent_fee_paise = ? WHERE court_id = ?')->execute([$u['minutes'] ?? null, $u['fee_paise'] ?? 0, $courtId]);
        }
        if (array_key_exists('repeat_months', $clean)) {
            $db->prepare('UPDATE booking_profiles SET repeat_months = ? WHERE court_id = ?')->execute([implode(',', $clean['repeat_months']), $courtId]);
        }
    }

    /** What a business offers: urgent {minutes, fee} or null, and repeat months. */
    public static function setupOf(PDO $db, int $courtId): array
    {
        try {
            $s = $db->prepare('SELECT urgent_minutes, urgent_fee_paise, repeat_months FROM booking_profiles WHERE court_id = ?');
            $s->execute([$courtId]);
            $r = $s->fetch(PDO::FETCH_ASSOC);
        } catch (PDOException) {
            $r = false; // before migration 078
        }
        if (!$r) return ['urgent' => null, 'repeat_months' => []];
        return [
            'urgent' => $r['urgent_minutes'] !== null ? ['minutes' => (int)$r['urgent_minutes'], 'fee' => (int)$r['urgent_fee_paise'] / 100] : null,
            'repeat_months' => array_values(array_map('intval', array_filter(explode(',', (string)$r['repeat_months']), 'strlen'))),
        ];
    }

    /**
     * An urgent visit from $now: {start, end, minutes, fee, free}, or null when not offered now
     * (urgent off, closed today, not yet open, or too near closing).
     */
    public static function urgentNow(?array $urgent, string $now, string $open, string $close, array $closedDays, bool $blocked, array $intervals, int $capacity): ?array
    {
        if ($urgent === null || $blocked) return null;
        if (in_array((int)date('w', strtotime($now)), $closedDays, true)) return null;
        $mins = (int)substr($now, 11, 2) * 60 + (int)substr($now, 14, 2);
        if ($mins < Appointment::minutesOf($open) || $mins + self::URGENT_CLOSE_MARGIN > Appointment::minutesOf($close, true)) return null;
        $start = substr($now, 0, 16) . ':00';
        $end = date('Y-m-d H:i:s', strtotime($start) + $urgent['minutes'] * 60);
        return ['start' => $start, 'end' => $end, 'minutes' => $urgent['minutes'], 'fee' => $urgent['fee'],
            'free' => ServiceBooking::peak($intervals, $start, $end) < max(1, $capacity)];
    }

    /** The repeat a customer picked: null for just once, else months the business offers. */
    public static function cleanRepeat(mixed $months, array $offered): ?int
    {
        if ($months === null || $months === '' || $months === 0 || $months === '0') return null;
        if (!is_numeric($months) || !in_array((int)$months, $offered, true)) throw new InvalidArgumentException('Choose just once, or a repeat they offer');
        return (int)$months;
    }

    /** The day the next visit is due: the visit's day plus the months. */
    public static function nextDue(string $start, int $months): string
    {
        return date('Y-m-d', strtotime(substr($start, 0, 10) . " +$months months"));
    }

    /** POST /visits/:id/repeat {months}: the customer changes or stops the repeat. */
    public static function setRepeat(PDO $db, int $id, array $user, mixed $months): array
    {
        $v = Visit::find($db, $id);
        if (!$v || Visit::role($db, $v, $user) !== 'customer') throw new DomainException('Visit not found', 404);
        $m = self::cleanRepeat($months, self::setupOf($db, (int)$v['court_id'])['repeat_months']);
        $db->prepare('UPDATE bookings SET repeat_months = ? WHERE id = ?')->execute([$m, $id]);
        return Visit::view(Visit::find($db, $id), 'customer');
    }

    /**
     * A week before a repeat visit is due: tell the customer to book it, once, unless the visit
     * was cancelled or missed, or they have booked there again since. Run daily or hourly.
     * @return int reminders sent
     */
    public static function reminders(PDO $db, string $now): int
    {
        try {
            $s = $db->prepare("SELECT b.id, b.user_id, b.court_id, b.start_time, b.repeat_months, b.event_type, c.name AS place FROM bookings b JOIN courts c ON c.id = b.court_id
                WHERE b.type = 'visit' AND b.status = 'confirmed' AND b.guest_name IS NULL AND b.repeat_months IS NOT NULL AND (b.attendance IS NULL OR b.attendance <> 'no_access')
                AND b.end_time < ? AND b.start_time > ?
                AND NOT EXISTS (SELECT 1 FROM bookings n WHERE n.user_id = b.user_id AND n.court_id = b.court_id AND n.type = 'visit' AND n.status = 'confirmed' AND n.start_time > b.end_time)");
            // Visits from the last 7 months, which covers a 6-month repeat.
            $s->execute([$now, date('Y-m-d H:i:s', strtotime("$now -7 months"))]);
        } catch (PDOException) {
            return 0;
        }
        $n = 0;
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $v) {
            $due = self::nextDue($v['start_time'], (int)$v['repeat_months']);
            $remind = date('Y-m-d', strtotime("$due -" . self::REMIND_DAYS . ' days'));
            if (substr($now, 0, 10) < $remind || substr($now, 0, 10) > $due) continue;
            $sent = Notify::once($db, (int)$v['user_id'], 'visit', "Time for your next visit from {$v['place']}",
                "{$v['event_type']}, every {$v['repeat_months']} months: due " . date('j M', strtotime($due)) . '. Book a window.', (int)$v['court_id'],
                "visit-repeat:{$v['id']}", ['visit_id' => (string)$v['id'], 'place_id' => (string)$v['court_id']]);
            if ($sent) $n++;
        }
        return $n;
    }
}
