<?php

/**
 * Kinds of business and how each is booked (docs/day-booking/DESIGN.md §0).
 *
 * The code follows the booking model, not the kind of business. A new kind of business is
 * a new entry here: its labels, its booking model and the details it asks for. It needs no
 * new endpoint, table or screen.
 *
 *   slot         by the hour: courts, turfs, pools (courts, sub_courts, bookings)
 *   session      by the session or day: halls, farm houses, studios (DayBooking, /places)
 *   appointment  a person's or a bay's time: salons, garages (clinics after a registration check)
 *   visit        at the customer's home: AC service, plumbing, cleaning
 *   quote        priced per job: caterers, decorators (planned)
 *   rental       items by the day: chairs, cars, cameras (planned)
 *   class        a seat in a batch, often monthly: tuition, dance (planned)
 *
 * The full list to grow into, and what each country needs, is docs/services/CATEGORIES.md.
 */
final class BusinessCategory
{
    public const SLOT = 'slot';
    public const SESSION = 'session';
    public const APPOINTMENT = 'appointment';
    public const VISIT = 'visit';
    public const QUOTE = 'quote';
    public const RENTAL = 'rental';
    public const CLASSES = 'class';

    /** Booking models and whether they can take bookings yet. */
    public const MODELS = [
        self::SLOT => true,
        self::SESSION => true,
        self::APPOINTMENT => true, // those needing a licence wait for the registration check: see bookable()
        self::VISIT => true, // those needing a licence (electrician, pest control) wait: see bookable()
        self::QUOTE => true,
        self::RENTAL => false,
        self::CLASSES => true, // batches with seats and a monthly fee (ClassBatch)
    ];

    /** Where the work is done. A category can allow more than one. */
    public const WHERE = ['place', 'customer', 'online'];

    /** How a category is priced: a fixed price, per hour, day, unit or month, or a quote per job. */
    public const PRICES = ['fixed', 'hour', 'day', 'unit', 'month', 'quote'];

    /** Sectors group categories for browsing. Labels in other languages are in lang/<code>.php. */
    public const SECTORS = [
        'sports' => 'Sports and fitness',
        'venues' => 'Halls and venues',
        'events' => 'Weddings and events',
        'vehicles' => 'Vehicles',
        'home' => 'Home services',
        'beauty' => 'Beauty',
        'health' => 'Health',
        'learning' => 'Classes',
    ];

    /**
     * Every kind of business. The key is fixed English: it is stored in courts.category and
     * never renamed or translated. Each kind gives:
     *   label    English name; other languages in lang/<code>.php
     *   sector   one of SECTORS
     *   model    how it is booked (MODELS)
     *   where    WHERE values it allows
     *   price    one of PRICES
     *   regions  ['all'] or ISO country codes where it makes sense
     *   licence  true when the business must show a licence or registration before listing
     *   capacity_label, details: as below
     *
     * details: what a place of this kind tells players beyond capacity.
     * Each field: label, type (bool | number | enum), options for enum, and filter = players
     * can narrow the list by it (bool: has it; enum: one value; number: at least).
     */
    public const ALL = [
        // ── Sports and venues (bookable) ──
        'sports' => [
            'label' => 'Sports venue', 'sector' => 'sports', 'model' => self::SLOT, 'where' => ['place'], 'price' => 'hour', 'regions' => ['all'], 'icon' => 'trophy',
            'capacity_label' => null, 'details' => [],
        ],
        'hall' => [
            'label' => 'Marriage & party hall', 'sector' => 'venues', 'model' => self::SESSION, 'where' => ['place'], 'price' => 'day', 'regions' => ['all'], 'icon' => 'building-2',
            'capacity_label' => 'Seating',
            'details' => [
                'dining_capacity' => ['label' => 'Dining hall seats', 'type' => 'number'],
                'ac' => ['label' => 'Air conditioning', 'type' => 'enum', 'options' => ['none', 'partial', 'full'], 'filter' => true],
                'rooms' => ['label' => 'Rooms', 'type' => 'number', 'filter' => true],
                'parking_cars' => ['label' => 'Car parking', 'type' => 'number'],
                'generator_backup' => ['label' => 'Generator backup', 'type' => 'bool'],
                'own_catering' => ['label' => 'Hall catering', 'type' => 'enum', 'options' => ['none', 'optional', 'mandatory']],
                'outside_catering' => ['label' => 'Outside caterers allowed', 'type' => 'bool'],
                'veg_only' => ['label' => 'Vegetarian only', 'type' => 'bool', 'filter' => true],
                'decoration' => ['label' => 'Decoration', 'type' => 'enum', 'options' => ['allowed', 'in_house', 'not_allowed']],
            ],
        ],
        'farmhouse' => [
            'label' => 'Farm house', 'sector' => 'venues', 'model' => self::SESSION, 'where' => ['place'], 'price' => 'day', 'regions' => ['all'], 'icon' => 'trees',
            'capacity_label' => 'Guests',
            'details' => [
                'rooms' => ['label' => 'Rooms', 'type' => 'number', 'filter' => true],
                'pool' => ['label' => 'Swimming pool', 'type' => 'bool', 'filter' => true],
                'ac' => ['label' => 'Air-conditioned rooms', 'type' => 'bool', 'filter' => true],
                'kitchen' => ['label' => 'Kitchen for guests', 'type' => 'bool'],
                'parking_cars' => ['label' => 'Car parking', 'type' => 'number'],
            ],
        ],
        'studio' => [
            'label' => 'Photo studio', 'sector' => 'venues', 'model' => self::SESSION, 'where' => ['place'], 'price' => 'hour', 'regions' => ['all'], 'icon' => 'camera',
            'capacity_label' => 'People',
            'details' => [
                'ac' => ['label' => 'Air conditioning', 'type' => 'bool', 'filter' => true],
                'area_sqft' => ['label' => 'Floor area (sq ft)', 'type' => 'number'],
                'lights' => ['label' => 'Lights included', 'type' => 'bool'],
            ],
        ],

        // ── Weddings and events (priced per job) ──
        'caterer' => [
            'label' => 'Caterers', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'utensils',
            'capacity_label' => 'Guests served',
            'details' => [
                'food' => ['label' => 'Food', 'type' => 'enum', 'options' => ['veg', 'non_veg', 'both'], 'filter' => true],
                'min_guests' => ['label' => 'Smallest order (guests)', 'type' => 'number'],
                'banana_leaf' => ['label' => 'Banana leaf service', 'type' => 'bool'],
                'serving_staff' => ['label' => 'Serving staff included', 'type' => 'bool'],
            ],
        ],
        'flower_decoration' => [
            'label' => 'Flower decoration', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'flower',
            'capacity_label' => null, 'details' => ['garlands' => ['label' => 'Garlands', 'type' => 'bool', 'filter' => true]],
        ],
        'decorator' => [
            'label' => 'Stage decoration', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'sparkles',
            'capacity_label' => null, 'details' => [],
        ],
        'photographer' => [
            'label' => 'Photo and video', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'camera',
            'capacity_label' => null,
            'details' => [
                'candid' => ['label' => 'Candid photos', 'type' => 'bool', 'filter' => true],
                'drone' => ['label' => 'Drone shots', 'type' => 'bool', 'filter' => true],
                'album' => ['label' => 'Printed album', 'type' => 'bool'],
                'live_stream' => ['label' => 'Live streaming', 'type' => 'bool'],
            ],
        ],
        'nadaswaram' => [
            'label' => 'Nadaswaram and melam', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['IN'], 'icon' => 'music',
            'capacity_label' => null, 'details' => ['team_size' => ['label' => 'Players in the team', 'type' => 'number']],
        ],
        'pandal' => [
            'label' => 'Pandal and shamiana', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'tent',
            'capacity_label' => null, 'details' => ['chairs' => ['label' => 'Chairs and tables too', 'type' => 'bool', 'filter' => true]],
        ],
        'sound_light' => [
            'label' => 'Sound and lighting', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'speaker',
            'capacity_label' => null, 'details' => ['generator' => ['label' => 'Generator', 'type' => 'bool']],
        ],
        'invitation_print' => [
            'label' => 'Invitation printing', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['place'], 'price' => 'unit', 'regions' => ['all'], 'icon' => 'printer',
            'capacity_label' => null, 'details' => ['min_cards' => ['label' => 'Smallest order (cards)', 'type' => 'number']],
        ],
        'priest' => [
            'label' => 'Priests and homams', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'flame',
            'capacity_label' => null, 'details' => [],
        ],
        'astrologer' => [
            'label' => 'Astrology and horoscope matching', 'sector' => 'events', 'model' => self::APPOINTMENT, 'where' => ['place', 'online'], 'price' => 'fixed', 'regions' => ['IN'], 'icon' => 'star',
            'capacity_label' => null, 'details' => [],
        ],
        'bridal_makeup' => [
            'label' => 'Bridal makeup', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer', 'place'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'sparkles',
            'capacity_label' => null, 'details' => ['saree_draping' => ['label' => 'Saree draping', 'type' => 'bool']],
        ],
        'mehendi' => [
            'label' => 'Mehendi', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['IN'], 'icon' => 'hand',
            'capacity_label' => null, 'details' => [],
        ],
        'return_gifts' => [
            'label' => 'Return gifts', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['place'], 'price' => 'unit', 'regions' => ['all'], 'icon' => 'gift',
            'capacity_label' => null, 'details' => [],
        ],
        'sweets_bulk' => [
            'label' => 'Sweets and snacks in bulk', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['place'], 'price' => 'unit', 'regions' => ['all'], 'icon' => 'cake',
            'capacity_label' => null, 'details' => [],
        ],

        // ── Vehicles (appointments) ──
        'bike_service' => [
            'label' => 'Bike and scooter service', 'sector' => 'vehicles', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'bike',
            'capacity_label' => null, 'details' => ['pickup' => ['label' => 'Pickup and drop', 'type' => 'bool', 'filter' => true]],
        ],
        'car_service' => [
            'label' => 'Car service', 'sector' => 'vehicles', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'car',
            'capacity_label' => null, 'details' => ['pickup' => ['label' => 'Pickup and drop', 'type' => 'bool', 'filter' => true]],
        ],
        'vehicle_wash' => [
            'label' => 'Bike and car wash', 'sector' => 'vehicles', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'droplets',
            'capacity_label' => null, 'details' => [],
        ],
        'tyres' => [
            'label' => 'Tyres and puncture', 'sector' => 'vehicles', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'circle',
            'capacity_label' => null, 'details' => [],
        ],
        'vehicle_battery' => [
            'label' => 'Vehicle battery', 'sector' => 'vehicles', 'model' => self::VISIT, 'where' => ['customer', 'place'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'battery',
            'capacity_label' => null, 'details' => [],
        ],

        // ── Home services (visits) ──
        'ac_service' => [
            'label' => 'AC service and repair', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'snowflake',
            'capacity_label' => null, 'details' => [],
        ],
        'electrician' => [
            'label' => 'Electrician', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'zap', 'licence' => true,
            'capacity_label' => null, 'details' => [],
        ],
        'plumber' => [
            'label' => 'Plumber', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'wrench',
            'capacity_label' => null, 'details' => [],
        ],
        'ro_service' => [
            'label' => 'Water purifier (RO) service', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'droplet',
            'capacity_label' => null, 'details' => [],
        ],
        'tank_cleaning' => [
            'label' => 'Water tank and sump cleaning', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'container',
            'capacity_label' => null, 'details' => [],
        ],
        'deep_cleaning' => [
            'label' => 'Home deep cleaning', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'sparkles',
            'capacity_label' => null, 'details' => [],
        ],
        'pest_control' => [
            'label' => 'Pest control', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'bug', 'licence' => true,
            'capacity_label' => null, 'details' => [],
        ],

        // ── Beauty (appointments) ──
        'salon' => [
            'label' => 'Salon', 'sector' => 'beauty', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'scissors',
            'capacity_label' => null, 'details' => ['for' => ['label' => 'For', 'type' => 'enum', 'options' => ['men', 'women', 'everyone'], 'filter' => true]],
        ],
        'beauty_parlour' => [
            'label' => 'Beauty parlour', 'sector' => 'beauty', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'sparkles',
            'capacity_label' => null, 'details' => ['bridal' => ['label' => 'Bridal packages', 'type' => 'bool', 'filter' => true]],
        ],
        'barber' => [
            'label' => 'Barber shop', 'sector' => 'beauty', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'scissors',
            'capacity_label' => null, 'details' => [],
        ],

        // ── Health (appointments; registration checked) ──
        'clinic' => [
            'label' => 'Doctor and clinic', 'sector' => 'health', 'model' => self::APPOINTMENT, 'where' => ['place', 'online'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'stethoscope', 'licence' => true,
            'capacity_label' => null, 'details' => [],
        ],
        'dentist' => [
            'label' => 'Dentist', 'sector' => 'health', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'smile', 'licence' => true,
            'capacity_label' => null, 'details' => [],
        ],
        'lab_test' => [
            'label' => 'Lab tests', 'sector' => 'health', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'flask', 'licence' => true,
            'capacity_label' => null, 'details' => ['home_collection' => ['label' => 'Sample collection at home', 'type' => 'bool', 'filter' => true]],
        ],
        'siddha' => [
            'label' => 'Siddha and Ayurveda', 'sector' => 'health', 'model' => self::APPOINTMENT, 'where' => ['place', 'online'], 'price' => 'fixed', 'regions' => ['IN'], 'icon' => 'leaf', 'licence' => true,
            'capacity_label' => null, 'details' => [],
        ],
        'physiotherapy' => [
            'label' => 'Physiotherapy', 'sector' => 'health', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer', 'online'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'activity', 'licence' => true,
            'capacity_label' => null, 'details' => [],
        ],

        // ── Classes (seats in a batch, monthly) ──
        'tuition' => [
            'label' => 'Tuition', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'customer', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'book',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'abacus' => [
            'label' => 'Abacus', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'calculator',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'spoken_english' => [
            'label' => 'Spoken English', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'languages',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'bharatanatyam' => [
            'label' => 'Bharatanatyam', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'music',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'carnatic_music' => [
            'label' => 'Carnatic music', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'music',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'silambam' => [
            'label' => 'Silambam', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place'], 'price' => 'month', 'regions' => ['IN'], 'icon' => 'swords',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
    ];

    /** Whether customers can book a kind now. Appointment kinds that must show a licence wait for the registration check. */
    public static function bookable(string $key): bool
    {
        $c = self::ALL[$key] ?? null;
        if (!$c || !self::MODELS[$c['model']]) return false;
        return !(in_array($c['model'], [self::APPOINTMENT, self::VISIT], true) && !empty($c['licence']));
    }

    public static function exists(?string $category): bool
    {
        return $category !== null && isset(self::ALL[$category]);
    }

    /** The booking model of a category. Unknown or empty reads as slot, as every venue was before. */
    public static function model(?string $category): string
    {
        return self::ALL[(string)$category]['model'] ?? self::SLOT;
    }

    /** Halls, farm houses and studios: booked by the session (/places), never by the hour. */
    public static function bySession(?string $category): bool
    {
        return self::model($category) === self::SESSION;
    }

    /** Booked through an enquiry and a quote, never by the hour: places by the session and services priced per job. */
    public static function byEnquiry(?string $category): bool
    {
        return in_array(self::model($category), [self::SESSION, self::QUOTE], true);
    }

    /** @return list<string> categories booked with $model */
    public static function withModel(string $model): array
    {
        return array_keys(array_filter(self::ALL, fn($c) => $c['model'] === $model));
    }

    /** A sector's or category's name in a language, falling back to English. */
    public static function label(string $key, string $lang = 'en', string $kind = 'category'): string
    {
        $english = $kind === 'sector' ? (self::SECTORS[$key] ?? $key) : (self::ALL[$key]['label'] ?? $key);
        if ($lang === 'en' || !preg_match('/^[a-z]{2}$/', $lang)) return $english;
        static $files = [];
        $files[$lang] ??= is_file($f = __DIR__ . "/../lang/$lang.php") ? (require $f) : [];
        return $files[$lang][$kind][$key] ?? $english;
    }

    /** Whether a category makes sense in a country (ISO code). */
    public static function inCountry(string $category, string $country): bool
    {
        $regions = self::ALL[$category]['regions'] ?? ['all'];
        return in_array('all', $regions, true) || in_array(strtoupper($country), $regions, true);
    }

    /**
     * What the apps show: every category with its model, whether it can be booked yet, and
     * its sector. With a country, only the categories that make sense there.
     */
    public static function catalogue(?string $country = null): array
    {
        $out = [];
        foreach (self::ALL as $key => $c) {
            if ($country !== null && !self::inCountry($key, $country)) continue;
            $out[] = ['key' => $key, 'label' => $c['label'], 'label_ta' => self::label($key, 'ta'), 'model' => $c['model'],
                'bookable' => self::bookable($key), 'icon' => $c['icon'], 'capacity_label' => $c['capacity_label'],
                'sector' => $c['sector'], 'sector_label' => self::SECTORS[$c['sector']], 'sector_label_ta' => self::label($c['sector'], 'ta', 'sector'),
                'where' => $c['where'], 'price' => $c['price'], 'regions' => $c['regions'], 'licence' => !empty($c['licence']),
                'details' => array_map(fn($k, $f) => ['key' => $k] + $f + ['filter' => false], array_keys($c['details']), $c['details'])];
        }
        return $out;
    }

    /**
     * A place's details, checked against its category: unknown keys and wrong types are refused.
     * @throws InvalidArgumentException
     */
    public static function cleanDetails(string $category, array $details): array
    {
        $fields = self::ALL[$category]['details'] ?? null;
        if ($fields === null) throw new InvalidArgumentException('Unknown kind of business');
        $out = [];
        foreach ($details as $key => $value) {
            $field = $fields[$key] ?? null;
            if ($field === null) throw new InvalidArgumentException("Unknown detail: $key");
            if ($value === null || $value === '') continue;
            if ($field['type'] === 'bool') {
                if (!is_bool($value)) throw new InvalidArgumentException("{$field['label']}: yes or no");
            } elseif ($field['type'] === 'number') {
                if (!is_numeric($value) || (float)$value < 0 || (float)$value > 1000000 || floor((float)$value) != (float)$value) throw new InvalidArgumentException("{$field['label']}: a whole number");
                $value = (int)$value;
            } elseif (!in_array($value, $field['options'], true)) {
                throw new InvalidArgumentException("{$field['label']}: one of " . implode(', ', $field['options']));
            }
            $out[$key] = $value;
        }
        return $out;
    }

    /**
     * Does a place match the filters players chose? $query holds the request's parameters;
     * only the category's filter fields are read.
     */
    public static function matches(string $category, array $details, array $query): bool
    {
        foreach (self::ALL[$category]['details'] ?? [] as $key => $field) {
            if (empty($field['filter']) || !isset($query[$key]) || $query[$key] === '') continue;
            $want = (string)$query[$key];
            $have = $details[$key] ?? null;
            if ($field['type'] === 'bool') {
                if ($want === '1' && $have !== true) return false;
            } elseif ($field['type'] === 'number') {
                if (is_numeric($want) && (int)$have < (int)$want) return false;
            } elseif ($have !== $want) {
                return false;
            }
        }
        return true;
    }
}
