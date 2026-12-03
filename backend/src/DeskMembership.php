<?php

/** Rules for a membership the venue records at the desk. */
final class DeskMembership
{
    /**
     * The start day as Y-m-d: today when not given, else 30 days back to 90 ahead.
     * Null when the value is not a real date or is out of that range.
     */
    public static function startDate(mixed $value, string $today): ?string
    {
        if ($value === null || $value === '') {
            return $today;
        }
        $day = DateTime::createFromFormat('!Y-m-d', (string)$value);
        if ($day === false || $day->format('Y-m-d') !== (string)$value) {
            return null;
        }
        $from = (new DateTime($today))->modify('-30 days')->format('Y-m-d');
        $to = (new DateTime($today))->modify('+90 days')->format('Y-m-d');
        $start = $day->format('Y-m-d');
        return $start >= $from && $start <= $to ? $start : null;
    }
}
