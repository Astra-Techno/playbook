// The business side on the web: setup for every kind, the month calendar and diary, and the
// licence check. Same rules as the Partner app (kocourt_owner/lib/screens/owner/place_fields.dart,
// appointment_fields.dart, visit_fields.dart, licence_fields.dart).
import { rupees } from './format'

const int = (v) => { const n = typeof v === 'number' ? v : parseInt(String(v ?? '').trim(), 10); return Number.isFinite(n) ? Math.trunc(n) : null }
const num = (v) => { const s = String(v ?? '').replace(/,/g, '').trim(); if (s === '') return null; const n = Number(s); return Number.isFinite(n) ? n : null }
const pad = (n) => String(n).padStart(2, '0')

// ── Kinds and setup ───────────────────────────────────────────────────────────

/** The kinds a business can be (from GET /places/:id/setup), grouped by sector, bookable ones. */
export function kindGroups(setup) {
    const groups = new Map()
    for (const c of Array.isArray(setup?.categories) ? setup.categories : []) {
        if (!c || c.bookable === false) continue
        const key = c.sector || 'other'
        if (!groups.has(key)) groups.set(key, { key, label: c.sector_label || 'Other', label_ta: c.sector_label_ta, kinds: [] })
        groups.get(key).kinds.push(c)
    }
    return [...groups.values()]
}

export const categoryOf = (setup, key) => (Array.isArray(setup?.categories) ? setup.categories.find(c => c?.key === key) : null) || null

/** The detail fields of a kind: key, label, type (bool, number, enum), options. */
export const detailFields = (category) => (Array.isArray(category?.details) ? category.details.filter(Boolean) : [])

/** What still stops customers booking, from the server's `ready` list, in plain words. */
export function missingSteps(setup) {
    const words = {
        kind: 'Choose what kind of business this is',
        profile: 'Save the details and terms',
        sessions: 'Add at least one session, with its price',
        events_at_once: 'Say how many events you can cover at the same time',
        at_once: 'Say how many customers you serve at once',
        menu: 'Add at least one service to your menu',
        per_window: 'Say how many visits you can make in each window',
        location: 'Set your location on the map in Edit Venue, so customers know how far you travel',
        batches: 'Add at least one batch, with its days, time, seats and fee',
        licence: 'Send your licence for KoCourt to check',
    }
    const waiting = setup?.licence?.state === 'pending'
    return (Array.isArray(setup?.ready) ? setup.ready : [])
        .map(k => (k === 'licence' && waiting ? 'KoCourt is checking your licence (up to two working days)' : words[k]))
        .filter(Boolean)
}

/** 'HH:MM' from what the owner typed: "6", "6:30", "06:30", "18" all work; null if not a time. */
export function cleanClock(text) {
    const m = /^\s*(\d{1,2})(?::(\d{2}))?\s*$/.exec(String(text ?? ''))
    if (!m) return null
    const h = Number(m[1]), min = Number(m[2] ?? 0)
    if (h > 23 || min > 59) return null
    return `${pad(h)}:${pad(min)}`
}

/** A session that ends at or before it starts runs past midnight. */
export const endsNextDay = (start, end) => String(end) <= String(start)

const c12 = (t) => {
    const [hh, mm = '00'] = String(t ?? '').split(':')
    const h = Number(hh) || 0
    return `${h % 12 === 0 ? 12 : h % 12}${mm === '00' ? '' : `:${mm}`} ${h < 12 ? 'AM' : 'PM'}`
}

/** Whether a session starts on the evening before its date (a wedding package). */
export const startsDayBefore = (s) => s?.starts_day_before === true || s?.starts_day_before === 1

/** "6 AM – 3 PM", "4 PM – 1 AM (next day)" or "3 PM (day before) – 2 PM", the same as the business app. */
export const sessionHours = (s) => (startsDayBefore(s)
    ? `${c12(s?.start_time)} (day before) – ${c12(s?.end_time)}`
    : `${c12(s?.start_time)} – ${c12(s?.end_time)}${s?.ends_next_day === true || s?.ends_next_day === 1 ? ' (next day)' : ''}`)

/** "6 AM", "4:30 PM" from "06:00" or "16:30:00". */
export const hour12 = c12

/** Kinds whose families book a wedding from the afternoon before to the wedding afternoon. */
export const weddingHallKinds = ['hall', 'temple_hall', 'community_hall']

/** A ready-made wedding package: reception from 3 PM the day before, muhurtham, out by 2 PM. */
export const weddingPackage = (name = 'Wedding (reception + muhurtham)') => ({ name, start_time: '15:00', end_time: '14:00', starts_day_before: true })

/** A special-date rate: "₹60,000", "20% off" or "10% more". */
export function rateWords(rate) {
    const price = num(rate?.price)
    if (price != null) return rupees(price)
    const pct = num(rate?.percent) || 0
    return `${Math.abs(pct)}% ${pct < 0 ? 'off' : 'more'}`
}

/** The body for PUT /places/:id/setup. Details keep only filled-in values of this kind. */
export function setupBody({ category, model, capacity, details, fields, advancePercent, balanceDueDays, balanceOnline, instantBooking, gstRegistered, gstin, service = {}, hours = {} }) {
    const clean = {}
    for (const f of fields) {
        const value = details[f.key]
        if (value == null || value === '') continue
        if (f.type === 'number') { const n = int(value); if (n != null) clean[f.key] = n }
        else if (f.type === 'bool') { if (typeof value === 'boolean') clean[f.key] = value }
        else clean[f.key] = String(value)
    }
    const timed = model === 'appointment' || model === 'visit'
    const body = {
        category, capacity: int(capacity), details: clean,
        advance_percent: num(advancePercent), balance_due_days: int(balanceDueDays), balance_online: !!balanceOnline,
        // A service always quotes first; appointments and visits are booked straight away.
        instant_booking: model === 'quote' ? false : (timed || !!instantBooking),
        gst_registered: !!gstRegistered, gstin: String(gstin || '').trim().toUpperCase(),
    }
    if (model === 'quote') Object.assign(body, { events_at_once: int(service.eventsAtOnce), price_from: num(service.priceFrom), area_km: int(service.areaKm) })
    if (timed) {
        Object.assign(body, { open_time: hours.openTime, close_time: hours.closeTime, closed_days: [...(hours.closedDays || [])].sort((a, b) => a - b) })
        if (model === 'appointment') body.at_once = int(hours.atOnce)
        else Object.assign(body, { per_window: int(hours.perWindow), area_km: int(hours.areaKm) })
    }
    return body
}

/** The body for adding or changing a session, or the first thing wrong with it. */
export function sessionBody({ name, start, end, price, spaceId = null, dayBefore = false }) {
    const n = String(name || '').trim().replace(/\s+/g, ' ')
    if (n.length < 2 || n.length > 40) return { body: null, error: 'Name the session: Morning, Evening, Full day…' }
    const s = cleanClock(start), e = cleanClock(end)
    if (!s || !e) return { body: null, error: 'Enter the start and end times, like 6 or 16:30' }
    if (s === e && !dayBefore) return { body: null, error: 'A session must end after it starts' }
    if (dayBefore && e > s) return { body: null, error: 'A session can be at most 24 hours long' }
    const p = num(price)
    if (p == null || p <= 0) return { body: null, error: 'Enter the price for the session' }
    return { body: { name: n, start_time: s, end_time: e, ends_next_day: !dayBefore && endsNextDay(s, e), starts_day_before: !!dayBefore, price: p, ...(spaceId ? { sub_court_id: spaceId } : {}) }, error: null }
}

/** The body for a special-date rate (a fixed price, or a percent up or down), or what is wrong. */
export function rateBody({ from, to, sessionId = null, mode, value, label }) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(String(from || ''))) return { body: null, error: 'Choose the first date' }
    const last = to || from
    if (last < from) return { body: null, error: 'The last date cannot be before the first' }
    const v = num(value)
    if (mode === 'price') { if (v == null || v <= 0) return { body: null, error: 'Enter the price for these dates' } }
    else if (v == null || v === 0 || v < -90 || v > 500) return { body: null, error: 'Enter a percent from -90 to 500: minus for less, like -20' }
    const l = String(label || '').trim()
    if (l.length > 40) return { body: null, error: 'Keep the label under 40 characters' }
    return { body: { date_from: from, date_to: last, session_id: sessionId, ...(mode === 'price' ? { price: v } : { percent: v }), label: l }, error: null }
}

export const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']

export const optionWord = (o) => ({
    none: 'None', partial: 'Partly', full: 'Fully', optional: 'Optional', mandatory: 'Must use the hall’s',
    allowed: 'Allowed', in_house: 'Only the hall’s own', not_allowed: 'Not allowed', veg: 'Veg', non_veg: 'Non-veg', both: 'Veg and non-veg',
}[o] || o)

// ── Month calendar and diary ──────────────────────────────────────────────────

export const ym = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}`

/** The days of a month reply, by date. */
export const daysByDate = (reply) => Object.fromEntries((Array.isArray(reply?.days) ? reply.days : []).filter(d => d?.date).map(d => [d.date, d]))

/** A place's day: 'free' (all sessions free), 'some', 'full', 'past' or 'none'. */
export function dayState(day) {
    const states = (Array.isArray(day?.sessions) ? day.sessions : []).map(s => String(s?.status))
    if (!states.length) return 'none'
    if (states.every(s => s === 'past')) return 'past'
    const free = states.filter(s => s === 'free').length
    return free === states.length ? 'free' : free === 0 ? 'full' : 'some'
}

/** A service's day: 'free' (nothing on), 'some' (work, room left), 'full', 'blocked' or 'past'. */
export function serviceDayState(day) {
    if (!day) return 'none'
    const s = String(day.status)
    if (s === 'past' || s === 'blocked') return s
    if (s === 'booked' || s === 'held') return 'full'
    return (day.events?.length || day.quotes?.length) ? 'some' : 'free'
}

export const statusWord = (s) => ({ free: 'Free', booked: 'Booked', held: 'Held for a quote', blocked: 'Blocked', past: 'Past' }[s] || s)

/** "6 AM – 2 PM" from two 'YYYY-MM-DD HH:MM:SS' times, with "(next day)" past midnight. */
export function eventHours(start, end) {
    const a = String(start ?? ''), b = String(end ?? '')
    if (a.length < 16 || b.length < 16) return ''
    return sessionHours({ start_time: a.slice(11, 16), end_time: b.slice(11, 16), ends_next_day: b.slice(0, 10) > a.slice(0, 10) })
}

/** The day after a date, as 'YYYY-MM-DD 00:00:00' (a whole-day block ends there). */
export function nextDayStart(date) {
    const [y, m, d] = String(date).split('-').map(Number)
    const n = new Date(y, m - 1, d + 1)
    return `${n.getFullYear()}-${pad(n.getMonth() + 1)}-${pad(n.getDate())} 00:00:00`
}

function money(total, advance, method) {
    const t = num(total)
    if (t == null || t < 0) return { error: 'Enter the total agreed' }
    const a = String(advance ?? '').trim() === '' ? 0 : num(advance)
    if (a == null || a < 0) return { error: 'Enter the advance paid, or leave it blank' }
    if (a > t) return { error: 'The advance cannot be more than the total' }
    if (a > 0 && !method) return { error: 'Say how the advance was paid: cash or UPI' }
    return { t, a }
}

/** The body for POST /places/:id/diary at a place (by the session), or why it can't be sent. */
export function diaryBody({ date, sessionIds, spaceId = null, name, phone, event, guests, total, advance, method, notes }) {
    if (!sessionIds.length) return { body: null, error: 'Choose the sessions booked' }
    if (String(name).trim().length < 2) return { body: null, error: 'Enter the customer’s name' }
    if (String(event).trim().length < 2) return { body: null, error: 'Say what the event is' }
    const m = money(total, advance, method)
    if (m.error) return { body: null, error: m.error }
    const g = int(guests)
    return { body: {
        date, session_ids: sessionIds, ...(spaceId ? { sub_court_id: spaceId } : {}),
        customer_name: String(name).trim(), customer_phone: String(phone || '').replace(/\D/g, ''), event_type: String(event).trim(),
        ...(g != null ? { guests: g } : {}), total: m.t, advance_paid: m.a, ...(m.a > 0 ? { method } : {}), notes: String(notes || '').trim(),
    }, error: null }
}

/** The body for POST /places/:id/diary at a service: a job taken by phone, on up to 7 dates. */
export function serviceDiaryBody({ dates, name, phone, event, guests, venue, total, advance, method, notes }) {
    if (!dates.length) return { body: null, error: 'Choose the dates' }
    if (dates.length > 7) return { body: null, error: 'Up to 7 dates in one job' }
    if (dates.some(d => d.to <= d.from && d.to !== '00:00')) return { body: null, error: 'Each date must end after it starts' }
    if (String(name).trim().length < 2) return { body: null, error: 'Enter the customer’s name' }
    if (String(event).trim().length < 2) return { body: null, error: 'Say what the event is' }
    if (String(venue).trim().length < 3) return { body: null, error: 'Say where the event is: the hall or the address' }
    const m = money(total, advance, method)
    if (m.error) return { body: null, error: m.error }
    const g = int(guests)
    const sorted = [...dates].sort((x, y) => `${x.date} ${x.from}`.localeCompare(`${y.date} ${y.from}`))
    return { body: {
        dates: sorted.map(d => ({ date: d.date, from: d.from, to: d.to })),
        customer_name: String(name).trim(), customer_phone: String(phone || '').replace(/\D/g, ''), event_type: String(event).trim(),
        ...(g != null ? { guests: g } : {}), venue_text: String(venue).trim(), total: m.t, advance_paid: m.a, ...(m.a > 0 ? { method } : {}), notes: String(notes || '').trim(),
    }, error: null }
}

// ── Licence ───────────────────────────────────────────────────────────────────

export const licenceTitle = (state) => ({
    pending: 'Waiting for KoCourt to check your licence', approved: 'Licence checked', expiring: 'Licence ends soon',
    expired: 'Licence ran out', rejected: 'Licence not approved',
}[state] || 'Send your licence')

/** "31 Mar 2028" for "2028-03-31"; null for none. */
export function untilWords(ymd) {
    const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(ymd || ''))
    if (!m) return null
    return `${Number(m[3])} ${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][Number(m[2]) - 1]} ${m[1]}`
}

/** The line under the title. */
export function licenceLine(licence) {
    const until = untilWords(licence?.approved?.valid_until)
    switch (licence?.state) {
        case 'pending': return 'We check it within two working days. Customers can find you once it is approved.'
        case 'approved': return until ? `Customers can find you. Valid until ${until}.` : 'Customers can find you. It has no end date.'
        case 'expiring': return `It ends on ${until}. Send the renewed one now, so customers can still find you.`
        case 'expired': return `Customers can't find you since it ended on ${until}. Send the renewed one.`
        case 'rejected': return "Customers can't find you yet. Fix what is below and send it again."
        default: return 'Customers can find you once KoCourt has checked it. It takes up to two working days.'
    }
}

/** Whether the form to send one comes first (nothing in force, nothing waiting). */
export const licenceFormFirst = (licence) => ['none', 'rejected', 'expired'].includes(licence?.state)

/** The fields for POST /places/:id/licence (the photo goes with them), or the first thing to fix. */
export function licenceBody({ number, holderName, issuedBy, validUntil, noEndDate, hasPhoto, today = new Date() }) {
    const n = String(number || '').trim().replace(/\s+/g, ' ').toUpperCase()
    if (!n) return { body: null, error: 'Enter the licence or registration number' }
    if (n.length < 3 || n.length > 40 || !/^[A-Z0-9][A-Z0-9 ./-]*$/.test(n)) return { body: null, error: 'Enter the number as it is on the certificate: letters, digits, / . or -' }
    const name = String(holderName || '').trim().replace(/\s+/g, ' ')
    if (name.length < 2 || name.length > 80) return { body: null, error: 'Enter the name on the certificate' }
    const by = String(issuedBy || '').trim().replace(/\s+/g, ' ')
    if (by.length < 2 || by.length > 120) return { body: null, error: 'Say who issued it' }
    if (!noEndDate) {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(String(validUntil || ''))) return { body: null, error: 'Choose the date it is valid until, or "No end date"' }
        const t = `${today.getFullYear()}-${pad(today.getMonth() + 1)}-${pad(today.getDate())}`
        if (validUntil < t) return { body: null, error: 'This licence has already run out. Renew it first, then send the new one.' }
    }
    if (!hasPhoto) return { body: null, error: 'Add a photo of the certificate' }
    return { body: { number: n, holder_name: name, issued_by: by, ...(noEndDate ? { no_end_date: 'true' } : { valid_until: validUntil }) }, error: null }
}

// ── Enquiries and quotes ──────────────────────────────────────────────────────

export const enquiryStatusWord = (s) => ({ new: 'New', quoted: 'Quote sent', booked: 'Booked', declined: 'Declined', expired: 'Expired', withdrawn: 'Withdrawn' }[s] || s)

/** Open enquiries need the business: new ones, and quotes not yet taken. */
export const enquiryOpen = (e) => e?.status === 'new' || e?.status === 'quoted'

/** Enquiries from GET /places/:id/enquiries; the closed tab keeps only closed ones. */
export function enquiryRows(reply, open = true) {
    const rows = (Array.isArray(reply?.enquiries) ? reply.enquiries : []).filter(e => e && typeof e === 'object')
    return open ? rows : rows.filter(e => !enquiryOpen(e))
}

/** The sessions asked for, by date: [['2027-02-14', ['Morning', 'Evening']]]. */
export function enquiryDates(e) {
    const out = new Map()
    for (const s of Array.isArray(e?.sessions) ? e.sessions : []) {
        if (!s?.date) continue
        if (!out.has(s.date)) out.set(s.date, [])
        if (s.name) out.get(s.date).push(s.name)
    }
    return [...out.entries()]
}

/** The body for POST /enquiries/:id/quote, or why it can't be sent yet. */
export const QUOTE_HOURS = [24, 48, 72, 168, 336]

export function quoteBody({ price, note, hours, token = '' }) {
    const p = num(price)
    if (p == null || p <= 0) return { body: null, error: 'Enter the price for all the sessions' }
    if (p > 10000000) return { body: null, error: 'Enter the price in rupees' }
    const n = String(note || '').trim()
    if (n.length > 300) return { body: null, error: 'Keep the note under 300 characters' }
    if (!QUOTE_HOURS.includes(Number(hours))) return { body: null, error: 'A quote is valid for 24, 48 or 72 hours, or 7 or 14 days' }
    // A token advance books a peak date for a small amount; the rest is the balance.
    const tk = String(token ?? '').trim() === '' ? null : num(token)
    if (tk !== null && (!Number.isInteger(tk) || tk < 500)) return { body: null, error: 'The token: at least ₹500, or leave it out' }
    if (tk !== null && tk >= p) return { body: null, error: 'The token must be less than the price' }
    return { body: { price: p, note: n, valid_hours: Number(hours), ...(tk !== null ? { token: tk } : {}) }, error: null }
}

// ── Balances ──────────────────────────────────────────────────────────────────

/** Days until a date, by calendar day: 0 today, negative when late. */
export function daysUntil(dueAt, now = new Date()) {
    const [y, m, d] = String(dueAt).slice(0, 10).split('-').map(Number)
    const due = new Date(y, m - 1, d)
    const today = new Date(now.getFullYear(), now.getMonth(), now.getDate())
    return Math.round((due - today) / 86400000)
}

/** "Due today", "Due tomorrow", "Due in 3 days", "1 day late", "4 days late". */
export function dueLine(dueAt, now = new Date()) {
    if (!dueAt || String(dueAt).length < 10) return 'No due date'
    const n = daysUntil(dueAt, now)
    if (n === 0) return 'Due today'
    if (n === 1) return 'Due tomorrow'
    if (n === -1) return '1 day late'
    if (n < 0) return `${-n} days late`
    return `Due in ${n} days`
}

export const paidByWord = (method) => (method === 'cash' ? 'Cash' : method === 'external_upi' ? 'UPI' : 'the app')
