// The business's day and classes on the web: the menu of services, the day's appointments and
// home visits (with bookings taken by phone or at the door, and marks), and class batches,
// students and fees. Same rules as the Partner app (appointment_fields.dart, visit_fields.dart,
// class_fields.dart).

const int = (v) => { const s = String(v ?? '').replace(/,/g, '').trim(); if (!/^-?\d+$/.test(s)) return null; return Number(s) }
const num = (v) => { const s = String(v ?? '').replace(/,/g, '').trim(); if (s === '') return null; const n = Number(s); return Number.isFinite(n) ? n : null }
const digits = (v) => String(v || '').replace(/\D/g, '')
const at = (t) => new Date(String(t ?? '').replace(' ', 'T'))

// ── Menu ──────────────────────────────────────────────────────────────────────

/** The body for adding or changing a service on the menu, or what is wrong. */
export function menuItemBody({ name, minutes, price, active = true, prep = null, latestStart = null }) {
    const n = String(name || '').trim().replace(/\s+/g, ' ')
    if (n.length < 2 || n.length > 60) return { body: null, error: 'Name the service' }
    const m = int(minutes)
    if (m == null || m < 5 || m > 480 || m % 5 !== 0) return { body: null, error: 'Say how long it takes: 5 minutes to 8 hours, in steps of 5' }
    const p = num(price)
    if (p == null || p < 0 || p > 100000) return { body: null, error: 'Enter the price in rupees (0 for free)' }
    const body = { name: n, minutes: m, price: p, active: !!active }
    // Only appointment services have these ("12 hours fasting", a fasting test by 10:30); a home visit's job leaves them out.
    if (prep != null) {
        const note = String(prep).trim().replace(/\s+/g, ' ')
        if (note.length > 200) return { body: null, error: 'Keep the preparation note under 200 letters' }
        body.prep = note
        body.latest_start = latestStart || ''
    }
    return { body, error: null }
}

// ── Bookings taken by phone or at the door ────────────────────────────────────

function contact({ name, phone, note }) {
    const n = String(name || '').trim()
    if (n.length < 2) return { error: "Enter the customer's name" }
    const d = digits(phone)
    if (d && d.length !== 10) return { error: 'The mobile number has 10 digits' }
    const t = String(note || '').trim()
    if (t.length > 300) return { error: 'Keep the note under 300 characters' }
    return { extra: { customer_name: n, ...(d ? { customer_phone: d } : {}), ...(t ? { note: t } : {}) } }
}

/** The body for POST /places/:id/appointments from the team, or what is wrong. */
export function phoneBookingBody({ date, time, serviceIds, name, phone, note }) {
    if (!serviceIds.length) return { body: null, error: 'Choose a service' }
    if (!time) return { body: null, error: 'Choose a time' }
    const c = contact({ name, phone, note })
    if (c.error) return { body: null, error: c.error }
    return { body: { date, time, service_ids: serviceIds, ...c.extra }, error: null }
}

/** The body for POST /places/:id/visits from the team, or what is wrong. */
export function phoneVisitBody({ date, window, serviceIds, address, name, phone, note }) {
    if (!serviceIds.length) return { body: null, error: 'Choose a job' }
    if (!window) return { body: null, error: 'Choose an arrival window' }
    const a = String(address || '').trim().replace(/\s+/g, ' ')
    if (a.length < 8) return { body: null, error: 'Enter the address: house, street and area' }
    if (a.length > 200) return { body: null, error: 'Keep the address under 200 characters' }
    const c = contact({ name, phone, note })
    if (c.error) return { body: null, error: c.error }
    return { body: { date, window, service_ids: serviceIds, address: a, ...c.extra }, error: null }
}

// ── Marks ─────────────────────────────────────────────────────────────────────

/** A mark in words. A vehicle is dropped off, made ready, then collected. */
export const attendanceWord = (a, dropOff = false) => ({ arrived: dropOff ? 'Dropped off' : 'Arrived', ready: 'Ready', done: dropOff ? 'Collected' : 'Done', no_show: 'No-show' }[a] || '')

/**
 * The ready-by to send for a clock the business typed ("17:30" or "5:30 PM"): on the drop-off day,
 * or the next day when it is not after the drop-off; '' when it is not a time. Same as the business app.
 */
export function readyByValue(start, typed) {
    const m = String(typed || '').trim().toLowerCase().match(/^(\d{1,2})(?::(\d{2}))?\s*(am|pm)?$/)
    const s = at(start)
    if (!m || Number.isNaN(s.getTime())) return ''
    let h = Number(m[1]); const min = Number(m[2] || 0)
    if (m[3] === 'pm' && h < 12) h += 12
    if (m[3] === 'am' && h === 12) h = 0
    if (h > 23 || min > 59) return ''
    const d = new Date(s.getFullYear(), s.getMonth(), s.getDate(), h, min)
    if (d <= s) d.setDate(d.getDate() + 1)
    const two = (n) => String(n).padStart(2, '0')
    return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}`
}
export const visitMarkWord = (a) => ({ on_the_way: 'On the way', done: 'Done', no_access: 'No one home' }[a] || '')

/** Marks an appointment can get now: arrived and done from an hour before, no-show once started. */
export function marksNow(a, now = new Date()) {
    if (a?.status !== 'confirmed') return []
    const start = at(a.start)
    if (Number.isNaN(start.getTime())) return []
    const cur = String(a.attendance ?? '')
    const near = start.getTime() - 3600000 <= now.getTime()
    if (a.dropoff === true) {
        return [
            near && !['arrived', 'ready', 'done'].includes(cur) && 'arrived',
            near && !['ready', 'done'].includes(cur) && 'ready',
            near && cur !== 'done' && 'done',
            start <= now && !['no_show', 'done', 'arrived', 'ready'].includes(cur) && 'no_show',
        ].filter(Boolean)
    }
    return [
        near && cur !== 'arrived' && cur !== 'done' && 'arrived',
        near && cur !== 'done' && 'done',
        start <= now && cur !== 'no_show' && cur !== 'done' && 'no_show',
    ].filter(Boolean)
}

/** Marks a visit can get now: on the way and done from two hours before, no one home once started. */
export function visitMarksNow(v, now = new Date()) {
    if (v?.status !== 'confirmed') return []
    const start = at(v.start)
    if (Number.isNaN(start.getTime())) return []
    const cur = String(v.attendance ?? '')
    const early = start.getTime() - 7200000 <= now.getTime()
    const finished = cur === 'done' || cur === 'no_access'
    return [
        early && !finished && cur !== 'on_the_way' && 'on_the_way',
        early && cur !== 'done' && 'done',
        start <= now && !finished && 'no_access',
    ].filter(Boolean)
}

/** A map link for a visit: the marked spot, or else a search for the address. */
export function visitMapLink(v) {
    const q = typeof v?.lat === 'number' && typeof v?.lng === 'number' ? `${v.lat},${v.lng}` : String(v?.address || '')
    return `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(q)}`
}

/** "9:30 AM" from '2026-12-28 09:30:00'. */
export function clockOf(t) {
    const d = at(t)
    if (Number.isNaN(d.getTime())) return ''
    const h = d.getHours(), m = d.getMinutes()
    return `${h % 12 === 0 ? 12 : h % 12}${m ? `:${String(m).padStart(2, '0')}` : ''} ${h < 12 ? 'AM' : 'PM'}`
}

// ── Classes ───────────────────────────────────────────────────────────────────

/** Monday = 1 … Sunday = 7, as the server numbers a batch's days. */
export const BATCH_DAYS = [[1, 'Mon'], [2, 'Tue'], [3, 'Wed'], [4, 'Thu'], [5, 'Fri'], [6, 'Sat'], [7, 'Sun']]

const minutesOf = (hhmm) => { const [h, m] = String(hhmm).split(':').map(Number); return h * 60 + (m || 0) }

/** The body for adding or changing a batch, or what is wrong. */
export function batchBody({ name, forWhom, weekdays, start, end, seats, fee, mode, startsOn = null, open = true }) {
    const n = String(name || '').trim().replace(/\s+/g, ' ')
    if (n.length < 2 || n.length > 60) return { body: null, error: 'Name the batch, like "Class 10 Maths" or "Beginners"' }
    const w = String(forWhom || '').trim().replace(/\s+/g, ' ')
    if (w.length > 60) return { body: null, error: 'Keep "who it is for" under 60 characters' }
    if (!weekdays.length) return { body: null, error: 'Choose the days the batch meets' }
    if (!start || !end) return { body: null, error: 'Give the start and end time' }
    const length = minutesOf(end) - minutesOf(start)
    if (length < 15) return { body: null, error: 'The class must end after it starts' }
    if (length > 360) return { body: null, error: 'A class can be up to 6 hours' }
    const s = int(seats)
    if (s == null || s < 1 || s > 200) return { body: null, error: 'Seats: 1 to 200' }
    const f = int(fee)
    if (f == null || f < 0 || f > 100000) return { body: null, error: 'The monthly fee in rupees: 0 to 100,000' }
    return { body: {
        name: n, for_whom: w, weekdays: [...weekdays].sort((a, b) => a - b), start_time: start, end_time: end,
        seats: s, fee: f, mode, starts_on: startsOn || null, status: open ? 'open' : 'closed',
    }, error: null }
}

/** The body for adding a student taken by phone or at the door, or what is wrong. */
export function studentBody({ student, age, parent, phone, firstMonthPaid }) {
    const s = String(student || '').trim().replace(/\s+/g, ' ')
    if (s.length < 2 || s.length > 60) return { body: null, error: "Enter the student's name" }
    const raw = String(age ?? '').trim()
    const a = raw === '' ? null : int(raw)
    if (raw !== '' && (a == null || a < 2 || a > 99)) return { body: null, error: 'Age: 2 to 99, or leave it out' }
    const d = digits(phone)
    if (d && d.length !== 10) return { body: null, error: 'The mobile number has 10 digits' }
    return { body: { student_name: s, student_age: a, parent_name: String(parent || '').trim(), phone: d, first_month_paid: !!firstMonthPaid }, error: null }
}

export const feeWord = (state) => ({ paid: 'Paid', first: 'First fee to come', due: 'Fee due', overdue: 'Fee overdue' }[state] || '')

/** "12 of 15 seats taken", or "Full". */
export function seatsLine(b) {
    const seats = Number(b?.seats) || 0, taken = Number(b?.taken) || 0
    return taken >= seats ? 'Full' : `${taken} of ${seats} seats taken`
}

// ── Clinics that give tokens ─────────────────────────────────────────────────

/** A queue on the day page: "Now serving 7 · 13 given", or "Not started · 12 tokens". */
export function queueLine(q, tr = (x) => x) {
    const serving = Number(q?.serving) || 0, taken = Number(q?.taken) || 0, top = (Number(q?.next_token) || 1) - 1
    if (serving <= 0) return tr('Not started · {0} tokens').replace('{0}', taken)
    return tr('Now serving {0} · {1} given').replace('{0}', serving).replace('{1}', top)
}

/** Kinds that can see patients by token number instead of exact times (ClinicToken::KINDS). */
export const tokenKinds = ['clinic', 'dentist', 'eye_clinic', 'siddha', 'vet_clinic']

/** The `tokens` part of PUT /places/:id/setup (null turns them off), or the first thing wrong. */
export function tokenSetupFields({ on, minutes, sessions }) {
    if (!on) return { body: null, error: null }
    const m = Number(minutes)
    if (!Number.isInteger(m) || m < 3 || m > 60) return { body: null, error: 'Minutes per patient: 3 to 60' }
    if (!sessions.length) return { body: null, error: 'Add at least one session' }
    const mins = (hhmm) => { const [h, mm = '0'] = String(hhmm).split(':'); return Number(h) * 60 + Number(mm) }
    const out = []
    for (const s of sessions) {
        const name = String(s.name || '').trim().replace(/\s+/g, ' ')
        if (name.length < 2 || name.length > 30) return { body: null, error: 'Name each session: Morning, Evening…' }
        if (mins(s.end) - mins(s.start) < 30) return { body: null, error: `${name} must be at least 30 minutes long` }
        const limit = Number(s.limit)
        if (!Number.isInteger(limit) || limit < 1 || limit > 200) return { body: null, error: `Tokens in ${name}: 1 to 200` }
        out.push({ name, start: s.start, end: s.end, limit })
    }
    out.sort((a, b) => a.start.localeCompare(b.start))
    for (let i = 1; i < out.length; i++) if (mins(out[i].start) < mins(out[i - 1].end)) return { body: null, error: 'Sessions must not overlap' }
    return { body: { minutes: m, sessions: out }, error: null }
}

