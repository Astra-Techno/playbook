<?php

require_once __DIR__ . '/ScheduleRules.php';
require_once __DIR__ . '/PeakAccess.php';

/**
 * One venue's day for "pick the time, then the court": every bookable hour of every
 * space with its price. Pure; the caller supplies the availability check, so the board
 * can never disagree with what checkout accepts.
 */
final class DayBoard
{
    /**
     * @param array         $court  courts.* row
     * @param list<array>   $spaces sub_courts.* rows; empty when the venue is one court
     * @param list<array>   $rules  pricing_rules rows of the venue
     * @param callable(string,string,?int):bool $free is this space free from start to end
     * @param null|callable(string,string,int):int $booked confirmed bookings in a shared space, for "3 left"
     * @return array{hours: list<int>, spaces: list<array>}
     */
    public static function build(array $court, array $spaces, array $rules, string $date, callable $free, ?callable $booked = null): array
    {
        $open = substr((string)($court['open_time'] ?? '06:00:00'), 0, 8);
        $close = substr((string)($court['close_time'] ?? '22:00:00'), 0, 8);
        $next = date('Y-m-d', strtotime($date . ' +1 day'));
        $windows = [];
        for ($h = 0; $h < 24; $h++) {
            $start = sprintf('%s %02d:00:00', $date, $h);
            $end = $h === 23 ? "$next 00:00:00" : sprintf('%s %02d:00:00', $date, $h + 1);
            if (ScheduleRules::windowInsideHours($open, $close, $start, $end)) $windows[$h] = [$start, $end];
        }

        $dayType = ScheduleRules::dayType($date);
        $out = [];
        foreach ($spaces ?: [null] as $space) {
            $id = $space === null ? null : (int)$space['id'];
            $base = ScheduleRules::baseRate((float)($court['hourly_rate'] ?? 0), $space['hourly_rate'] ?? null);
            $split = ScheduleRules::splitRules($rules, $id);
            $places = $booked !== null && ($space['booking_mode'] ?? '') === 'shared' ? max(1, (int)($space['capacity'] ?? 1)) : null;
            $membersAtPeak = PeakAccess::peakMembersOnlyApplies($court, $space);
            $slots = [];
            foreach ($windows as $h => [$start, $end]) {
                $peak = PeakAccess::getPeakType($start, $court);
                $isFree = (bool)$free($start, $end, $id);
                $slots[] = [
                    'hour' => $h,
                    'free' => $isFree,
                    'price' => ScheduleRules::hourlyRate($split['facility'], $split['venue'], $base, $h, $dayType, $date)['effective_price'],
                    // Which membership opens this hour, or null when anyone may book it.
                    'members' => $membersAtPeak ? $peak : null,
                    // Places left in a shared space; null for a court one group takes whole.
                    // A free hour never says 0: a payment being made right now is not counted here.
                    'left' => $places === null ? null : ($isFree ? max(1, $places - $booked($start, $end, $id)) : 0),
                ];
            }
            $out[] = ['id' => $id, 'name' => $space['name'] ?? null, 'slots' => $slots];
        }
        return ['hours' => array_keys($windows), 'spaces' => $out];
    }
}
