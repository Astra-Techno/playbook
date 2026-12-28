// The sections with businesses near the customer (GET /explore/sections), shared by Home's menu
// and the section pages, with their short menu words and icons. Sports is always there.
import { ref } from 'vue'
import axios from 'axios'
import {
    Trophy, Building2, PartyPopper, Car, House, Sparkles, HeartPulse, GraduationCap, Hammer, ShoppingBasket, PawPrint, Store,
} from 'lucide-vue-next'
import { recall, remember } from './swr'

const SPORTS = { key: 'sports', label: 'Sports and fitness', count: 0, kinds: [] }
export const sections = ref(recall('sections') || [SPORTS])
let asked = null

export const SECTION_TABS = {
    sports: 'Sports', venues: 'Halls', events: 'Wedding services', vehicles: 'Vehicles', home: 'Home services',
    beauty: 'Beauty', health: 'Health', learning: 'Classes', repairs: 'Repairs', everyday: 'Everyday', pets: 'Pets',
}
const ICONS = {
    sports: Trophy, venues: Building2, events: PartyPopper, vehicles: Car, home: House, beauty: Sparkles,
    health: HeartPulse, learning: GraduationCap, repairs: Hammer, everyday: ShoppingBasket, pets: PawPrint,
}
export const sectionIcon = (key) => ICONS[key] || Store

/** A reply's sections, sports first so the menu is never empty. */
export function sectionRows(reply) {
    const rows = (Array.isArray(reply?.sections) ? reply.sections : []).filter(s => s && s.key)
    if (!rows.some(s => s.key === 'sports')) rows.unshift({ ...SPORTS })
    return rows
}

export async function loadSections(spot) {
    const key = spot ? `${spot.lat.toFixed(3)},${spot.lng.toFixed(3)}` : 'none'
    if (asked === key) return sections.value
    asked = key
    try {
        const res = await axios.get('/explore/sections', { params: spot ? { lat: spot.lat, lng: spot.lng } : {} })
        sections.value = sectionRows(res.data)
        remember('sections', sections.value)
    } catch { /* keep what we have: at least Sports */ }
    return sections.value
}

/** Icon tint per section: a soft square behind a deeper icon (same as the customer app). */
const TINTS = {
    sports: ['#E6F4EA', '#15803D'], venues: ['#EFE7D7', '#16284C'], events: ['#FDECF3', '#BE185D'],
    home: ['#FEF3E2', '#B45309'], beauty: ['#FCE8EF', '#9D174D'], health: ['#E6F7F5', '#0F766E'],
    learning: ['#EEF0FF', '#4338CA'], vehicles: ['#E8F0FE', '#1D4ED8'], repairs: ['#F1F1F4', '#3F3B4A'],
    everyday: ['#FEF9C3', '#854D0E'], pets: ['#ECFCCB', '#3F6212'],
}
export const sectionTint = (key) => {
    const [bg, fg] = TINTS[key] || ['#EFE7D7', '#0E1A33']
    return { bg, fg }
}

/** Everyday words that point to a section, for Home's search ("haircut" is Beauty). */
const WORDS = {
    beauty: ['salon', 'haircut', 'hair', 'parlour', 'parlor', 'spa', 'makeup', 'facial', 'shave'],
    home: ['ac', 'plumber', 'electrician', 'carpenter', 'ro', 'pest', 'clean', 'paint', 'repair'],
    venues: ['hall', 'mahal', 'marriage', 'wedding', 'party', 'function', 'farm', 'mandapam'],
    events: ['caterer', 'catering', 'food', 'photo', 'video', 'decoration', 'decor', 'stage', 'nadaswaram', 'mehendi', 'makeup'],
    health: ['doctor', 'dentist', 'clinic', 'physio', 'lab', 'scan'],
    learning: ['class', 'tuition', 'dance', 'music', 'abacus', 'coaching', 'silambam', 'yoga', 'swim'],
    sports: ['badminton', 'turf', 'football', 'cricket', 'court', 'tennis', 'gym', 'pickleball', 'nets', 'game'],
    vehicles: ['bike', 'car', 'scooter', 'service', 'wash', 'tyre', 'battery', 'towing'],
    repairs: ['mobile', 'phone', 'tv', 'laptop', 'fridge', 'washing', 'repair'],
    everyday: ['tailor', 'laundry', 'iron', 'xerox', 'print', 'key'],
    pets: ['pet', 'dog', 'cat', 'vet', 'grooming'],
}

/**
 * Home search: sections and kinds whose name, Tamil name or everyday words match the query.
 * An empty query lists every section. `tab` gives a section's short name, `label` a server label.
 */
export function searchSections(rows, query, { tab = (k) => SECTION_TABS[k] || k, label = (i) => i?.label || '', ta = false } = {}) {
    const q = `${query || ''}`.trim().toLowerCase()
    const out = []
    const seen = new Set()
    const add = (text, section) => { if (!seen.has(section + '|' + text)) { seen.add(section + '|' + text); out.push({ label: text, section }) } }
    for (const s of rows || []) {
        const names = [tab(s.key), s.label || '', s.label_ta || ''].map(n => n.toLowerCase())
        const words = WORDS[s.key] || []
        if (!q || names.some(n => n.includes(q)) || words.some(w => w.startsWith(q) || q.startsWith(w))) add(tab(s.key), s.key)
        if (!q) continue
        for (const k of s.kinds || []) {
            if (`${k.label || ''}`.toLowerCase().includes(q) || (k.label_ta && k.label_ta.includes(q))) add(ta ? label(k) : k.label, s.key)
        }
    }
    return out
}

// The greeting at the top of a section, as in the app: what the page is for, with the
// customer's first name where it reads well; the same line without it when signed out.
const GREETINGS = {
    sports: ['Game on, {0}', 'Find your game'],
    venues: ['Plan your event, {0}', 'Plan your event'],
    events: ['Make it a day to remember', 'Make it a day to remember'],
    beauty: ['Look your best, {0}', 'Look your best'],
    home: ['Get it fixed today', 'Get it fixed today'],
    repairs: ['Get it fixed today', 'Get it fixed today'],
    health: ['Take care, {0}', 'Take care'],
    learning: ['Learn something new', 'Learn something new'],
    vehicles: ['Keep it running, {0}', 'Keep it running'],
}
export function sectionGreeting(key, first, tr = (s) => s) {
    const [named, plain] = GREETINGS[key] || ['Hello, {0}', 'What do you need today?']
    const name = String(first || '').trim()
    return name ? tr(named).replace('{0}', name) : tr(plain)
}

// Each section's drawing (public/section-art/<key>.svg), shown on a soft lavender
// square like the customer app's section_art.dart. Other sections show their icon.
const ART = new Set(['sports', 'venues', 'events', 'beauty', 'home', 'health', 'learning', 'vehicles', 'repairs', 'pets', 'everyday'])
export const sectionArt = (key) => (ART.has(key) ? `/section-art/${key}.svg` : '')
