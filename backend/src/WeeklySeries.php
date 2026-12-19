<?php

/**
 * The dates of a weekly series (POST /bookings/recurring) and how its result is told.
 * Every requested date ends up either booked or skipped with a reason.
 */
final class WeeklySeries
{
    public const MAX_WEEKS = 12;

    public const REASONS = [
        'taken' => 'already booked or blocked',
        'closed' => 'outside opening hours',
        'members_only' => 'members-only peak hours',
        'not_saved' => 'could not be saved',
    ];

    /**
     * One slot per matching weekday from the first date up to $lastDate (at most 12 weeks).
     * Each slot keeps the first slot's length, so 11 PM to midnight ends at the next day's midnight.
     *
     * @param list<int> $weekdays 0 = Sunday .. 6 = Saturday
     * @return list<array{start:string,end:string,date:string}>
     */
    public static function slots(string $start, string $end, array $weekdays, string $lastDate): array
    {
        $zone = new DateTimeZone('Asia/Kolkata');
        $first = DateTimeImmutable::createFromFormat('!Y-m-d H:i:s', $start, $zone);
        $firstEnd = DateTimeImmutable::createFromFormat('!Y-m-d H:i:s', $end, $zone);
        $limit = DateTimeImmutable::createFromFormat('!Y-m-d H:i:s', $lastDate . ' 23:59:59', $zone);
        if (!$first || !$firstEnd || !$limit || $first->format('Y-m-d H:i:s') !== $start || $firstEnd->format('Y-m-d H:i:s') !== $end) {
            throw new InvalidArgumentException('Provide start and end as YYYY-MM-DD HH:MM:SS and the last date as YYYY-MM-DD.');
        }
        $length = $firstEnd->getTimestamp() - $first->getTimestamp();
        if ($length <= 0 || $length > 86400) {
            throw new InvalidArgumentException('The end must be after the start, within 24 hours.');
        }
        $max = $first->modify('+' . self::MAX_WEEKS . ' weeks');
        if ($limit > $max) $limit = $max;
        $days = array_map('intval', $weekdays);
        $slots = [];
        for ($day = $first; $day <= $limit; $day = $day->modify('+1 day')) {
            if (!in_array((int)$day->format('w'), $days, true)) continue;
            $slots[] = [
                'date' => $day->format('Y-m-d'),
                'start' => $day->format('Y-m-d H:i:s'),
                'end' => $day->modify("+$length seconds")->format('Y-m-d H:i:s'),
            ];
        }
        return $slots;
    }

    /** "2 already booked or blocked, 1 outside opening hours" */
    public static function reasonSummary(array $skipped): string
    {
        $counts = [];
        foreach ($skipped as $row) $counts[$row['reason']] = ($counts[$row['reason']] ?? 0) + 1;
        $parts = [];
        foreach (self::REASONS as $reason => $label) {
            if (!empty($counts[$reason])) $parts[] = $counts[$reason] . ' ' . $label;
        }
        return implode(', ', $parts);
    }

    /** @return array{http:int, json:array<string,mixed>} */
    public static function result(array $bookedIds, array $skipped): array
    {
        $dates = array_column($skipped, 'date');
        if (!$bookedIds) {
            $why = $skipped ? ' ' . count($skipped) . ' date(s) skipped: ' . self::reasonSummary($skipped) . '.' : ' No dates matched the chosen weekdays.';
            return ['http' => 409, 'json' => ['bookings' => [], 'skipped' => $dates, 'skipped_details' => $skipped, 'message' => 'No bookings were created.' . $why]];
        }
        $message = count($bookedIds) . ' booking(s) created' . ($skipped ? ', ' . count($skipped) . ' date(s) skipped (' . self::reasonSummary($skipped) . ')' : '');
        return ['http' => 201, 'json' => ['bookings' => $bookedIds, 'skipped' => $dates, 'skipped_details' => $skipped, 'message' => $message]];
    }
}
