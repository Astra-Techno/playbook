<?php

require_once __DIR__ . '/Appointment.php';
require_once __DIR__ . '/Visit.php';
require_once __DIR__ . '/ServiceBooking.php';

/**
 * Booking assistant: a sentence such as "haircut and shave tomorrow evening" or "catering for 200 on
 * 27 Jan, wedding" becomes a booking ready to confirm at one place (docs: voice and AI booking).
 *
 * read() only understands the words: date, part of the day, clock time, "as soon as possible", guests,
 * the function and meals, and which of the place's own services were named. It is plain rules, free and
 * instant, in English and Tamil; an AI model can later stand in for read() without changing the rest.
 *
 * forPlace() then asks the place's real calendar, so a time it offers is always free at that moment.
 * Nothing is booked here: the customer still taps Book, Send enquiry or Pay.
 */
class BookingAssist
{
    public const MAX_TEXT = 300;
    /** Days looked through for a free time when the customer names no date. */
    public const LOOK_AHEAD_DAYS = 7;

    /** Parts of the day as [from, to) clock times. */
    public const PARTS = [
        'morning' => ['06:00', '12:00'],
        'afternoon' => ['12:00', '16:00'],
        'evening' => ['16:00', '20:00'],
        'night' => ['19:00', '24:00'],
    ];

    /** The functions the apps plan around (same keys as the apps' function chips). */
    private const FUNCTIONS = [
        'Reception' => ['reception', 'வரவேற்பு', 'ரிசப்ஷன்'],
        'Engagement' => ['engagement', 'nichayathartham', 'nichayathaartham', 'நிச்சயதார்த்தம்', 'நிச்சயம்'],
        'Wedding' => ['wedding', 'marriage', 'kalyanam', 'muhurtham', 'திருமணம்', 'கல்யாணம்', 'முகூர்த்தம்'],
        'Housewarming' => ['housewarming', 'house warming', 'grihapravesam', 'griha pravesam', 'கிரகப்பிரவேசம்', 'புதுமனை'],
        'Birthday' => ['birthday', 'bday', 'பிறந்தநாள்', 'பிறந்த நாள்'],
        'Naming ceremony' => ['naming', 'cradle ceremony', 'பெயர் சூட்டு', 'தொட்டில்'],
        'Puberty function' => ['puberty', 'manjal neerattu', 'மஞ்சள் நீராட்டு', 'சடங்கு'],
        'Party' => ['party', 'get together', 'get-together', 'பார்ட்டி', 'விருந்து'],
        'Meeting' => ['meeting', 'conference', 'seminar', 'கூட்டம்', 'மீட்டிங்'],
    ];

    private const MEALS = [
        'breakfast' => ['breakfast', 'tiffin', 'காலை உணவு', 'காலை சாப்பாடு', 'டிபன்'],
        'lunch' => ['lunch', 'மதிய உணவு', 'மதிய சாப்பாடு', 'மதியம் சாப்பாடு'],
        'dinner' => ['dinner', 'supper', 'இரவு உணவு', 'இரவு சாப்பாடு', 'ராத்திரி சாப்பாடு'],
    ];

    private const PART_WORDS = [
        'morning' => ['morning', 'காலை', 'காலையில்'],
        'afternoon' => ['afternoon', 'noon', 'மதியம்', 'மதியத்துக்கு'],
        'evening' => ['evening', 'மாலை', 'சாயங்காலம்', 'சாயந்திரம்'],
        'night' => ['night', 'tonight', 'இரவு', 'ராத்திரி', 'நைட்'],
    ];

    private const ASAP = ['asap', 'as soon as possible', 'right now', 'urgent', 'soonest', 'earliest', 'immediately',
        'இப்போ', 'இப்போது', 'உடனே', 'சீக்கிரம்', 'அவசரம்'];

    /** Other words customers use for common menu items (the key is found inside the menu item's name). */
    private const SERVICE_WORDS = [
        'haircut' => ['hair cut', 'haircut', 'cutting', 'trim', 'முடி வெட்ட', 'முடிவெட்ட', 'கட்டிங்'],
        'hair cut' => ['hair cut', 'haircut', 'cutting', 'trim', 'முடி வெட்ட', 'முடிவெட்ட', 'கட்டிங்'],
        'shave' => ['shave', 'shaving', 'ஷேவ்', 'ஷேவிங்', 'சவரம்'],
        'beard' => ['beard', 'தாடி'],
        'facial' => ['facial', 'ஃபேஷியல்', 'பேஷியல்'],
        'colour' => ['hair colour', 'hair color', 'colouring', 'coloring', 'dye', 'டை'],
        'color' => ['hair colour', 'hair color', 'colouring', 'coloring', 'dye', 'டை'],
        'wash' => ['wash', 'washing', 'வாஷ்', 'கழுவ'],
        'service' => ['service', 'servicing', 'சர்வீஸ்'],
        'oil' => ['oil change', 'ஆயில்'],
        'cleaning' => ['cleaning', 'clean', 'சுத்தம்'],
    ];

    private const WEEKDAYS = [
        0 => ['sunday', 'sun', 'ஞாயிறு', 'ஞாயிற்றுக்கிழமை'],
        1 => ['monday', 'mon', 'திங்கள்', 'திங்கட்கிழமை'],
        2 => ['tuesday', 'tue', 'tues', 'செவ்வாய்', 'செவ்வாய்க்கிழமை'],
        3 => ['wednesday', 'wed', 'புதன்', 'புதன்கிழமை'],
        4 => ['thursday', 'thu', 'thur', 'thurs', 'வியாழன்', 'வியாழக்கிழமை'],
        5 => ['friday', 'fri', 'வெள்ளி', 'வெள்ளிக்கிழமை'],
        6 => ['saturday', 'sat', 'சனி', 'சனிக்கிழமை'],
    ];

    private const MONTHS = [
        1 => ['january', 'jan', 'ஜனவரி'], 2 => ['february', 'feb', 'பிப்ரவரி'], 3 => ['march', 'mar', 'மார்ச்'],
        4 => ['april', 'apr', 'ஏப்ரல்'], 5 => ['may', 'மே'], 6 => ['june', 'jun', 'ஜூன்'], 7 => ['july', 'jul', 'ஜூலை'],
        8 => ['august', 'aug', 'ஆகஸ்ட்'], 9 => ['september', 'sep', 'sept', 'செப்டம்பர்'], 10 => ['october', 'oct', 'அக்டோபர்'],
        11 => ['november', 'nov', 'நவம்பர்'], 12 => ['december', 'dec', 'டிசம்பர்'],
    ];

    /** Requests allowed from one visitor in a window (docs: rate-limit requests). */
    public const LIMIT = 30;
    public const WINDOW_SECONDS = 600;

    /**
     * Whether one more request from this visitor fits the limit; counts it when it does. Only a hash of the
     * visitor's address is kept, in a small file in $dir (the server's temp folder), never the address itself.
     */
    public static function allow(string $visitor, int $now, ?string $dir = null): bool
    {
        $dir ??= sys_get_temp_dir() . '/kocourt-assist';
        if (!is_dir($dir) && !@mkdir($dir, 0700, true) && !is_dir($dir)) return true; // no place to count: do not block customers
        $file = $dir . '/' . hash('sha256', 'assist|' . $visitor);
        $fh = @fopen($file, 'c+');
        if (!$fh) return true;
        try {
            flock($fh, LOCK_EX);
            $hits = array_filter(array_map('intval', explode(',', (string)stream_get_contents($fh))), fn($t) => $t > $now - self::WINDOW_SECONDS);
            if (count($hits) >= self::LIMIT) return false;
            $hits[] = $now;
            ftruncate($fh, 0);
            rewind($fh);
            fwrite($fh, implode(',', $hits));
            return true;
        } finally {
            flock($fh, LOCK_UN);
            fclose($fh);
        }
    }

    /**
     * What the words say. $menu is the place's active services ([id, name]); $now is 'Y-m-d H:i:s'.
     * Returns date (Y-m-d or null), part, time (HH:MM or null), asap, guests, function, meals and services (ids).
     */
    public static function read(string $text, array $menu, string $now): array
    {
        $t = self::norm($text);
        $today = substr($now, 0, 10);
        $meals = [];
        foreach (self::MEALS as $meal => $words) if (self::has($t, $words)) $meals[] = $meal;
        $part = null;
        // A meal names its own part of the day; "காலை உணவு" must not also read as the morning word alone.
        $noMeals = self::without($t, array_merge(...array_values(self::MEALS)));
        foreach (self::PART_WORDS as $p => $words) if (self::has($noMeals, $words)) { $part = $p; break; }
        $function = null;
        foreach (self::FUNCTIONS as $name => $words) if (self::has($t, $words)) { $function = $name; break; }
        return [
            'date' => self::date($t, $today),
            'part' => $part,
            'time' => self::clock($t, $part),
            'asap' => self::has($t, self::ASAP) || (bool)preg_match('/(^|\s)now(\s|$)/u', $t),
            'guests' => self::guests($t),
            'function' => $function,
            'meals' => $meals,
            'services' => self::services($t, $menu),
        ];
    }

    /**
     * POST /places/:id/assist {text}: what was understood, and the booking to show already filled in,
     * from the place's real free times. 'missing' lists what the customer still has to pick.
     */
    public static function forPlace(PDO $db, int $placeId, string $text, string $now): array
    {
        $text = trim($text);
        if ($text === '') throw new InvalidArgumentException('Tell us what you need');
        if (mb_strlen($text) > self::MAX_TEXT) throw new InvalidArgumentException('Please keep it short');
        $stmt = $db->prepare('SELECT c.*, p.closed_days, p.details, p.token_setup, p.service_area_km FROM courts c JOIN booking_profiles p ON p.court_id = c.id WHERE c.id = ?');
        $stmt->execute([$placeId]);
        $court = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$court || !VenuePublicationPolicy::visible($court)) throw new DomainException('Place not found', 404);
        $category = $court['category'] ?? null;
        $kind = Appointment::isAppointment($category) ? 'appointment' : (Visit::isVisit($category) ? 'visit' : (ServiceBooking::isService($category) ? 'service' : 'other'));
        $menu = in_array($kind, ['appointment', 'visit'], true) ? Appointment::menu($db, $placeId) : [];
        $read = self::read($text, $menu, $now);
        $out = ['kind' => $kind, 'read' => $read, 'prefill' => [], 'missing' => []];

        if ($kind === 'service') {
            $meals = $read['meals'] ?: self::mealsOfPart($read['part']);
            $out['prefill'] = array_filter(['function' => $read['function'], 'date' => self::ahead($read['date'], $now), 'meals' => $meals, 'guests' => $read['guests']],
                fn($v) => $v !== null && $v !== []);
            if (!isset($out['prefill']['date'])) $out['missing'][] = 'date';
            return $out;
        }
        if ($kind === 'other') {
            $out['prefill'] = array_filter(['date' => self::ahead($read['date'], $now), 'time' => $read['time']], fn($v) => $v !== null);
            return $out;
        }

        // Salons, garages, clinics and home services: the services, then the first fitting free time.
        $ids = $read['services'];
        if (!$ids && count($menu) === 1) $ids = [$menu[0]['id']];
        $out['prefill']['services'] = $ids;
        if (!$ids) {
            $out['missing'][] = 'services';
            if (($d = self::ahead($read['date'], $now)) !== null) $out['prefill']['date'] = $d;
            return $out;
        }
        $days = $read['date'] !== null ? [$read['date']] : self::nextDays(substr($now, 0, 10), self::LOOK_AHEAD_DAYS);
        foreach ($days as $date) {
            try {
                $reply = $kind === 'visit' ? Visit::slots($db, $court, $date, $ids, $now) : Appointment::slots($db, $court, $date, $ids, $now);
            } catch (InvalidArgumentException) {
                continue;
            }
            if (($reply['closed'] ?? null) === 'tokens') {
                $out['prefill']['date'] = $date;
                $out['missing'][] = 'session';
                return $out;
            }
            if ($kind === 'visit' && $read['asap'] && !empty($reply['urgent'])) {
                $out['prefill'] += ['date' => $date, 'window' => 'urgent'];
                return $out;
            }
            $free = $kind === 'visit'
                ? array_values(array_map(fn($w) => $w['from'], array_filter($reply['windows'] ?? [], fn($w) => !empty($w['free']))))
                : array_values(array_map(fn($x) => $x['time'], array_filter($reply['times'] ?? [], fn($x) => !empty($x['free']))));
            $pick = self::pickTime($free, $read['time'], $read['part']);
            if ($pick !== null) {
                $out['prefill'] += ['date' => $date, $kind === 'visit' ? 'window' : 'time' => $pick];
                return $out;
            }
        }
        // Nothing fits: keep the day they named, so the usual picker shows its free times.
        if ($read['date'] !== null) $out['prefill']['date'] = $read['date'];
        $out['missing'][] = 'time';
        return $out;
    }

    /**
     * The free time that fits best: the asked clock time, else the next free one after it in the same part
     * of the day; a part alone takes its first free time; nothing said takes the first free time.
     */
    public static function pickTime(array $free, ?string $time, ?string $part): ?string
    {
        sort($free);
        [$from, $to] = $part ? self::PARTS[$part] : ['00:00', '24:00'];
        if ($time !== null) {
            if (in_array($time, $free, true)) return $time;
            // Half an hour either way of the asked time, the later first.
            foreach ($free as $f) if ($f > $time && Appointment::minutesOf($f) - Appointment::minutesOf($time) <= 30) return $f;
            foreach (array_reverse($free) as $f) if ($f < $time && Appointment::minutesOf($time) - Appointment::minutesOf($f) <= 30) return $f;
            return null;
        }
        foreach ($free as $f) if ($f >= $from && $f < $to) return $f;
        return null;
    }

    public static function mealsOfPart(?string $part): array
    {
        return match ($part) { 'morning' => ['breakfast'], 'afternoon' => ['lunch'], 'evening', 'night' => ['dinner'], default => [] };
    }

    // ── Reading the words ────────────────────────────────────────────────

    private static function norm(string $text): string
    {
        $t = mb_strtolower($text, 'UTF-8');
        $t = preg_replace('/[,;!?()\[\]"“”]+/u', ' ', $t);
        return trim(preg_replace('/\s+/u', ' ', $t));
    }

    /** Whether any of the words or phrases appears as a whole word (Tamil words may carry an ending). */
    private static function has(string $t, array $words): bool
    {
        foreach ($words as $w) if (self::at($t, $w) !== null) return true;
        return false;
    }

    private static function at(string $t, string $w): ?int
    {
        $tamil = (bool)preg_match('/\p{Tamil}/u', $w);
        // English words end at a word boundary; a Tamil word may go on with a case ending (நாளைக்கு).
        $re = '/(^|[^\p{L}\p{M}\d])' . preg_quote($w, '/') . ($tamil ? '' : '(?![\p{L}\p{M}\d])') . '/u';
        return preg_match($re, $t, $m, PREG_OFFSET_CAPTURE) ? $m[0][1] : null;
    }

    private static function without(string $t, array $words): string
    {
        foreach ($words as $w) $t = str_replace($w, ' ', $t);
        return $t;
    }

    private static function date(string $t, string $today): ?string
    {
        $day = fn(int $n) => date('Y-m-d', strtotime("$today +$n days"));
        if (self::has($t, ['day after tomorrow', 'நாளை மறுநாள்', 'நாளைமறுநாள்', 'நாளன்னைக்கு'])) return $day(2);
        if (self::has($t, ['tomorrow', 'tmrw', 'tmr', 'நாளை', 'நாளைக்கு'])) return $day(1);
        if (self::has($t, ['today', 'tonight', 'இன்று', 'இன்னைக்கு', 'இன்றைக்கு'])) return $today;
        // 27 jan, 27th january, jan 27, 27 ஜனவரி
        foreach (self::MONTHS as $m => $names) {
            foreach ($names as $name) {
                $n = preg_quote($name, '/');
                if (preg_match('/(?<![\d])(\d{1,2})(?:st|nd|rd|th)?\s*(?:of\s+)?' . $n . '(?![a-z])/u', $t, $x)
                    || preg_match('/(?<![a-z])' . $n . '\s*(\d{1,2})(?:st|nd|rd|th)?(?![\d])/u', $t, $x)) {
                    return self::onOrAfter((int)$x[1], $m, $today);
                }
            }
        }
        // 27/1, 27-01, 27.1 (day first, as written in India)
        if (preg_match('/(?<![\d:])(\d{1,2})[\/\-.](\d{1,2})(?:[\/\-.](\d{2,4}))?(?![\d:])/u', $t, $x)) {
            $year = isset($x[3]) ? (int)(strlen($x[3]) === 2 ? '20' . $x[3] : $x[3]) : null;
            $found = $year !== null
                ? (checkdate((int)$x[2], (int)$x[1], $year) ? sprintf('%04d-%02d-%02d', $year, $x[2], $x[1]) : null)
                : self::onOrAfter((int)$x[1], (int)$x[2], $today);
            // "5.30" is a clock time, not a date: only a real day and month counts.
            if ($found !== null) return $found;
        }
        // saturday / next saturday / சனிக்கிழமை
        foreach (self::WEEKDAYS as $w => $names) {
            foreach ($names as $name) {
                $at = self::at($t, $name);
                if ($at === null) continue;
                $next = (bool)preg_match('/next\s+$/u', mb_substr($t, 0, $at + 1));
                $gap = ($w - (int)date('w', strtotime($today)) + 7) % 7;
                if ($gap === 0 && $next) $gap = 7;
                return $day($gap);
            }
        }
        return null;
    }

    /** That day and month this year, or next year once it has passed. */
    private static function onOrAfter(int $d, int $m, string $today): ?string
    {
        $y = (int)substr($today, 0, 4);
        if (!checkdate($m, $d, $y)) return checkdate($m, $d, $y + 1) ? sprintf('%04d-%02d-%02d', $y + 1, $m, $d) : null;
        $date = sprintf('%04d-%02d-%02d', $y, $m, $d);
        return $date < $today ? sprintf('%04d-%02d-%02d', $y + 1, $m, $d) : $date;
    }

    private static function clock(string $t, ?string $part): ?string
    {
        // 5 pm, 5:30pm, 5.30 p.m.
        if (preg_match('/(?<![\d:.])(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm|a\.m\.?|p\.m\.?)(?![a-z])/u', $t, $x)) {
            $h = (int)$x[1] % 12 + (str_starts_with($x[3], 'p') ? 12 : 0);
            return $h <= 23 && (int)($x[2] ?? 0) < 60 ? sprintf('%02d:%02d', $h, (int)($x[2] ?? 0)) : null;
        }
        // 17:30
        if (preg_match('/(?<![\d\/\-.])([01]?\d|2[0-3]):([0-5]\d)(?![\d\/\-])/u', $t, $x)) return sprintf('%02d:%02d', $x[1], $x[2]);
        // at 5 (with evening), 5 மணி, 5 o'clock
        if (preg_match('/(?:at\s+)(\d{1,2})(?![\d:\/\-.])|(\d{1,2})\s*(?:மணி|மணிக்கு|o\'?clock)/u', $t, $x)) {
            $h = (int)(($x[1] ?? '') !== '' ? $x[1] : ($x[2] ?? 0));
            if ($h < 1 || $h > 23) return null;
            if ($h < 12 && in_array($part, ['afternoon', 'evening', 'night'], true) && !($part === 'afternoon' && $h === 12)) $h += 12;
            elseif ($h < 7 && $part === null) $h += 12; // "at 5" with no part: 5 in the evening, not at dawn
            return sprintf('%02d:00', $h);
        }
        return null;
    }

    private static function guests(string $t): ?int
    {
        // "for 27 jan" is a date, not 27 guests.
        $months = implode('|', array_map(fn($n) => preg_quote($n, '/'), array_merge(...array_values(self::MONTHS))));
        $t = preg_replace('/\d{1,2}(?:st|nd|rd|th)?\s*(?:of\s+)?(?:' . $months . ')(?![a-z])/u', ' ', $t);
        if (preg_match('/(\d{1,5})\s*(?:people|persons|person|guests|guest|pax|members|heads|plates|nos|பேர்|பேருக்கு|நபர்|நபர்களுக்கு)/u', $t, $x)
            || preg_match('/for\s+(\d{2,5})(?!\s*(?:am|pm|a\.m|p\.m|:|\d|\/|-|st|nd|rd|th|days?|hours?|hrs?|mins?))/u', $t, $x)) {
            $n = (int)$x[1];
            return $n > 0 && $n <= 20000 ? $n : null;
        }
        return null;
    }

    /** The menu items named: by their own name, all its longer words, or a common other word for it. */
    private static function services(string $t, array $menu): array
    {
        $ids = [];
        foreach ($menu as $m) {
            $name = self::norm((string)($m['name'] ?? ''));
            if ($name === '' || !isset($m['id'])) continue;
            $hit = self::at($t, $name) !== null || self::at($t, $name . 's') !== null || self::at($t, rtrim($name, 's')) !== null;
            if (!$hit) {
                $words = array_filter(explode(' ', $name), fn($w) => mb_strlen($w) >= 4);
                $hit = $words && count(array_filter($words, fn($w) => self::at($t, $w) !== null || self::at($t, rtrim($w, 's')) !== null)) === count($words);
            }
            if (!$hit) {
                foreach (self::SERVICE_WORDS as $key => $others) {
                    if (str_contains($name, $key) && self::has($t, $others)) { $hit = true; break; }
                }
            }
            if ($hit) $ids[] = (int)$m['id'];
        }
        return $ids;
    }

    private static function ahead(?string $date, string $now): ?string
    {
        return $date !== null && $date >= substr($now, 0, 10) ? $date : null;
    }

    private static function nextDays(string $today, int $n): array
    {
        $out = [];
        for ($i = 0; $i < $n; $i++) $out[] = date('Y-m-d', strtotime("$today +$i days"));
        return $out;
    }
}
