<?php

/** Creates the day-booking tables and columns from the migration file (safe to run again). */
final class DayBookingSchema
{
    public const FILE = '054_day_booking.sql';

    public static function ensure(PDO $db): void
    {
        $sql = preg_replace('/^--.*$/m', '', (string)file_get_contents(__DIR__ . '/../migrations/' . self::FILE));
        foreach (array_filter(array_map('trim', explode(';', $sql))) as $statement) {
            try {
                $db->exec($statement);
            } catch (PDOException $e) {
                // 1060 duplicate column, 1061 duplicate key, 1091 nothing to drop: already applied.
                $code = (int)($e->errorInfo[1] ?? 0);
                if (!in_array($code, [1060, 1061, 1091], true)) throw $e;
            }
        }
    }
}
