<?php

/** How a walk-in price is recorded. Online bookings leave this empty. */
class CollectionMethod
{
    public const ALLOWED = ['pay_at_venue', 'cash', 'external_upi'];

    /** @return string|false */
    public static function forWalkIn(mixed $value): string|false
    {
        if ($value === null || $value === '') {
            return 'pay_at_venue';
        }
        $value = trim((string)$value);
        return in_array($value, self::ALLOWED, true) ? $value : false;
    }

    /** A player booking may skip online checkout only when asked for and the venue has pay-at-venue on. */
    public static function playerPaysAtVenue(bool $requested, ?array $court): bool
    {
        return $requested && $court !== null && (int)($court['pay_at_venue'] ?? 0) === 1;
    }

    /** A pay-at-venue booking the desk has not collected took no money, so cancelling it refunds nothing. */
    public static function nothingPaid(?string $method): bool
    {
        return $method === 'pay_at_venue';
    }
}
