<?php

require_once __DIR__ . '/DayBooking.php';
require_once __DIR__ . '/Notify.php';
require_once __DIR__ . '/Push.php';

/**
 * Plans by months, freezing and trial passes for classes (docs/services/CLASSES.md §6), first for gyms.
 *
 * - Plans: a batch can sell 3, 6 or 12 months at once for one price, besides the monthly fee.
 *   class_batches.plans holds "3:330000,6:600000" (months:paise). A student keeps plan_months;
 *   each time the team marks it paid, paid_until moves that many months on.
 * - Freezing: a batch can let a paid member freeze for up to freeze_days in each paid stretch.
 *   Freezing pushes paid_until back by the days frozen.
 * - Trial: a batch can offer one trial day (trial_fee_paise: 0 free, else paid at the class),
 *   one per customer per business, on a class day in the next two weeks (class_trials).
 */
final class ClassPlans
{
    public const PLAN_MONTHS = [3, 6, 12];
    public const MAX_FREEZE_DAYS = 90;
    public const MAX_TRIAL_FEE = 2000;
    public const TRIAL_AHEAD_DAYS = 14;
    public const TRIALS_PER_CLASS = 5;

    /** "3:330000,6:600000" to [3 => 330000, 6 => 600000]. */
    public static function parse(?string $s): array
    {
        $out = [];
        foreach (explode(',', (string)$s) as $part) {
            if (!preg_match('/^(\d+):(\d+)$/', trim($part), $m)) continue;
            if (in_array((int)$m[1], self::PLAN_MONTHS, true)) $out[(int)$m[1]] = (int)$m[2];
        }
        ksort($out);
        return $out;
    }

    public static function store(array $plans): string
    {
        ksort($plans);
        return implode(',', array_map(fn($m, $p) => "$m:$p", array_keys($plans), $plans));
    }

    /**
     * The plans, freeze days and trial of a batch body, each kept as it was when left out.
     * plans: [{months, fee}] in rupees; freeze_days: 0 to 90; trial: null or {fee}.
     */
    public static function cleanBatch(array $b, ?array $current): array
    {
        $out = [
            'plans' => self::parse($current['plans'] ?? ''),
            'freeze_days' => (int)($current['freeze_days'] ?? 0),
            'trial_fee_paise' => isset($current['trial_fee_paise']) ? (int)$current['trial_fee_paise'] : null,
        ];
        if (array_key_exists('plans', $b)) {
            if (!is_array($b['plans'])) throw new InvalidArgumentException('Plans are a list of months and prices');
            $plans = [];
            foreach ($b['plans'] as $p) {
                $months = is_array($p) ? ($p['months'] ?? null) : null;
                $fee = is_array($p) ? ($p['fee'] ?? null) : null;
                if (!is_numeric($months) || !in_array((int)$months, self::PLAN_MONTHS, true)) throw new InvalidArgumentException('Plans are for 3, 6 or 12 months');
                if (!is_numeric($fee) || (int)$fee != $fee || (int)$fee < 1 || (int)$fee > ClassBatch::MAX_FEE * (int)$months) throw new InvalidArgumentException("Give the price for {$months} months in rupees");
                if (isset($plans[(int)$months])) throw new InvalidArgumentException("{$months} months is listed twice");
                $plans[(int)$months] = (int)$fee * 100;
            }
            $out['plans'] = $plans;
        }
        if (array_key_exists('freeze_days', $b)) {
            $d = $b['freeze_days'] ?? 0;
            if (!is_numeric($d) || (int)$d != $d || (int)$d < 0 || (int)$d > self::MAX_FREEZE_DAYS) throw new InvalidArgumentException('Freeze: 0 to ' . self::MAX_FREEZE_DAYS . ' days');
            $out['freeze_days'] = (int)$d;
        }
        if (array_key_exists('trial', $b)) {
            $t = $b['trial'];
            if ($t === null || $t === false) {
                $out['trial_fee_paise'] = null;
            } else {
                $fee = is_array($t) ? ($t['fee'] ?? 0) : null;
                if (!is_numeric($fee) || (float)$fee < 0 || (float)$fee > self::MAX_TRIAL_FEE || (int)$fee != $fee) throw new InvalidArgumentException('The trial costs ₹0 to ₹' . self::MAX_TRIAL_FEE);
                $out['trial_fee_paise'] = (int)$fee * 100;
            }
        }
        return $out;
    }

    /** What the apps show for a batch's plans: [{months, fee, per_month}], freeze_days, trial {fee} or null. */
    public static function batchView(array $b): array
    {
        $plans = [];
        foreach (self::parse($b['plans'] ?? '') as $m => $p) {
            $plans[] = ['months' => $m, 'fee' => $p / 100, 'per_month' => (int)round($p / 100 / $m)];
        }
        return [
            'plans' => $plans,
            'freeze_days' => (int)($b['freeze_days'] ?? 0),
            'trial' => isset($b['trial_fee_paise']) && $b['trial_fee_paise'] !== null ? ['fee' => (int)$b['trial_fee_paise'] / 100] : null,
        ];
    }

    /** The months a customer picks when joining: 1 (the monthly fee) or a plan the batch sells. */
    public static function cleanPlan(mixed $months, array $offered): int
    {
        if ($months === null || $months === '' || (int)$months === 1) return 1;
        if (!is_numeric($months) || !isset($offered[(int)$months])) throw new InvalidArgumentException('Choose a plan this batch sells');
        return (int)$months;
    }

    /** What one payment is for a student: the monthly fee, or the plan's price. */
    public static function feeFor(array $s): int
    {
        $months = (int)($s['plan_months'] ?? 1);
        if ($months <= 1) return (int)$s['fee_paise'];
        return self::parse($s['plans'] ?? '')[$months] ?? (int)$s['fee_paise'] * $months;
    }

    /** $n months after $date, on the same day of the month (the 29th to 31st counting as the 28th). */
    public static function monthsAfter(string $date, int $n): string
    {
        $first = date('Y-m-01', strtotime(substr($date, 0, 7) . "-01 +$n month"));
        return substr($first, 0, 8) . sprintf('%02d', min(28, (int)substr($date, 8, 2)));
    }

    /** Freezing for a student: {days, left, from, until, on} where on says it covers $today. */
    public static function freezeOf(array $s, string $today): array
    {
        $allowed = (int)($s['freeze_days'] ?? 0);
        $from = $s['frozen_from'] ?? null;
        $until = $s['frozen_until'] ?? null;
        $current = $until !== null && $until >= $today;
        return [
            'days' => $allowed,
            'left' => max(0, $allowed - (int)($s['freeze_used'] ?? 0)),
            'from' => $current ? $from : null,
            'until' => $current ? $until : null,
            'on' => $current && $from <= $today,
        ];
    }

    /**
     * The checks for freezing $days from $from, as a refusal message or null. Only a paid member,
     * not already frozen, within the days left, starting from today up to the day paid until.
     */
    public static function freezeRefusal(array $s, string $from, int $days, string $today): ?string
    {
        $f = self::freezeOf($s, $today);
        if ($f['days'] === 0) return 'This batch does not allow freezing';
        if (($s['state'] ?? 'active') !== 'active') return 'This student has left the batch';
        $paidUntil = $s['paid_until'] ?? null;
        if ($paidUntil === null || $paidUntil <= $today) return 'Pay the fee first; a paid membership can be frozen';
        if ($f['until'] !== null) return 'Already frozen until ' . date('j M', strtotime($f['until']));
        if ($f['left'] === 0) return 'No freeze days left until the next payment';
        if ($days < 1 || $days > $f['left']) return "Freeze for 1 to {$f['left']} days";
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $from) || date('Y-m-d', strtotime($from)) !== $from) return 'Choose the day to start';
        if ($from < $today || $from >= $paidUntil) return 'Start from today, before ' . date('j M', strtotime($paidUntil));
        return null;
    }

    /** Freeze: paid_until moves on by the days, and the other side is told. */
    public static function freeze(PDO $db, int $id, array $user, array $b): array
    {
        $s = ClassBatch::student($db, $id);
        $role = $s ? ClassBatch::role($db, $s, $user) : null;
        if (!$s || $role === null) throw new DomainException('Student not found', 404);
        $today = substr(DayBooking::now(), 0, 10);
        $from = (string)($b['from'] ?? $today);
        $days = is_numeric($b['days'] ?? null) ? (int)$b['days'] : 0;
        $why = self::freezeRefusal($s, $from, $days, $today);
        if ($why !== null) throw new InvalidArgumentException($why);
        $until = date('Y-m-d', strtotime("$from +" . ($days - 1) . ' days'));
        $paidUntil = date('Y-m-d', strtotime($s['paid_until'] . " +$days days"));
        $upd = $db->prepare('UPDATE class_students SET frozen_from = ?, frozen_until = ?, freeze_used = freeze_used + ?, paid_until = ? WHERE id = ? AND paid_until = ?');
        $upd->execute([$from, $until, $days, $paidUntil, $id, $s['paid_until']]);
        if ($upd->rowCount() !== 1) throw new DomainException('This student just changed. Reload.', 409);
        $line = "{$s['student_name']}, {$s['batch_name']}: frozen " . date('j M', strtotime($from)) . ' to ' . date('j M', strtotime($until)) . '. Paid until ' . date('j M', strtotime($paidUntil)) . ' now.';
        if ($role === 'customer') {
            self::tell($db, (int)$s['owner_id'], 'Membership frozen', $line, (int)$s['court_id'], ['student_id' => (string)$id]);
        } elseif ($s['source'] === 'app') {
            self::tell($db, (int)$s['user_id'], "{$s['place']}: membership frozen", $line, (int)$s['court_id'], ['student_id' => (string)$id]);
        }
        return ClassBatch::view(ClassBatch::student($db, $id), $role, DayBooking::now());
    }

    // ── Trials ──────────────────────────────────────────────────────────────────────

    /** The class days a trial can be on: from today (if the class has not started) for two weeks. */
    public static function trialDays(array $weekdays, string $start, ?string $startsOn, string $now): array
    {
        $today = substr($now, 0, 10);
        $out = [];
        for ($i = 0; $i <= self::TRIAL_AHEAD_DAYS; $i++) {
            $d = date('Y-m-d', strtotime("$today +$i days"));
            if ($startsOn !== null && $d < $startsOn) continue;
            if (!in_array((int)date('N', strtotime($d)), $weekdays, true)) continue;
            if ($d === $today && substr($now, 11, 5) >= $start) continue;
            $out[] = $d;
        }
        return $out;
    }

    /** A customer books a trial {date, name}. */
    public static function bookTrial(PDO $db, int $batchId, array $user, array $b): array
    {
        $now = DayBooking::now();
        $batch = ClassBatch::batch($db, $batchId);
        if (!$batch) throw new DomainException('Batch not found', 404);
        $court = ClassBatch::place($db, (int)$batch['court_id']);
        if (!$court || !VenuePublicationPolicy::visible($court) || !ClassBatch::bookable($court['category'])) throw new DomainException('Batch not found', 404);
        if (!VenuePublicationPolicy::bookable($court)) throw new InvalidArgumentException(VenuePublicationPolicy::closedMessage($court));
        if ((int)$court['owner_id'] === (int)$user['id']) throw new InvalidArgumentException('This is your own business');
        if ($batch['status'] !== 'open' || $batch['trial_fee_paise'] === null) throw new InvalidArgumentException('This batch has no trial');
        $name = trim(preg_replace('/\s+/', ' ', (string)($b['name'] ?? $user['name'] ?? '')));
        if (mb_strlen($name) < 2 || mb_strlen($name) > 60) throw new InvalidArgumentException('Enter the name of who is coming');
        $date = (string)($b['date'] ?? '');
        $start = substr((string)$batch['start_time'], 0, 5);
        if (!in_array($date, self::trialDays(ClassBatch::weekdays((string)$batch['weekdays']), $start, $batch['starts_on'], $now), true)) {
            throw new InvalidArgumentException('Choose a class day in the next two weeks');
        }
        $courtId = (int)$court['id'];
        if (!SlotLock::hold($db, $courtId)) throw new DomainException('The class is busy. Try again.', 409);
        try {
            $stmt = $db->prepare("SELECT COUNT(*) FROM class_trials WHERE user_id = ? AND court_id = ? AND state <> 'cancelled'");
            $stmt->execute([(int)$user['id'], $courtId]);
            if ((int)$stmt->fetchColumn() > 0) throw new DomainException('You have had a trial here already', 409);
            $stmt = $db->prepare("SELECT COUNT(*) FROM class_students s JOIN class_batches b ON b.id = s.batch_id WHERE s.user_id = ? AND b.court_id = ? AND s.state = 'active'");
            $stmt->execute([(int)$user['id'], $courtId]);
            if ((int)$stmt->fetchColumn() > 0) throw new DomainException('You are already a member here', 409);
            $stmt = $db->prepare("SELECT COUNT(*) FROM class_trials WHERE batch_id = ? AND on_date = ? AND state = 'booked'");
            $stmt->execute([$batchId, $date]);
            if ((int)$stmt->fetchColumn() >= self::TRIALS_PER_CLASS) throw new DomainException('No more trials on that day. Choose another.', 409);
            $db->prepare('INSERT INTO class_trials (batch_id, court_id, user_id, name, on_date) VALUES (?, ?, ?, ?, ?)')
                ->execute([$batchId, $courtId, (int)$user['id'], $name, $date]);
            $id = (int)$db->lastInsertId();
        } finally {
            SlotLock::release($db, $courtId);
        }
        $fee = (int)$batch['trial_fee_paise'] / 100;
        self::tell($db, (int)$court['owner_id'], "Trial booked: {$batch['name']}", "$name, " . ClassBatch::dayLine($date) . ', ' . ClassBatch::timeLine($start, substr((string)$batch['end_time'], 0, 5)) . '. ' . ($fee > 0 ? ClassBatch::rupees($fee) . ' to pay at the class.' : 'Free trial.'), $courtId, ['trial_id' => (string)$id]);
        return self::trialView(self::trial($db, $id), 'customer', $now);
    }

    public static function trial(PDO $db, int $id): ?array
    {
        $stmt = $db->prepare('SELECT t.*, b.name AS batch_name, b.start_time, b.end_time, b.trial_fee_paise, c.name AS place, c.owner_id, c.location, c.contact_phone, u.name AS user_name, u.phone AS user_phone
            FROM class_trials t JOIN class_batches b ON b.id = t.batch_id JOIN courts c ON c.id = t.court_id JOIN users u ON u.id = t.user_id WHERE t.id = ?');
        $stmt->execute([$id]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    public static function trialView(array $t, string $role, string $now): array
    {
        $start = substr((string)$t['start_time'], 0, 5);
        $end = substr((string)$t['end_time'], 0, 5);
        $out = [
            'id' => (int)$t['id'], 'batch_id' => (int)$t['batch_id'], 'place_id' => (int)$t['court_id'], 'place' => $t['place'], 'batch' => $t['batch_name'],
            'name' => $t['name'], 'date' => $t['on_date'], 'start' => "{$t['on_date']} $start:00", 'end' => "{$t['on_date']} $end:00",
            'when' => ClassBatch::dayLine($t['on_date']) . ', ' . ClassBatch::timeLine($start, $end),
            'fee' => $t['trial_fee_paise'] !== null ? (int)$t['trial_fee_paise'] / 100 : 0,
            'state' => $t['state'], 'location' => $t['location'], 'contact_phone' => $t['contact_phone'],
            'can_cancel' => $t['state'] === 'booked' && "{$t['on_date']} $start:00" > $now,
        ];
        if ($role === 'team') $out['customer'] = ['name' => $t['user_name'], 'phone' => $t['user_phone']];
        return $out;
    }

    /** The customer's coming trials. */
    public static function mine(PDO $db, array $user): array
    {
        $now = DayBooking::now();
        $stmt = $db->prepare("SELECT t.id FROM class_trials t JOIN class_batches b ON b.id = t.batch_id WHERE t.user_id = ? AND t.state = 'booked' AND CONCAT(t.on_date, ' ', b.end_time) >= ? ORDER BY t.on_date, b.start_time");
        $stmt->execute([(int)$user['id'], $now]);
        return array_map(fn($id) => self::trialView(self::trial($db, (int)$id), 'customer', $now), $stmt->fetchAll(PDO::FETCH_COLUMN));
    }

    /** The business's coming trials, for the team. */
    public static function forPlace(PDO $db, int $courtId): array
    {
        $now = DayBooking::now();
        $stmt = $db->prepare("SELECT t.id FROM class_trials t JOIN class_batches b ON b.id = t.batch_id WHERE t.court_id = ? AND t.state = 'booked' AND CONCAT(t.on_date, ' ', b.end_time) >= ? ORDER BY t.on_date, b.start_time");
        $stmt->execute([$courtId, $now]);
        return array_map(fn($id) => self::trialView(self::trial($db, (int)$id), 'team', $now), $stmt->fetchAll(PDO::FETCH_COLUMN));
    }

    /** The customer or the team cancels a trial before it starts; the other side is told. */
    public static function cancelTrial(PDO $db, int $id, array $user): array
    {
        $t = self::trial($db, $id);
        if (!$t) throw new DomainException('Trial not found', 404);
        $team = StaffAccess::canAtVenue($db, (int)$t['court_id'], $user, 'booking_changes');
        $mine = (int)$t['user_id'] === (int)$user['id'];
        if (!$team && !$mine) throw new DomainException('Trial not found', 404);
        $now = DayBooking::now();
        if (!self::trialView($t, 'customer', $now)['can_cancel']) throw new DomainException('This trial can no longer be cancelled', 409);
        $db->prepare("UPDATE class_trials SET state = 'cancelled' WHERE id = ? AND state = 'booked'")->execute([$id]);
        $line = "{$t['name']}, {$t['batch_name']}, " . ClassBatch::dayLine($t['on_date']) . '.';
        if ($mine && !$team) {
            self::tell($db, (int)$t['owner_id'], 'Trial cancelled', $line, (int)$t['court_id'], ['trial_id' => (string)$id]);
        } else {
            self::tell($db, (int)$t['user_id'], "{$t['place']}: trial cancelled", $line . ' Call them to know more.', (int)$t['court_id'], ['trial_id' => (string)$id]);
        }
        return self::trialView(self::trial($db, $id), $mine && !$team ? 'customer' : 'team', $now);
    }

    private static function tell(PDO $db, int $userId, string $title, string $body, int $courtId, array $data): void
    {
        try {
            Notify::row($db, $userId, 'class', $title, $body, $courtId, $data);
            Push::sendToUser($userId, $title, $body, ['type' => 'class', 'court_id' => (string)$courtId] + $data);
        } catch (Throwable $e) {
            error_log('class notification failed: ' . $e->getMessage());
        }
    }
}
