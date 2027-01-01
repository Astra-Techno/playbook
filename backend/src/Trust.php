<?php

require_once __DIR__ . '/PlaceSummary.php';
require_once __DIR__ . '/CommerceSettings.php';

/**
 * Step 6, trust (docs/trust/TRUST.md):
 *   - why a customer can trust a place: Reservd checked it (and when), its rating comes only
 *     from people who booked, how often it was booked this month, money paid through Reservd;
 *   - what comes back if a booking is cancelled, as steps in time, shown before paying and on
 *     the ticket.
 */
class Trust
{
    /** GET /places/{id}/trust */
    public static function of(PDO $db, int $courtId, string $now): ?array
    {
        $s = $db->prepare('SELECT id, is_verified, verified_at, created_at FROM courts WHERE id = ?');
        $s->execute([$courtId]);
        $c = $s->fetch(PDO::FETCH_ASSOC);
        if (!$c) return null;
        $summary = PlaceSummary::of($db, $courtId, $now);
        $verified = (bool)$c['is_verified'];
        $policy = CommerceSettings::load($db, $courtId);
        return [
            'verified' => $verified,
            // Places checked before the date was kept show no date.
            'verified_on' => $verified && $c['verified_at'] ? substr((string)$c['verified_at'], 0, 10) : null,
            'rating' => $summary['rating'],
            'reviews' => $summary['reviews'],
            'booked_month' => $summary['booked_month'],
            'on_kocourt_since' => substr((string)$c['created_at'], 0, 7),
            'cancellation' => [
                'enabled' => (bool)$policy['cancellation.enabled'],
                'full_hours' => (int)$policy['cancellation.full_hours'],
                'partial_hours' => (int)$policy['cancellation.partial_hours'],
                'partial_percent' => (int)$policy['cancellation.partial_percent'],
                'late_percent' => (int)$policy['cancellation.late_percent'],
            ],
        ];
    }

    /**
     * What comes back, in steps, if the customer cancels: "All back till …", "Half back till …",
     * "Nothing back". $venue and $fee are what was paid, in paise. Steps already past are left
     * out; `now` is what comes back if cancelled at $nowTs.
     *
     * @return array{enabled: bool, steps: list<array{until: ?string, percent: int, paise: int}>, now: array{percent: int, paise: int}}
     */
    public static function steps(array $policy, int $startTs, int $venue, int $fee, int $nowTs): array
    {
        $enabled = (bool)($policy['cancellation.enabled'] ?? true);
        $snapshot = ['policy' => $policy, 'price' => ['venue' => ['total' => $venue], 'fee' => ['total' => $fee]]];
        $back = fn(float $hours) => CommerceSettings::refund($snapshot, $hours, false);
        $tiers = [
            [(int)$policy['cancellation.full_hours'], 100],
            [(int)$policy['cancellation.partial_hours'], (int)$policy['cancellation.partial_percent']],
        ];
        $steps = [];
        if ($enabled) {
            foreach ($tiers as [$hours, $percent]) {
                $until = $startTs - $hours * 3600;
                if ($until <= $nowTs) continue;
                // A tier that pays the same as the one before it adds nothing to the line.
                $paise = $back($hours)['total'];
                if ($steps && end($steps)['paise'] === $paise) { $steps[count($steps) - 1]['until'] = date('Y-m-d H:i', $until); continue; }
                $steps[] = ['until' => date('Y-m-d H:i', $until), 'percent' => $percent, 'paise' => $paise];
            }
            $late = $back(0)['total'];
            if (!$steps || end($steps)['paise'] !== $late) $steps[] = ['until' => null, 'percent' => (int)$policy['cancellation.late_percent'], 'paise' => $late];
            else $steps[count($steps) - 1]['until'] = null;
        }
        $nowBack = $enabled && $startTs > $nowTs ? $back(($startTs - $nowTs) / 3600) : ['total' => 0, 'venue_percent' => 0];
        return ['enabled' => $enabled, 'steps' => $steps, 'now' => ['percent' => (int)$nowBack['venue_percent'], 'paise' => (int)$nowBack['total']]];
    }

    /** The steps for a paid booking, from the terms it was paid under; null when nothing was paid online. */
    public static function forBooking(array $b, int $nowTs): ?array
    {
        $snapshot = json_decode((string)($b['commerce_snapshot'] ?? ''), true);
        if (!is_array($snapshot) || !isset($snapshot['policy'], $snapshot['price'])) return null;
        if (($b['status'] ?? '') === 'cancelled') return null;
        $start = (new DateTimeImmutable((string)$b['start_time'], new DateTimeZone('Asia/Kolkata')))->getTimestamp();
        // Each booking row keeps its own share of the order (CommerceCheckout's per-slot snapshot).
        $price = $snapshot['price'];
        return self::steps($snapshot['policy'], $start, (int)$price['venue']['total'], (int)$price['fee']['total'], $nowTs);
    }
}
