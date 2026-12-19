<?php

/** Owner view of peak-hour members. Phone numbers stay off this list. */
final class MembershipDirectory
{
    /** @param array<string,mixed> $row */
    public static function row(array $row): array
    {
        return [
            'id' => (int)($row['id'] ?? 0),
            'user_id' => (int)($row['user_id'] ?? 0),
            'user_name' => (string)($row['user_name'] ?? ''),
            'plan_name' => (string)($row['plan_name'] ?? ''),
            'slot_type' => (string)($row['slot_type'] ?? ''),
            'status' => (string)($row['status'] ?? ''),
            'start_date' => $row['start_date'] ?? null,
            'end_date' => $row['end_date'] ?? null,
            // The desk list shows visits and freezes; without these, Frozen and "End the freeze" never appear.
            'frozen_from' => $row['frozen_from'] ?? null,
            'frozen_until' => $row['frozen_until'] ?? null,
            'visits_this_month' => (int)($row['visits_this_month'] ?? 0),
            'last_visit' => $row['last_visit'] ?? null,
            // From a ledger import: a name-only member has no phone (staff can add one), and
            // "still owes" shows as Owes ₹… until the desk collects it.
            'no_phone' => !empty($row['no_phone']),
            'owes' => round(max(0, (int)($row['owes_paise'] ?? 0)) / 100, 2),
            'imported' => ($row['source'] ?? null) === 'import',
        ];
    }
}
