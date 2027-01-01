<?php

/**
 * Picking a person, and a gap between customers (docs/services/APPOINTMENTS.md §8).
 *
 * A salon, parlour, spa or barber can list the people who take bookings. Each one serves one
 * customer at a time, so with people listed they set how many can be booked at once. A
 * customer picks a person or "anyone free"; anyone free goes to the free person with the
 * fewest appointments that day. Bookings from before people were listed (no person) still take
 * a chair: a time is free only if enough people are left over for them.
 *
 * The gap is kept free after every appointment, for cleaning or setting up the next customer.
 */
final class AppointmentPeople
{
    public const MAX_PEOPLE = 10;
    public const GAPS = [0, 5, 10, 15];

    /** The people taking bookings at a business, in order: [{id, name}]; all, hidden too, with $all. */
    public static function list(PDO $db, int $courtId, bool $all = false): array
    {
        try {
            $stmt = $db->prepare('SELECT id, name, active FROM appointment_people WHERE court_id = ?' . ($all ? '' : ' AND active = 1') . ' ORDER BY sort_order, id');
            $stmt->execute([$courtId]);
        } catch (PDOException) {
            return []; // before migration 076
        }
        return array_map(fn($r) => ['id' => (int)$r['id'], 'name' => $r['name']] + ($all ? ['active' => (int)$r['active'] === 1] : []), $stmt->fetchAll(PDO::FETCH_ASSOC));
    }

    /** Minutes kept free after each appointment. */
    public static function gap(PDO $db, int $courtId): int
    {
        try {
            $stmt = $db->prepare('SELECT gap_minutes FROM booking_profiles WHERE court_id = ?');
            $stmt->execute([$courtId]);
            return (int)$stmt->fetchColumn();
        } catch (PDOException) {
            return 0;
        }
    }

    /** The people part of Business setup: [{id?, name}], tidied; null leaves them as they are. */
    public static function cleanPeople(mixed $people): ?array
    {
        if ($people === null) return null;
        if (!is_array($people)) throw new InvalidArgumentException('List the people who take bookings');
        if (count($people) > self::MAX_PEOPLE) throw new InvalidArgumentException('Up to ' . self::MAX_PEOPLE . ' people');
        $out = $seen = [];
        foreach ($people as $p) {
            $name = trim(preg_replace('/\s+/u', ' ', (string)(is_array($p) ? ($p['name'] ?? '') : $p)));
            if (mb_strlen($name) < 2 || mb_strlen($name) > 40) throw new InvalidArgumentException('Give each person a name (2 to 40 letters)');
            $key = mb_strtolower($name);
            if (isset($seen[$key])) throw new InvalidArgumentException("$name is listed twice");
            $seen[$key] = true;
            $id = is_array($p) && isset($p['id']) && is_numeric($p['id']) ? (int)$p['id'] : null;
            $out[] = ['id' => $id, 'name' => $name];
        }
        return $out;
    }

    public static function cleanGap(mixed $gap): int
    {
        if (!is_numeric($gap) || !in_array((int)$gap, self::GAPS, true)) throw new InvalidArgumentException('The gap between customers is 0, 5, 10 or 15 minutes');
        return (int)$gap;
    }

    /** Store the people (inside the caller's transaction): kept, renamed, added; left out are hidden, not deleted. */
    public static function save(PDO $db, int $courtId, array $people): void
    {
        $now = DayBooking::now();
        $keep = [];
        foreach ($people as $i => $p) {
            if ($p['id'] !== null) {
                $stmt = $db->prepare('UPDATE appointment_people SET name = ?, active = 1, sort_order = ? WHERE id = ? AND court_id = ?');
                $stmt->execute([$p['name'], $i, $p['id'], $courtId]);
                $check = $db->prepare('SELECT id FROM appointment_people WHERE id = ? AND court_id = ?');
                $check->execute([$p['id'], $courtId]);
                if ($check->fetchColumn()) { $keep[] = $p['id']; continue; }
            }
            $db->prepare('INSERT INTO appointment_people (court_id, name, active, sort_order, created_at) VALUES (?, ?, 1, ?, ?)')->execute([$courtId, $p['name'], $i, $now]);
            $keep[] = (int)$db->lastInsertId();
        }
        $sql = 'UPDATE appointment_people SET active = 0 WHERE court_id = ?' . ($keep ? ' AND id NOT IN (' . implode(',', array_map('intval', $keep)) . ')' : '');
        $db->prepare($sql)->execute([$courtId]);
    }

    public static function saveGap(PDO $db, int $courtId, int $gap): void
    {
        $db->prepare('UPDATE booking_profiles SET gap_minutes = ? WHERE court_id = ?')->execute([$gap, $courtId]);
    }

    /**
     * Is [$start, $end) free, counting $gap minutes after each appointment and after this one?
     * $rows: [{start, end, person}] of the day's confirmed appointments. With people listed, the
     * answer is the person to book (the one asked for, or the free one with the fewest
     * appointments that day), or null when no one fits; without people, true or null by $atOnce.
     *
     * @param list<array{id:int, name:string}> $people
     */
    public static function freeAt(array $rows, string $start, string $end, int $gap, array $people, ?int $personId, int $atOnce): int|bool|null
    {
        $until = date('Y-m-d H:i:s', strtotime($end) + $gap * 60);
        $over = [];
        foreach ($rows as $r) {
            $rEnd = date('Y-m-d H:i:s', strtotime($r['end']) + $gap * 60);
            if ($r['start'] < $until && $rEnd > $start) $over[] = $r + ['until' => $rEnd];
        }
        if (!$people) {
            return ServiceBooking::peak(array_map(fn($r) => [$r['start'], $r['until']], $over), $start, $until) < max(1, $atOnce) ? true : null;
        }
        $ids = array_column($people, 'id');
        $busy = [];
        $loose = [];
        foreach ($over as $r) {
            if ($r['person'] !== null && in_array((int)$r['person'], $ids, true)) $busy[(int)$r['person']] = true;
            else $loose[] = [$r['start'], $r['until']];
        }
        $free = array_values(array_filter($ids, fn($id) => !isset($busy[$id])));
        // Appointments with no person (from before people were listed) still need someone.
        $needed = ServiceBooking::peak($loose, $start, $until);
        if ($personId !== null) {
            return in_array($personId, $free, true) && count($free) - 1 >= $needed ? $personId : null;
        }
        if (count($free) <= $needed) return null;
        // Anyone free: the one with the fewest appointments that day, then the first listed.
        $load = array_fill_keys($free, 0);
        foreach ($rows as $r) if ($r['person'] !== null && isset($load[(int)$r['person']])) $load[(int)$r['person']]++;
        $best = $free[0];
        foreach ($free as $id) if ($load[$id] < $load[$best]) $best = $id;
        return $best;
    }

    /** The day's confirmed appointments at a business, for freeAt. */
    public static function rows(PDO $db, int $courtId, string $from, string $to, ?int $except = null): array
    {
        try {
            $stmt = $db->prepare("SELECT start_time, end_time, person_id FROM bookings WHERE court_id = ? AND status = 'confirmed' AND start_time < ? AND end_time > ?" . ($except ? ' AND id <> ?' : ''));
            $stmt->execute(array_merge([$courtId, $to, $from], $except ? [$except] : []));
            return array_map(fn($r) => ['start' => $r['start_time'], 'end' => $r['end_time'], 'person' => $r['person_id'] !== null ? (int)$r['person_id'] : null], $stmt->fetchAll(PDO::FETCH_ASSOC));
        } catch (PDOException) {
            $stmt = $db->prepare("SELECT start_time, end_time FROM bookings WHERE court_id = ? AND status = 'confirmed' AND start_time < ? AND end_time > ?");
            $stmt->execute([$courtId, $to, $from]);
            return array_map(fn($r) => ['start' => $r['start_time'], 'end' => $r['end_time'], 'person' => null], $stmt->fetchAll(PDO::FETCH_ASSOC));
        }
    }
}
