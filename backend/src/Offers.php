<?php

/**
 * A business's own offers (docs/offers/OFFERS.md): % off, ₹ off, every Nth game free (a stamp
 * card) and ₹ off a first visit. The business gives the discount: it comes off the business's
 * price, and KoCourt's fee is worked out on the full price, so KoCourt's fee stays the same.
 * Offers apply to hourly bookings paid online. One offer per booking: the best one, unless the
 * customer picks another or none.
 */
class Offers
{
    public const KINDS = ['percent', 'flat', 'nth_free', 'first_visit'];
    public const AUDIENCES = ['everyone', 'new', 'code'];
    public const MAX_ACTIVE = 10;
    private const DAY_NAMES = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    private const DAY_NAMES_TA = ['திங்கள்', 'செவ்வாய்', 'புதன்', 'வியாழன்', 'வெள்ளி', 'சனி', 'ஞாயிறு'];

    /** The offer a business sends, checked; throws InvalidArgumentException with a message to show. */
    public static function clean(array $b, string $today): array
    {
        $kind = (string)($b['kind'] ?? '');
        if (!in_array($kind, self::KINDS, true)) throw new InvalidArgumentException('Pick what kind of offer');
        $value = $b['value'] ?? null;
        if (!is_numeric($value) || (int)$value != $value) throw new InvalidArgumentException('Enter how much, in whole numbers');
        $value = (int)$value;
        [$lo, $hi, $what] = match ($kind) {
            'percent' => [1, 90, 'Percent off must be 1 to 90'],
            'nth_free' => [2, 20, 'Every Nth game free: N must be 2 to 20'],
            default => [10, 5000, 'Rupees off must be ₹10 to ₹5,000'],
        };
        if ($value < $lo || $value > $hi) throw new InvalidArgumentException($what);
        $maxOff = null;
        if ($kind === 'percent' && isset($b['max_off']) && $b['max_off'] !== '' && $b['max_off'] !== null) {
            if (!is_numeric($b['max_off']) || (int)$b['max_off'] < 10 || (int)$b['max_off'] > 5000) throw new InvalidArgumentException('"Up to" must be ₹10 to ₹5,000');
            $maxOff = (int)$b['max_off'];
        }
        $days = (string)($b['days'] ?? '1111111');
        if (!preg_match('/^[01]{7}$/', $days) || $days === '0000000') throw new InvalidArgumentException('Pick at least one day');
        $start = $b['start_minute'] ?? null;
        $end = $b['end_minute'] ?? null;
        if (($start === null || $start === '') !== ($end === null || $end === '')) throw new InvalidArgumentException('Pick both a start and an end time');
        if ($start !== null && $start !== '') {
            if (!is_numeric($start) || !is_numeric($end) || (int)$start < 0 || (int)$end > 1440 || (int)$start >= (int)$end) throw new InvalidArgumentException('The end time must be after the start time');
            $start = (int)$start; $end = (int)$end;
        } else {
            $start = $end = null;
        }
        $startsOn = (string)($b['starts_on'] ?? '') ?: $today;
        $endsOn = isset($b['ends_on']) && $b['ends_on'] !== '' ? (string)$b['ends_on'] : null;
        foreach ([$startsOn, $endsOn] as $d) {
            if ($d !== null && (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $d) || !strtotime($d))) throw new InvalidArgumentException('Enter dates as YYYY-MM-DD');
        }
        if ($endsOn !== null && ($endsOn < $today || $endsOn < $startsOn)) throw new InvalidArgumentException('The last day must be today or later');
        $audience = (string)($b['audience'] ?? 'everyone');
        if ($kind === 'first_visit') $audience = 'new';
        if (!in_array($audience, self::AUDIENCES, true)) throw new InvalidArgumentException('Pick who gets it');
        $code = null;
        if ($audience === 'code') {
            $code = strtoupper(trim((string)($b['code'] ?? '')));
            if (!preg_match('/^[A-Z0-9]{4,20}$/', $code)) throw new InvalidArgumentException('A code is 4 to 20 letters and numbers');
        }
        return ['kind' => $kind, 'value' => $value, 'max_off' => $maxOff, 'days' => $days, 'start_minute' => $start, 'end_minute' => $end,
            'starts_on' => $startsOn, 'ends_on' => $endsOn, 'audience' => $audience, 'code' => $code];
    }

    public static function create(PDO $db, int $courtId, array $b, int $userId, string $today): array
    {
        $o = self::clean($b, $today);
        $n = $db->prepare('SELECT COUNT(*) FROM offers WHERE court_id = ? AND active = 1 AND (ends_on IS NULL OR ends_on >= ?)');
        $n->execute([$courtId, $today]);
        if ((int)$n->fetchColumn() >= self::MAX_ACTIVE) throw new InvalidArgumentException('A place can run up to ' . self::MAX_ACTIVE . ' offers at once. End one first.');
        if ($o['code'] !== null) {
            $dup = $db->prepare('SELECT 1 FROM offers WHERE court_id = ? AND active = 1 AND code = ? AND (ends_on IS NULL OR ends_on >= ?)');
            $dup->execute([$courtId, $o['code'], $today]);
            if ($dup->fetchColumn()) throw new InvalidArgumentException('Another offer here already uses this code');
        }
        $db->prepare('INSERT INTO offers (court_id, kind, value, max_off, days, start_minute, end_minute, starts_on, ends_on, audience, code, created_by, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)')
            ->execute([$courtId, $o['kind'], $o['value'], $o['max_off'], $o['days'], $o['start_minute'], $o['end_minute'], $o['starts_on'], $o['ends_on'], $o['audience'], $o['code'], $userId, date('Y-m-d H:i:s')]);
        return self::find($db, (int)$db->lastInsertId());
    }

    public static function find(PDO $db, int $id): ?array
    {
        $s = $db->prepare('SELECT * FROM offers WHERE id = ?');
        $s->execute([$id]);
        return $s->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    /** Running now or later: active and not past its last day. */
    public static function live(PDO $db, int $courtId, string $today): array
    {
        $s = $db->prepare('SELECT * FROM offers WHERE court_id = ? AND active = 1 AND (ends_on IS NULL OR ends_on >= ?) ORDER BY id');
        $s->execute([$courtId, $today]);
        return $s->fetchAll(PDO::FETCH_ASSOC);
    }

    /** Every offer of a place for its business: running ones first, then ended ones (the last 20). */
    public static function forBusiness(PDO $db, int $courtId, string $today): array
    {
        $s = $db->prepare('SELECT * FROM offers WHERE court_id = ? ORDER BY (active = 1 AND (ends_on IS NULL OR ends_on >= ?)) DESC, id DESC LIMIT 30');
        $s->execute([$courtId, $today]);
        return array_map(function ($o) use ($db, $today) {
            $running = (int)$o['active'] === 1 && ($o['ends_on'] === null || $o['ends_on'] >= $today);
            return self::view($o) + ['running' => $running, 'code' => $o['code'], 'used' => self::timesUsed($db, (int)$o['id'], (int)$o['court_id'])];
        }, $s->fetchAll(PDO::FETCH_ASSOC));
    }

    /** Paid bookings that used the offer. */
    public static function timesUsed(PDO $db, int $offerId, int $courtId): int
    {
        $s = $db->prepare("SELECT commerce_snapshot FROM payments WHERE status IN ('paid', 'refund_pending') AND type = 'booking' AND commerce_snapshot LIKE ?");
        $s->execute(['%"offer":{"id":' . $offerId . ',%']);
        return count($s->fetchAll(PDO::FETCH_COLUMN));
    }

    public static function end(PDO $db, int $id): void
    {
        $db->prepare('UPDATE offers SET active = 0 WHERE id = ?')->execute([$id]);
    }

    /** What customers see: the title, a line, and a badge, in English and Tamil. */
    public static function view(array $o): array
    {
        $v = (int)$o['value'];
        $rupees = fn(int $r) => '₹' . number_format($r);
        [$title, $titleTa, $badge, $badgeTa] = match ($o['kind']) {
            'percent' => ["$v% off", "$v% தள்ளுபடி", "$v% OFF", "$v% தள்ளுபடி"],
            'flat' => [$rupees($v) . ' off', $rupees($v) . ' தள்ளுபடி', $rupees($v) . ' OFF', $rupees($v) . ' தள்ளுபடி'],
            'nth_free' => [self::ordinal($v) . ' game free', $v . 'வது விளையாட்டு இலவசம்', 'STAMP', 'முத்திரை'],
            default => [$rupees($v) . ' off your first visit', 'முதல் வருகைக்கு ' . $rupees($v) . ' தள்ளுபடி', 'NEW', 'புதியது'],
        };
        [$when, $whenTa] = self::when($o);
        $line = [];
        $lineTa = [];
        if ($when !== '') { $line[] = $when; $lineTa[] = $whenTa; }
        if ($o['kind'] === 'percent' && $o['max_off'] !== null) { $line[] = 'Up to ' . $rupees((int)$o['max_off']); $lineTa[] = 'அதிகபட்சம் ' . $rupees((int)$o['max_off']); }
        if ($o['kind'] === 'nth_free') { $line[] = ($v - 1) . ' games, then one free'; $lineTa[] = ($v - 1) . ' விளையாட்டுகள், பிறகு ஒன்று இலவசம்'; }
        if ($o['audience'] === 'new' && $o['kind'] !== 'first_visit') { $line[] = 'New customers'; $lineTa[] = 'புதிய வாடிக்கையாளர்கள்'; }
        if ($o['audience'] === 'code') { $line[] = 'With a code'; $lineTa[] = 'குறியீட்டுடன்'; }
        if ($o['ends_on'] !== null) {
            $d = date('j M', strtotime($o['ends_on']));
            $line[] = "Till $d"; $lineTa[] = "$d வரை";
        }
        return ['id' => (int)$o['id'], 'court_id' => (int)$o['court_id'], 'kind' => $o['kind'], 'value' => $v, 'sample' => !empty($o['is_sample']),
            'max_off' => $o['max_off'] !== null ? (int)$o['max_off'] : null, 'days' => $o['days'],
            'start_minute' => $o['start_minute'] !== null ? (int)$o['start_minute'] : null, 'end_minute' => $o['end_minute'] !== null ? (int)$o['end_minute'] : null,
            'starts_on' => $o['starts_on'], 'ends_on' => $o['ends_on'], 'audience' => $o['audience'],
            'title' => $title, 'title_ta' => $titleTa, 'badge' => $badge, 'badge_ta' => $badgeTa,
            'line' => implode(' · ', $line), 'line_ta' => implode(' · ', $lineTa), 'funded_by' => 'place'];
    }

    /** "Mon–Fri, 5–8 PM" and its Tamil; empty when the offer runs every day at every hour. */
    public static function when(array $o): array
    {
        $days = (string)$o['days'];
        [$d, $dTa] = match ($days) {
            '1111111' => ['', ''],
            '1111100' => ['Mon–Fri', 'திங்கள்–வெள்ளி'],
            '0000011' => ['Sat–Sun', 'சனி–ஞாயிறு'],
            default => [
                implode(', ', array_values(array_filter(self::DAY_NAMES, fn($i) => $days[$i] === '1', ARRAY_FILTER_USE_KEY))),
                implode(', ', array_values(array_filter(self::DAY_NAMES_TA, fn($i) => $days[$i] === '1', ARRAY_FILTER_USE_KEY))),
            ],
        };
        $t = '';
        if ($o['start_minute'] !== null) $t = self::clock((int)$o['start_minute'], (int)$o['end_minute']);
        $en = trim($d . ($d !== '' && $t !== '' ? ', ' : '') . $t);
        $ta = trim($dTa . ($dTa !== '' && $t !== '' ? ', ' : '') . $t);
        return [$en, $ta];
    }

    /** "5–8 PM", "11 AM–2 PM", "6:30–8 PM". */
    public static function clock(int $start, int $end): string
    {
        $f = function (int $m, bool $suffix) {
            $h = intdiv($m, 60) % 24; $min = $m % 60;
            $h12 = $h % 12 === 0 ? 12 : $h % 12;
            return $h12 . ($min ? sprintf(':%02d', $min) : '') . ($suffix ? ($h < 12 ? ' AM' : ' PM') : '');
        };
        $samePart = (intdiv($start, 60) % 24 < 12) === (intdiv($end, 60) % 24 < 12) && $end < 1440;
        return $f($start, !$samePart) . '–' . $f($end, true);
    }

    public static function ordinal(int $n): string
    {
        $s = in_array($n % 100, [11, 12, 13], true) ? 'th' : (['th', 'st', 'nd', 'rd'][$n % 10] ?? 'th');
        return $n . $s;
    }

    /** True when an hour starting at $start (Y-m-d H:i:s) is in the offer's days, hours and dates. */
    public static function covers(array $o, string $start): bool
    {
        $day = substr($start, 0, 10);
        if ($day < $o['starts_on'] || ($o['ends_on'] !== null && $day > $o['ends_on'])) return false;
        $weekday = (int)date('N', strtotime($day)) - 1;
        if (($o['days'][$weekday] ?? '0') !== '1') return false;
        if ($o['start_minute'] === null) return true;
        $minute = (int)substr($start, 11, 2) * 60 + (int)substr($start, 14, 2);
        return $minute >= (int)$o['start_minute'] && $minute < (int)$o['end_minute'];
    }

    /** Has the customer paid for a booking here before (not counting cancelled ones)? */
    public static function hasBookedHere(PDO $db, int $userId, int $courtId): bool
    {
        $s = $db->prepare("SELECT 1 FROM bookings WHERE user_id = ? AND court_id = ? AND status <> 'cancelled' AND payment_status = 'paid' LIMIT 1");
        $s->execute([$userId, $courtId]);
        return (bool)$s->fetchColumn();
    }

    /** Stamps on the card: paid checkouts here since the offer started (a free one counts too). */
    public static function stamps(PDO $db, array $o, int $userId): int
    {
        $s = $db->prepare("SELECT COUNT(DISTINCT payment_id) FROM bookings WHERE user_id = ? AND court_id = ? AND payment_id IS NOT NULL
            AND status <> 'cancelled' AND payment_status = 'paid' AND created_at >= ?");
        $s->execute([$userId, (int)$o['court_id'], $o['created_at']]);
        return (int)$s->fetchColumn();
    }

    /**
     * The offers for one checkout, and the one applied.
     * $slots: [{start_time, end_time}]; $bases: each slot's price in paise without add-ons.
     * $choice: null or 'auto' for the best one, 'none', or an offer id. $code: what the customer typed.
     * Returns ['list' => [view + eligible, reason, saving], 'applied' => view or null, 'off' => paise, 'code' => null|'applied'|'not_found'].
     */
    public static function forQuote(PDO $db, int $courtId, ?int $userId, array $slots, array $bases, $choice, ?string $code, string $today): array
    {
        $code = $code !== null && trim($code) !== '' ? strtoupper(trim($code)) : null;
        $list = [];
        $codeFound = false;
        $isNew = $userId === null ? true : !self::hasBookedHere($db, $userId, $courtId);
        foreach (self::live($db, $courtId, $today) as $o) {
            if ($o['audience'] === 'code') {
                if ($code === null || $o['code'] !== $code) continue;
                $codeFound = true;
            }
            $view = self::view($o);
            $matching = [];
            foreach ($slots as $i => $slot) if (self::covers($o, (string)$slot['start_time'])) $matching[] = (int)$bases[$i];
            $off = 0;
            $reason = null;
            $progress = null;
            if (!$matching) {
                $reason = $o['start_minute'] !== null || $o['days'] !== '1111111' ? 'Only ' . self::when($o)[0] : 'Not on this date';
                $reasonTa = $o['start_minute'] !== null || $o['days'] !== '1111111' ? self::when($o)[1] . ' மட்டும்' : 'இந்த தேதியில் இல்லை';
            } elseif ($o['audience'] === 'new' && !$isNew) {
                $reason = 'For new customers only'; $reasonTa = 'புதிய வாடிக்கையாளர்களுக்கு மட்டும்';
            } elseif ($o['kind'] === 'nth_free') {
                $n = (int)$o['value'];
                if ($userId === null) { $reason = 'Log in to collect stamps'; $reasonTa = 'முத்திரைகள் சேர்க்க உள்நுழையவும்'; }
                else {
                    $have = self::stamps($db, $o, $userId) % $n;
                    $progress = ['have' => $have, 'need' => $n - 1];
                    if ($have === $n - 1) $off = min($matching);
                    else {
                        $left = $n - 1 - $have;
                        $reason = "You have $have of " . ($n - 1) . " games here. $left more and the next is free.";
                        $reasonTa = "இங்கே " . ($n - 1) . " இல் $have விளையாட்டுகள். இன்னும் $left, அடுத்தது இலவசம்.";
                    }
                }
            } else {
                $sum = array_sum($matching);
                $off = match ($o['kind']) {
                    'percent' => min((int)floor($sum * (int)$o['value'] / 100), $o['max_off'] !== null ? (int)$o['max_off'] * 100 : PHP_INT_MAX),
                    default => min((int)$o['value'] * 100, $sum),
                };
            }
            $list[] = $view + ['eligible' => $off > 0, 'reason' => $reason, 'reason_ta' => $reason !== null ? $reasonTa : null,
                'saving' => $off / 100, 'saving_paise' => $off, 'stamps' => $progress];
        }
        $eligible = array_values(array_filter($list, fn($x) => $x['eligible']));
        $applied = null;
        if ($choice === null || $choice === '' || $choice === 'auto') {
            usort($eligible, fn($a, $b) => $b['saving_paise'] <=> $a['saving_paise'] ?: $a['id'] <=> $b['id']);
            $applied = $eligible[0] ?? null;
            // A code the customer typed wins when it saves anything.
            foreach ($eligible as $x) if ($x['audience'] === 'code') { $applied = $x; break; }
        } elseif ($choice !== 'none') {
            foreach ($eligible as $x) if ($x['id'] === (int)$choice) $applied = $x;
        }
        foreach ($list as &$x) $x['applied'] = $applied !== null && $x['id'] === $applied['id'];
        unset($x);
        usort($list, fn($a, $b) => $b['eligible'] <=> $a['eligible'] ?: $b['saving_paise'] <=> $a['saving_paise'] ?: $a['id'] <=> $b['id']);
        return ['list' => $list, 'applied' => $applied, 'off' => $applied['saving_paise'] ?? 0,
            'code' => $code === null ? null : ($codeFound ? 'applied' : 'not_found')];
    }

    /** Offers a customer may see on the place page (not code-only ones), with their stamp card. */
    public static function forPlace(PDO $db, int $courtId, ?int $userId, string $today): array
    {
        $out = [];
        foreach (self::live($db, $courtId, $today) as $o) {
            if ($o['audience'] === 'code' || $o['starts_on'] > $today) continue;
            $v = self::view($o);
            if ($o['kind'] === 'nth_free' && $userId !== null) {
                $n = (int)$o['value'];
                $v['stamps'] = ['have' => self::stamps($db, $o, $userId) % $n, 'need' => $n - 1];
            }
            $out[] = $v;
        }
        return $out;
    }

    /**
     * The price a slot grid shows with the best automatic offer that needs nothing from the
     * customer (% or ₹ off for everyone), or null. $rupees is the slot's price.
     */
    public static function slotPrice(array $liveOffers, string $start, float $rupees): ?float
    {
        $best = null;
        foreach ($liveOffers as $o) {
            if ($o['audience'] !== 'everyone' || !in_array($o['kind'], ['percent', 'flat'], true) || !self::covers($o, $start)) continue;
            $off = $o['kind'] === 'percent' ? min($rupees * (int)$o['value'] / 100, $o['max_off'] !== null ? (float)$o['max_off'] : INF) : min((float)$o['value'], $rupees);
            $price = round($rupees - floor($off), 2);
            if ($best === null || $price < $best) $best = $price;
        }
        return $best !== null && $best < $rupees ? $best : null;
    }

    /**
     * For a new offer, what the last 30 days say: bookings in its days and hours and about how much
     * would have come off at full use. Null for a first-visit offer (no way to tell who is new).
     */
    public static function estimate(PDO $db, int $courtId, array $b, string $today): ?array
    {
        $o = self::clean($b + ['value' => 1], $today);
        if ($o['kind'] === 'first_visit' || $o['audience'] === 'code') return null;
        $o['starts_on'] = date('Y-m-d', strtotime("$today -30 days"));
        $o['ends_on'] = null;
        $s = $db->prepare("SELECT start_time, total_price FROM bookings WHERE court_id = ? AND status <> 'cancelled' AND start_time >= ? AND start_time < ?");
        $s->execute([$courtId, $o['starts_on'] . ' 00:00:00', $today . ' 00:00:00']);
        $count = 0; $off = 0.0;
        foreach ($s->fetchAll(PDO::FETCH_ASSOC) as $r) {
            if (!self::covers($o, $r['start_time'])) continue;
            $count++;
            $price = (float)$r['total_price'];
            $off += match ($o['kind']) {
                'percent' => min($price * $o['value'] / 100, $o['max_off'] ?? INF),
                'flat' => min((float)$o['value'], $price),
                default => $price / $o['value'],
            };
        }
        return ['bookings' => $count, 'off' => (int)round($off), 'days' => 30];
    }
}
