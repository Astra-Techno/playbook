<?php

/**
 * Adds the publication columns to courts (schema v43) without changing who sees what today.
 *
 * Order matters and each step is safe to run again:
 *  1. add publication_state with no default, so existing rows read NULL;
 *  2. classify those existing rows as live (their claim status and pause switch
 *     still apply, so listings stay exactly as they were);
 *  3. only then make 'draft' the column default, so any insert that forgets the
 *     column starts private rather than public.
 * New venues are written with an explicit state by Court::create.
 */
final class VenuePublicationSchema
{
    public static function ensure(PDO $db): void
    {
        $driver = $db->getAttribute(PDO::ATTR_DRIVER_NAME);
        $cols = self::columns($db, $driver);
        if (!$cols) return; // no courts table yet
        $add = [
            'accepting_bookings' => 'TINYINT(1) NOT NULL DEFAULT 1',
            'publication_state'  => 'VARCHAR(20) NULL DEFAULT NULL',
            'approved_revision'  => 'INT NULL DEFAULT NULL',
            'published_at'       => 'DATETIME NULL DEFAULT NULL',
            'suspended_at'       => 'DATETIME NULL DEFAULT NULL',
        ];
        foreach ($add as $name => $definition) {
            if (in_array($name, $cols, true)) continue;
            try { $db->exec("ALTER TABLE courts ADD COLUMN $name $definition"); } catch (PDOException $e) {}
        }
        $db->exec("UPDATE courts SET publication_state = 'live' WHERE publication_state IS NULL");
        if ($driver === 'mysql') {
            try { $db->exec("ALTER TABLE courts ALTER COLUMN publication_state SET DEFAULT 'draft'"); } catch (PDOException $e) {}
            try { $db->exec('ALTER TABLE courts ADD INDEX idx_courts_publication (publication_state)'); } catch (PDOException $e) {}
        }
    }

    /** @return string[] */
    private static function columns(PDO $db, string $driver): array
    {
        try {
            if ($driver === 'sqlite') {
                return array_column($db->query('PRAGMA table_info(courts)')->fetchAll(PDO::FETCH_ASSOC), 'name');
            }
            return array_column($db->query('SHOW COLUMNS FROM courts')->fetchAll(PDO::FETCH_ASSOC), 'Field');
        } catch (PDOException $e) {
            return [];
        }
    }
}
