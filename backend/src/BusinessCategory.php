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
 *   appointment  a person's time: salons, clinics (planned)
 *   visit        at the customer's home: electrician, cleaning (planned)
 *   quote        priced per job: caterers, decorators (planned)
 */
final class BusinessCategory
{
    public const SLOT = 'slot';
    public const SESSION = 'session';
    public const APPOINTMENT = 'appointment';
    public const VISIT = 'visit';
    public const QUOTE = 'quote';

    /** Booking models and whether they can take bookings yet. */
    public const MODELS = [
        self::SLOT => true,
        self::SESSION => true,
        self::APPOINTMENT => false,
        self::VISIT => false,
        self::QUOTE => false,
    ];

    /**
     * details: what a place of this kind tells players beyond capacity.
     * Each field: label, type (bool | number | enum), options for enum, and filter = players
     * can narrow the list by it (bool: has it; enum: one value; number: at least).
     */
    public const ALL = [
        'sports' => [
            'label' => 'Sports venue', 'label_ta' => 'விளையாட்டு மைதானம்', 'model' => self::SLOT, 'icon' => 'trophy',
            'capacity_label' => null, 'details' => [],
        ],
        'hall' => [
            'label' => 'Marriage & party hall', 'label_ta' => 'திருமண மண்டபம்', 'model' => self::SESSION, 'icon' => 'building-2',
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
            'label' => 'Farm house', 'label_ta' => 'பண்ணை வீடு', 'model' => self::SESSION, 'icon' => 'trees',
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
            'label' => 'Photo studio', 'label_ta' => 'புகைப்பட ஸ்டுடியோ', 'model' => self::SESSION, 'icon' => 'camera',
            'capacity_label' => 'People',
            'details' => [
                'ac' => ['label' => 'Air conditioning', 'type' => 'bool', 'filter' => true],
                'area_sqft' => ['label' => 'Floor area (sq ft)', 'type' => 'number'],
                'lights' => ['label' => 'Lights included', 'type' => 'bool'],
            ],
        ],
    ];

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

    /** @return list<string> categories booked with $model */
    public static function withModel(string $model): array
    {
        return array_keys(array_filter(self::ALL, fn($c) => $c['model'] === $model));
    }

    /** What the apps show: every category with its model and whether it can be booked yet. */
    public static function catalogue(): array
    {
        $out = [];
        foreach (self::ALL as $key => $c) {
            $out[] = ['key' => $key, 'label' => $c['label'], 'label_ta' => $c['label_ta'], 'model' => $c['model'],
                'bookable' => self::MODELS[$c['model']], 'icon' => $c['icon'], 'capacity_label' => $c['capacity_label'],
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
