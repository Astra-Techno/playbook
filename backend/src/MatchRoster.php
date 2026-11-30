<?php

/** How many extra players a host still needs. The host already has a seat. */
class MatchRoster
{
    public static function spotsLeft(int $playersNeeded, int $participantCount): int
    {
        $needed = max(1, $playersNeeded);
        $others = max(0, $participantCount - 1);
        return max(0, $needed - $others);
    }

    public static function isFull(int $playersNeeded, int $participantCount): bool
    {
        return self::spotsLeft($playersNeeded, $participantCount) === 0;
    }

    /** What the host is told when someone joins their game. */
    public static function joinNotice(string $joiner, string $game, int $playersNeeded, int $participantCount): array
    {
        $left = self::spotsLeft($playersNeeded, $participantCount);
        $name = trim($joiner) === '' ? 'A player' : trim($joiner);
        return [
            'title' => "$name joined your game",
            'body' => trim($game) . ' · ' . ($left === 0 ? 'Your game is full.' : ($left === 1 ? '1 spot left.' : "$left spots left.")),
        ];
    }
}
