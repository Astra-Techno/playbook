<?php

/**
 * Rules for moving a confirmed booking to another time (PUT /bookings/:id).
 * A move is a new time for the same paid booking, so it keeps what was paid for:
 * the same length, the venue's opening hours, members-only peak hours and the
 * rented kit.
 */
final class BookingMove
{
    private static function at(string $time): DateTimeImmutable
    {
        return new DateTimeImmutable($time, new DateTimeZone('Asia/Kolkata'));
    }

    public static function lengthSeconds(string $start, string $end): int
    {
        return self::at($end)->getTimestamp() - self::at($start)->getTimestamp();
    }

    /**
     * The price stored on a booking is for its length. A move that changes the length
     * would keep the old price, so it is refused (null when the length is kept).
     */
    public static function lengthProblem(string $oldStart, string $oldEnd, string $newStart, string $newEnd): ?string
    {
        $old = self::lengthSeconds($oldStart, $oldEnd);
        if ($old === self::lengthSeconds($newStart, $newEnd)) return null;
        $minutes = intdiv($old, 60);
        $label = $minutes % 60 === 0 ? intdiv($minutes, 60) . ' hour' . ($minutes === 60 ? '' : 's') : $minutes . ' minutes';
        return "A move keeps the booking's length ($label). To change the length, cancel and book again.";
    }

    public static function shiftSeconds(string $oldStart, string $newStart): int
    {
        return self::at($newStart)->getTimestamp() - self::at($oldStart)->getTimestamp();
    }

    /**
     * Members-only peak hours apply to a player's own booking moved by the player.
     * A walk-in, or a move made by the venue (owner, staff, admin), is the venue's
     * decision, the same as when the venue records a walk-in in peak hours.
     */
    public static function peakCheckApplies(bool $isWalkIn, bool $movedByVenue): bool
    {
        return !$isWalkIn && !$movedByVenue;
    }
}
