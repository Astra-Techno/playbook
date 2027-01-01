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
 *   quote        priced per job: caterers, decorators, painters
 *   rental       items by the day: chairs, cars, cameras (planned)
 *   class        a seat in a batch, often monthly: tuition, dance, gyms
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
        self::APPOINTMENT => true, // a place of a kind needing a licence is hidden until it is checked (LicenceCheck)
        self::VISIT => true, // the same for electricians and pest control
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
        'repairs' => 'Repairs and building',
        'everyday' => 'Everyday services',
        'pets' => 'Pets',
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

        // ── Added for Tamil Nadu, second batch (docs/services/CATEGORIES.md §5) ──
        // Repairs and building
        'carpenter' => [
            'label' => 'Carpenter', 'sector' => 'repairs', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'hammer',
            'capacity_label' => null, 'details' => [],
        ],
        'fridge_repair' => [
            'label' => 'Fridge repair', 'sector' => 'repairs', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'refrigerator',
            'capacity_label' => null, 'details' => [],
        ],
        'washing_machine' => [
            'label' => 'Washing machine repair', 'sector' => 'repairs', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'washing-machine',
            'capacity_label' => null, 'details' => [],
        ],
        'tv_repair' => [
            'label' => 'TV repair', 'sector' => 'repairs', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'tv',
            'capacity_label' => null, 'details' => [],
        ],
        'inverter_service' => [
            'label' => 'Inverter and UPS battery', 'sector' => 'repairs', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'battery-charging',
            'capacity_label' => null, 'details' => [],
        ],
        'gas_stove_repair' => [
            'label' => 'Gas stove repair', 'sector' => 'repairs', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'flame',
            'capacity_label' => null, 'details' => [],
        ],
        'motor_pump_repair' => [
            'label' => 'Motor pump and borewell repair', 'sector' => 'repairs', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'droplets',
            'capacity_label' => null, 'details' => [],
        ],
        'locksmith' => [
            'label' => 'Locksmith', 'sector' => 'repairs', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'key',
            'capacity_label' => null, 'details' => [],
        ],
        'mobile_repair' => [
            'label' => 'Mobile phone repair', 'sector' => 'repairs', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'smartphone',
            'capacity_label' => null, 'details' => [],
        ],
        'laptop_repair' => [
            'label' => 'Laptop and computer repair', 'sector' => 'repairs', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'laptop',
            'capacity_label' => null, 'details' => [],
        ],
        'painter' => [
            'label' => 'Painters', 'sector' => 'repairs', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'paintbrush',
            'capacity_label' => null, 'details' => [],
        ],
        'mason' => [
            'label' => 'Masons and tiling', 'sector' => 'repairs', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'brick-wall',
            'capacity_label' => null, 'details' => [],
        ],
        'waterproofing' => [
            'label' => 'Waterproofing and leak repair', 'sector' => 'repairs', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'umbrella',
            'capacity_label' => null, 'details' => [],
        ],
        'welding' => [
            'label' => 'Welding and grills', 'sector' => 'repairs', 'model' => self::QUOTE, 'where' => ['customer', 'place'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'flame',
            'capacity_label' => null, 'details' => [],
        ],
        'cctv' => [
            'label' => 'CCTV and security', 'sector' => 'repairs', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'cctv',
            'capacity_label' => null, 'details' => [],
        ],
        'solar' => [
            'label' => 'Solar panels', 'sector' => 'repairs', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'sun',
            'capacity_label' => null, 'details' => [],
        ],
        'borewell_drilling' => [
            'label' => 'Borewell drilling', 'sector' => 'repairs', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'drill',
            'capacity_label' => null, 'details' => [],
        ],
        // Home services
        'sofa_cleaning' => [
            'label' => 'Sofa and carpet cleaning', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'sofa',
            'capacity_label' => null, 'details' => [],
        ],
        'termite_control' => [
            'label' => 'Termite treatment', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'bug', 'licence' => true,
            'capacity_label' => null, 'details' => [],
        ],
        'laundry' => [
            'label' => 'Laundry and ironing pickup', 'sector' => 'home', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'shirt',
            'capacity_label' => null, 'details' => [],
        ],
        // Vehicles
        'towing' => [
            'label' => 'Towing and roadside help', 'sector' => 'vehicles', 'model' => self::VISIT, 'where' => ['customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'truck',
            'capacity_label' => null, 'details' => [],
        ],
        'wheel_alignment' => [
            'label' => 'Wheel alignment and balancing', 'sector' => 'vehicles', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'circle-dot',
            'capacity_label' => null, 'details' => [],
        ],
        'car_ac' => [
            'label' => 'Car AC service', 'sector' => 'vehicles', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'snowflake',
            'capacity_label' => null, 'details' => ['pickup' => ['label' => 'Pickup and drop', 'type' => 'bool', 'filter' => true]],
        ],
        'puc_test' => [
            'label' => 'Pollution (PUC) test', 'sector' => 'vehicles', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['IN'], 'icon' => 'gauge',
            'capacity_label' => null, 'details' => [],
        ],
        'auto_service' => [
            'label' => 'Auto-rickshaw service', 'sector' => 'vehicles', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['IN'], 'icon' => 'wrench',
            'capacity_label' => null, 'details' => ['pickup' => ['label' => 'Pickup and drop', 'type' => 'bool', 'filter' => true]],
        ],
        // Beauty
        'spa' => [
            'label' => 'Spa and massage', 'sector' => 'beauty', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'flower-2',
            'capacity_label' => null, 'details' => [],
        ],
        // Health
        'eye_clinic' => [
            'label' => 'Eye clinic and optician', 'sector' => 'health', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'eye', 'licence' => true,
            'capacity_label' => null, 'details' => [],
        ],
        // Pets
        'vet_clinic' => [
            'label' => 'Veterinary clinic', 'sector' => 'pets', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'paw-print', 'licence' => true,
            'capacity_label' => null, 'details' => [],
        ],
        'pet_grooming' => [
            'label' => 'Pet grooming', 'sector' => 'pets', 'model' => self::APPOINTMENT, 'where' => ['place', 'customer'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'dog',
            'capacity_label' => null, 'details' => [],
        ],
        // Everyday services
        'tailor' => [
            'label' => 'Tailors', 'sector' => 'everyday', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'scissors',
            'capacity_label' => null, 'details' => [],
        ],
        'esevai' => [
            'label' => 'e-Sevai and document help', 'sector' => 'everyday', 'model' => self::APPOINTMENT, 'where' => ['place'], 'price' => 'fixed', 'regions' => ['IN'], 'icon' => 'file-text',
            'capacity_label' => null, 'details' => [],
        ],
        'accountant' => [
            'label' => 'Accountants and tax filing', 'sector' => 'everyday', 'model' => self::APPOINTMENT, 'where' => ['place', 'online'], 'price' => 'fixed', 'regions' => ['all'], 'icon' => 'calculator',
            'capacity_label' => null, 'details' => [],
        ],
        'packers_movers' => [
            'label' => 'Packers and movers', 'sector' => 'everyday', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'truck',
            'capacity_label' => null, 'details' => [],
        ],
        'interior_designer' => [
            'label' => 'Interior designers', 'sector' => 'everyday', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'sofa',
            'capacity_label' => null, 'details' => [],
        ],
        // Weddings and events
        'wedding_planner' => [
            'label' => 'Wedding planners', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'clipboard-list',
            'capacity_label' => null, 'details' => [],
        ],
        'band' => [
            'label' => 'Bands and live music', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'music',
            'capacity_label' => null, 'details' => [],
        ],
        'anchor' => [
            'label' => 'Event anchors', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['customer'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'mic',
            'capacity_label' => null, 'details' => [],
        ],
        'cake_order' => [
            'label' => 'Cakes and bakery orders', 'sector' => 'events', 'model' => self::QUOTE, 'where' => ['place'], 'price' => 'quote', 'regions' => ['all'], 'icon' => 'cake',
            'capacity_label' => null, 'details' => [],
        ],
        // Classes
        'fitness_gym' => [
            'label' => 'Gym', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'dumbbell',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'yoga_class' => [
            'label' => 'Yoga', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'flower',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'martial_arts' => [
            'label' => 'Karate and martial arts', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'swords',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'dance_class' => [
            'label' => 'Dance (western and folk)', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'music',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'music_lessons' => [
            'label' => 'Music instruments', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'customer', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'guitar',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'drawing_class' => [
            'label' => 'Drawing and art', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'palette',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'chess_class' => [
            'label' => 'Chess', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'crown',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'computer_course' => [
            'label' => 'Computer courses', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'monitor',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'exam_coaching' => [
            'label' => 'Exam coaching (NEET, TNPSC)', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'online'], 'price' => 'month', 'regions' => ['IN'], 'icon' => 'graduation-cap',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        'driving_school' => [
            'label' => 'Driving school', 'sector' => 'learning', 'model' => self::CLASSES, 'where' => ['place', 'customer'], 'price' => 'month', 'regions' => ['all'], 'icon' => 'car',
            'capacity_label' => 'Students in a batch', 'details' => [],
        ],
        // Halls and venues
        'community_hall' => [
            'label' => 'Community hall', 'sector' => 'venues', 'model' => self::SESSION, 'where' => ['place'], 'price' => 'day', 'regions' => ['all'], 'icon' => 'building',
            'capacity_label' => 'Seating', 'details' => [
                'ac' => ['label' => 'Air conditioning', 'type' => 'bool', 'filter' => true],
                'dining_capacity' => ['label' => 'Dining hall seats', 'type' => 'number'],
                'parking_cars' => ['label' => 'Car parking', 'type' => 'number'],
            ],
        ],
        'temple_hall' => [
            'label' => 'Temple wedding hall', 'sector' => 'venues', 'model' => self::SESSION, 'where' => ['place'], 'price' => 'day', 'regions' => ['IN'], 'icon' => 'landmark',
            'capacity_label' => 'Seating', 'details' => [
                'ac' => ['label' => 'Air conditioning', 'type' => 'bool', 'filter' => true],
                'dining_capacity' => ['label' => 'Dining hall seats', 'type' => 'number'],
                'veg_only' => ['label' => 'Vegetarian only', 'type' => 'bool', 'filter' => true],
            ],
        ],
    ];

    /**
     * Whether customers can book a kind now. Kinds marked 'licence' are bookable too, but each
     * place of such a kind stays hidden until its licence is approved (LicenceCheck::cleared).
     */
    public static function bookable(string $key): bool
    {
        $c = self::ALL[$key] ?? null;
        return $c && self::MODELS[$c['model']];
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

    /** Sold by the hour, with memberships: sports venues only. Every other kind has its own way to book. */
    public static function byTheHour(?string $category): bool
    {
        return self::model($category) === self::SLOT;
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
