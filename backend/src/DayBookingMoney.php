<?php

require_once __DIR__ . '/CommerceSettings.php';

/**
 * Advance, balance and refunds for hall bookings (docs/day-booking/DESIGN.md §5, PR 3).
 * Every amount is integer paise.
 *
 * - The player pays an advance online: advance_percent of the venue price (with its GST),
 *   rounded to ₹100, plus the whole platform fee. The rest is the balance, due
 *   balance_due_days before the first session.
 * - When that day has already come, everything is paid now.
 * - A cancellation refunds a share of what was actually paid online: the advance, and the
 *   balance if it was paid online. A balance paid at the venue is the venue's to refund.
 */
final class DayBookingMoney
{
    public const ROUND_TO = 10000; // ₹100

    /** The advance and balance of one order belong to every booking it made: group "p<payment id>". */
    public static function group(int $paymentId): string
    {
        return 'p' . $paymentId;
    }

    public static function paymentOf(string $group): ?int
    {
        return preg_match('/^p([1-9]\d*)$/', $group, $m) ? (int)$m[1] : null;
    }

    /** Online advance and balance for a venue total, with when the balance is due. */
    public static function split(int $venuePaise, float $advancePercent, int $balanceDueDays, string $firstStart, string $now): array
    {
        $dueAt = date('Y-m-d H:i:s', strtotime($firstStart . ' -' . max(0, $balanceDueDays) . ' days'));
        if ($advancePercent >= 100 || $dueAt <= $now) {
            return ['advance' => $venuePaise, 'balance' => 0, 'balance_due_at' => null];
        }
        $advance = (int)round($venuePaise * max(0, $advancePercent) / 100 / self::ROUND_TO) * self::ROUND_TO;
        $advance = min($venuePaise, max($advance, min($venuePaise, self::ROUND_TO)));
        return ['advance' => $advance, 'balance' => $venuePaise - $advance, 'balance_due_at' => $venuePaise > $advance ? $dueAt : null];
    }

    /**
     * What the player pays now: the advance share of the venue price (its GST in the same
     * share) and the whole platform fee. $full is CommerceSettings::price() of the full venue price.
     */
    public static function charged(array $full, int $advance): array
    {
        $total = (int)$full['venue']['total'];
        $tax = $total > 0 ? (int)round((int)$full['venue']['tax'] * $advance / $total) : 0;
        $venue = ['base' => $advance - $tax, 'tax' => $tax, 'total' => $advance];
        return ['venue' => $venue, 'fee' => $full['fee'], 'total' => $advance + (int)$full['fee']['total']];
    }

    /** A balance payment's price: the amount, with GST in the share the full venue price had it. */
    public static function balancePrice(int $amount, array $full): array
    {
        $total = (int)($full['venue']['total'] ?? 0);
        $tax = $total > 0 ? (int)round((int)$full['venue']['tax'] * $amount / $total) : 0;
        $zero = ['base' => 0, 'tax' => 0, 'total' => 0];
        return ['venue' => ['base' => $amount - $tax, 'tax' => $tax, 'total' => $amount], 'fee' => $zero, 'total' => $amount];
    }

    /**
     * Split $total in proportion to $weights; the last part takes what rounding leaves.
     * @param list<int> $weights
     * @return list<int>
     */
    public static function shares(int $total, array $weights): array
    {
        $sum = array_sum($weights);
        $out = [];
        $given = 0;
        foreach ($weights as $i => $w) {
            $part = $i === count($weights) - 1 ? $total - $given : ($sum > 0 ? intdiv($total * $w, $sum) : 0);
            $out[] = $part;
            $given += $part;
        }
        return $out;
    }

    /**
     * Refund when a hall booking is cancelled.
     * $advanceTerms: the order's commerce snapshot for the sessions still booked (policy + price paid).
     * $balancePaidOnline: paise of the balance paid online (0 if due, waived or paid at the venue).
     * Returns the advance refund (venue, fee), the balance refund and the percentage used.
     */
    public static function refund(array $advanceTerms, int $balancePaidOnline, float $hoursNotice, bool $venueCancelled): array
    {
        $advance = CommerceSettings::refund($advanceTerms, $hoursNotice, $venueCancelled);
        $balance = (int)round($balancePaidOnline * $advance['venue_percent'] / 100);
        return [
            'advance' => ['venue' => $advance['venue'], 'fee' => $advance['fee']],
            'balance' => $balance,
            'percent' => $advance['venue_percent'],
            'total' => $advance['total'] + $balance,
        ];
    }

    /** Terms for several bookings of one order added together (their prices summed). */
    public static function combine(array $snapshots): ?array
    {
        $snapshots = array_values(array_filter($snapshots, fn($s) => is_array($s) && isset($s['price'])));
        if (!$snapshots) return null;
        $sum = ['venue' => ['base' => 0, 'tax' => 0, 'total' => 0], 'fee' => ['base' => 0, 'tax' => 0, 'total' => 0], 'total' => 0];
        foreach ($snapshots as $s) {
            foreach (['venue', 'fee'] as $c) {
                foreach (['base', 'tax', 'total'] as $f) $sum[$c][$f] += (int)($s['price'][$c][$f] ?? 0);
            }
        }
        $sum['total'] = $sum['venue']['total'] + $sum['fee']['total'];
        return ['version' => 1, 'policy' => $snapshots[0]['policy'], 'price' => $sum];
    }
}
