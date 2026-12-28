// A section landing's helpers, shared by For you and the section pages: when a business is
// next free, its price and kind, ratings, the search, sorts and kinds' icons.
import {
    Activity, Battery, BatteryCharging, Bike, Book, BrickWall, Bug, Building,
    Building2, Cake, Calculator, Camera, Car, Cctv, Circle, CircleDot,
    ClipboardList, Container, Crown, Dog, Drill, Droplet, Droplets, Dumbbell,
    Eye, FileText, Flame, FlaskConical, Flower, Flower2, Gauge, Gift,
    GraduationCap, Guitar, Hammer, Hand, Key, Landmark, Languages, Laptop,
    Leaf, Mic, Monitor, Music, Paintbrush, Palette, PawPrint, Printer,
    Refrigerator, Scissors, Shirt, Smartphone, Smile, Snowflake, Sofa, Sparkles,
    Speaker, Star, Stethoscope, Sun, Swords, Tent, Trees, Trophy,
    Truck, Tv, Umbrella, Utensils, WashingMachine, Wrench, Zap,
} from 'lucide-vue-next'
import { t, lang } from '../i18n'
import { rupees } from './format'
import { sectionIcon } from './sections'

// The registry's icon names (BusinessCategory 'icon') for each kind.
const ICONS = {
    'music': Music,
    'sparkles': Sparkles,
    'scissors': Scissors,
    'flame': Flame,
    'wrench': Wrench,
    'truck': Truck,
    'swords': Swords,
    'sofa': Sofa,
    'snowflake': Snowflake,
    'flower': Flower,
    'droplets': Droplets,
    'car': Car,
    'camera': Camera,
    'calculator': Calculator,
    'cake': Cake,
    'bug': Bug,
    'zap': Zap,
    'washing-machine': WashingMachine,
    'utensils': Utensils,
    'umbrella': Umbrella,
    'tv': Tv,
    'trophy': Trophy,
    'trees': Trees,
    'tent': Tent,
    'sun': Sun,
    'stethoscope': Stethoscope,
    'star': Star,
    'speaker': Speaker,
    'smile': Smile,
    'smartphone': Smartphone,
    'shirt': Shirt,
    'refrigerator': Refrigerator,
    'printer': Printer,
    'paw-print': PawPrint,
    'palette': Palette,
    'paintbrush': Paintbrush,
    'monitor': Monitor,
    'mic': Mic,
    'leaf': Leaf,
    'laptop': Laptop,
    'languages': Languages,
    'landmark': Landmark,
    'key': Key,
    'hand': Hand,
    'hammer': Hammer,
    'guitar': Guitar,
    'graduation-cap': GraduationCap,
    'gift': Gift,
    'gauge': Gauge,
    'flower-2': Flower2,
    'flask': FlaskConical,
    'file-text': FileText,
    'eye': Eye,
    'dumbbell': Dumbbell,
    'droplet': Droplet,
    'drill': Drill,
    'dog': Dog,
    'crown': Crown,
    'container': Container,
    'clipboard-list': ClipboardList,
    'circle-dot': CircleDot,
    'circle': Circle,
    'cctv': Cctv,
    'building-2': Building2,
    'building': Building,
    'brick-wall': BrickWall,
    'book': Book,
    'bike': Bike,
    'battery-charging': BatteryCharging,
    'battery': Battery,
    'activity': Activity,
}

/** A kind's icon from the server's icon name; the section's icon for an unknown one. */
export const kindIcon = (name, section) => ICONS[name] || sectionIcon(section)

const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
const TA_WEEKDAYS = ['ஞாயிறு', 'திங்கள்', 'செவ்வாய்', 'புதன்', 'வியாழன்', 'வெள்ளி', 'சனி']

/** "18:30" → "6:30 PM"; '' for anything else. */
export const clock = (hhmm) => {
    const [h, m] = `${hhmm}`.split(':').map(Number)
    if (Number.isNaN(h)) return ''
    return `${h % 12 || 12}${m ? ':' + String(m).padStart(2, '0') : ''} ${h < 12 ? 'AM' : 'PM'}`
}

/** When a card is next free: "Free 6:30 PM", "Free today", "Tomorrow 9 AM", "Sat 9 AM", "Free Sat"; '' without. */
export function freeWhen(x, now = new Date()) {
    const f = x?.free
    if (!f || typeof f !== 'object') return ''
    const at = f.at ? clock(f.at) : ''
    const day = Number(f.day) || 0
    if (day > 1) {
        const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + day)
        const weekday = (lang.value === 'ta' ? TA_WEEKDAYS : WEEKDAYS)[d.getDay()]
        return at ? `${weekday} ${at}` : t('Free {0}').replace('{0}', weekday)
    }
    if (day === 1) return at ? t('Tomorrow {0}').replace('{0}', at) : t('Free tomorrow')
    return at ? t('Free {0}').replace('{0}', at) : t('Free today')
}

/** "₹500 an hour", "₹299 a visit", "from ₹150": a card's price, or ''. */
export function nearPrice(x) {
    if (!(Number(x?.from_price) > 0)) return ''
    const r = rupees(x.from_price)
    return ({ hour: t('{0} an hour'), visit: t('{0} a visit'), month: t('{0} a month') }[x.unit] || t('from {0}')).replace('{0}', r)
}

/** The kind on a card, in the customer's language. */
export const nearKind = (x) => (lang.value === 'ta' && x?.kind_ta) || x?.kind || ''

/** "★ 4.5 (12)" for a card with reviews, '' without. */
export function ratingLine(x) {
    if (x?.rating == null || x.rating === '') return ''
    const n = Number(x.reviews) || 0
    return n > 0 ? `★ ${x.rating} (${n})` : `★ ${x.rating}`
}

/** The places whose name, area or landmark holds the query (any case); all for an empty one. */
export function placesMatching(places, query) {
    const q = String(query || '').trim().toLowerCase()
    if (!q) return places
    return places.filter(p => `${p.name || ''} ${p.location || ''} ${p.landmark || ''}`.toLowerCase().includes(q))
}

// The free row's days (as the server names them) and the list's sorts.
export const FREE_DAYS = ['today', 'tomorrow', 'weekend']
export const dayChip = (day) => t({ tomorrow: 'Tomorrow', weekend: 'This weekend' }[day] || 'Today')
export const freeTitle = (day) => t({ tomorrow: 'Free tomorrow', weekend: 'Free this weekend' }[day] || 'Free right now')
/** Classes run in batches, and Sports has its own: no free row for them. */
export const hasFreeRow = (section) => section !== 'learning' && section !== 'sports'
export const SORTS = ['nearby', 'rating', 'price']
export const sortLabel = (sort) => t({ rating: 'Best rated', price: 'Lowest price' }[sort] || 'Nearby')
