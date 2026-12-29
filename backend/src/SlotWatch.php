<?php

require_once __DIR__ . '/Notify.php';
require_once __DIR__ . '/Models/Booking.php';
require_once __DIR__ . '/Models/Court.php';
require_once __DIR__ . '/VenuePublicationPolicy.php';

/**
 * "Tell me when it frees up" (docs/discovery/DISCOVERY.md). A customer watches hours that are
 * full at a sports place. When a booking there is cancelled and the hours are free again,
 * each watcher gets one message; whoever books first gets the slot. A watch that has told
 * its customer, or whose day has passed, is over.
 */
final class SlotWatch
{
    public const MAX_ACTIVE = 10;
    public const MAX_DAYS_AHEAD = 30;
    public const MAX_HOURS = 4;

    /** Cleans a request: {day 'YYYY-MM-DD', start_hour, end_hour, sub_court_id?}. */
    public static function clean(array $b, string $today): array
    {
        $day = (string)($b['day'] ?? '');
        if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $day) || strtotime($day) === false) throw new InvalidArgumentException('Pick a day');
        if ($day < $today) throw new InvalidArgumentException('That day has passed');
        if ($day > date('Y-m-d', strtotime("$today +" . self::MAX_DAYS_AHEAD . ' days'))) throw new InvalidArgumentException('You can watch up to 30 days ahead');
        $start = filter_var($b['start_hour'] ?? null, FILTER_VALIDATE_INT);
        $end = filter_var($b['end_hour'] ?? null, FILTER_VALIDATE_INT);
        if ($start === false || $end === false || $start < 0 || $end > 24 || $end <= $start) throw new InvalidArgumentException('Pick the hours to watch');
        if ($end - $start > self::MAX_HOURS) throw new InvalidArgumentException('Watch up to 4 hours at a time');
        $space = isset($b['sub_court_id']) && $b['sub_court_id'] !== null && $b['sub_court_id'] !== '' ? filter_var($b['sub_court_id'], FILTER_VALIDATE_INT) : null;
        if ($space === false) throw new InvalidArgumentException('Pick a court');
        return ['day' => $day, 'start_hour' => $start, 'end_hour' => $end, 'sub_court_id' => $space];
    }

    /** Starts a watch. The place must be a listed sports place, and a space must be one of its own. */
    public static function create(PDO $db, int $userId, int $courtId, array $b, string $now): array
    {
        $w = self::clean($b, substr($now, 0, 10));
        $c = $db->prepare('SELECT * FROM courts WHERE id = ?');
        $c->execute([$courtId]);
        $court = $c->fetch(PDO::FETCH_ASSOC);
        if (!$court || !VenuePublicationPolicy::visible($court)) throw new DomainException('Place not found', 404);
        if ($w['sub_court_id'] !== null) {
            $sc = $db->prepare('SELECT 1 FROM sub_courts WHERE id = ? AND court_id = ?');
            $sc->execute([$w['sub_court_id'], $courtId]);
            if (!$sc->fetchColumn()) throw new InvalidArgumentException('Pick a court');
        }
        if ($w['end_hour'] < 24 && sprintf('%s %02d:00:00', $w['day'], $w['end_hour']) <= $now) throw new InvalidArgumentException('Those hours have passed');
        self::expire($db, $now);
        $n = $db->prepare('SELECT COUNT(*) FROM slot_watches WHERE user_id = ? AND notified_at IS NULL');
        $n->execute([$userId]);
        if ((int)$n->fetchColumn() >= self::MAX_ACTIVE) throw new InvalidArgumentException('You can watch up to 10 slots. Stop one first.');
        // Watching the same hours again is not an error: the watch is started afresh.
        $db->prepare('INSERT INTO slot_watches (user_id, court_id, sub_court_id, day, start_hour, end_hour, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE notified_at = NULL, sub_court_id = VALUES(sub_court_id), created_at = VALUES(created_at)')
            ->execute([$userId, $courtId, $w['sub_court_id'], $w['day'], $w['start_hour'], $w['end_hour'], $now]);
        $id = $db->prepare('SELECT id FROM slot_watches WHERE user_id = ? AND court_id = ? AND day = ? AND start_hour = ? AND end_hour = ?');
        $id->execute([$userId, $courtId, $w['day'], $w['start_hour'], $w['end_hour']]);
        return self::find($db, (int)$id->fetchColumn());
    }

    public static function find(PDO $db, int $id): ?array
    {
        $s = $db->prepare('SELECT w.*, c.name AS venue, sc.name AS sub_court FROM slot_watches w JOIN courts c ON c.id = w.court_id
            LEFT JOIN sub_courts sc ON sc.id = w.sub_court_id WHERE w.id = ?');
        $s->execute([$id]);
        $r = $s->fetch(PDO::FETCH_ASSOC);
        return $r ? self::view($r) : null;
    }

    public static function view(array $r): array
    {
        return ['id' => (int)$r['id'], 'court_id' => (int)$r['court_id'], 'venue' => $r['venue'] ?? null,
            'sub_court_id' => $r['sub_court_id'] !== null ? (int)$r['sub_court_id'] : null, 'sub_court' => $r['sub_court'] ?? null,
            'day' => $r['day'], 'start_hour' => (int)$r['start_hour'], 'end_hour' => (int)$r['end_hour'],
            'state' => $r['notified_at'] !== null ? 'told' : 'watching', 'notified_at' => $r['notified_at']];
    }

    /** The customer's watches still to come: watching first, then those that told them (last 7 days). */
    public static function forUser(PDO $db, int $userId, string $now): array
    {
        self::expire($db, $now);
        $s = $db->prepare('SELECT w.*, c.name AS venue, sc.name AS sub_court FROM slot_watches w JOIN courts c ON c.id = w.court_id
            LEFT JOIN sub_courts sc ON sc.id = w.sub_court_id WHERE w.user_id = ? AND w.day >= ?
            ORDER BY w.notified_at IS NOT NULL, w.day, w.start_hour');
        $s->execute([$userId, substr($now, 0, 10)]);
        return array_map([self::class, 'view'], $s->fetchAll(PDO::FETCH_ASSOC));
    }

    /** Stops a watch. Only its customer can. */
    public static function stop(PDO $db, int $userId, int $id): bool
    {
        $d = $db->prepare('DELETE FROM slot_watches WHERE id = ? AND user_id = ?');
        $d->execute([$id, $userId]);
        return $d->rowCount() > 0;
    }

    /** Watches whose day has passed are deleted. */
    public static function expire(PDO $db, string $now): void
    {
        $db->prepare('DELETE FROM slot_watches WHERE day < ?')->execute([substr($now, 0, 10)]);
    }

    /**
     * A booking at a sports place was cancelled ($start..$end, on $space or the whole place):
     * tells every customer watching hours it overlaps, when those hours are now free. The
     * customer who cancelled is not told about their own slot.
     * @return int how many were told
     */
    public static function released(PDO $db, int $courtId, ?int $space, string $start, string $end, ?int $cancelledBy, string $now): int
    {
        $day = substr($start, 0, 10);
        $fromHour = (int)substr($start, 11, 2);
        $toHour = substr($end, 0, 10) > $day ? 24 : (int)substr($end, 11, 2) + ((int)substr($end, 14, 2) > 0 ? 1 : 0);
        $s = $db->prepare('SELECT w.*, u.notify_watch FROM slot_watches w JOIN users u ON u.id = w.user_id
            WHERE w.court_id = ? AND w.day = ? AND w.notified_at IS NULL AND w.start_hour < ? AND w.end_hour > ?');
        $s->execute([$courtId, $day, $toHour, $fromHour]);
        $watches = $s->fetchAll(PDO::FETCH_ASSOC);
        if (!$watches) return 0;
        $c = $db->prepare('SELECT name FROM courts WHERE id = ?');
        $c->execute([$courtId]);
        $venue = (string)$c->fetchColumn();
        $booking = new Booking();
        $told = 0;
        foreach ($watches as $w) {
            if ((int)$w['user_id'] === $cancelledBy) continue;
            // A watch on one court only hears about that court.
            if ($w['sub_court_id'] !== null && $space !== null && (int)$w['sub_court_id'] !== $space) continue;
            $from = max((int)$w['start_hour'], $fromHour);
            $to = min((int)$w['end_hour'], $toHour);
            $hStart = sprintf('%s %02d:00:00', $day, $from);
            if ($hStart <= $now) continue;
            $hEnd = $to >= 24 ? date('Y-m-d 00:00:00', strtotime("$day +1 day")) : sprintf('%s %02d:00:00', $day, $to);
            $check = $w['sub_court_id'] !== null ? (int)$w['sub_court_id'] : $space;
            if (!$booking->isSlotAvailable($courtId, $hStart, $hEnd, $check)) continue;
            $upd = $db->prepare('UPDATE slot_watches SET notified_at = ? WHERE id = ? AND notified_at IS NULL');
            $upd->execute([$now, (int)$w['id']]);
            if (!$upd->rowCount()) continue;
            if (!(int)$w['notify_watch']) continue;
            $when = self::clock($from, $to);
            $dayText = date('D j M', strtotime($day));
            Notify::once($db, (int)$w['user_id'], 'slot_free', "$when is free at $venue", "$dayText. Someone cancelled. Book before it goes.", $courtId,
                'watch:' . $w['id'] . ':' . $hStart, ['route' => "/courts/$courtId", 'date' => $day, 'start_hour' => $from, 'end_hour' => $to]);
            $told++;
        }
        return $told;
    }

    /** "6 – 7 PM", "11 AM – 1 PM". */
    public static function clock(int $from, int $to): string
    {
        $h = fn(int $x) => [($x % 12) === 0 ? 12 : $x % 12, $x % 24 < 12 ? 'AM' : 'PM'];
        [$a, $am] = $h($from);
        [$b, $bm] = $h($to);
        return $am === $bm ? "$a – $b $bm" : "$a $am – $b $bm";
    }
}
