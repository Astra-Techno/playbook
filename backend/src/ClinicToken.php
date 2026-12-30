<?php

require_once __DIR__ . '/Appointment.php';

/**
 * Tokens for clinics (docs/services/TOKENS.md). Many clinics in Tamil Nadu see patients by token
 * number in a morning and an evening session, not at exact times. A clinic that turns tokens on
 * sets its sessions, the minutes it gives each patient and how many tokens a session takes.
 *
 * A token is a row in bookings (type 'appointment') with token_no and token_session; its
 * start_time is the estimated time: the session's start plus the patients before it. The clinic
 * calls patients in order ("Call next"), kept in token_queue, and the patient is told when three
 * are ahead and when it is their turn. Walk-ins get the next token like anyone else.
 */
class ClinicToken
{
    public const KINDS = ['clinic', 'dentist', 'eye_clinic', 'siddha', 'vet_clinic'];
    public const MAX_SESSIONS = 3;
    public const MIN_MINUTES = 3;
    public const MAX_MINUTES = 60;
    public const MAX_LIMIT = 200;
    public const AHEAD_DAYS = 7;
    /** Told this many patients ahead to start coming. */
    public const HEADS_UP = 3;

    public static function isTokenKind(?string $category): bool
    {
        return in_array((string)$category, self::KINDS, true);
    }

    /**
     * The token part of a clinic's setup: {minutes, sessions: [{name, start, end, limit}]}, or null
     * when it books exact times. Sessions must not overlap.
     */
    public static function cleanSetup(mixed $t): ?array
    {
        if ($t === null || $t === false || (is_array($t) && array_key_exists('on', $t) && !$t['on'])) return null;
        if (!is_array($t)) throw new InvalidArgumentException('Set up the token sessions');
        $minutes = $t['minutes'] ?? null;
        if (!is_numeric($minutes) || (int)$minutes < self::MIN_MINUTES || (int)$minutes > self::MAX_MINUTES) {
            throw new InvalidArgumentException('Minutes per patient: ' . self::MIN_MINUTES . ' to ' . self::MAX_MINUTES);
        }
        $sessions = [];
        foreach (is_array($t['sessions'] ?? null) ? $t['sessions'] : [] as $s) {
            if (!is_array($s)) continue;
            $name = trim(preg_replace('/\s+/', ' ', (string)($s['name'] ?? '')));
            if (mb_strlen($name) < 2 || mb_strlen($name) > 30) throw new InvalidArgumentException('Name each session: Morning, Evening…');
            $start = Appointment::hhmm(self::clock($s['start'] ?? null), '');
            $end = Appointment::hhmm(self::clock($s['end'] ?? null), '');
            if ($start === '' || $end === '') throw new InvalidArgumentException("Enter when $name starts and ends");
            if (Appointment::minutesOf($end, true) - Appointment::minutesOf($start) < 30) throw new InvalidArgumentException("$name must be at least 30 minutes long");
            $limit = $s['limit'] ?? null;
            if (!is_numeric($limit) || (int)$limit < 1 || (int)$limit > self::MAX_LIMIT) throw new InvalidArgumentException("Tokens in $name: 1 to " . self::MAX_LIMIT);
            $sessions[] = ['name' => $name, 'start' => $start, 'end' => $end, 'limit' => (int)$limit];
        }
        if (!$sessions) throw new InvalidArgumentException('Add at least one session');
        if (count($sessions) > self::MAX_SESSIONS) throw new InvalidArgumentException('Up to ' . self::MAX_SESSIONS . ' sessions a day');
        usort($sessions, fn($a, $b) => strcmp($a['start'], $b['start']));
        for ($i = 1; $i < count($sessions); $i++) {
            if (Appointment::minutesOf($sessions[$i]['start']) < Appointment::minutesOf($sessions[$i - 1]['end'], true)) throw new InvalidArgumentException('Sessions must not overlap');
        }
        return ['minutes' => (int)$minutes, 'sessions' => $sessions];
    }

    /** "9" or "17" as "9:00" and "17:00"; anything else as it came. */
    private static function clock(mixed $t): string
    {
        $t = trim((string)$t);
        return preg_match('/^\d{1,2}$/', $t) ? "$t:00" : $t;
    }

    /** The clinic's token setup, or null when it books exact times. */
    public static function setupOf(?string $category, ?string $stored): ?array
    {
        if (!self::isTokenKind($category)) return null;
        $t = json_decode((string)$stored, true);
        return is_array($t) && !empty($t['sessions']) ? $t : null;
    }

    /** The estimated time of a token: the session's start plus the patients before it ("2027-01-06 09:40:00"). */
    public static function estimate(string $date, array $session, int $minutes, int $token): string
    {
        return date('Y-m-d H:i:s', strtotime("$date {$session['start']}:00") + max(0, $token - 1) * $minutes * 60);
    }

    /**
     * Once the clinic has started calling, the estimate moves with the queue: no earlier than now
     * plus the patients still ahead.
     */
    public static function liveEstimate(string $estimate, int $token, int $serving, int $minutes, string $now): string
    {
        if ($serving <= 0 || $token <= $serving) return $estimate;
        $moving = date('Y-m-d H:i:s', strtotime($now) + ($token - $serving) * $minutes * 60);
        return max($estimate, $moving);
    }

    private static function checkDate(string $date, string $now, bool $team): void
    {
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date) || !checkdate((int)substr($date, 5, 2), (int)substr($date, 8, 2), (int)substr($date, 0, 4))) {
            throw new InvalidArgumentException('Choose a date');
        }
        $today = substr($now, 0, 10);
        if ($date < $today) throw new InvalidArgumentException('That date has passed');
        if (!$team && $date > date('Y-m-d', strtotime("$today +" . self::AHEAD_DAYS . ' days'))) throw new InvalidArgumentException('Tokens open up to ' . self::AHEAD_DAYS . ' days ahead');
    }

    /** How many tokens are given in each session of a day: [session_no => count]. */
    private static function taken(PDO $db, int $courtId, string $date): array
    {
        $stmt = $db->prepare("SELECT token_session, COUNT(*) n FROM bookings WHERE court_id = ? AND type = 'appointment' AND token_date = ? AND status = 'confirmed' GROUP BY token_session");
        $stmt->execute([$courtId, $date]);
        $out = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) $out[(int)$r['token_session']] = (int)$r['n'];
        return $out;
    }

    /** The highest token given in a session (cancelled ones keep their number: tokens are never reused). */
    private static function topToken(PDO $db, int $courtId, string $date, int $no): int
    {
        $stmt = $db->prepare("SELECT MAX(token_no) FROM bookings WHERE court_id = ? AND type = 'appointment' AND token_session = ? AND token_date = ?");
        $stmt->execute([$courtId, $no, $date]);
        return (int)$stmt->fetchColumn();
    }

    public static function serving(PDO $db, int $courtId, string $date, int $no): int
    {
        $stmt = $db->prepare('SELECT serving FROM token_queue WHERE court_id = ? AND queue_date = ? AND session_no = ?');
        $stmt->execute([$courtId, $date, $no]);
        return (int)$stmt->fetchColumn();
    }

    /** GET /places/:id/tokens?date: each session with its next token, its estimated time and how many are left. */
    public static function day(PDO $db, array $court, string $date, string $now, bool $team = false): array
    {
        $setup = self::setupOf($court['category'] ?? null, $court['token_setup'] ?? null);
        if (!$setup) throw new DomainException('This clinic books exact times', 409);
        // The clinic's team may look back at past days too; patients see today and ahead.
        self::checkDate($date, $team ? '0000-00-00' : $now, $team);
        $closed = in_array((int)date('w', strtotime($date)), Appointment::closedList($court['closed_days'] ?? null), true)
            ? 'closed' : (ServiceBooking::blocked($db, (int)$court['id'], "$date 00:00:00", date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00') ? 'not_taking' : null);
        $counts = self::taken($db, (int)$court['id'], $date);
        $sessions = [];
        foreach ($setup['sessions'] as $no => $s) {
            $taken = $counts[$no] ?? 0;
            $next = self::topToken($db, (int)$court['id'], $date, $no) + 1;
            $serving = self::serving($db, (int)$court['id'], $date, $no);
            $ends = "$date {$s['end']}:00";
            $state = $closed ?? ($ends <= $now ? 'over' : ($taken >= $s['limit'] ? 'full' : 'open'));
            $sessions[] = [
                'no' => $no, 'name' => $s['name'], 'start' => $s['start'], 'end' => $s['end'], 'limit' => $s['limit'],
                'taken' => $taken, 'left' => max(0, $s['limit'] - $taken), 'next_token' => $next,
                'next_time' => self::liveEstimate(self::estimate($date, $s, $setup['minutes'], $next), $next, $serving, $setup['minutes'], $now),
                'serving' => $serving, 'state' => $state,
            ];
        }
        return ['date' => $date, 'minutes' => $setup['minutes'], 'closed' => $closed, 'sessions' => $sessions];
    }

    /**
     * POST /places/:id/tokens {date, session, service_ids?, note}: the next token in a session. The
     * clinic's team gives a walk-in one with customer_name (and customer_phone).
     */
    public static function book(PDO $db, array $court, array $user, array $b, bool $asTeam): array
    {
        $now = DayBooking::now();
        $courtId = (int)$court['id'];
        $setup = self::setupOf($court['category'] ?? null, $court['token_setup'] ?? null);
        if (!$setup) throw new DomainException('This clinic books exact times', 409);
        if (!$asTeam) {
            if (!VenuePublicationPolicy::visible($court) || !Appointment::bookable($court['category'])) throw new DomainException('Place not found', 404);
            if (!VenuePublicationPolicy::bookable($court)) throw new InvalidArgumentException(VenuePublicationPolicy::closedMessage($court));
            if ((int)$court['owner_id'] === (int)$user['id']) throw new InvalidArgumentException('This is your own business');
        }
        $date = (string)($b['date'] ?? '');
        self::checkDate($date, $now, $asTeam);
        $no = $b['session'] ?? null;
        if (!is_numeric($no) || !isset($setup['sessions'][(int)$no])) throw new InvalidArgumentException('Choose a session');
        $no = (int)$no;
        $session = $setup['sessions'][$no];
        if ("$date {$session['end']}:00" <= $now) throw new InvalidArgumentException("{$session['name']} is over for today");
        if (in_array((int)date('w', strtotime($date)), Appointment::closedList($court['closed_days'] ?? null), true)) throw new InvalidArgumentException('Closed on ' . date('l', strtotime($date)) . 's');
        $ids = $b['service_ids'] ?? [];
        $picked = is_array($ids) && $ids ? Appointment::pickItems(Appointment::menu($db, $courtId), $ids) : ['items' => [], 'paise' => 0, 'minutes' => 0];
        $note = trim((string)($b['note'] ?? ''));
        if (mb_strlen($note) > 300) throw new InvalidArgumentException('Keep the note under 300 characters');
        $name = $phone = null;
        if ($asTeam) {
            $name = trim((string)($b['customer_name'] ?? ''));
            if (mb_strlen($name) < 2 || mb_strlen($name) > 60) throw new InvalidArgumentException("Enter the patient's name");
            $phone = preg_replace('/\D/', '', (string)($b['customer_phone'] ?? ''));
            if ($phone !== '' && strlen($phone) !== 10) throw new InvalidArgumentException('The mobile number has 10 digits');
        }
        if (!SlotLock::hold($db, $courtId)) throw new DomainException('The clinic is busy. Try again.', 409);
        try {
            if (ServiceBooking::blocked($db, $courtId, "$date 00:00:00", date('Y-m-d', strtotime("$date +1 day")) . ' 00:00:00')) {
                throw new DomainException($asTeam ? 'You stopped taking bookings on this date' : 'Not taking bookings on this date', 409);
            }
            if (!$asTeam) {
                $stmt = $db->prepare("SELECT COUNT(*) FROM bookings WHERE user_id = ? AND court_id = ? AND token_date = ? AND token_session = ? AND status = 'confirmed' AND guest_name IS NULL");
                $stmt->execute([(int)$user['id'], $courtId, $date, $no]);
                if ((int)$stmt->fetchColumn() > 0) throw new DomainException('You already have a token in this session', 409);
                $stmt = $db->prepare("SELECT COUNT(*) FROM bookings WHERE user_id = ? AND type = 'appointment' AND status = 'confirmed' AND end_time > ?");
                $stmt->execute([(int)$user['id'], $now]);
                if ((int)$stmt->fetchColumn() >= Appointment::MAX_UPCOMING) throw new DomainException('You have ' . Appointment::MAX_UPCOMING . ' bookings coming up. Finish or cancel one first.', 409);
            }
            $taken = self::taken($db, $courtId, $date)[$no] ?? 0;
            if ($taken >= $session['limit']) throw new DomainException("All tokens for {$session['name']} are taken", 409);
            $team = ServiceBooking::team($db, $courtId);
            if (!$team) throw new DomainException('This clinic is not set up yet', 409);
            $token = self::topToken($db, $courtId, $date, $no) + 1;
            $start = self::estimate($date, $session, $setup['minutes'], $token);
            $end = date('Y-m-d H:i:s', strtotime($start) + $setup['minutes'] * 60);
            $line = "Token $token · {$session['name']}" . ($picked['items'] ? ' · ' . Appointment::itemsLine($picked['items']) : '');
            $db->prepare("INSERT INTO bookings (user_id, court_id, sub_court_id, start_time, end_time, type, total_price, status, payment_status, collection_method,
                    guest_name, guest_phone, notes, event_type, items, token_no, token_session, token_date) VALUES (?, ?, ?, ?, ?, 'appointment', ?, 'confirmed', 'pending', 'pay_at_venue', ?, ?, ?, ?, ?, ?, ?, ?)")
                ->execute([(int)$user['id'], $courtId, (int)$team['id'], $start, $end, $picked['paise'] / 100, $name, $phone !== '' ? $phone : null,
                    $note !== '' ? $note : null, mb_substr($line, 0, 120), json_encode($picked['items']), $token, $no, $date]);
            $id = (int)$db->lastInsertId();
        } finally {
            SlotLock::release($db, $courtId);
        }
        if (!$asTeam) {
            Appointment::notify($db, (int)$court['owner_id'], "Token $token booked: {$session['name']}",
                ($user['name'] ?? 'A patient') . ', ' . date('D j M', strtotime($date)) . ', about ' . date('g:i A', strtotime($start)), $courtId, $id);
        }
        return Appointment::view($db, Appointment::find($db, $id), $asTeam ? 'team' : 'customer');
    }

    /**
     * POST /places/:id/tokens/next {date, session}: the clinic calls the next patient. Skips tokens
     * that were cancelled; tells the patient called and the one HEADS_UP behind.
     */
    public static function callNext(PDO $db, array $court, string $date, mixed $no): array
    {
        $setup = self::setupOf($court['category'] ?? null, $court['token_setup'] ?? null);
        if (!$setup) throw new DomainException('This clinic books exact times', 409);
        if (!is_numeric($no) || !isset($setup['sessions'][(int)$no])) throw new InvalidArgumentException('Choose a session');
        $no = (int)$no;
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date)) throw new InvalidArgumentException('Choose a date');
        $courtId = (int)$court['id'];
        $serving = self::serving($db, $courtId, $date, $no);
        $stmt = $db->prepare("SELECT * FROM bookings WHERE court_id = ? AND type = 'appointment' AND token_date = ? AND token_session = ? AND status = 'confirmed' AND token_no > ? ORDER BY token_no LIMIT " . (self::HEADS_UP + 1));
        $stmt->execute([$courtId, $date, $no, $serving]);
        $ahead = $stmt->fetchAll(PDO::FETCH_ASSOC);
        if (!$ahead) throw new DomainException('No one else is waiting', 409);
        $called = $ahead[0];
        $db->prepare('INSERT INTO token_queue (court_id, queue_date, session_no, serving) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE serving = VALUES(serving)')
            ->execute([$courtId, $date, $no, (int)$called['token_no']]);
        $place = $court['name'] ?? 'The clinic';
        if ($called['guest_name'] === null) {
            Appointment::notify($db, (int)$called['user_id'], "$place: your turn, token {$called['token_no']}", 'Please go in now.', $courtId, (int)$called['id']);
        }
        $soon = $ahead[self::HEADS_UP] ?? null;
        if ($soon && $soon['guest_name'] === null) {
            Appointment::notify($db, (int)$soon['user_id'], "$place: token {$soon['token_no']} soon", self::HEADS_UP . ' patients are ahead of you. Start coming.', $courtId, (int)$soon['id']);
        }
        return ['serving' => (int)$called['token_no'], 'called' => Appointment::view($db, Appointment::find($db, (int)$called['id']), 'team'), 'day' => self::day($db, $court, $date, DayBooking::now(), true)];
    }

    /** What a token adds to an appointment's view: its number, session, the estimate and who is in now. */
    public static function viewPart(PDO $db, array $a): ?array
    {
        if (($a['token_no'] ?? null) === null) return null;
        $setup = self::setupOf($a['category'] ?? null, $a['token_setup'] ?? null);
        $no = (int)$a['token_session'];
        $session = $setup['sessions'][$no] ?? null;
        $serving = self::serving($db, (int)$a['court_id'], (string)$a['token_date'], $no);
        $estimate = $setup ? self::liveEstimate($a['start_time'], (int)$a['token_no'], $serving, $setup['minutes'], DayBooking::now()) : $a['start_time'];
        return [
            'no' => (int)$a['token_no'], 'session' => $session['name'] ?? null,
            'session_time' => $session ? ['start' => $session['start'], 'end' => $session['end']] : null,
            'serving' => $serving, 'ahead' => max(0, (int)$a['token_no'] - max($serving, 0) - 1), 'estimate' => $estimate,
        ];
    }
}
