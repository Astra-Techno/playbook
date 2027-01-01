<?php

require_once __DIR__ . '/AdminAccess.php';
require_once __DIR__ . '/StaffAccess.php';
require_once __DIR__ . '/Notify.php';
require_once __DIR__ . '/RefundService.php';
require_once __DIR__ . '/Trust.php';

/**
 * Step 6, help (docs/trust/TRUST.md): a customer picks a booking and a topic and writes to
 * Reservd. Reservd's team (admin staff allowed 'bookings') and the business that was booked
 * (its owner and staff who may see bookings) can both answer. The customer says when it is solved;
 * writing again opens it again.
 */
class HelpChat
{
    public const TOPICS = ['refund', 'closed', 'charge', 'change', 'other'];
    public const MAX_BODY = 2000;
    /** New chats a customer may start in a day, so the inbox cannot be flooded. */
    public const DAILY_LIMIT = 10;

    /** POST /help {topic, message, booking_id?, court_id?} */
    public static function start(PDO $db, array $user, array $b, string $now): array
    {
        $userId = (int)$user['id'];
        $topic = (string)($b['topic'] ?? '');
        if (!in_array($topic, self::TOPICS, true)) throw new InvalidArgumentException('Pick what it is about');
        $body = self::body($b['message'] ?? '');
        $bookingId = isset($b['booking_id']) && ctype_digit((string)$b['booking_id']) ? (int)$b['booking_id'] : null;
        $courtId = isset($b['court_id']) && ctype_digit((string)$b['court_id']) ? (int)$b['court_id'] : null;
        if ($bookingId !== null) {
            // Only the customer's own booking; its place is the booking's, whatever was sent.
            $s = $db->prepare('SELECT court_id FROM bookings WHERE id = ? AND user_id = ?');
            $s->execute([$bookingId, $userId]);
            $c = $s->fetchColumn();
            if ($c === false) throw new DomainException('Booking not found', 404);
            $courtId = (int)$c;
        } elseif ($courtId !== null) {
            $s = $db->prepare('SELECT 1 FROM courts WHERE id = ?');
            $s->execute([$courtId]);
            if (!$s->fetchColumn()) throw new DomainException('Place not found', 404);
        }
        $n = $db->prepare('SELECT COUNT(*) FROM help_chats WHERE user_id = ? AND created_at >= ?');
        $n->execute([$userId, date('Y-m-d H:i:s', strtotime($now) - 86400)]);
        if ((int)$n->fetchColumn() >= self::DAILY_LIMIT) throw new DomainException('You have asked for help many times today. Please write in one of your open chats.', 429);

        $db->beginTransaction();
        $db->prepare('INSERT INTO help_chats (user_id, court_id, booking_id, topic, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)')
            ->execute([$userId, $courtId, $bookingId, $topic, $now, $now]);
        $id = (int)$db->lastInsertId();
        $db->prepare("INSERT INTO help_messages (chat_id, sender_id, side, body, created_at) VALUES (?, ?, 'customer', ?, ?)")
            ->execute([$id, $userId, $body, $now]);
        $db->commit();

        if ($courtId !== null) {
            $o = $db->prepare('SELECT owner_id, name FROM courts WHERE id = ?');
            $o->execute([$courtId]);
            $place = $o->fetch(PDO::FETCH_ASSOC);
            if ($place && (int)$place['owner_id'] !== $userId) {
                self::tell($db, (int)$place['owner_id'], 'A customer needs help', self::preview($body), $courtId, $id);
            }
        }
        return self::one($db, $user, $id, $now);
    }

    /** GET /help: the customer's own chats, newest first. */
    public static function mine(PDO $db, int $userId): array
    {
        $s = $db->prepare(self::LIST_SQL . ' WHERE h.user_id = ? ORDER BY h.updated_at DESC, h.id DESC LIMIT 50');
        $s->execute([$userId]);
        return array_map([self::class, 'row'], $s->fetchAll(PDO::FETCH_ASSOC));
    }

    /**
     * GET /help/inbox?court_id=&status=: for Reservd's team every chat (or one place's); for a
     * business the chats about its places. Open ones first.
     */
    public static function inbox(PDO $db, array $user, ?int $courtId, ?string $status): array
    {
        $where = [];
        $args = [];
        if ($courtId !== null) {
            if (!self::isKoCourt($user) && !StaffAccess::canAtVenue($db, $courtId, $user, 'bookings')) throw new DomainException('Forbidden', 403);
            $where[] = 'h.court_id = ?';
            $args[] = $courtId;
        } elseif (!self::isKoCourt($user)) {
            // Every place this person owns or works at with bookings access.
            $ids = self::placesFor($db, $user);
            if (!$ids) return [];
            $where[] = 'h.court_id IN (' . implode(',', array_fill(0, count($ids), '?')) . ')';
            array_push($args, ...$ids);
        }
        if ($status !== null && $status !== '') {
            if (!in_array($status, ['open', 'answered', 'solved'], true)) throw new InvalidArgumentException('Unknown status');
            $where[] = 'h.status = ?';
            $args[] = $status;
        }
        $sql = self::LIST_SQL . ($where ? ' WHERE ' . implode(' AND ', $where) : '')
            . " ORDER BY FIELD(h.status, 'open', 'answered', 'solved'), h.updated_at DESC, h.id DESC LIMIT 100";
        $s = $db->prepare($sql);
        $s->execute($args);
        return array_map([self::class, 'row'], $s->fetchAll(PDO::FETCH_ASSOC));
    }

    /** GET /help/{id}: the chat, its messages, its booking and the refund for that booking. */
    public static function one(PDO $db, array $user, int $id, string $now): array
    {
        $chat = self::find($db, $id);
        $side = $chat ? self::sideOf($db, $user, $chat) : null;
        if ($side === null) throw new DomainException('Help chat not found', 404);
        $s = $db->prepare('SELECT m.id, m.side, m.body, m.created_at, u.name FROM help_messages m LEFT JOIN users u ON u.id = m.sender_id WHERE m.chat_id = ? ORDER BY m.id');
        $s->execute([$id]);
        $messages = array_map(fn($m) => [
            'id' => (int)$m['id'],
            'side' => $m['side'],
            'body' => $m['body'],
            'at' => $m['created_at'],
            // The customer sees "Reservd help" or the business, never a staff member's name.
            'name' => $m['side'] === 'customer' ? PlaceSummary::shortName((string)$m['name']) : null,
        ], $s->fetchAll(PDO::FETCH_ASSOC));

        $out = self::row($chat) + ['messages' => $messages, 'you' => $side, 'booking' => null, 'refund' => null];
        if ($chat['booking_id']) {
            $b = $db->prepare('SELECT b.id, b.start_time, b.end_time, b.status, b.total_price, b.commerce_snapshot, sc.name AS space_name
                FROM bookings b LEFT JOIN sub_courts sc ON sc.id = b.sub_court_id WHERE b.id = ?');
            $b->execute([(int)$chat['booking_id']]);
            if ($row = $b->fetch(PDO::FETCH_ASSOC)) {
                $out['booking'] = ['id' => (int)$row['id'], 'start_time' => $row['start_time'], 'end_time' => $row['end_time'],
                    'status' => $row['status'], 'total_price' => (float)$row['total_price'], 'space_name' => $row['space_name']];
            }
            $out['refund'] = self::refund($db, (int)$chat['booking_id']);
        }
        return $out;
    }

    /** POST /help/{id}/messages {message} */
    public static function reply(PDO $db, array $user, int $id, $text, string $now): array
    {
        $chat = self::find($db, $id);
        $side = $chat ? self::sideOf($db, $user, $chat) : null;
        if ($side === null) throw new DomainException('Help chat not found', 404);
        $body = self::body($text);
        $status = $side === 'customer' ? 'open' : 'answered';
        $db->prepare('INSERT INTO help_messages (chat_id, sender_id, side, body, created_at) VALUES (?, ?, ?, ?, ?)')
            ->execute([$id, (int)$user['id'], $side, $body, $now]);
        $db->prepare('UPDATE help_chats SET status = ?, updated_at = ? WHERE id = ?')->execute([$status, $now, $id]);
        if ($side !== 'customer') {
            $title = $side === 'kocourt' ? 'Reservd help replied' : 'The place replied';
            self::tell($db, (int)$chat['user_id'], $title, self::preview($body), $chat['court_id'] ? (int)$chat['court_id'] : null, $id);
        }
        return self::one($db, $user, $id, $now);
    }

    /** POST /help/{id}/solved {solved}: only the customer; "No" keeps it open for an answer. */
    public static function solved(PDO $db, array $user, int $id, bool $solved, string $now): array
    {
        $chat = self::find($db, $id);
        if (!$chat || (int)$chat['user_id'] !== (int)$user['id']) throw new DomainException('Help chat not found', 404);
        $db->prepare('UPDATE help_chats SET status = ?, updated_at = ? WHERE id = ?')->execute([$solved ? 'solved' : 'open', $now, $id]);
        return self::one($db, $user, $id, $now);
    }

    /** customer, kocourt or business: how this person takes part in the chat; null if they may not see it. */
    public static function sideOf(PDO $db, array $user, array $chat): ?string
    {
        if ((int)$chat['user_id'] === (int)($user['id'] ?? 0)) return 'customer';
        if (self::isKoCourt($user)) return 'kocourt';
        if ($chat['court_id'] && StaffAccess::canAtVenue($db, (int)$chat['court_id'], $user, 'bookings')) return 'business';
        return null;
    }

    public static function isKoCourt(array $user): bool
    {
        return AdminAccess::allowed($user, 'bookings');
    }

    /** The latest refund for a booking, as the help chat's refund card shows it. */
    public static function refund(PDO $db, int $bookingId): ?array
    {
        try {
            $s = $db->prepare('SELECT * FROM refund_requests WHERE booking_id = ? ORDER BY id DESC LIMIT 1');
            $s->execute([$bookingId]);
            $r = $s->fetch(PDO::FETCH_ASSOC);
        } catch (PDOException $e) {
            return null;
        }
        if (!$r) return null;
        return RefundService::publicStatus($r) + ['asked_on' => substr((string)$r['created_at'], 0, 10), 'stage' => self::stage((string)$r['status'])];
    }

    /** Refund status in three steps the customer understands: asked, sent to the bank, in your account. */
    public static function stage(string $status): string
    {
        return match ($status) {
            'success', 'simulated' => 'done',
            'failed' => 'problem',
            'pending', 'retry_wait', 'manual_review' => 'asked',
            default => 'sent',
        };
    }

    private const LIST_SQL = 'SELECT h.*, c.name AS court_name, u.name AS user_name,
        (SELECT body FROM help_messages m WHERE m.chat_id = h.id ORDER BY m.id DESC LIMIT 1) AS last_body,
        (SELECT side FROM help_messages m WHERE m.chat_id = h.id ORDER BY m.id DESC LIMIT 1) AS last_side
        FROM help_chats h LEFT JOIN courts c ON c.id = h.court_id LEFT JOIN users u ON u.id = h.user_id';

    private static function find(PDO $db, int $id): ?array
    {
        $s = $db->prepare(self::LIST_SQL . ' WHERE h.id = ?');
        $s->execute([$id]);
        return $s->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    private static function row(array $h): array
    {
        return [
            'id' => (int)$h['id'],
            'topic' => $h['topic'],
            'status' => $h['status'],
            'court_id' => $h['court_id'] !== null ? (int)$h['court_id'] : null,
            'court_name' => $h['court_name'] ?? null,
            'booking_id' => $h['booking_id'] !== null ? (int)$h['booking_id'] : null,
            'customer' => PlaceSummary::shortName((string)($h['user_name'] ?? '')),
            'last' => isset($h['last_body']) ? self::preview((string)$h['last_body']) : null,
            'last_side' => $h['last_side'] ?? null,
            'created_at' => $h['created_at'],
            'updated_at' => $h['updated_at'],
        ];
    }

    /** @return list<int> */
    private static function placesFor(PDO $db, array $user): array
    {
        $uid = (int)$user['id'];
        $ids = [];
        $s = $db->prepare('SELECT id FROM courts WHERE owner_id = ?');
        $s->execute([$uid]);
        foreach ($s->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;
        try {
            $s = $db->prepare('SELECT court_id, role FROM court_staff WHERE user_id = ?');
            $s->execute([$uid]);
            foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) {
                if (StaffAccess::allows((string)$r['role'], 'bookings', true)) $ids[(int)$r['court_id']] = true;
            }
        } catch (PDOException $e) { /* no staff table: owners only */ }
        return array_keys($ids);
    }

    private static function body($text): string
    {
        $body = trim((string)$text);
        if ($body === '') throw new InvalidArgumentException('Write a message');
        if (mb_strlen($body) > self::MAX_BODY) throw new InvalidArgumentException('Keep it under ' . self::MAX_BODY . ' letters');
        return $body;
    }

    private static function preview(string $body): string
    {
        $one = preg_replace('/\s+/', ' ', trim($body));
        return mb_strlen($one) > 80 ? mb_substr($one, 0, 79) . '…' : $one;
    }

    private static function tell(PDO $db, int $userId, string $title, string $body, ?int $courtId, int $chatId): void
    {
        try {
            Notify::row($db, $userId, 'help', $title, $body, $courtId, ['help_id' => $chatId]);
            Push::sendToUser($userId, $title, $body, ['type' => 'help', 'help_id' => $chatId, 'court_id' => $courtId]);
        } catch (Throwable $e) { /* a missed note never stops the chat */ }
    }
}
