<?php

require_once __DIR__ . '/Notify.php';
require_once __DIR__ . '/AccountLookup.php';
require_once __DIR__ . '/Models/Court.php';

/**
 * Changes to a listed business's main details wait for the Reservd team
 * (docs: migrations/071_change_requests.sql). One open request per business: a new
 * edit while one waits is added to it. Approving copies the new values onto the
 * business and shows its new gallery photos; rejecting drops them and tells the owner why.
 */
final class ChangeRequests
{
    /** The fields that wait for approval. Everything else (prices, hours…) saves at once. */
    public const REVIEWED = ['name', 'location', 'lat', 'lng', 'landmark', 'image_url', 'description', 'contact_phone'];
    /** Tax details, kept in the business's commerce settings, that wait too. */
    public const GST = ['gst_registered', 'gstin'];

    /**
     * A business still being set up, or in its first review, changes freely (the team checks it
     * all before it is listed). Once approved or listed, its main details wait.
     */
    public static function needed(array $court): bool
    {
        return in_array($court['publication_state'] ?? 'live', ['live', 'approved', 'suspended'], true);
    }

    /**
     * Whether changing the business type to [$to] is refused. A business picks its type while
     * it is being set up (a draft); once sent for review or listed, the type is fixed. "sports"
     * is the column default, so a business with no courts and no bookings has not really been
     * set up yet and may still pick its type.
     */
    public static function typeLocked(PDO $db, array $court, string $to): bool
    {
        $set = (string)($court['category'] ?? 'sports');
        if ($to === $set) return false;
        if (($court['publication_state'] ?? 'live') === 'draft') return false;
        if ($set !== 'sports') return true;
        $q = $db->prepare("SELECT (SELECT COUNT(*) FROM sub_courts WHERE court_id = ?) + (SELECT COUNT(*) FROM bookings WHERE court_id = ?)");
        $q->execute([(int)$court['id'], (int)$court['id']]);
        return (int)$q->fetchColumn() > 0;
    }

    /** Drops an open request left with nothing to approve (its photos were deleted). */
    public static function tidy(PDO $db, int $courtId): void
    {
        $open = self::pending($db, $courtId);
        if ($open && !$open['changes'] && !$open['photos']) $db->prepare('DELETE FROM court_change_requests WHERE id = ?')->execute([$open['id']]);
    }

    /** Of [$new] (field => value), the reviewed fields whose value differs from [$court]'s. */
    public static function differences(array $court, array $new): array
    {
        $out = [];
        foreach (self::REVIEWED as $f) {
            if (!array_key_exists($f, $new)) continue;
            $now = $court[$f] ?? null;
            $next = $new[$f];
            if (in_array($f, ['lat', 'lng'], true)) {
                $same = ($next === null || $now === null) ? $next === $now : abs((float)$next - (float)$now) < 0.000001;
                if ($same) continue;
            } elseif (trim((string)($next ?? '')) === trim((string)($now ?? ''))) {
                continue;
            }
            $out[$f] = $next;
        }
        return $out;
    }

    /**
     * For a listed business's edit [$data] (the request body): keeps the main details that changed
     * as a request, and puts their live values back in [$data] so the rest saves at once.
     * Returns the open request (or null when nothing waits).
     */
    public static function hold(PDO $db, array $old, object $data, int $userId): ?array
    {
        $new = [];
        foreach (self::REVIEWED as $f) if (property_exists($data, $f)) $new[$f] = $data->$f;
        if (array_key_exists('contact_phone', $new)) {
            $raw = trim((string)$new['contact_phone']);
            $phone = $raw === '' ? '' : AccountLookup::normalize($raw);
            if ($raw !== '' && $phone === '') throw new InvalidArgumentException('Enter a 10-digit mobile number for the venue phone.');
            $new['contact_phone'] = $phone === '' ? null : $phone;
        }
        if (array_key_exists('landmark', $new)) {
            $new['landmark'] = trim((string)$new['landmark']) === '' ? null : trim((string)$new['landmark']);
            if (strlen((string)$new['landmark']) > 160) throw new InvalidArgumentException('The landmark is too long.');
        }
        if (array_key_exists('name', $new)) $new['name'] = trim((string)$new['name']);
        if (array_key_exists('image_url', $new) && Court::isMapsPhoto((string)$new['image_url'])) unset($new['image_url']);
        foreach (['lat', 'lng'] as $f) if (array_key_exists($f, $new)) $new[$f] = $new[$f] === null ? null : (float)$new[$f];
        $diff = self::differences($old, $new);
        // What waits is saved with its live value for now.
        foreach (array_keys($diff) as $f) {
            if (in_array($f, ['contact_phone', 'landmark'], true)) unset($data->$f);
            else $data->$f = $old[$f];
        }
        $open = self::pending($db, (int)$old['id']);
        if ($diff || ($open && array_intersect_key($open['changes'], $new))) {
            // A field sent back as it is live drops out of the open request.
            $back = $open ? array_intersect_key($new, $open['changes']) : [];
            self::submit($db, $old, $userId, $diff + array_diff_key($back, $diff));
            self::tidy($db, (int)$old['id']);
        }
        $open = self::pending($db, (int)$old['id']);
        return $open && ($open['changes'] || $open['photos']) ? $open : null;
    }

    /**
     * Holds other fields (GST) that changed: [$now] the live values, [$asked] the new ones.
     * A field asked back to its live value drops out of the open request.
     */
    public static function holdFields(PDO $db, array $court, int $userId, array $now, array $asked): void
    {
        $open = self::pending($db, (int)$court['id']);
        $diff = [];
        foreach ($asked as $f => $v) if ($v !== ($now[$f] ?? null)) $diff[$f] = $v;
        $back = $open ? array_diff_key(array_intersect_key($asked, $open['changes']), $diff) : [];
        if (!$diff && !$back) return;
        $court = array_replace($court, $now);
        self::submit($db, $court, $userId, $diff + $back);
        self::tidy($db, (int)$court['id']);
    }

    /** The open request of a business, or null. */
    public static function pending(PDO $db, int $courtId): ?array
    {
        $q = $db->prepare("SELECT * FROM court_change_requests WHERE court_id = ? AND status = 'pending' ORDER BY id DESC LIMIT 1");
        $q->execute([$courtId]);
        $r = $q->fetch(PDO::FETCH_ASSOC);
        return $r ? self::view($db, $r) : null;
    }

    /** Adds [$changes] to the business's open request (or opens one). Returns the request. */
    public static function submit(PDO $db, array $court, int $userId, array $changes): array
    {
        $open = self::pending($db, (int)$court['id']);
        if ($open) {
            $merged = array_merge($open['changes'], $changes);
            $before = $open['before'];
            foreach ($changes as $f => $_) if (!array_key_exists($f, $before)) $before[$f] = $court[$f] ?? null;
            // A change back to what is live needs no approval.
            foreach ($merged as $f => $v) {
                $same = in_array($f, self::GST, true) ? $v === ($before[$f] ?? null) : !self::differences([$f => $before[$f] ?? null], [$f => $v]);
                if ($same) unset($merged[$f], $before[$f]);
            }
            foreach (array_keys($before) as $f) if (!array_key_exists($f, $merged)) unset($before[$f]);
            $db->prepare('UPDATE court_change_requests SET changes = ?, before_values = ?, user_id = ?, updated_at = NOW() WHERE id = ?')
                ->execute([json_encode((object)$merged), json_encode((object)$before), $userId, $open['id']]);
            return self::pending($db, (int)$court['id']) ?? $open;
        }
        $before = [];
        foreach ($changes as $f => $_) $before[$f] = $court[$f] ?? null;
        $db->prepare('INSERT INTO court_change_requests (court_id, user_id, changes, before_values) VALUES (?, ?, ?, ?)')
            ->execute([(int)$court['id'], $userId, json_encode((object)$changes), json_encode((object)$before)]);
        return self::pending($db, (int)$court['id']);
    }

    /** Opens an empty request for a new gallery photo, so the team sees it. */
    public static function forPhoto(PDO $db, array $court, int $userId): void
    {
        if (!self::pending($db, (int)$court['id'])) self::submit($db, $court, $userId, []);
    }

    /** Waiting requests (or decided ones, newest first) with their business, for the admin queue. */
    public static function queue(PDO $db, string $status = 'pending'): array
    {
        $status = in_array($status, ['pending', 'approved', 'rejected'], true) ? $status : 'pending';
        $q = $db->prepare("SELECT r.*, c.name AS court_name, c.category, c.location AS court_location, u.name AS owner_name, u.phone AS owner_phone
            FROM court_change_requests r JOIN courts c ON c.id = r.court_id LEFT JOIN users u ON u.id = c.owner_id
            WHERE r.status = ? ORDER BY " . ($status === 'pending' ? 'r.created_at ASC' : 'r.decided_at DESC') . ' LIMIT 200');
        $q->execute([$status]);
        return array_map(fn($r) => self::view($db, $r), $q->fetchAll(PDO::FETCH_ASSOC));
    }

    /** Approve: the new values go live, with the waiting gallery photos. */
    public static function approve(PDO $db, int $id, array $admin): array
    {
        $r = self::open($db, $id);
        $sets = [];
        $vals = [];
        foreach ($r['changes'] as $f => $v) {
            if (!in_array($f, self::REVIEWED, true)) continue;
            $sets[] = "$f = ?";
            $vals[] = in_array($f, ['lat', 'lng'], true) ? ($v === null ? null : (float)$v) : (($v === '' && in_array($f, ['landmark', 'contact_phone'], true)) ? null : $v);
        }
        $gst = [];
        if (array_key_exists('gst_registered', $r['changes'])) $gst['venue.gst_registered'] = (bool)$r['changes']['gst_registered'];
        if (array_key_exists('gstin', $r['changes'])) $gst['venue.gstin'] = strtoupper(trim((string)$r['changes']['gstin']));
        $db->beginTransaction();
        try {
            if ($sets) {
                $vals[] = $r['court_id'];
                $db->prepare('UPDATE courts SET ' . implode(', ', $sets) . ' WHERE id = ?')->execute($vals);
            }
            if ($gst) {
                require_once __DIR__ . '/PlaceSetup.php';
                PlaceSetup::saveGst($db, $r['court_id'], $gst, (int)$admin['id']);
            }
            $db->prepare('UPDATE court_photos SET pending = 0 WHERE court_id = ? AND pending = 1')->execute([$r['court_id']]);
            $db->prepare("UPDATE court_change_requests SET status = 'approved', decided_at = NOW(), decided_by = ? WHERE id = ?")->execute([(int)$admin['id'], $id]);
            $db->commit();
        } catch (Throwable $e) {
            $db->rollBack();
            throw $e;
        }
        self::tell($db, $r, 'Your changes are live', 'Reservd approved the changes to ' . $r['court_name'] . '.');
        return self::find($db, $id);
    }

    /** Reject: the live details stay; the waiting gallery photos are removed and the owner is told why. */
    public static function reject(PDO $db, int $id, array $admin, string $note): array
    {
        $note = trim($note);
        if ($note === '') throw new InvalidArgumentException('Say why, so the business can fix it');
        if (mb_strlen($note) > 255) throw new InvalidArgumentException('Keep the reason under 255 characters');
        $r = self::open($db, $id);
        $db->prepare('DELETE FROM court_photos WHERE court_id = ? AND pending = 1')->execute([$r['court_id']]);
        $db->prepare("UPDATE court_change_requests SET status = 'rejected', note = ?, decided_at = NOW(), decided_by = ? WHERE id = ?")
            ->execute([$note, (int)$admin['id'], $id]);
        self::tell($db, $r, 'Changes not approved', 'Reservd did not approve the changes to ' . $r['court_name'] . ': ' . $note);
        return self::find($db, $id);
    }

    public static function find(PDO $db, int $id): ?array
    {
        $q = $db->prepare('SELECT r.*, c.name AS court_name FROM court_change_requests r JOIN courts c ON c.id = r.court_id WHERE r.id = ?');
        $q->execute([$id]);
        $r = $q->fetch(PDO::FETCH_ASSOC);
        return $r ? self::view($db, $r) : null;
    }

    private static function open(PDO $db, int $id): array
    {
        $r = self::find($db, $id);
        if (!$r) throw new DomainException('Not found', 404);
        if ($r['status'] !== 'pending') throw new DomainException('This request was already decided', 409);
        return $r;
    }

    private static function tell(PDO $db, array $r, string $title, string $body): void
    {
        $owner = $db->prepare('SELECT owner_id FROM courts WHERE id = ?');
        $owner->execute([$r['court_id']]);
        $ownerId = (int)$owner->fetchColumn();
        if ($ownerId) Notify::send($db, $ownerId, 'business_changes', $title, $body, (int)$r['court_id'], ['request' => (string)$r['id'], 'app' => 'business']);
    }

    private static function view(PDO $db, array $r): array
    {
        $photos = $db->prepare('SELECT id, url FROM court_photos WHERE court_id = ? AND pending = 1 ORDER BY sort_order, id');
        $photos->execute([(int)$r['court_id']]);
        $out = [
            'id' => (int)$r['id'],
            'court_id' => (int)$r['court_id'],
            'status' => $r['status'],
            'changes' => json_decode((string)$r['changes'], true) ?: [],
            'before' => json_decode((string)$r['before_values'], true) ?: [],
            'photos' => $r['status'] === 'pending' ? $photos->fetchAll(PDO::FETCH_ASSOC) : [],
            'note' => $r['note'],
            'created_at' => $r['created_at'],
            'decided_at' => $r['decided_at'],
        ];
        foreach (['court_name', 'category', 'court_location', 'owner_name', 'owner_phone'] as $k) if (array_key_exists($k, $r)) $out[$k] = $r[$k];
        return $out;
    }
}
