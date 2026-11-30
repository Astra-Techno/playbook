<?php

require_once __DIR__ . '/PassCode.php';

/**
 * QR check-in for court bookings. The pass shows "KOCOURT-CHECKIN:<booking id>:<code>",
 * where code is a random 8-character door code stored on the booking (never derived).
 */
final class BookingCheckIn
{
    public const PREFIX = 'KOCOURT-CHECKIN';

    public static function payload(int $bookingId, string $code): string
    {
        return PassCode::payload(self::PREFIX, $bookingId, $code);
    }

    /** @return array{id:int,code:string}|null */
    public static function parse(string $payload): ?array
    {
        return PassCode::parse(self::PREFIX, $payload);
    }

    public static function matches(?string $stored, string $scanned): bool
    {
        return PassCode::matches($stored, $scanned);
    }

    /** The booker and players added to the squad may show the pass. */
    public static function canShow(int $bookerId, int $userId, bool $isSquadPlayer): bool
    {
        return $bookerId === $userId || $isSquadPlayer;
    }

    /** Existing code, or a new unique one saved on the row. */
    public static function ensureCode(PDO $db, int $bookingId, ?string $current): string
    {
        return PassCode::ensure($db, 'bookings', $bookingId, $current);
    }
}
