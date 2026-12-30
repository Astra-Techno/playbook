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
     * together get one reminder, for the first. Each booking is reminded once.
     * @return int reminders sent
     */
    public static function bookings(PDO $db, string $now): int
    {
        $until = date('Y-m-d H:i:s', strtotime($now) + max(self::LEADS) * 60);
        $s = $db->prepare("SELECT b.id, b.user_id, b.court_id, b.sub_court_id, b.start_time, b.end_time, c.name AS venue, sc.name AS sub_court, u.reminder_minutes
            FROM bookings b JOIN courts c ON c.id = b.court_id JOIN users u ON u.id = b.user_id LEFT JOIN sub_courts sc ON sc.id = b.sub_court_id
            WHERE b.type = 'hourly' AND b.status = 'confirmed' AND b.start_time > ? AND b.start_time <= ? AND u.reminder_minutes > 0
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
