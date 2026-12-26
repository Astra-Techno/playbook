// The sections with businesses near the customer (GET /explore/sections), shared by Home's menu
// and the section pages, with their short menu words and icons. Sports is always there.
import { ref } from 'vue'
import axios from 'axios'
import {
    Trophy, Building2, PartyPopper, Car, House, Sparkles, HeartPulse, GraduationCap, Hammer, ShoppingBasket, PawPrint, Store,
} from 'lucide-vue-next'

const SPORTS = { key: 'sports', label: 'Sports and fitness', count: 0, kinds: [] }
export const sections = ref([SPORTS])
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
    } catch { /* keep what we have: at least Sports */ }
    return sections.value
}
