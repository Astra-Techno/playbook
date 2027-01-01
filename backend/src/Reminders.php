<?php

require_once __DIR__ . '/Notify.php';
require_once __DIR__ . '/SlotWatch.php';
require_once __DIR__ . '/Offers.php';

/**
 * What a customer hears about (docs/discovery/DISCOVERY.md): a reminder before a sports
 * booking, slots they watch, and new offers at places they saved. Their choices live on
 * users: reminder_minutes (0 for never), notify_watch, notify_offers.
 */
final class Reminders
{
    public const LEADS = [0, 60, 120, 240, 1440];

    public static function settings(PDO $db, int $userId): array
    {
        $s = $db->prepare('SELECT reminder_minutes, notify_watch, notify_offers FROM users WHERE id = ?');
        $s->execute([$userId]);
        $r = $s->fetch(PDO::FETCH_ASSOC) ?: ['reminder_minutes' => 120, 'notify_watch' => 1, 'notify_offers' => 1];
        return ['reminder_minutes' => (int)$r['reminder_minutes'], 'notify_watch' => (bool)$r['notify_watch'], 'notify_offers' => (bool)$r['notify_offers'], 'leads' => self::LEADS];
    }

    /** Saves what the request sends; anything left out stays as it was. */
    public static function save(PDO $db, int $userId, array $b): array
    {
        $sets = [];
        $args = [];
        if (array_key_exists('reminder_minutes', $b)) {
            $m = filter_var($b['reminder_minutes'], FILTER_VALIDATE_INT);
            if ($m === false || !in_array($m, self::LEADS, true)) throw new InvalidArgumentException('Pick when to be reminded');
            $sets[] = 'reminder_minutes = ?'; $args[] = $m;
        }
        foreach (['notify_watch', 'notify_offers'] as $k) {
            if (array_key_exists($k, $b)) { $sets[] = "$k = ?"; $args[] = filter_var($b[$k], FILTER_VALIDATE_BOOLEAN) ? 1 : 0; }
        }
        if ($sets) {
            $args[] = $userId;
            $db->prepare('UPDATE users SET ' . implode(', ', $sets) . ' WHERE id = ?')->execute($args);
        }
        return self::settings($db, $userId);
    }

    /**
     * Reminds customers of sports bookings starting within their chosen time (run by the
     * hourly cron, so a reminder can come up to an hour early). Back-to-back hours booked
     * together get one reminder, for the first. Each booking is reminded once. Not walk-ins:
     * the business booked those under its own account for a guest.
     * @return int reminders sent
     */
    public static function bookings(PDO $db, string $now): int
    {
        $until = date('Y-m-d H:i:s', strtotime($now) + max(self::LEADS) * 60);
        $s = $db->prepare("SELECT b.id, b.user_id, b.court_id, b.sub_court_id, b.start_time, b.end_time, c.name AS venue, sc.name AS sub_court, u.reminder_minutes
            FROM bookings b JOIN courts c ON c.id = b.court_id JOIN users u ON u.id = b.user_id LEFT JOIN sub_courts sc ON sc.id = b.sub_court_id
            WHERE b.type = 'hourly' AND b.status = 'confirmed' AND b.start_time > ? AND b.start_time <= ? AND u.reminder_minutes > 0
              AND (b.guest_name IS NULL OR b.guest_name = '')
            AND NOT EXISTS (SELECT 1 FROM bookings p WHERE p.user_id = b.user_id AND p.court_id = b.court_id AND p.status = 'confirmed'
                AND p.end_time = b.start_time AND (p.sub_court_id <=> b.sub_court_id))");
        $s->execute([$now, $until]);
        $sent = 0;
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $b) {
            $mins = (strtotime($b['start_time']) - strtotime($now)) / 60;
            if ($mins > (int)$b['reminder_minutes']) continue;
            $at = date('g A', strtotime($b['start_time']));
            $today = substr($b['start_time'], 0, 10) === substr($now, 0, 10);
            $title = $mins < 90 ? 'Your booking is in an hour' : ($today ? 'Your booking is today at ' . $at : 'Your booking is tomorrow at ' . $at);
            $where = $b['venue'] . ($b['sub_court'] ? ', ' . $b['sub_court'] : '') . ', ' . $at . '.';
            if (Notify::once($db, (int)$b['user_id'], 'booking_reminder', $title, "$where Show your ticket at the desk.", (int)$b['court_id'],
                'remind:' . $b['id'], ['booking_id' => (int)$b['id'], 'route' => '/bookings/' . $b['id']])) $sent++;
        }
        return $sent;
    }

    /** From this hour (IST) the business hears about the day's bookings. */
    public const OWNER_DAY_FROM = 7;
    /** Minutes after the start before the business is asked who came. */
    public const OWNER_MARK_AFTER = 15;

    /**
     * The business's morning note, once a day per place: "Today at KO Sports Arena: 5 bookings,
     * the first at 8 AM." Sent from 7 AM, and only while a booking of the day has still to start.
     * @return int notes sent
     */
    public static function ownerDay(PDO $db, string $now): int
    {
        if ((int)date('G', strtotime($now)) < self::OWNER_DAY_FROM) return 0;
        $day = substr($now, 0, 10);
        $s = $db->prepare("SELECT b.court_id, c.owner_id, c.name AS venue, COUNT(*) AS n, MIN(b.start_time) AS first_start, MAX(b.start_time) AS last_start
            FROM bookings b JOIN courts c ON c.id = b.court_id
            WHERE b.status = 'confirmed' AND b.type IN ('hourly', 'appointment', 'visit') AND b.start_time >= ? AND b.start_time < ? + INTERVAL 1 DAY
              AND c.owner_id IS NOT NULL
            GROUP BY b.court_id, c.owner_id, c.name
            HAVING MAX(b.start_time) > ?");
        $s->execute([$day . ' 00:00:00', $day . ' 00:00:00', $now]);
        $sent = 0;
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) {
            $n = (int)$r['n'];
            $first = date('g:i A', strtotime($r['first_start']));
            $body = $n === 1 ? "1 booking today, at $first." : "$n bookings today, the first at $first.";
            if (Notify::once($db, (int)$r['owner_id'], 'owner_day', 'Today at ' . $r['venue'], $body . ' Check them in as they come.', (int)$r['court_id'],
                "owner-day:{$r['court_id']}:$day", ['court_id' => (string)$r['court_id'], 'app' => 'business'])) $sent++;
        }
        return $sent;
    }

    /**
     * Asks the business who came, 15 minutes after a booking started and nobody has marked it:
     * "Did Raju come? 8 AM, KO Sports Arena. Mark check-in or no-show." Bookings starting together
     * at one place get one note. Not for bookings that started more than 3 hours ago (a late
     * run would only send stale notes), and each start is asked about once.
     * @return int notes sent
     */
    public static function ownerMarks(PDO $db, string $now): int
    {
        $s = $db->prepare("SELECT b.id, b.court_id, b.type, b.start_time, c.owner_id, c.name AS venue, sc.name AS space,
                COALESCE(NULLIF(b.guest_name, ''), u.name) AS who
            FROM bookings b JOIN courts c ON c.id = b.court_id LEFT JOIN users u ON u.id = b.user_id LEFT JOIN sub_courts sc ON sc.id = b.sub_court_id
            WHERE b.status = 'confirmed' AND b.type IN ('hourly', 'appointment', 'visit') AND (b.attendance IS NULL OR b.attendance = '')
              AND b.start_time <= ? - INTERVAL " . self::OWNER_MARK_AFTER . " MINUTE AND b.start_time > ? - INTERVAL 3 HOUR
              AND c.owner_id IS NOT NULL
            ORDER BY b.court_id, b.start_time, b.id");
        $s->execute([$now, $now]);
        $groups = [];
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $b) $groups[$b['court_id'] . '|' . $b['start_time']][] = $b;
        $sent = 0;
        foreach ($groups as $rows) {
            $b = $rows[0];
            $at = date('g:i A', strtotime($b['start_time']));
            $mark = $b['type'] === 'hourly' ? 'Mark check-in or no-show.' : 'Mark it done or no-show.';
            if (count($rows) === 1) {
                $who = trim((string)$b['who']) !== '' ? trim((string)$b['who']) : 'the customer';
                $title = "Did $who come?";
                $body = "$at, {$b['venue']}" . ($b['space'] ? ", {$b['space']}" : '') . ". $mark";
                $data = ['booking_id' => (string)$b['id'], 'court_id' => (string)$b['court_id'], 'app' => 'business'];
            } else {
                $title = count($rows) . " bookings at $at not marked";
                $body = "{$b['venue']}: mark who came and who did not.";
                $data = ['court_id' => (string)$b['court_id'], 'app' => 'business'];
            }
            if (Notify::once($db, (int)$b['owner_id'], 'checkin', $title, $body, (int)$b['court_id'],
                "owner-mark:{$b['court_id']}:{$b['start_time']}", $data)) $sent++;
        }
        return $sent;
    }

    /**
     * How to get ready for an appointment ("12 hours fasting"): told once, from 6 PM the evening
     * before, or straight away when booked later than that. Not for an appointment starting
     * within two hours, or one the customer booked with no such service.
     * @return int reminders sent
     */
    public static function prep(PDO $db, string $now): int
    {
        $from = date('Y-m-d H:i:s', strtotime($now) + 120 * 60);
        $until = date('Y-m-d 23:59:59', strtotime($now) + 86400);
        $s = $db->prepare("SELECT b.id, b.user_id, b.court_id, b.start_time, b.items, c.name AS venue
            FROM bookings b JOIN courts c ON c.id = b.court_id
            WHERE b.type = 'appointment' AND b.status = 'confirmed' AND b.guest_name IS NULL AND b.start_time > ? AND b.start_time <= ? AND b.items LIKE '%\"prep\"%'");
        $s->execute([$from, $until]);
        $sent = 0;
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $b) {
            $tomorrow = substr($b['start_time'], 0, 10) !== substr($now, 0, 10);
            // For tomorrow: from 6 PM today.
            if ($tomorrow && (int)substr($now, 11, 2) < 18) continue;
            $notes = array_values(array_unique(array_filter(array_map(fn($i) => $i['prep'] ?? null, json_decode((string)$b['items'], true) ?: []))));
            if (!$notes) continue;
            $at = date('g:i A', strtotime($b['start_time']));
            $title = ($tomorrow ? 'Tomorrow ' : 'Today ') . "$at: how to get ready";
            if (Notify::once($db, (int)$b['user_id'], 'appointment_prep', $title, $b['venue'] . '. ' . implode(' ', $notes), (int)$b['court_id'],
                'prep:' . $b['id'], ['appointment_id' => (string)$b['id']])) $sent++;
        }
        return $sent;
    }

    /**
     * A place started an offer: tells customers who saved it, once each, unless it needs a
     * code or they turned these off.
     * @return int customers told
     */
    public static function offerStarted(PDO $db, array $offer): int
    {
        if (($offer['audience'] ?? '') === 'code') return 0;
        $c = $db->prepare('SELECT name FROM courts WHERE id = ?');
        $c->execute([(int)$offer['court_id']]);
        $venue = (string)$c->fetchColumn();
        $v = Offers::view($offer);
        $s = $db->prepare('SELECT f.user_id FROM favorites f JOIN users u ON u.id = f.user_id WHERE f.court_id = ? AND u.notify_offers = 1');
        $s->execute([(int)$offer['court_id']]);
        $told = 0;
        foreach (array_map('intval', $s->fetchAll(PDO::FETCH_COLUMN)) as $uid) {
            $line = $v['line'] !== '' ? $v['line'] . '.' : 'At a place you saved.';
            if (Notify::once($db, $uid, 'offer', "$venue: " . $v['title'], $line, (int)$offer['court_id'], 'offer:' . $offer['id'],
                ['route' => '/courts/' . $offer['court_id']])) $told++;
        }
        return $told;
    }
}
