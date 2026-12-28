<?php

require_once __DIR__ . '/Models/Court.php';
require_once __DIR__ . '/BusinessCategory.php';

/**
 * How a place looks on a ticket: its photo and what kind of place it is ("Marriage & party hall").
 * Read once per place in a request, so a list of tickets costs one query per place.
 */
class PlaceLook
{
    private static array $seen = [];

    /** ['photo' => URL or null, 'kind' => label or null] for the place. */
    public static function of(PDO $db, int $courtId): array
    {
        if ($courtId <= 0) return ['photo' => null, 'kind' => null];
        if (isset(self::$seen[$courtId])) return self::$seen[$courtId];
        $stmt = $db->prepare('SELECT c.category, ' . Court::photoSql('c') . ' AS photo FROM courts c WHERE c.id = ?');
        $stmt->execute([$courtId]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC) ?: [];
        return self::$seen[$courtId] = [
            'photo' => Court::photoUrl($row['photo'] ?? null),
            'kind' => self::kind($row['category'] ?? null),
        ];
    }

    /** The kind's label; a place with no kind is a sports venue. */
    public static function kind(?string $category): ?string
    {
        $key = $category === null || $category === '' ? 'sports' : $category;
        return BusinessCategory::ALL[$key]['label'] ?? null;
    }

    /** For tests: forget what was read. */
    public static function reset(): void
    {
        self::$seen = [];
    }
}
