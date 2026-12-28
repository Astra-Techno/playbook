<?php

require_once __DIR__ . '/BusinessCategory.php';

/**
 * The customer Home's banners and collections (migrations/067_home_cards.sql), set from the
 * admin dashboard. Until an admin adds any of a kind, Home shows the built-in ones below.
 */
final class HomeCards
{
    public const PLACES = ['banner', 'collection'];
    /** Card colours: the apps and the website draw each as a gradient of the brand. */
    public const TONES = ['navy', 'blue', 'bronze', 'wine', 'green', 'plum'];
    /** The section pictures a card can show. */
    public const ARTS = ['sports', 'venues', 'events', 'vehicles', 'home', 'repairs', 'beauty', 'health', 'learning', 'everyday', 'pets'];
    public const SECTIONS = ['sports', 'venues', 'events', 'vehicles', 'home', 'repairs', 'beauty', 'health', 'learning', 'everyday', 'pets'];

    private const LIMITS = ['title' => 80, 'title_ta' => 160, 'line' => 120, 'line_ta' => 240, 'badge' => 30, 'badge_ta' => 60, 'cta' => 30, 'cta_ta' => 60];

    /** Shown until an admin adds banners or collections of their own. */
    public const DEFAULTS = [
        'banner' => [
            ['title' => 'Halls with dates still free', 'title_ta' => 'தேதிகள் இன்னும் காலியாக உள்ள மண்டபங்கள்', 'line' => 'See free dates and send one enquiry', 'line_ta' => 'காலியான தேதிகளைப் பார்த்து ஒரே விசாரணை அனுப்புங்கள்', 'badge' => 'WEDDING SEASON', 'badge_ta' => 'திருமண சீசன்', 'cta' => 'See dates', 'cta_ta' => 'தேதிகள்', 'section' => 'venues', 'kind' => null, 'art' => 'venues', 'tone' => 'navy'],
            ['title' => 'Courts free near you', 'title_ta' => 'அருகில் காலியான மைதானங்கள்', 'line' => 'Badminton, turf and cricket nets by the hour', 'line_ta' => 'பேட்மிண்டன், டர்ஃப், கிரிக்கெட் வலை மணி நேரத்திற்கு', 'badge' => 'PLAY TONIGHT', 'badge_ta' => 'இன்று விளையாடுங்கள்', 'cta' => 'See courts', 'cta_ta' => 'மைதானங்கள்', 'section' => 'sports', 'kind' => null, 'art' => 'sports', 'tone' => 'blue'],
            ['title' => 'AC service, plumber, electrician', 'title_ta' => 'ஏசி சர்வீஸ், பிளம்பர், எலக்ட்ரீஷியன்', 'line' => 'They come to you; pay after the work', 'line_ta' => 'அவர்கள் உங்களிடம் வருவார்கள்; வேலைக்குப் பின் பணம்', 'badge' => 'AT YOUR DOOR', 'badge_ta' => 'உங்கள் வீட்டுக்கே', 'cta' => 'Book a visit', 'cta_ta' => 'பதிவு செய்', 'section' => 'home', 'kind' => null, 'art' => 'home', 'tone' => 'bronze'],
        ],
        'collection' => [
            ['title' => 'Wedding season halls', 'title_ta' => 'திருமண சீசன் மண்டபங்கள்', 'section' => 'venues', 'kind' => null, 'art' => 'venues', 'tone' => 'navy'],
            ['title' => 'At your door today', 'title_ta' => 'இன்று உங்கள் வீட்டுக்கே', 'section' => 'home', 'kind' => null, 'art' => 'repairs', 'tone' => 'blue'],
            ['title' => 'Weekend turfs', 'title_ta' => 'வார இறுதி டர்ஃப்கள்', 'section' => 'sports', 'kind' => null, 'art' => 'sports', 'tone' => 'bronze'],
            ['title' => 'Salon and makeup', 'title_ta' => 'சலூன் மற்றும் மேக்கப்', 'section' => 'beauty', 'kind' => null, 'art' => 'beauty', 'tone' => 'wine'],
        ],
    ];

    /** Every card of a kind for the admin page, in order (hidden and out-of-date ones too). */
    public static function all(PDO $db): array
    {
        $rows = $db->query('SELECT * FROM home_cards ORDER BY place, sort_order, id')->fetchAll(PDO::FETCH_ASSOC);
        return array_map([self::class, 'shape'], $rows);
    }

    /**
     * What Home shows on $today: the admin's cards that are on and in date, in order, or the
     * built-in ones for a kind no admin card was ever added for.
     * @return array{banner: list<array>, collection: list<array>}
     */
    public static function live(PDO $db, string $today): array
    {
        $out = ['banner' => [], 'collection' => []];
        $made = ['banner' => false, 'collection' => false];
        foreach ($db->query('SELECT * FROM home_cards ORDER BY sort_order, id')->fetchAll(PDO::FETCH_ASSOC) as $r) {
            $made[$r['place']] = true;
            if (!(int)$r['active']) continue;
            if ($r['starts_on'] !== null && $r['starts_on'] > $today) continue;
            if ($r['ends_on'] !== null && $r['ends_on'] < $today) continue;
            $out[$r['place']][] = self::shape($r);
        }
        foreach (self::PLACES as $place) {
            if ($made[$place]) continue;
            foreach (self::DEFAULTS[$place] as $i => $d) {
                $out[$place][] = self::shape($d + ['id' => null, 'place' => $place, 'sort_order' => $i, 'active' => 1, 'starts_on' => null, 'ends_on' => null]);
            }
        }
        return $out;
    }

    /** Checks an admin's card and returns the columns to store. */
    public static function clean(array $b): array
    {
        $place = (string)($b['place'] ?? '');
        if (!in_array($place, self::PLACES, true)) throw new InvalidArgumentException('Choose banner or collection.');
        $c = ['place' => $place];
        foreach (self::LIMITS as $field => $max) {
            $v = trim((string)($b[$field] ?? ''));
            if (mb_strlen($v) > $max) throw new InvalidArgumentException(ucfirst(str_replace('_ta', ' (Tamil)', $field)) . " can be at most $max letters.");
            $c[$field] = $v === '' ? null : $v;
        }
        if ($c['title'] === null) throw new InvalidArgumentException('Give the card a title.');
        $section = (string)($b['section'] ?? '');
        if (!in_array($section, self::SECTIONS, true)) throw new InvalidArgumentException('Choose which section the card opens.');
        $c['section'] = $section;
        $kind = trim((string)($b['kind'] ?? ''));
        if ($kind !== '' && (!isset(BusinessCategory::ALL[$kind]) || (BusinessCategory::ALL[$kind]['sector'] ?? '') !== $section)) {
            throw new InvalidArgumentException('That kind of business is not in the section chosen.');
        }
        $c['kind'] = $kind === '' ? null : $kind;
        $art = (string)($b['art'] ?? '');
        $c['art'] = in_array($art, self::ARTS, true) ? $art : $section;
        $tone = (string)($b['tone'] ?? 'navy');
        if (!in_array($tone, self::TONES, true)) throw new InvalidArgumentException('Choose one of the card colours.');
        $c['tone'] = $tone;
        $c['sort_order'] = (int)($b['sort_order'] ?? 0);
        $c['active'] = !empty($b['active']) ? 1 : 0;
        foreach (['starts_on', 'ends_on'] as $f) {
            $v = trim((string)($b[$f] ?? ''));
            if ($v !== '' && !preg_match('/^\d{4}-\d{2}-\d{2}$/', $v)) throw new InvalidArgumentException('Dates are written 2027-01-31.');
            $c[$f] = $v === '' ? null : $v;
        }
        if ($c['starts_on'] !== null && $c['ends_on'] !== null && $c['ends_on'] < $c['starts_on']) {
            throw new InvalidArgumentException('The last day is before the first day.');
        }
        return $c;
    }

    public static function create(PDO $db, array $b): array
    {
        $c = self::clean($b);
        $cols = array_keys($c);
        $db->prepare('INSERT INTO home_cards (' . implode(', ', $cols) . ') VALUES (' . implode(', ', array_fill(0, count($cols), '?')) . ')')
            ->execute(array_values($c));
        return self::find($db, (int)$db->lastInsertId());
    }

    public static function update(PDO $db, int $id, array $b): array
    {
        self::find($db, $id);
        $c = self::clean($b);
        $set = implode(', ', array_map(fn($k) => "$k = ?", array_keys($c)));
        $db->prepare("UPDATE home_cards SET $set WHERE id = ?")->execute([...array_values($c), $id]);
        return self::find($db, $id);
    }

    public static function delete(PDO $db, int $id): void
    {
        self::find($db, $id);
        $db->prepare('DELETE FROM home_cards WHERE id = ?')->execute([$id]);
    }

    public static function find(PDO $db, int $id): array
    {
        $s = $db->prepare('SELECT * FROM home_cards WHERE id = ?');
        $s->execute([$id]);
        $r = $s->fetch(PDO::FETCH_ASSOC);
        if (!$r) throw new DomainException('Not found', 404);
        return self::shape($r);
    }

    private static function shape(array $r): array
    {
        $out = ['id' => $r['id'] !== null ? (int)$r['id'] : null, 'place' => $r['place']];
        foreach (array_keys(self::LIMITS) as $f) $out[$f] = $r[$f] ?? null;
        return $out + [
            'section' => $r['section'], 'kind' => $r['kind'] ?? null, 'art' => $r['art'] ?? $r['section'], 'tone' => $r['tone'] ?? 'navy',
            'sort_order' => (int)($r['sort_order'] ?? 0), 'active' => (bool)(int)($r['active'] ?? 1),
            'starts_on' => $r['starts_on'] ?? null, 'ends_on' => $r['ends_on'] ?? null,
        ];
    }
}
