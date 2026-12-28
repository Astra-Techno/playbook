<?php

/**
 * What the top of a business page shows, for every kind: the rating with its star bars,
 * the newest written review and how often it was booked in the last 30 days.
 */
class PlaceSummary
{
    public static function of(PDO $db, int $courtId, string $now): array
    {
        $s = $db->prepare('SELECT rating, COUNT(*) AS n FROM reviews WHERE court_id = ? GROUP BY rating');
        $s->execute([$courtId]);
        $stars = [5 => 0, 4 => 0, 3 => 0, 2 => 0, 1 => 0];
        $count = 0;
        $sum = 0;
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) {
            $star = (int)$r['rating'];
            if (!isset($stars[$star])) continue;
            $stars[$star] = (int)$r['n'];
            $count += (int)$r['n'];
            $sum += $star * (int)$r['n'];
        }

        $s = $db->prepare("SELECT r.rating, r.comment, r.created_at, u.name FROM reviews r JOIN users u ON u.id = r.user_id
            WHERE r.court_id = ? AND TRIM(COALESCE(r.comment, '')) <> '' ORDER BY r.created_at DESC, r.id DESC LIMIT 1");
        $s->execute([$courtId]);
        $latest = $s->fetch(PDO::FETCH_ASSOC) ?: null;

        $s = $db->prepare("SELECT COUNT(DISTINCT COALESCE(booking_group, CONCAT('b', id))) FROM bookings
            WHERE court_id = ? AND created_at >= ? AND status <> 'cancelled'");
        $s->execute([$courtId, date('Y-m-d H:i:s', strtotime($now) - 30 * 86400)]);

        return [
            'rating' => $count > 0 ? round($sum / $count, 1) : null,
            'reviews' => $count,
            // Highest first: 5 stars down to 1.
            'stars' => array_values($stars),
            'latest' => $latest ? [
                'name' => self::shortName((string)$latest['name']),
                'rating' => (int)$latest['rating'],
                'comment' => trim((string)$latest['comment']),
                'date' => substr((string)$latest['created_at'], 0, 10),
            ] : null,
            'booked_month' => (int)$s->fetchColumn(),
        ];
    }

    /** "Meena Sundaram" → "Meena S.": a review shows who wrote it without the full name. */
    public static function shortName(string $name): string
    {
        $parts = preg_split('/\s+/u', trim($name)) ?: [];
        $parts = array_values(array_filter($parts, fn($p) => $p !== ''));
        if (!$parts) return 'Customer';
        if (count($parts) === 1) return $parts[0];
        return $parts[0] . ' ' . mb_strtoupper(mb_substr(end($parts), 0, 1)) . '.';
    }
}
