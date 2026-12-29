// Saved places, "Tell me when it frees up", Book again and reminder choices: the same rules as the
// app's saved_logic.dart (docs/discovery/DISCOVERY.md).
import axios from 'axios'
import { ref } from 'vue'
import { t, lang } from '../i18n'
import { rupees } from './format'
import { SECTION_TABS } from './sections'

const tab = (key) => t(SECTION_TABS[key] || key)

/** The customer's saved place ids, asked for once per sign-in and shared by every heart. */
export const savedIds = ref(new Set())
let askedFor = null
export async function loadSavedIds(userId) {
    if (!userId || askedFor === userId) return
    askedFor = userId
    try {
        const res = await axios.get('/favorites', { params: { user_id: userId } })
        savedIds.value = new Set((res.data?.ids || []).map(Number))
    } catch { askedFor = null }
}
/** Saves or unsaves [placeId]; the heart changes at once and the server's answer settles it. */
export async function toggleSaved(placeId, userId) {
    const id = Number(placeId)
    const before = savedIds.value.has(id)
    const next = new Set(savedIds.value)
    before ? next.delete(id) : next.add(id)
    savedIds.value = next
    try {
        const res = await axios.post('/favorites', { user_id: userId, court_id: id })
        const s = new Set(savedIds.value)
        res.data?.favorited ? s.add(id) : s.delete(id)
        savedIds.value = s
        return !!res.data?.favorited
    } catch {
        const s = new Set(savedIds.value)
        before ? s.add(id) : s.delete(id)
        savedIds.value = s
        throw new Error('save failed')
    }
}

/** The section chips over Saved: All, then each section with how many. */
export function savedChips(places) {
    const counts = new Map()
    for (const p of places) counts.set(p.section || 'sports', (counts.get(p.section || 'sports') || 0) + 1)
    return [{ key: 'all', label: t('All'), count: places.length }, ...[...counts].map(([key, count]) => ({ key, label: tab(key), count }))]
}
export const savedIn = (places, chip) => (chip === 'all' ? places : places.filter(p => (p.section || 'sports') === chip))

const clockOf = (h) => {
    const h12 = h % 12 === 0 ? 12 : h % 12
    return { n: h12, half: h < 12 ? 'AM' : 'PM' }
}
/** "6–8 PM", "11 AM–1 PM", like the app's clockRange. */
export function hoursLabel(start, end) {
    const a = clockOf(start), b = clockOf(end)
    return a.half === b.half ? `${a.n}–${b.n} ${b.half}` : `${a.n} ${a.half}–${b.n} ${b.half}`
}

const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
const TA_WEEKDAYS = ['ஞாயிறு', 'திங்கள்', 'செவ்வாய்', 'புதன்', 'வியாழன்', 'வெள்ளி', 'சனி']
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const FULL_DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']
const parseDay = (ymd) => {
    const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(ymd || ''))
    return m ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3])) : null
}

/** "Today", "Tomorrow", or "Sat 4 Jan". */
export function dayLabel(ymd, now = new Date()) {
    const d = parseDay(ymd)
    if (!d) return ''
    const diff = Math.round((d - new Date(now.getFullYear(), now.getMonth(), now.getDate())) / 86400000)
    if (diff === 0) return t('Today')
    if (diff === 1) return t('Tomorrow')
    return `${(lang.value === 'ta' ? TA_WEEKDAYS : WEEKDAYS)[d.getDay()]} ${d.getDate()} ${t(MONTHS[d.getMonth()])}`
}

/** "Tomorrow · 6–8 PM · any court". */
export function watchLine(w, now = new Date()) {
    const start = Number(w.start_hour) || 0
    const end = Number(w.end_hour) || start + 1
    return [dayLabel(w.day, now), hoursLabel(start, end), (w.sub_court || '').trim() || t('any court')].filter(Boolean).join(' · ')
}
export const watchTold = (w) => w.state === 'told'

const hourOf = (dt) => {
    const m = /(\d{2}):(\d{2})/.exec(String(dt || '').split(' ').pop())
    return m ? Number(m[1]) : null
}
const clock = (h) => { const c = clockOf(h); return `${c.n} ${c.half}` }

/** "Tuesday 6 PM at Smash Arena?" */
export function againTitle(a) {
    const d = parseDay(a.date)
    const h = hourOf(a.start)
    return t('{0} {1} at {2}?').replace('{0}', d ? t(FULL_DAYS[d.getDay()]) : '').replace('{1}', h == null ? '' : clock(h)).replace('{2}', a.venue || '')
}
/** "You played there 3 times in the last 5 weeks. Court A is free." */
export function againLine(a) {
    const played = t('You played there {0} times in the last 5 weeks.').replace('{0}', Number(a.weeks) || 2)
    const court = (a.sub_court || '').trim()
    return `${played} ${court ? t('{0} is free.').replace('{0}', court) : t('A court is free.')}`
}
/** "Book ₹320": the offer price when an offer covers that hour. */
export function againButton(a) {
    const price = Number(a.offer_price) > 0 ? a.offer_price : a.price
    return Number(price) > 0 ? t('Book {0}').replace('{0}', rupees(price)) : t('Book')
}
/** The court page with those hours (and that court) picked. */
export function againLink(a) {
    const h = hourOf(a.start)
    const hours = Number(a.hours) || 1
    const q = new URLSearchParams({ date: a.date })
    if (h != null) { q.set('start', h); q.set('end', h + hours) }
    if (a.sub_court_id != null) q.set('space', a.sub_court_id)
    return `/courts/${a.court_id}?${q}`
}
export const againKey = (a) => `${a.court_id}:${a.date}:${a.start}`
export const AGAIN_HIDDEN_KEY = 'kocourt_book_again_hidden'

export const REMINDER_LEADS = [0, 60, 120, 240, 1440]
export function leadLabel(m) {
    if (m === 0) return t('Off')
    if (m === 60) return t('1 hour before')
    if (m === 1440) return t('1 day before')
    return t('{0} hours before').replace('{0}', m / 60)
}
