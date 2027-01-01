// Halls (booked by the session) and wedding services (priced per job) on the web: the month
// grid, enquiry bodies, enquiries, orders and their terms. Same rules as the customer app
// (kocourt_flutter/lib/screens/places/places_logic.dart, kocourt_shared payment_service.dart).
import { rupees, friendlyDay, clockRange, clock } from './format'

const at = (v) => {
    if (!v) return null
    const d = v instanceof Date ? v : new Date(String(v).replace(' ', 'T'))
    return Number.isNaN(d.getTime()) ? null : d
}
const pad = (n) => String(n).padStart(2, '0')
export const ymd = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
export const ym = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}`

// ── The month grid ───────────────────────────────────────────────────────────

/** The weeks of a month, Monday first; null for days of other months. */
export function monthWeeks(month) {
    const first = new Date(month.getFullYear(), month.getMonth(), 1)
    const days = new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate()
    const lead = (first.getDay() + 6) % 7
    const cells = [...Array(lead).fill(null), ...Array.from({ length: days }, (_, i) => new Date(month.getFullYear(), month.getMonth(), i + 1))]
    while (cells.length % 7) cells.push(null)
    const weeks = []
    for (let i = 0; i < cells.length; i += 7) weeks.push(cells.slice(i, i + 7))
    return weeks
}

/** Calendar days from GET /places/:id/calendar, by date. */
export function calendarDays(reply) {
    const out = {}
    for (const d of Array.isArray(reply?.days) ? reply.days : []) if (d && d.date) out[d.date] = d
    return out
}

/** A hall's date: free (all sessions), some, full, past, or none (no sessions). */
export function dayState(day) {
    const sessions = (day?.sessions || []).filter(Boolean)
    if (!sessions.length) return 'none'
    if (sessions.every(s => s.status === 'past')) return 'past'
    const free = sessions.filter(s => s.status === 'free').length
    if (!free) return 'full'
    return free === sessions.length ? 'free' : 'some'
}

/** A special label on a date (a muhurtham day), from any of its sessions. */
export const dayLabel = (day) => (day?.sessions || []).map(s => String(s?.label || '').trim()).find(Boolean) || null

export const sessionWord = (status) => ({ free: 'Free', booked: 'Booked', held: 'Taken', blocked: 'Not available', past: 'Past' }[status] || status)

export const listedTotal = (sessions) => sessions.reduce((sum, s) => sum + (Number(s.price) || 0), 0)

/** A service's date: 'free' (room left), 'full' (booked, held or not working), 'past', 'none'. */
export function serviceDayState(day) {
    if (!day) return 'none'
    if (day.status === 'past') return 'past'
    return day.status === 'free' && Number(day.left || 0) > 0 ? 'free' : 'full'
}

/** "6 AM – 2 PM", or "6 PM – 1 AM (next day)", from two 'HH:MM'. */
// The meals of a function day, in order: [key, words, from, to]. A day's hours run from its first
// chosen meal to its last; no meal chosen means hours of the family's own (same as the app).
export const mealTimes = [
    ['breakfast', 'Breakfast', '06:00', '11:00'],
    ['lunch', 'Lunch', '11:00', '16:00'],
    ['dinner', 'Dinner', '17:00', '23:00'],
]

// The functions a family picks first, and what each usually needs: [days from the main date,
// the part of the function, its meals]. A wedding is the reception dinner the evening before,
// then the muhurtham breakfast and lunch on the day.
export const functionPlans = {
    Wedding: [[-1, 'Reception', ['dinner']], [0, 'Muhurtham', ['breakfast', 'lunch']]],
    Reception: [[0, 'Reception', ['dinner']]],
    Engagement: [[0, 'Engagement', ['lunch']]],
    Housewarming: [[0, 'Housewarming', ['breakfast', 'lunch']]],
    Birthday: [[0, 'Birthday', ['dinner']]],
    'Naming ceremony': [[0, 'Naming ceremony', ['lunch']]],
    'Puberty function': [[0, 'Puberty function', ['lunch']]],
    Party: [[0, 'Party', ['dinner']]],
    Meeting: [[0, 'Meeting', ['lunch']]],
}

// Sets a date's from/to from its meals (left alone for hours of the family's own).
export function syncHours(d) {
    const chosen = mealTimes.filter(m => d.meals.includes(m[0]))
    if (chosen.length) { d.from = chosen[0][2]; d.to = chosen.at(-1)[3] }
    return d
}

export const serviceDate = (date, meals = ['breakfast', 'lunch', 'dinner'], part = '') => syncHours({ date, meals: [...meals], part, from: '06:00', to: '23:00' })

// Turns a meal on or off; the last meal stays (use "Other time" instead).
export function toggleMeal(d, key) {
    if (d.meals.includes(key)) { if (d.meals.length > 1) d.meals = d.meals.filter(m => m !== key) } else d.meals = [...d.meals, key]
    return syncHours(d)
}

// The dates a function needs from its main date, skipping days not open (open(date) says).
export function functionPlan(fn, mainDate, open = () => true) {
    const [y, m, d] = mainDate.split('-').map(Number)
    const out = []
    for (const [offset, part, meals] of functionPlans[fn] || []) {
        const day = new Date(y, m - 1, d + offset)
        const key = `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`
        if (offset !== 0 && !open(key)) continue
        out.push(serviceDate(key, meals, part))
    }
    return out
}

// The plan for the business, one line a day: "Sat 25 Jan · Reception: Dinner".
export function planNote(dates, t = (x) => x, dayWord = (x) => x) {
    return dates.filter(d => d.part || d.meals.length).map(d => {
        const meals = mealTimes.filter(m => d.meals.includes(m[0])).map(m => t(m[1])).join(' + ')
        return `${dayWord(d.date)}${d.part ? ` · ${t(d.part)}` : ''}: ${meals || hoursLine(d.from, d.to)}`
    }).join('\n')
}

export function hoursLine(from, to) {
    const c = (t) => {
        const [h, m = '00'] = String(t).split(':')
        const n = Number(h) || 0
        return `${n % 12 || 12}${m === '00' ? '' : `:${m}`} ${n < 12 ? 'AM' : 'PM'}`
    }
    return `${c(from)} – ${c(to)}${to <= from ? ' (next day)' : ''}`
}

// ── Enquiries ────────────────────────────────────────────────────────────────

export const eventTypes = ['Wedding', 'Reception', 'Engagement', 'Birthday', 'Party', 'Meeting']

function eventChecks(eventType, guests, message) {
    const event = String(eventType || '').trim()
    if (event.length < 2) return { error: 'Say what the event is' }
    if (event.length > 60) return { error: 'Keep the event under 60 characters' }
    const g = String(guests ?? '').trim()
    const n = g === '' ? null : Number(g)
    if (g !== '' && (!Number.isInteger(n) || n <= 0 || n > 100000)) return { error: 'Enter the number of guests' }
    if (String(message || '').trim().length > 500) return { error: 'Keep the message under 500 characters' }
    return { event, guests: n, message: String(message || '').trim() }
}

/** The date a calendar session is booked on. A wedding package starts the day before it. */
export const sessionDate = (s) => (/^\d{4}-\d{2}-\d{2}$/.test(String(s?.date || '')) ? s.date : String(s?.start || '').slice(0, 10))

/**
 * A session's hours on its date, like the app: "6 AM–3 PM", "4 PM–1 AM (next day)",
 * or for a wedding package "3 PM the day before – 2 PM". Words come back for t().
 */
export function sessionTimes(s, tr = (x) => x) {
    const a = String(s?.start || ''), b = String(s?.end || '')
    if (a.length < 16 || b.length < 16) return ''
    const d = sessionDate(s)
    const at = (x) => new Date(x.replace(' ', 'T'))
    if (a.slice(0, 10) < d) return `${clock(at(a))} ${tr('the day before')} – ${clock(at(b))}`
    return clockRange(at(a), at(b)) + (b.slice(0, 10) > d ? ` ${tr('(next day)')}` : '')
}

/** Body for POST /places/:id/enquiries to a hall, or { error }. */
export function enquiryBody({ sessions, eventType, guests, message, spaceId }) {
    if (!sessions?.length) return { error: 'Choose at least one session' }
    const c = eventChecks(eventType, guests, message)
    if (c.error) return c
    return {
        body: {
            ...(spaceId ? { sub_court_id: spaceId } : {}),
            sessions: sessions.map(s => ({ date: sessionDate(s), session_id: s.session_id })),
            event_type: c.event,
            ...(c.guests ? { guests: c.guests } : {}),
            ...(c.message ? { message: c.message } : {}),
        },
    }
}

/** Body for POST /places/:id/enquiries to a service, or { error }. dates: [{date, from, to}]. */
export function serviceEnquiryBody({ dates, eventType, guests, message, venueCourtId, venueText = '', siteVisit = null, homeWork = false }) {
    if (!dates?.length) return { error: 'Choose at least one date' }
    if (dates.length > 7) return { error: 'Choose up to 7 dates' }
    const c = eventChecks(eventType, guests, '')
    if (c.error) return homeWork && c.error === 'Say what the event is' ? { error: 'Say what work you need' } : c
    const where = String(venueText || '').trim()
    if (!venueCourtId && where.length < 3) return { error: homeWork ? 'Enter the address of the site' : 'Say where the event is: your hall, or an address' }
    const first = [...dates].map(d => d.date).sort()[0]
    if (siteVisit && siteVisit.date > first) return { error: 'The site visit must be before the work starts' }
    if (where.length > 200) return { error: 'Keep the address under 200 characters' }
    const note = String(message || '').trim()
    if (note.length > 500) return { error: 'Keep the message under 500 characters' }
    return {
        body: {
            dates: [...dates].sort((a, b) => a.date.localeCompare(b.date)).map(d => ({ date: d.date, from: d.from, to: d.to })),
            event_type: c.event,
            ...(c.guests ? { guests: c.guests } : {}),
            ...(venueCourtId ? { venue_court_id: venueCourtId } : { venue_text: where }),
            ...(note ? { message: note } : {}),
            ...(siteVisit ? { site_visit: { date: siteVisit.date, window: siteVisit.window } } : {}),
        },
    }
}

// ── Site visit before the quote (painters, masons, CCTV, solar…) ─────────────

/** The parts of the day a customer can ask for, with their hours (ServiceBooking::VISIT_WINDOWS). */
export const visitWindows = [['morning', '9 AM – 12 PM'], ['afternoon', '12 – 4 PM'], ['evening', '4 – 7 PM']]

/** Days for the visit, as YYYY-MM-DD: today to 14 days ahead, on or before the first work date. */
export function siteVisitDays(firstWorkDate, now = new Date()) {
    const out = []
    for (let i = 0; i <= 14; i++) {
        const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + i)
        const key = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
        if (key <= firstWorkDate) out.push(key)
    }
    return out
}

/** "Site visit: Sat 3 Jan, 10:30 AM", or what was asked while the business has not set a time. */
export function siteVisitLine(e, tr = (x) => x, now = new Date()) {
    const v = e?.site_visit
    if (!v) return null
    if (v.at) return tr('Site visit: {0}, {1}').replace('{0}', friendlyDay(v.at, now)).replace('{1}', clock(at(v.at)))
    if (!v.wanted_on) return null
    return tr('Site visit asked for {0}, {1}. Waiting for a time.').replace('{0}', friendlyDay(`${v.wanted_on} 00:00:00`, now)).replace('{1}', tr(v.window || ''))
}

/** How many businesses one enquiry can go to (Enquiry::MAX_SEVERAL on the server). */
export const maxSeveral = 3

/** Others of the same kind to ask too, from GET /places for the first date: not this one, with room. */
export const otherChoices = (reply, selfId, limit = 6) =>
    (Array.isArray(reply?.places) ? reply.places : []).filter(p => p && p.id !== selfId && Number(p.free_sessions ?? 1) > 0).slice(0, limit)

/** Halls the customer has booked, to say where a service should come (booked session enquiries). */
export function bookedHalls(enquiries) {
    const out = new Map()
    for (const e of enquiries || []) {
        if (e.status !== 'booked' || e.model === 'quote' || !e.place_id) continue
        const had = out.get(e.place_id)
        const dates = new Set([...(had?.dates || []), ...(e.sessions || []).map(s => s?.date).filter(Boolean)])
        out.set(e.place_id, { placeId: e.place_id, name: e.place || 'Your hall', dates: [...dates].sort() })
    }
    return [...out.values()]
}

/** The line under "Your enquiries" on My bookings, the same as the app: quotes to pay first. */
export function enquiriesLine(rows, tr = (x) => x, now = new Date()) {
    const pay = rows.filter((e) => canPayQuote(e, now)).length
    const waiting = rows.filter((e) => e.status === 'new').length
    const parts = [
        ...(pay ? [tr(pay === 1 ? '{0} quote to pay' : '{0} quotes to pay').replace('{0}', pay)] : []),
        ...(waiting ? [tr('{0} waiting for a reply').replace('{0}', waiting)] : []),
    ]
    return parts.length ? parts.join(' · ') : tr('All answered')
}

export const myEnquiries = (reply) => (Array.isArray(reply?.enquiries) ? reply.enquiries.filter(Boolean) : [])

export const enquiryWord = (status) => ({
    new: 'Waiting for the place', quoted: 'Price ready', booked: 'Booked', declined: 'Not available', expired: 'Expired', withdrawn: 'Withdrawn',
}[status] || status)

export const enquiryOpen = (e) => e.status === 'new' || e.status === 'quoted'

/** A quote can be paid while it is open and has not run out. */
export function canPayQuote(e, now = new Date()) {
    if (e.status !== 'quoted' || !e.quote) return false
    const until = at(e.quote.expires_at)
    return !until || until > now
}

/** The first session's start, for dates on the checkout terms. */
export function firstStart(e) {
    const starts = (e.sessions || []).map(s => at(s?.start)).filter(Boolean)
    return starts.length ? new Date(Math.min(...starts)) : null
}

/** One line per date: "Sat 20 Mar 2027 · Morning, Evening". */
export function enquiryLines(e, now = new Date()) {
    const byDate = new Map()
    for (const s of e.sessions || []) if (s?.date) byDate.set(s.date, [...(byDate.get(s.date) || []), s.name || ''])
    return [...byDate].map(([date, names]) => `${friendlyDay(`${date} 00:00:00`, now)} · ${names.join(', ')}`)
}

/** Enquiries sent together (one request_key) in one group; priced ones first, cheapest first. */
export function enquiryGroups(rows) {
    const groups = new Map()
    for (const e of rows) {
        const key = e.request_key ? e.request_key : `e${e.id}`
        groups.set(key, [...(groups.get(key) || []), e])
    }
    const price = (e) => (e.status === 'quoted' && e.quote && Number.isFinite(Number(e.quote.price)) ? Number(e.quote.price) : Infinity)
    return [...groups.values()].map(g => [...g].sort((a, b) => price(a) - price(b)))
}

/** The cheapest priced quote's id in a group, for the "lowest price" mark; null with fewer than two prices. */
export function cheapestQuote(group) {
    const quoted = group.filter(e => e.status === 'quoted' && e.quote && Number.isFinite(Number(e.quote.price)))
    if (quoted.length < 2) return null
    return [...quoted].sort((a, b) => Number(a.quote.price) - Number(b.quote.price))[0].id
}

/** A withdrawn enquiry whose request was booked with another business reads "You chose another". */
export function enquiryWordAmong(e, all) {
    if (e.status === 'withdrawn' && e.request_key && all.some(o => o.id !== e.id && o.request_key === e.request_key && o.status === 'booked')) return 'You chose another'
    return enquiryWord(e.status)
}

/** Open enquiries sent together with this one. */
export const siblingsOpen = (e, all) => (e.request_key ? all.filter(o => o.id !== e.id && o.request_key === e.request_key && enquiryOpen(o)).length : 0)

// ── Orders (GET /places/orders/:id) ──────────────────────────────────────────

export const installment = (order, kind) => (order?.installments || []).find(i => i?.kind === kind) || null

export const paidSoFar = (order) => (order?.installments || []).filter(i => i?.status === 'paid').reduce((s, i) => s + (Number(i.amount) || 0), 0)

/** { text, late } for the balance on the ticket, or null when nothing is owed. */
export function balanceLine(order, now = new Date()) {
    const b = installment(order, 'balance')
    if (!b || b.status !== 'due') return null
    const due = at(b.due_at)
    const amount = rupees(b.amount)
    if (!due) return { text: `${amount} balance due`, late: false }
    const late = new Date(due.getFullYear(), due.getMonth(), due.getDate()) < new Date(now.getFullYear(), now.getMonth(), now.getDate())
    return { text: late ? `${amount} balance was due ${friendlyDay(due, now)}` : `${amount} due by ${friendlyDay(due, now)}`, late }
}

export const canPayBalance = (order) => order?.status === 'confirmed' && order?.balance_online === true && installment(order, 'balance')?.status === 'due'

/** The share of the advance a cancellation now would return (0–100), or null when it can't be cancelled here. */
export function refundPercentNow(terms, first, now = new Date()) {
    if (!terms || terms['cancellation.enabled'] !== true || !first) return null
    const hours = (first - now) / 3600000
    const full = Number(terms['cancellation.full_hours']) || 0
    const partial = Number(terms['cancellation.partial_hours']) || 0
    if (hours >= full) return 100
    if (partial > 0 && hours >= partial) return Number(terms['cancellation.partial_percent']) || 0
    return Number(terms['cancellation.late_percent']) || 0
}

/** "Sat 15 May 2027 · 6 AM–3 PM", with "(ends next day)", for the confirmed sessions of an order (all of them with `all`, for a cancelled one). */
export const orderSessionLines = (order, now = new Date(), all = false) => (order?.sessions || [])
    .filter(s => s && (all || s.status === 'confirmed'))
    .map(s => {
        const a = at(s.start), b = at(s.end)
        return `${friendlyDay(a, now)} · ${clockRange(a, b)}${a && b && a.getDate() !== b.getDate() ? ' (ends next day)' : ''}`
    })

export function orderFirstStart(order) {
    const starts = (order?.sessions || []).map(s => at(s?.start)).filter(Boolean)
    return starts.length ? new Date(Math.min(...starts)) : null
}

/** The order a booked enquiry became, for its ticket. */
export const bookedPaymentId = (e) => (Number(e?.payment_id) > 0 ? Number(e.payment_id) : null)

/** The cancellation terms as dates, for the checkout and the ticket. */
export function dayTermLines(policy, eventStart, now = null) {
    if (!policy || policy['cancellation.enabled'] !== true) {
        return ['This place does not take cancellations online', 'If the place cancels, you get the full amount back']
    }
    const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
    const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
    const before = (hours) => new Date(eventStart.getTime() - Math.round(hours) * 3600000)
    const day = (hours) => { const d = before(hours); return `${DAYS[d.getDay()]} ${d.getDate()} ${MONTHS[d.getMonth()]} ${d.getFullYear()}` }
    const full = Number(policy['cancellation.full_hours']) || 0
    const partial = Number(policy['cancellation.partial_hours']) || 0
    const partialPct = Number(policy['cancellation.partial_percent']) || 0
    const late = Number(policy['cancellation.late_percent']) || 0
    const open = (hours) => !now || before(hours) > now
    const fullOpen = open(full)
    const partialOpen = partial > 0 && partial < full && partialPct > 0 && open(partial)
    const lateLine = late === 0 ? 'no refund' : `${late}% refund`
    return [
        ...(fullOpen ? [`Cancel by ${day(full)}: full refund`] : []),
        ...(partialOpen ? [`Cancel by ${day(partial)}: ${partialPct}% refund`] : []),
        fullOpen || partialOpen ? `After that: ${lateLine}` : `Cancel now: ${lateLine}`,
        'If the place cancels, you get the full amount back',
        `Refunds reach your payment method in about ${policy['refund.expected_days']} working days`,
    ]
}
