<?php

require_once __DIR__ . '/TournamentCheckIn.php';

/**
 * A door pass "<PREFIX>:<row id>:<code>" where code is a random 8-character code stored on the row
 * (never derived). Shared by booking passes and membership passes.
 */
final class PassCode
{
    public static function payload(string $prefix, int $id, string $code): string
    {
        return $prefix . ':' . $id . ':' . $code;
    }

    /** @return array{id:int,code:string}|null */
    public static function parse(string $prefix, string $payload): ?array
    {
        $parts = explode(':', trim($payload));
        if (count($parts) !== 3 || $parts[0] !== $prefix || !ctype_digit($parts[1]) || (int)$parts[1] <= 0) {
            return null;
        }
        $code = TournamentCheckIn::codeValue($parts[2]);
        return $code === false ? null : ['id' => (int)$parts[1], 'code' => $code];
    }

    /** Stored code matches the scanned one, in constant time. */
    public static function matches(?string $stored, string $scanned): bool
    {
        return $stored !== null && $stored !== '' && hash_equals($stored, $scanned);
    }

    /**
     * Existing code, or a new unique one saved on the row.
     * $table is a fixed name from our code ('bookings', 'user_subscriptions'), never user input.
     */
    public static function ensure(PDO $db, string $table, int $id, ?string $current): string
    {
        if ($current !== null && $current !== '') {
            return $current;
        }
        $save = $db->prepare("UPDATE $table SET check_in_code = ? WHERE id = ? AND check_in_code IS NULL");
        for ($attempt = 0; $attempt < 5; $attempt++) {
            try {
                $save->execute([TournamentCheckIn::code(), $id]);
            } catch (PDOException $e) {
                continue; // unique collision; draw again
            }
            break;
        }
        // Another request may have set it first; the stored value wins.
        $read = $db->prepare("SELECT check_in_code FROM $table WHERE id = ?");
        $read->execute([$id]);
        $stored = (string)$read->fetchColumn();
        if ($stored === '') {
            throw new RuntimeException('Could not create a check-in code.');
        }
        return $stored;
    }
}
