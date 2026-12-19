<?php

/** Creates the onboarding tables on MySQL from the migration files (safe to run again). */
final class OnboardingSchema
{
    public const FILES = [
        '051_onboarding_cases.sql',
        '052_member_import.sql',
        '053_venue_review.sql',
    ];

    public static function ensure(PDO $db): void
    {
        foreach (self::FILES as $file) {
            $sql = preg_replace('/^--.*$/m', '', (string)file_get_contents(__DIR__ . '/../migrations/' . $file));
            foreach (array_filter(array_map('trim', explode(';', $sql))) as $statement) {
                try {
                    $db->exec($statement);
                } catch (PDOException $e) {
                    // 1060 duplicate column, 1061 duplicate key: already applied.
                    $code = (int)($e->errorInfo[1] ?? 0);
                    if (!in_array($code, [1060, 1061, 1091], true)) throw $e;
                }
            }
        }
    }
}
