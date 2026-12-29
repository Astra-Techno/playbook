// The search page's rules, the same as the app's search_logic.dart (docs/discovery/DISCOVERY.md).
// Server: GET /search, /search/suggest and /search/trending.
import { t } from '../i18n'
import { rupees } from './format'

/** Where the customer's last searches are kept, in this browser only. */
export const RECENT_KEY = 'kocourt_recent_searches'
export const RECENT_MAX = 6

export function loadRecent() {
    try {
        const v = JSON.parse(localStorage.getItem(RECENT_KEY) || '[]')
        return Array.isArray(v) ? v.filter(x => typeof x === 'string') : []
    } catch { return [] }
}

/** [recent] with [q] first: the same words in any case once, six at most. */
export function addRecent(recent, q) {
    const text = String(q || '').trim().replace(/\s+/g, ' ')
    if (text.length < 2) return recent
    return [text, ...recent.filter(r => r.toLowerCase() !== text.toLowerCase())].slice(0, RECENT_MAX)
}

export const SORTS = ['near', 'cheap', 'rating', 'soon']
export const SPORT_FEATURES = ['indoor', 'parking', 'floodlights', 'coaching']
export const DISTANCES = [2, 5, 10]
/** Price bands: [min, max]. */
export const PRICES = [[null, 300], [300, 700], [700, null]]
export const QUICK_UNDER = 500

export const noFilters = () => ({ openNow: false, offers: false, minPrice: null, maxPrice: null, minRating: null, km: null, features: [], sort: 'near' })

/** How many filters are on, for "Filters · 2". The sort is not a filter. */
export const filterCount = (f) =>
    (f.openNow ? 1 : 0) + (f.offers ? 1 : 0) + (f.minPrice != null || f.maxPrice != null ? 1 : 0) +
    (f.minRating != null ? 1 : 0) + (f.km != null ? 1 : 0) + f.features.length

/** The query the server reads. */
export function filterParams(f) {
    const p = {}
    if (f.openNow) p.open_now = 1
    if (f.offers) p.offers = 1
    if (f.minPrice != null) p.min_price = f.minPrice
    if (f.maxPrice != null) p.max_price = f.maxPrice
    if (f.minRating != null) p.min_rating = f.minRating
    if (f.km != null) p.km = f.km
    if (f.features.length) p.features = [...f.features].sort().join(',')
    if (f.sort !== 'near') p.sort = f.sort
    return p
}

export const QUICK = ['open', 'offers', 'under', 'rating']

export function quickOn(f, chip) {
    if (chip === 'open') return f.openNow
    if (chip === 'offers') return f.offers
    if (chip === 'under') return f.maxPrice === QUICK_UNDER && f.minPrice == null
    if (chip === 'rating') return f.minRating === 4
    return false
}

export function quickToggle(f, chip) {
    const on = quickOn(f, chip)
    if (chip === 'open') return { ...f, openNow: !on }
    if (chip === 'offers') return { ...f, offers: !on }
    if (chip === 'under') return { ...f, minPrice: null, maxPrice: on ? null : QUICK_UNDER }
    if (chip === 'rating') return { ...f, minRating: on ? null : 4 }
    return f
}

export const quickLabel = (chip) => ({
    open: t('Open now'),
    offers: t('Offers'),
    under: t('Under {0}').replace('{0}', rupees(QUICK_UNDER)),
    rating: t('4+ ★'),
}[chip] || chip)

export const sortLabel = (s) => t({ cheap: 'Cheapest', rating: 'Top rated', soon: 'Free soonest' }[s] || 'Nearest')
export const featureLabel = (x) => t({ indoor: 'Indoor', parking: 'Parking', floodlights: 'Floodlights', coaching: 'Coaching' }[x] || x)

export function priceBandLabel([min, max]) {
    if (min == null && max != null) return t('Under {0}').replace('{0}', rupees(max))
    if (min != null && max == null) return t('{0}+').replace('{0}', rupees(min))
    if (min != null && max != null) return `${rupees(min)} – ${rupees(max)}`
    return t('Any')
}

/** "₹400/hr" for an hourly place, "From ₹250" for the rest. */
export function resultPrice(x) {
    if (!(Number(x?.from_price) > 0)) return ''
    return (x.unit === 'hour' ? t('{0}/hr') : t('From {0}')).replace('{0}', rupees(x.from_price))
}

/** "1.2 km · ★ 4.6 (212)". */
export function resultLine(x) {
    const n = Number(x?.reviews) || 0
    const parts = []
    if (x?.distance_km != null) parts.push(`${x.distance_km} km`)
    if (Number(x?.rating) > 0) parts.push(n > 0 ? `★ ${x.rating} (${n})` : `★ ${x.rating}`)
    if (x?.distance_km == null && x?.location) parts.push(x.location)
    return parts.join(' · ')
}

/** Where a result opens: a court's page with its free hour today picked, or a place's page. */
export function resultLink(x, now = new Date()) {
    if (x.page !== 'court') return `/places/${x.id}`
    const f = x.free
    const hour = f && Number(f.day) === 0 && f.at ? parseInt(String(f.at), 10) : NaN
    if (Number.isNaN(hour)) return `/courts/${x.id}`
    const day = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`
    return `/courts/${x.id}?date=${day}&start=${hour}&end=${hour + 1}`
}

/** [text] cut where it matches [typed], for bold typed letters: [['Badm', true], ['inton', false]]. */
export function matchParts(text, typed) {
    const q = String(typed || '').trim().toLowerCase()
    const s = String(text || '')
    const at = q ? s.toLowerCase().indexOf(q) : -1
    if (at < 0) return [[s, false]]
    return [[s.slice(0, at), false], [s.slice(at, at + q.length), true], [s.slice(at + q.length), false]].filter(([p]) => p)
}
