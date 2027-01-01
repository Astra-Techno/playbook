<?php

require_once __DIR__ . '/PlaceLook.php';
require_once __DIR__ . '/BusinessCategory.php';
require_once __DIR__ . '/DayBooking.php';
require_once __DIR__ . '/SlotLock.php';
require_once __DIR__ . '/StaffAccess.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';
require_once __DIR__ . '/Notify.php';
require_once __DIR__ . '/Push.php';
require_once __DIR__ . '/ClassPlans.php';
require_once __DIR__ . '/ClassCourse.php';

/**
 * Classes (docs/services/CLASSES.md): tuition, music, dance and the like teach a batch on the
 * same weekdays every week and charge by the month. A customer (often a parent) joins a batch for
 * a student; the seat is held at once and the fee is paid at the class, where the business marks
 * each month paid.
 *
 * class_batches holds the batches and class_students the seats. A student's fee is paid up to
 * paid_until; until the first month is paid, the first fee is due on the day the student joined
 * (or the day the batch starts, if later). Each month falls on the same day, the 29th to 31st
 * counting as the 28th.
 */
final class ClassBatch
{
    public const MODES = ['place', 'online'];
    public const MAX_SEATS = 200;
    public const MAX_FEE = 100000;
    public const MAX_PER_BATCH = 3;
    public const MAX_STUDENTS = 10;
    public const OVERDUE_DAYS = 7;
    public const STARTS_AHEAD_DAYS = 180;
    public const MIN_MINUTES = 15;
    public const MAX_MINUTES = 360;
    public const DAY_NAMES = [1 => 'Mon', 2 => 'Tue', 3 => 'Wed', 4 => 'Thu', 5 => 'Fri', 6 => 'Sat', 7 => 'Sun'];

    public static function isClass(?string $category): bool
    {
        return BusinessCategory::model($category) === BusinessCategory::CLASSES;
    }

    public static function bookable(?string $category): bool
    {
        return self::isClass($category) && BusinessCategory::bookable((string)$category);
    }

    /** @return list<string> */
    public static function kinds(): array
    {
        return array_values(array_filter(BusinessCategory::withModel(BusinessCategory::CLASSES), [self::class, 'bookable']));
    }

    // ── Rules (no database) ────────────────────────────────────────────────

    /** 'HH:MM' from 'H:MM', 'HH:MM' or 'HH:MM:SS'; null when it isn't a time of day. */
    public static function hhmm(mixed $v): ?string
    {
        if (!is_string($v) || !preg_match('/^(\d{1,2}):(\d{2})(?::\d{2})?$/', trim($v), $m)) return null;
        $h = (int)$m[1];
        $i = (int)$m[2];
        return $h < 24 && $i < 60 ? sprintf('%02d:%02d', $h, $i) : null;
    }

    /** Weekdays, Monday = 1 to Sunday = 7, from a list or '1,3,5': sorted, at least one. */
    public static function weekdays(mixed $v): array
    {
        $list = is_array($v) ? $v : (is_string($v) && $v !== '' ? explode(',', $v) : []);
        $out = [];
        foreach ($list as $d) {
            if (!is_numeric($d) || (int)$d != $d || (int)$d < 1 || (int)$d > 7) throw new InvalidArgumentException('Choose the days the batch meets');
            $out[(int)$d] = (int)$d;
        }
        if (!$out) throw new InvalidArgumentException('Choose the days the batch meets');
        ksort($out);
        return array_values($out);
    }

    /**
     * A batch as the business sends it, checked. $current is the batch being changed (or null),
     * $taken its active students, $today the date in India.
     * @return array{name:string, for_whom:?string, weekdays:list<int>, start_time:string, end_time:string, seats:int, fee:int, mode:string, starts_on:?string, status:string}
     */
    public static function clean(array $b, ?array $current, int $taken, string $today): array
    {
        $pick = fn(string $k, mixed $fallback = null) => array_key_exists($k, $b) ? $b[$k] : ($current[$k] ?? $fallback);
        $name = trim(preg_replace('/\s+/', ' ', (string)$pick('name', '')));
        if (mb_strlen($name) < 2 || mb_strlen($name) > 60) throw new InvalidArgumentException('Name the batch, like "Class 10 Maths" or "Beginners"');
        $for = trim(preg_replace('/\s+/', ' ', (string)$pick('for_whom', '')));
        if (mb_strlen($for) > 60) throw new InvalidArgumentException('Keep "who it is for" under 60 characters');
        $days = self::weekdays($pick('weekdays'));
        $start = self::hhmm($pick('start_time'));
        $end = self::hhmm($pick('end_time'));
        if ($start === null || $end === null) throw new InvalidArgumentException('Give the start and end time');
        $minutes = self::minutes($end) - self::minutes($start);
        if ($minutes < self::MIN_MINUTES) throw new InvalidArgumentException('The class must end after it starts');
        if ($minutes > self::MAX_MINUTES) throw new InvalidArgumentException('A class can be up to 6 hours');
        $seats = $pick('seats');
        if (!is_numeric($seats) || (int)$seats != $seats || (int)$seats < 1 || (int)$seats > self::MAX_SEATS) throw new InvalidArgumentException('Seats: 1 to ' . self::MAX_SEATS);
        if ((int)$seats < $taken) throw new InvalidArgumentException("This batch has $taken students. Seats can't be fewer.");
        $fee = $pick('fee');
        if (!is_numeric($fee) || (int)$fee != $fee || (int)$fee < 0 || (int)$fee > self::MAX_FEE) throw new InvalidArgumentException('The monthly fee in rupees: 0 to ' . number_format(self::MAX_FEE));
        $mode = (string)$pick('mode', 'place');
        if (!in_array($mode, self::MODES, true)) throw new InvalidArgumentException('At the class or online?');
        $startsOn = $pick('starts_on');
        $startsOn = $startsOn === null || $startsOn === '' ? null : (string)$startsOn;
        if ($startsOn !== null) {
            if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $startsOn) || !strtotime($startsOn) || date('Y-m-d', strtotime($startsOn)) !== $startsOn) throw new InvalidArgumentException('The start date is not a date');
            // A date already passed is kept as it was; a new one can't be too far ahead.
            $was = $current['starts_on'] ?? null;
            if ($startsOn !== $was && $startsOn > date('Y-m-d', strtotime("$today +" . self::STARTS_AHEAD_DAYS . ' days'))) throw new InvalidArgumentException('Start within 6 months');
        }
        $status = (string)$pick('status', 'open');
        if (!in_array($status, ['open', 'closed'], true)) throw new InvalidArgumentException('A batch is open or closed');
        $out = ['name' => $name, 'for_whom' => $for !== '' ? $for : null, 'weekdays' => $days, 'start_time' => $start, 'end_time' => $end,
            'seats' => (int)$seats, 'fee' => (int)$fee, 'mode' => $mode, 'starts_on' => $startsOn, 'status' => $status];
        $course = ClassCourse::cleanBatch($b, $current, $taken);
        $plans = ClassPlans::cleanBatch($b, $current);
        // A course is paid once: no plans by months and no freezing.
        if ($course['course_sessions'] !== null) $plans = ['plans' => [], 'freeze_days' => 0] + $plans;
        return $out + $plans + $course;
    }

    public static function minutes(string $hhmm): int
    {
        [$h, $m] = array_map('intval', explode(':', $hhmm));
        return $h * 60 + $m;
    }

    /** "Mon, Wed, Fri" or "Mon to Sat" or "Every day". */
    public static function daysLine(array $days): string
    {
        sort($days);
        if (count($days) === 7) return 'Every day';
        $run = count($days) >= 3 && $days[count($days) - 1] - $days[0] === count($days) - 1;
        if ($run) return self::DAY_NAMES[$days[0]] . ' to ' . self::DAY_NAMES[$days[count($days) - 1]];
        return implode(', ', array_map(fn($d) => self::DAY_NAMES[$d], $days));
    }

    /** "5–6 PM", "10:30 AM–12 PM". */
    public static function timeLine(string $start, string $end): string
    {
        $fmt = function (string $t): array {
            $m = self::minutes($t);
            $h = intdiv($m, 60) % 12 ?: 12;
            $i = $m % 60;
            return [$i ? sprintf('%d:%02d', $h, $i) : (string)$h, intdiv($m, 60) < 12 ? 'AM' : 'PM'];
        };
        [$a, $ap] = $fmt($start);
        [$b, $bp] = $fmt($end);
        return $ap === $bp ? "{$a}–{$b} $bp" : "$a {$ap}–{$b} $bp";
    }

    /**
     * The next class not yet over, from $now ('Y-m-d H:i:s'), on or after the start date.
     * @return array{start:string, end:string}
     */
    public static function nextClass(array $days, string $start, string $end, ?string $startsOn, string $now): array
    {
        $day = substr($now, 0, 10);
        if ($startsOn !== null && $startsOn > $day) $day = $startsOn;
        for ($i = 0; $i < 8; $i++) {
            $d = date('Y-m-d', strtotime("$day +$i days"));
            if (!in_array((int)date('N', strtotime($d)), $days, true)) continue;
            if ("$d $end:00" <= $now) continue;
            return ['start' => "$d $start:00", 'end' => "$d $end:00"];
        }
        throw new LogicException('A batch meets at least once a week');
    }

    /** The day of the month fees fall on: the first fee's day, the 29th to 31st counting as the 28th. */
    public static function feeDay(string $firstDue): int
    {
        return min(28, (int)substr($firstDue, 8, 2));
    }

    /** The first fee is due when the student joins, or when the batch starts if that is later. */
    public static function firstDue(string $joinedOn, ?string $startsOn): string
    {
        return $startsOn !== null && $startsOn > $joinedOn ? $startsOn : $joinedOn;
    }

    /** The next fee is due on paid_until, or the first fee's day while nothing is paid. */
    public static function dueOn(?string $paidUntil, string $firstDue): string
    {
        return $paidUntil ?? $firstDue;
    }

    /** One month after $due, on the fee day. */
    public static function monthAfter(string $due, int $feeDay): string
    {
        $first = date('Y-m-01', strtotime(substr($due, 0, 7) . '-01 +1 month'));
        return substr($first, 0, 8) . sprintf('%02d', $feeDay);
    }

    /**
     * Where a student's fee stands on $today: 'paid' (paid until a later day), 'first' (the first
     * fee, due later), 'due' (from the fee day), 'overdue' (7 days after).
     */
    public static function feeState(?string $paidUntil, string $firstDue, string $today): string
    {
        $due = self::dueOn($paidUntil, $firstDue);
        if ($today < $due) return $paidUntil === null ? 'first' : 'paid';
        return $today >= date('Y-m-d', strtotime("$due +" . self::OVERDUE_DAYS . ' days')) ? 'overdue' : 'due';
    }

    /** "Sat 2 Jan". */
    public static function dayLine(string $date): string
    {
        return date('D j M', strtotime($date));
    }

    public static function rupees(int|float $n): string
    {
        return '₹' . number_format((float)$n);
    }

    // ── Database ───────────────────────────────────────────────────────────

    /** A class business with its profile, or null. */
    public static function place(PDO $db, int $courtId): ?array
    {
        $stmt = $db->prepare('SELECT c.* FROM courts c JOIN booking_profiles p ON p.court_id = c.id WHERE c.id = ?');
        $stmt->execute([$courtId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        return $court && self::isClass($court['category']) ? $court : null;
    }

    public static function batch(PDO $db, int $id): ?array
    {
        $stmt = $db->prepare('SELECT b.*, c.name AS place, c.owner_id, c.category, c.location, c.contact_phone, c.lat, c.lng
            FROM class_batches b JOIN courts c ON c.id = b.court_id WHERE b.id = ?');
        $stmt->execute([$id]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    private static function taken(PDO $db, int $batchId): int
    {
        $stmt = $db->prepare("SELECT COUNT(*) FROM class_students WHERE batch_id = ? AND state = 'active'");
        $stmt->execute([$batchId]);
        return (int)$stmt->fetchColumn();
    }

    /** What the apps show for a batch. */
    public static function batchView(array $b, int $taken, string $now): array
    {
        $days = self::weekdays((string)$b['weekdays']);
        $start = substr((string)$b['start_time'], 0, 5);
        $end = substr((string)$b['end_time'], 0, 5);
        $plans = ClassPlans::batchView($b);
        return [
            'id' => (int)$b['id'], 'place_id' => (int)$b['court_id'], 'name' => $b['name'], 'for_whom' => $b['for_whom'],
            'weekdays' => $days, 'start_time' => $start, 'end_time' => $end, 'when' => self::daysLine($days) . ', ' . self::timeLine($start, $end),
            'seats' => (int)$b['seats'], 'taken' => $taken, 'left' => max(0, (int)$b['seats'] - $taken), 'fee' => (int)$b['fee_paise'] / 100,
            'mode' => $b['mode'], 'starts_on' => $b['starts_on'], 'status' => $b['status'],
            'next' => self::nextClass($days, $start, $end, $b['starts_on'], $now),
        ] + $plans + ClassCourse::batchView($b) + [
            // The days a trial can be booked on, when the batch offers one.
            'trial_days' => $plans['trial'] !== null ? ClassPlans::trialDays($days, $start, $b['starts_on'], $now) : [],
        ];
    }

    /** The batches of a business: open ones for customers; the team sees closed ones too. */
    public static function batches(PDO $db, int $courtId, bool $team): array
    {
        $stmt = $db->prepare("SELECT b.*, (SELECT COUNT(*) FROM class_students s WHERE s.batch_id = b.id AND s.state = 'active') AS taken
            FROM class_batches b WHERE b.court_id = ?" . ($team ? '' : " AND b.status = 'open'") . ' ORDER BY b.status DESC, b.start_time, b.id');
        $stmt->execute([$courtId]);
        $now = DayBooking::now();
        return array_map(fn($b) => self::batchView($b, (int)$b['taken'], $now), $stmt->fetchAll(PDO::FETCH_ASSOC));
    }

    /** Add a batch ($id null) or change one; the students are told when the days, time or fee change. */
    public static function save(PDO $db, array $court, ?int $id, array $b): array
    {
        $today = substr(DayBooking::now(), 0, 10);
        $current = null;
        $taken = 0;
        if ($id !== null) {
            $row = self::batch($db, $id);
            if (!$row || (int)$row['court_id'] !== (int)$court['id']) throw new DomainException('Batch not found', 404);
            $current = ['name' => $row['name'], 'for_whom' => $row['for_whom'], 'weekdays' => $row['weekdays'], 'start_time' => $row['start_time'],
                'end_time' => $row['end_time'], 'seats' => (int)$row['seats'], 'fee' => (int)$row['fee_paise'] / 100, 'mode' => $row['mode'],
                'starts_on' => $row['starts_on'], 'status' => $row['status'], 'plans' => $row['plans'] ?? '', 'freeze_days' => (int)($row['freeze_days'] ?? 0),
                'trial_fee_paise' => $row['trial_fee_paise'] ?? null, 'course_sessions' => $row['course_sessions'] ?? null, 'course_note' => $row['course_note'] ?? null];
            $taken = self::taken($db, $id);
        }
        $c = self::clean($b, $current, $taken, $today);
        $args = [$c['name'], $c['for_whom'], implode(',', $c['weekdays']), $c['start_time'], $c['end_time'], $c['seats'], $c['fee'] * 100, $c['mode'], $c['starts_on'], $c['status'],
            ClassPlans::store($c['plans']), $c['freeze_days'], $c['trial_fee_paise'], $c['course_sessions'], $c['course_note']];
        if ($id === null) {
            $db->prepare('INSERT INTO class_batches (name, for_whom, weekdays, start_time, end_time, seats, fee_paise, mode, starts_on, status, plans, freeze_days, trial_fee_paise, course_sessions, course_note, court_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)')
                ->execute([...$args, (int)$court['id']]);
            $id = (int)$db->lastInsertId();
        } else {
            $db->prepare('UPDATE class_batches SET name = ?, for_whom = ?, weekdays = ?, start_time = ?, end_time = ?, seats = ?, fee_paise = ?, mode = ?, starts_on = ?, status = ?, plans = ?, freeze_days = ?, trial_fee_paise = ?, course_sessions = ?, course_note = ? WHERE id = ?')
                ->execute([...$args, $id]);
            $changes = [];
            if (self::weekdays((string)$current['weekdays']) !== $c['weekdays'] || substr((string)$current['start_time'], 0, 5) !== $c['start_time'] || substr((string)$current['end_time'], 0, 5) !== $c['end_time']) {
                $changes[] = 'now ' . self::daysLine($c['weekdays']) . ', ' . self::timeLine($c['start_time'], $c['end_time']);
            }
            if ((int)$current['fee'] !== $c['fee']) $changes[] = 'the fee is now ' . self::rupees($c['fee']) . ($c['course_sessions'] !== null ? ' for the course' : ' a month');
            if ($changes) {
                foreach (self::appStudents($db, $id) as $s) {
                    self::tell($db, (int)$s['user_id'], "{$court['name']}: {$c['name']} changed", ucfirst(implode('; ', $changes)) . '.', (int)$court['id'], (int)$s['id']);
                }
            }
        }
        $row = self::batch($db, $id);
        return self::batchView($row, self::taken($db, $id), DayBooking::now());
    }

    /** One row per app account in a batch, for telling them. */
    private static function appStudents(PDO $db, int $batchId): array
    {
        $stmt = $db->prepare("SELECT MIN(id) AS id, user_id FROM class_students WHERE batch_id = ? AND state = 'active' AND source = 'app' AND user_id IS NOT NULL GROUP BY user_id");
        $stmt->execute([$batchId]);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }

    /**
     * A seat in a batch: a customer joining ($asTeam false) or the team adding a student taken by
     * phone or at the door, with the parent's name and number, and whether the first month is paid.
     */
    public static function join(PDO $db, int $batchId, array $user, array $b, bool $asTeam): array
    {
        $now = DayBooking::now();
        $today = substr($now, 0, 10);
        $batch = self::batch($db, $batchId);
        if (!$batch) throw new DomainException('Batch not found', 404);
        $court = self::place($db, (int)$batch['court_id']);
        if (!$court) throw new DomainException('Batch not found', 404);
        if (!$asTeam) {
            if (!VenuePublicationPolicy::visible($court) || !self::bookable($court['category'])) throw new DomainException('Batch not found', 404);
            if (!VenuePublicationPolicy::bookable($court)) throw new InvalidArgumentException(VenuePublicationPolicy::closedMessage($court));
            if ((int)$court['owner_id'] === (int)$user['id']) throw new InvalidArgumentException('This is your own business');
        }
        if ($batch['status'] !== 'open') throw new DomainException($asTeam ? 'This batch is closed. Open it to add students.' : 'This batch is not taking students', 409);
        $student = trim(preg_replace('/\s+/', ' ', (string)($b['student_name'] ?? '')));
        if (mb_strlen($student) < 2 || mb_strlen($student) > 60) throw new InvalidArgumentException("Enter the student's name");
        $age = $b['student_age'] ?? null;
        if ($age !== null && $age !== '') {
            if (!is_numeric($age) || (int)$age != $age || (int)$age < 2 || (int)$age > 99) throw new InvalidArgumentException('Age: 2 to 99, or leave it out');
            $age = (int)$age;
        } else {
            $age = null;
        }
        $parent = $phone = null;
        $paid = false;
        if ($asTeam) {
            $parent = trim((string)($b['parent_name'] ?? ''));
            if ($parent === '') $parent = $student;
            if (mb_strlen($parent) < 2 || mb_strlen($parent) > 60) throw new InvalidArgumentException('Enter the name to call');
            $phone = preg_replace('/\D/', '', (string)($b['phone'] ?? ''));
            if ($phone !== '' && strlen($phone) !== 10) throw new InvalidArgumentException('The mobile number has 10 digits');
            $paid = ($b['first_month_paid'] ?? false) === true;
        }
        $plan = ClassPlans::cleanPlan($b['plan_months'] ?? null, ClassPlans::parse($batch['plans'] ?? ''));
        $courtId = (int)$court['id'];
        if (!SlotLock::hold($db, $courtId)) throw new DomainException('The class is busy. Try again.', 409);
        try {
            if (!$asTeam) {
                $stmt = $db->prepare("SELECT SUM(batch_id = ?), COUNT(*), SUM(batch_id = ? AND LOWER(student_name) = LOWER(?)) FROM class_students WHERE user_id = ? AND source = 'app' AND state = 'active'");
                $stmt->execute([$batchId, $batchId, $student, (int)$user['id']]);
                [$here, $all, $same] = array_map('intval', $stmt->fetch(PDO::FETCH_NUM));
                if ($same > 0) throw new DomainException("$student is already in this batch", 409);
                if ($here >= self::MAX_PER_BATCH) throw new DomainException('Up to ' . self::MAX_PER_BATCH . ' students in one batch from one account', 409);
                if ($all >= self::MAX_STUDENTS) throw new DomainException('You have ' . self::MAX_STUDENTS . ' students in classes. Leave one first.', 409);
            }
            if (self::taken($db, $batchId) >= (int)$batch['seats']) throw new DomainException($asTeam ? 'This batch is full. Add seats first.' : 'This batch just filled up', 409);
            $first = self::firstDue($today, $batch['starts_on']);
            // A course is paid once: paid_until keeps the day it was paid.
            $paidUntil = $paid ? (ClassCourse::isCourse($batch) ? $today : ClassPlans::monthsAfter($first, $plan)) : null;
            $db->beginTransaction();
            try {
                $db->prepare('INSERT INTO class_students (batch_id, user_id, parent_name, phone, student_name, student_age, source, joined_on, paid_until, plan_months) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)')
                    ->execute([$batchId, $asTeam ? null : (int)$user['id'], $parent, $phone !== '' ? $phone : null, $student, $age, $asTeam ? 'team' : 'app', $today, $paidUntil, $plan]);
                $id = (int)$db->lastInsertId();
                if ($paid) self::recordFee($db, $id, $courtId, ClassPlans::feeFor(['plan_months' => $plan] + $batch), $first, $now, $user);
                $db->commit();
            } catch (Throwable $e) {
                $db->rollBack();
                throw $e;
            }
        } finally {
            SlotLock::release($db, $courtId);
        }
        if (!$asTeam) {
            self::tell($db, (int)$court['owner_id'], "New student: {$batch['name']}", "$student" . ($age !== null ? " ($age)" : '') . ' joined' . ($plan > 1 ? " on the $plan-month plan" : '') . ', through ' . ($user['name'] ?? 'a customer') . '. The fee is paid at the class.', $courtId, $id);
        }
        return self::view(self::student($db, $id), $asTeam ? 'team' : 'customer', $now);
    }

    public static function student(PDO $db, int $id): ?array
    {
        $stmt = $db->prepare('SELECT s.*, b.court_id, b.name AS batch_name, b.for_whom, b.weekdays, b.start_time, b.end_time, b.fee_paise, b.mode, b.starts_on, b.status AS batch_status, b.plans, b.freeze_days, b.trial_fee_paise, b.course_sessions, b.course_note,
                c.name AS place, c.owner_id, c.category, c.location, c.contact_phone, c.lat, c.lng, u.name AS user_name, u.phone AS user_phone
            FROM class_students s JOIN class_batches b ON b.id = s.batch_id JOIN courts c ON c.id = b.court_id LEFT JOIN users u ON u.id = s.user_id WHERE s.id = ?');
        $stmt->execute([$id]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    /** 'team' for the business's team, 'customer' for whoever joined in the app, else null. */
    public static function role(PDO $db, array $s, array $user): ?string
    {
        if (StaffAccess::canAtVenue($db, (int)$s['court_id'], $user, 'booking_changes')) return 'team';
        if ($s['source'] === 'app' && (int)$s['user_id'] === (int)$user['id']) return 'customer';
        return null;
    }

    /** What the apps show for one student's seat. The team sees who to call. */
    public static function view(array $s, string $role, string $now): array
    {
        $today = substr($now, 0, 10);
        $days = self::weekdays((string)$s['weekdays']);
        $start = substr((string)$s['start_time'], 0, 5);
        $end = substr((string)$s['end_time'], 0, 5);
        $first = self::firstDue((string)$s['joined_on'], $s['starts_on']);
        $active = $s['state'] === 'active';
        $course = ClassCourse::studentView($s);
        $out = [
            'id' => (int)$s['id'], 'batch_id' => (int)$s['batch_id'], 'place_id' => (int)$s['court_id'], 'place' => $s['place'], 'category' => $s['category'],
            'batch' => $s['batch_name'], 'for_whom' => $s['for_whom'], 'when' => self::daysLine($days) . ', ' . self::timeLine($start, $end), 'mode' => $s['mode'],
            'student' => $s['student_name'], 'age' => $s['student_age'] !== null ? (int)$s['student_age'] : null,
            'state' => $s['state'], 'reason' => $s['reason'], 'joined_on' => $s['joined_on'],
            'fee' => (int)$s['fee_paise'] / 100, 'paid_until' => $s['paid_until'],
            'due_on' => $active && !($course && $s['paid_until'] !== null) ? self::dueOn($course ? null : $s['paid_until'], $first) : null,
            'fee_state' => $active ? ($course ? ClassCourse::feeState($s, $first, $today) : self::feeState($s['paid_until'], $first, $today)) : null,
            'next' => $active ? self::nextClass($days, $start, $end, $s['starts_on'], $now) : null,
            'location' => $s['location'], 'lat' => $s['lat'] !== null ? (float)$s['lat'] : null, 'lng' => $s['lng'] !== null ? (float)$s['lng'] : null,
            'contact_phone' => $s['contact_phone'], 'can_leave' => $active,
            // A plan of 3, 6 or 12 months is paid in one go; a paid member may freeze.
            'plan_months' => (int)($s['plan_months'] ?? 1), 'plan_fee' => ClassPlans::feeFor($s) / 100,
            'freeze' => ClassPlans::freezeOf($s, $today),
            'can_freeze' => $active && !$course && ClassPlans::freezeRefusal($s, $today, 1, $today) === null,
            // A course: how many classes are done of how many; the team marks each one.
            'course' => $course,
        ] + PlaceLook::of(Database::getConnection(), (int)$s['court_id']);
        if ($role === 'team') {
            $byPhone = $s['source'] === 'team';
            $out['source'] = $byPhone ? 'business' : 'app';
            $out['parent'] = ['name' => $byPhone ? $s['parent_name'] : $s['user_name'], 'phone' => $byPhone ? $s['phone'] : $s['user_phone']];
        }
        return $out;
    }

    /** The active students of a batch, for the team, by name. */
    public static function students(PDO $db, int $batchId): array
    {
        $stmt = $db->prepare("SELECT id FROM class_students WHERE batch_id = ? AND state = 'active' ORDER BY student_name, id");
        $stmt->execute([$batchId]);
        $now = DayBooking::now();
        return array_map(fn($id) => self::view(self::student($db, (int)$id), 'team', $now), $stmt->fetchAll(PDO::FETCH_COLUMN));
    }

    /** The students whose fee is due or overdue, across the business's batches, the longest waiting first. */
    public static function fees(PDO $db, int $courtId): array
    {
        $stmt = $db->prepare("SELECT s.id FROM class_students s JOIN class_batches b ON b.id = s.batch_id WHERE b.court_id = ? AND s.state = 'active'");
        $stmt->execute([$courtId]);
        $now = DayBooking::now();
        $rows = array_filter(array_map(fn($id) => self::view(self::student($db, (int)$id), 'team', $now), $stmt->fetchAll(PDO::FETCH_COLUMN)),
            fn($v) => in_array($v['fee_state'], ['due', 'overdue'], true));
        usort($rows, fn($a, $b) => strcmp($a['due_on'], $b['due_on']) ?: strcmp($a['student'], $b['student']));
        return array_values($rows);
    }

    /** A fee as it was paid (a month, a plan or a course), for the owner's desk total: a later change of fee does not touch it. */
    private static function recordFee(PDO $db, int $studentId, int $courtId, int $paise, string $due, string $now, array $user): void
    {
        if ($paise <= 0) return;
        $db->prepare('INSERT INTO class_fee_payments (student_id, court_id, amount_paise, due_on, paid_at, recorded_by) VALUES (?, ?, ?, ?, ?, ?)')
            ->execute([$studentId, $courtId, $paise, $due, $now, (int)$user['id']]);
    }

    /** The team marks the month due paid: paid_until moves one month on. */
    public static function paid(PDO $db, int $id, array $user): array
    {
        $s = self::student($db, $id);
        if (!$s || self::role($db, $s, $user) !== 'team') throw new DomainException('Student not found', 404);
        if ($s['state'] !== 'active') throw new DomainException('This student has left the batch', 409);
        $first = self::firstDue((string)$s['joined_on'], $s['starts_on']);
        $isCourse = ClassCourse::isCourse($s);
        if ($isCourse && $s['paid_until'] !== null) throw new DomainException('The course fee is already paid', 409);
        $due = self::dueOn($s['paid_until'], $first);
        $next = $isCourse ? substr(DayBooking::now(), 0, 10) : ClassPlans::monthsAfter($due, (int)($s['plan_months'] ?? 1));
        $db->beginTransaction();
        try {
            // A new paid stretch: its freeze days start again.
            $upd = $db->prepare('UPDATE class_students SET paid_until = ?, freeze_used = 0 WHERE id = ? AND paid_until <=> ?');
            $upd->execute([$next, $id, $s['paid_until']]);
            if ($upd->rowCount() !== 1) throw new DomainException('This student just changed. Reload.', 409);
            self::recordFee($db, $id, (int)$s['court_id'], ClassPlans::feeFor($s), $due, DayBooking::now(), $user);
            $db->commit();
        } catch (Throwable $e) {
            $db->rollBack();
            throw $e;
        }
        if ($s['source'] === 'app') {
            self::tell($db, (int)$s['user_id'], "{$s['place']}: fee received", "{$s['student_name']}, {$s['batch_name']}: " . self::rupees(ClassPlans::feeFor($s) / 100) . ' paid.' . ($isCourse ? '' : ' The next fee is due ' . self::dayLine($next) . '.'), (int)$s['court_id'], $id);
        }
        return self::view(self::student($db, $id), 'team', DayBooking::now());
    }

    /** The customer leaves, or the team removes a student with a reason the parent is told. */
    public static function leave(PDO $db, int $id, array $user, string $reason = ''): array
    {
        $s = self::student($db, $id);
        $role = $s ? self::role($db, $s, $user) : null;
        if (!$s || $role === null) throw new DomainException('Student not found', 404);
        if ($s['state'] !== 'active') throw new DomainException('This student has already left the batch', 409);
        $reason = mb_substr(trim($reason), 0, 200);
        $state = $role === 'team' ? 'removed' : 'left';
        $upd = $db->prepare("UPDATE class_students SET state = ?, reason = ? WHERE id = ? AND state = 'active'");
        $upd->execute([$state, $reason !== '' ? $reason : null, $id]);
        if ($upd->rowCount() !== 1) throw new DomainException('This student just changed. Reload.', 409);
        if ($role === 'customer') {
            self::tell($db, (int)$s['owner_id'], "Left {$s['batch_name']}", "{$s['student_name']} left the batch. The seat is free again.", (int)$s['court_id'], $id);
        } elseif ($s['source'] === 'app') {
            self::tell($db, (int)$s['user_id'], "{$s['place']}: {$s['student_name']} removed from {$s['batch_name']}", $reason !== '' ? $reason : 'Call them to know more.', (int)$s['court_id'], $id);
        }
        return self::view(self::student($db, $id), $role, DayBooking::now());
    }

    /** The customer's students: active first, by the next class, then those who left. */
    public static function mine(PDO $db, array $user): array
    {
        $stmt = $db->prepare("SELECT id FROM class_students WHERE user_id = ? AND source = 'app' ORDER BY id DESC LIMIT 100");
        $stmt->execute([(int)$user['id']]);
        $now = DayBooking::now();
        $rows = array_map(fn($id) => self::view(self::student($db, (int)$id), 'customer', $now), $stmt->fetchAll(PDO::FETCH_COLUMN));
        $active = array_values(array_filter($rows, fn($r) => $r['state'] === 'active'));
        usort($active, fn($a, $b) => strcmp($a['next']['start'], $b['next']['start']));
        return ['active' => $active, 'past' => array_values(array_filter($rows, fn($r) => $r['state'] !== 'active'))];
    }

    /** What the place page and list need: the open batches, the cheapest fee, the batches with seats. */
    public static function summary(PDO $db, int $courtId): array
    {
        $batches = self::batches($db, $courtId, false);
        $fees = array_map(fn($b) => $b['fee'], $batches);
        return ['batches' => $batches, 'from_fee' => $fees ? min($fees) : null, 'with_seats' => count(array_filter($batches, fn($b) => $b['left'] > 0))];
    }

    /** Fee reminders: the day before a fee falls due, once, for app students. Run hourly. */
    public static function reminders(PDO $db, string $now): int
    {
        $tomorrow = date('Y-m-d', strtotime(substr($now, 0, 10) . ' +1 day'));
        $stmt = $db->prepare("SELECT s.id FROM class_students s JOIN class_batches b ON b.id = s.batch_id
            WHERE s.state = 'active' AND s.source = 'app' AND s.user_id IS NOT NULL AND b.fee_paise > 0
              AND (s.paid_until = ? OR (s.paid_until IS NULL AND GREATEST(s.joined_on, COALESCE(b.starts_on, s.joined_on)) = ?))");
        $stmt->execute([$tomorrow, $tomorrow]);
        $n = 0;
        foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) {
            $s = self::student($db, (int)$id);
            $sent = Notify::once($db, (int)$s['user_id'], 'class', "{$s['batch_name']}: fee due tomorrow",
                "{$s['student_name']}, " . self::rupees(ClassPlans::feeFor($s) / 100) . " to pay at {$s['place']}.", (int)$s['court_id'], "class-fee:{$s['id']}:$tomorrow", ['student_id' => (string)$s['id']]);
            if ($sent) $n++;
        }
        return $n;
    }

    private static function tell(PDO $db, int $userId, string $title, string $body, int $courtId, int $id): void
    {
        try {
            Notify::row($db, $userId, 'class', $title, $body, $courtId, ['student_id' => (string)$id]);
            Push::sendToUser($userId, $title, $body, ['type' => 'class', 'court_id' => (string)$courtId, 'student_id' => (string)$id]);
        } catch (Throwable $e) {
            error_log('class notification failed: ' . $e->getMessage());
        }
    }
}
