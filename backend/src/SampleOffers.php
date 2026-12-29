<?php

require_once __DIR__ . '/Offers.php';
require_once __DIR__ . '/AdminLog.php';

/**
 * Sample offers (docs/trust/TRUST.md): an admin adds a small set to places they pick, to show
 * how offers look in the apps. They are real offers while they run (customers get the money
 * off, and the business pays for it), so they end after SAMPLE_DAYS and can all be removed at once.
 */
class SampleOffers
{
    public const SAMPLE_DAYS = 14;
    public const MAX_PLACES = 20;

    /** The set each picked place gets. */
    public static function set(string $today): array
    {
        $ends = date('Y-m-d', strtotime($today) + self::SAMPLE_DAYS * 86400);
        return [
            // 20% off weekday mornings, 6 to 9, up to ₹100.
            ['kind' => 'percent', 'value' => 20, 'max_off' => 100, 'days' => '1111100', 'start_minute' => 360, 'end_minute' => 540, 'starts_on' => $today, 'ends_on' => $ends],
            // ₹50 off a first visit.
            ['kind' => 'first_visit', 'value' => 50, 'starts_on' => $today, 'ends_on' => $ends],
            // Every 6th game free.
            ['kind' => 'nth_free', 'value' => 6, 'starts_on' => $today, 'ends_on' => $ends],
        ];
    }

    /** POST /admin/sample-offers {court_ids}: adds the set where it is not there yet. */
    public static function add(PDO $db, array $courtIds, array $admin, string $today): array
    {
        $ids = array_values(array_unique(array_map('intval', array_filter($courtIds, fn($v) => ctype_digit((string)$v)))));
        if (!$ids) throw new InvalidArgumentException('Pick at least one place');
        if (count($ids) > self::MAX_PLACES) throw new InvalidArgumentException('Pick up to ' . self::MAX_PLACES . ' places at a time');
        $added = 0;
        $places = [];
        foreach ($ids as $id) {
            $c = $db->prepare('SELECT id, name FROM courts WHERE id = ?');
            $c->execute([$id]);
            $court = $c->fetch(PDO::FETCH_ASSOC);
            if (!$court) continue;
            $has = $db->prepare('SELECT kind FROM offers WHERE court_id = ? AND is_sample = 1 AND active = 1 AND (ends_on IS NULL OR ends_on >= ?)');
            $has->execute([$id, $today]);
            $already = array_flip($has->fetchAll(PDO::FETCH_COLUMN));
            $here = 0;
            foreach (self::set($today) as $offer) {
                if (isset($already[$offer['kind']])) continue;
                try {
                    $o = Offers::create($db, $id, $offer, (int)$admin['id'], $today);
                } catch (InvalidArgumentException $e) {
                    break; // the place already runs as many offers as it may
                }
                $db->prepare('UPDATE offers SET is_sample = 1 WHERE id = ?')->execute([(int)$o['id']]);
                $here++;
            }
            $added += $here;
            $places[] = ['id' => (int)$court['id'], 'name' => $court['name'], 'added' => $here];
        }
        self::log($db, $admin, 'sample_offers.add', ['places' => array_column($places, 'id'), 'added' => $added]);
        return ['added' => $added, 'places' => $places, 'ends_on' => date('Y-m-d', strtotime($today) + self::SAMPLE_DAYS * 86400)];
    }

    /** DELETE /admin/sample-offers: ends every sample offer still running. */
    public static function removeAll(PDO $db, array $admin): array
    {
        $s = $db->prepare('UPDATE offers SET active = 0 WHERE is_sample = 1 AND active = 1');
        $s->execute();
        $n = $s->rowCount();
        self::log($db, $admin, 'sample_offers.remove', ['ended' => $n]);
        return ['ended' => $n];
    }

    /** GET /admin/sample-offers: the places that have sample offers running. */
    public static function running(PDO $db, string $today): array
    {
        $s = $db->prepare('SELECT c.id, c.name, COUNT(*) AS n, MAX(o.ends_on) AS ends_on FROM offers o JOIN courts c ON c.id = o.court_id
            WHERE o.is_sample = 1 AND o.active = 1 AND (o.ends_on IS NULL OR o.ends_on >= ?) GROUP BY c.id, c.name ORDER BY c.name');
        $s->execute([$today]);
        return array_map(fn($r) => ['id' => (int)$r['id'], 'name' => $r['name'], 'offers' => (int)$r['n'], 'ends_on' => $r['ends_on']], $s->fetchAll(PDO::FETCH_ASSOC));
    }

    private static function log(PDO $db, array $admin, string $action, array $detail): void
    {
        try { AdminLog::write($db, $admin, $action, null, null, $detail); } catch (Throwable $e) { /* the log never stops the change */ }
    }
}
