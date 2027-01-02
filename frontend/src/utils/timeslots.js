// Appointments (salons, clinics: a start time) and home visits (AC service, plumbers: an
// arrival window) on the web. Same rules as the customer app
// (kocourt_flutter/lib/screens/places/appointment_logic.dart and visit_logic.dart).
import { rupees, friendlyDay, clock, clockRange } from './format'
import { kmBetween } from './where'

export const maxServices = 5
const DAY_NAMES = ['Sundays', 'Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays']
const int = (v) => Math.trunc(Number(v) || 0)
const at = (v) => (v ? new Date(String(v).replace(' ', 'T')) : null)
const pad = (n) => String(n).padStart(2, '0')
export const ymd = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`

/** "30 min", "1 h", "1 h 30 min". */
export function durationWord(minutes) {
    const m = int(minutes)
    if (m < 60) return `${m} min`
    return m % 60 ? `${Math.floor(m / 60)} h ${m % 60} min` : `${m / 60} h`
}

/** The services on the menu that are shown. */
export const menuOf = (hours) => (Array.isArray(hours?.menu) ? hours.menu.filter(m => m && m.active !== false) : [])

/** The weekdays shut, Sunday = 0 as the server counts. */
export const closedDaysOf = (hours) => new Set((Array.isArray(hours?.closed_days) ? hours.closed_days : []).filter(d => typeof d === 'number'))

export const closedOn = (day, closed) => closed.has(day.getDay())

/** "Open now · till 9 PM", "Opens 9 AM today", "Closed for today", "Closed today · shut on Tuesdays". */
export function hoursToday(hours, now = new Date()) {
    if (!hours) return ''
    const closed = closedDaysOf(hours)
    if (closedOn(now, closed)) return `Closed today · shut on ${[...closed].sort().map(d => DAY_NAMES[d]).join(', ')}`
    const mins = (t) => { const p = String(t || '').split(':'); return p.length < 2 ? -1 : int(p[0]) * 60 + int(p[1]) }
    const open = mins(hours.open_time), close = mins(hours.close_time)
    if (open < 0 || close < 0) return ''
    const minute = now.getHours() * 60 + now.getMinutes()
    if (minute < open) return `Opens ${clock(hours.open_time)} today`
    if (minute < close) return `Open now · till ${clock(hours.close_time)}`
    return 'Closed for today'
}

/** Today and the next days, each with whether the business is shut that weekday. */
export function bookingDays(closed, now = new Date(), days = 14) {
    return Array.from({ length: days }, (_, i) => {
        const day = new Date(now.getFullYear(), now.getMonth(), now.getDate() + i)
        return { day, closed: closedOn(day, closed) }
    })
}

/** The first day open, from today. */
export const firstOpenDay = (closed, now = new Date()) => (bookingDays(closed, now, 8).find(d => !d.closed) || bookingDays(closed, now, 1)[0]).day

/** The chosen services in menu order, with their minutes and total. */
export function picked(menu, ids) {
    const items = menu.filter(m => ids.includes(int(m.id)))
    return { items, minutes: items.reduce((s, m) => s + int(m.minutes), 0), total: items.reduce((s, m) => s + (Number(m.price) || 0), 0) }
}

/** The free start times of GET /places/:id/slots. */
export const freeTimes = (reply) => (Array.isArray(reply?.times) ? reply.times.filter(t => t?.free === true).map(t => String(t.time)) : [])

/** Every start time of GET /places/:id/slots, free or already taken. */
export const slotTimes = (reply) => (Array.isArray(reply?.times)
    ? reply.times.filter(t => t?.time != null).map(t => ({ time: String(t.time), free: t.free === true })) : [])

/**
 * All times grouped by hour (taken ones too, shown greyed): one row of hours, then that hour's
 * quarter-hours, so a whole day of 15-minute times fits in two short rows. Same as the app.
 */
export function slotHours(reply) {
    const byHour = new Map()
    for (const t of slotTimes(reply)) {
        const h = int(t.time.split(':')[0])
        if (!byHour.has(h)) byHour.set(h, [])
        byHour.get(h).push(t)
    }
    return [...byHour.keys()].sort((a, b) => a - b)
        .map(hour => ({ hour, times: byHour.get(hour), free: byHour.get(hour).filter(t => t.free).length }))
}

/** The hour to open: the one holding the chosen time, else the first with a free time. */
export function openHour(hours, chosen) {
    const held = hours.findIndex(h => h.times.some(t => t.time === chosen))
    if (held >= 0) return held
    const free = hours.findIndex(h => h.free > 0)
    return free >= 0 ? free : 0
}

/** Free times by part of the day, keeping only parts that have some. */
export function timeGroups(times) {
    const h = (t) => int(String(t).split(':')[0])
    return [
        ['Morning', times.filter(t => h(t) < 12)],
        ['Afternoon', times.filter(t => h(t) >= 12 && h(t) < 17)],
        ['Evening', times.filter(t => h(t) >= 17)],
    ].filter(([, list]) => list.length)
}

/** Why a day shows no times; null when it has some free. */
export function noTimesReason(reply) {
    if (!reply) return null
    const why = {
        closed: 'Closed on this day of the week. Pick another day.',
        not_taking: 'Not taking bookings on this date. Pick another day.',
        too_late: 'No time left today. Try tomorrow.',
        too_long: 'These services together take longer than they are open. Choose fewer.',
    }[reply.closed]
    if (why) return why
    return freeTimes(reply).length ? null : 'Fully booked on this day. Pick another day.'
}

/** The body for POST /places/:id/appointments. */
export const bookBody = ({ day, time, serviceIds, note = '', pickupAddress = '', dropBack = false, personId = null }) => ({
    date: ymd(day), time, service_ids: serviceIds, ...(note.trim() ? { note: note.trim() } : {}),
    ...(String(pickupAddress || '').trim() ? { pickup: { address: pickupAddress.trim(), drop: !!dropBack } } : {}),
    ...(personId != null ? { person_id: personId } : {}),
})

// ── Vehicles left for the day (bike, car, auto, car AC service) ─────────────

/** A garage where the vehicle is dropped off and collected later. */
export const isDropOff = (hours) => hours?.dropoff === true
/** Whether the garage picks vehicles up and drops them back. */
export const offersPickup = (hours) => isDropOff(hours) && hours?.pickup === true

/** The clock the work should be done by, from a drop-off time and its minutes: "12:30 PM". */
export function readyAbout(hhmm, minutes) {
    const [h, m = '0'] = String(hhmm || '').split(':')
    const total = (Number(h) || 0) * 60 + (Number(m) || 0) + (Number(minutes) || 0)
    return clock(`${Math.floor(total / 60) % 24}:${String(total % 60).padStart(2, '0')}`)
}

/** "Ready by 5:30 PM" once the garage has said, else "Ready by about 12:30 PM"; words come back for t(). */
export function readyLine(a, tr = (x) => x, now = new Date()) {
    const start = at(a?.start), ready = at(a?.ready_by)
    if (!ready) return ''
    const when = start && start.toDateString() === ready.toDateString() ? clock(ready) : `${friendlyDay(ready, now)}, ${clock(ready)}`
    return tr(a.ready_set === true ? 'Ready by {0}' : 'Ready by about {0}').replace('{0}', when)
}

/** Where an appointment stands, in a word. */
export function appointmentState(a, now = new Date()) {
    if (a.status === 'cancelled') return 'Cancelled'
    return { done: 'Done', no_show: 'Missed', arrived: a.dropoff === true ? 'Dropped off' : 'Checked in', ready: 'Ready to collect' }[a.attendance] || (at(a.end) && at(a.end) < now ? 'Past' : 'Booked')
}

/** "Wed 6 Jan · 10–10:45 AM", or for a vehicle "Wed 6 Jan · drop off 9:30 AM". */
export function appointmentWhen(a, now = new Date(), tr = (x) => x) {
    const start = at(a.start), end = at(a.end)
    if (!start) return ''
    if (a.token) return `${friendlyDay(start, now)} · ${tr('Token {0}').replace('{0}', a.token.no)} · ${tr('about {0}').replace('{0}', clock(start))}`
    if (a.dropoff === true) return `${friendlyDay(start, now)} · ${tr('drop off {0}').replace('{0}', clock(start))}`
    return `${friendlyDay(start, now)} · ${end ? clockRange(start, end) : clock(start)}`
}

// ── Home visits ──────────────────────────────────────────────────────────────

/** The arrival windows of GET /places/:id/windows. */
export const windowsOf = (reply) => (Array.isArray(reply?.windows) ? reply.windows.filter(Boolean).map(w => ({ from: String(w.from), to: String(w.to), free: w.free === true })) : [])

/** Why a day shows no windows to book; null when one is free. */
export function noWindowsReason(reply) {
    if (!reply) return null
    const why = {
        closed: 'They do not work on this day of the week. Pick another day.',
        not_taking: 'Not taking bookings on this date. Pick another day.',
        too_late: 'No window left today. Try tomorrow.',
    }[reply.closed]
    if (why) return why
    return windowsOf(reply).some(w => w.free) ? null : 'Fully booked on this day. Pick another day.'
}

/** How far the spot is from the business (one decimal), and whether they come that far. */
export function reach({ fromLat, fromLng, lat, lng, areaKm }) {
    const bLat = Number(fromLat), bLng = Number(fromLng)
    if (fromLat == null || fromLng == null || Number.isNaN(bLat) || Number.isNaN(bLng) || lat == null || lng == null) return { km: null, inArea: true }
    const km = Math.round(kmBetween({ lat: bLat, lng: bLng }, { lat, lng }) * 10) / 10
    return { km, inArea: areaKm == null || km <= Number(areaKm) }
}

/** "0.7 km from them", or "15.6 km away. They travel up to 8 km." */
export function reachLine(r, areaKm) {
    if (r.km == null) return ''
    return r.inArea ? `${r.km} km from them` : `${r.km} km away. They travel up to ${areaKm} km.`
}

/** What is wrong with the address, or null when it will do. */
export function addressError(address) {
    const a = String(address || '').trim().replace(/\s+/g, ' ')
    if (a.length < 8) return 'Enter the address: house, street and area'
    if (a.length > 200) return 'Keep the address under 200 characters'
    return null
}

/** The body for POST /places/:id/visits. */
export const visitBookBody = ({ day, window, serviceIds, address, lat, lng, note = '', urgent = false, repeatMonths = null }) => ({
    date: ymd(day), ...(urgent ? { urgent: true } : { window }), service_ids: serviceIds, address: String(address).trim().replace(/\s+/g, ' '), lat, lng,
    ...(note.trim() ? { note: note.trim() } : {}),
    ...(repeatMonths ? { repeat_months: repeatMonths } : {}),
})

// ── Urgent visits today, and repeat visits ───────────────────────────────────

/** Today's urgent visit from the windows reply: {start, end, minutes, fee, free}, or null. */
export const urgentOf = (reply) => (reply?.urgent && typeof reply.urgent === 'object' ? reply.urgent : null)

/** The repeats the business offers: [3, 6]. */
export const repeatsOffered = (reply) => (Array.isArray(reply?.repeat_months) ? reply.repeat_months.map(Number) : [])

/** "As soon as possible, within 1 h 30 min". */
export function urgentLine(u, tr = (x) => x) {
    const m = Number(u?.minutes) || 90
    const within = [Math.floor(m / 60) ? `${Math.floor(m / 60)} h` : '', m % 60 ? `${m % 60} min` : ''].filter(Boolean).join(' ')
    return tr('As soon as possible, within {0}').replace('{0}', within)
}

/** "Just once", "Every 3 months". */
export const repeatWord = (months, tr = (x) => x) => (months ? tr('Every {0} months').replace('{0}', months) : tr('Just once'))

/** Where a visit stands, in a word. */
export function visitState(v, now = new Date()) {
    if (v.status === 'cancelled') return 'Cancelled'
    return { done: 'Done', no_access: 'Missed', on_the_way: 'On the way' }[v.attendance] || (at(v.end) && at(v.end) < now ? 'Past' : 'Booked')
}

/** "AC service · ₹599 · pay after the work". */
export const visitLine = (v) => [
    v.services, v.total != null && rupees(v.total), v.status === 'confirmed' && v.attendance !== 'done' && 'pay after the work',
].filter(Boolean).join(' · ')

/** "Haircut, Shave · ₹210 · pay at the shop". */
export const appointmentLine = (a) => [a.services, a.total != null && rupees(a.total), a.status === 'confirmed' && 'pay at the shop'].filter(Boolean).join(' · ')

// ── Clinics that give tokens ─────────────────────────────────────────────────

/** Tokens open this many days ahead (ClinicToken::AHEAD_DAYS on the server). */
export const tokenDaysAhead = 7

/** A clinic that sees patients by token number in sessions, not at exact times. */
export const isTokenClinic = (hours) => !!hours && typeof hours.tokens === 'object' && hours.tokens !== null

/** The sessions of GET /places/:id/tokens. */
export const tokenSessions = (reply) => (Array.isArray(reply?.sessions) ? reply.sessions.filter(s => s && typeof s === 'object') : [])

/** Under a session: "Next: token 13 · about 11 AM · 17 left", or why none can be taken. */
export function tokenSessionLine(s, tr = (x) => x) {
    const why = { full: 'All tokens taken', over: 'Over for today', closed: 'Closed on this day', not_taking: 'Not taking bookings on this date' }[s?.state]
    if (why) return tr(why)
    return tr('Next: token {0} · about {1} · {2} left').replace('{0}', s.next_token).replace('{1}', at(s.next_time) ? clock(at(s.next_time)) : '').replace('{2}', s.left)
}

/** The body for POST /places/:id/tokens. */
export const tokenBody = ({ day, session, serviceIds = [], note = '' }) => ({
    date: ymd(day), session, ...(serviceIds.length ? { service_ids: serviceIds } : {}), ...(note.trim() ? { note: note.trim() } : {}),
})

/** On a token's ticket: who is in now. */
export function tokenQueueLine(token, tr = (x) => x) {
    const no = Number(token?.no) || 0, serving = Number(token?.serving) || 0, ahead = Number(token?.ahead) || 0
    if (serving <= 0) return tr('Not started yet')
    if (serving === no) return tr('Your turn now')
    const now = tr('Now serving token {0}').replace('{0}', serving)
    if (serving > no) return now
    return `${now} · ${ahead === 0 ? tr('you are next') : tr('{0} ahead of you').replace('{0}', ahead)}`
}

// ── Picking a person ─────────────────────────────────────────────────────────

/** The people a business lists for customers to pick: [{id, name}]. */
export const peopleOf = (hours) => (Array.isArray(hours?.people) ? hours.people.filter(p => p && p.id != null) : [])

/** "with Ravi", or "with anyone free" when the customer did not mind. */
export function withWhom(people, personId, tr = (x) => x) {
    const p = people.find(x => x.id === personId)
    return p ? tr('with {0}').replace('{0}', p.name) : tr('with anyone free')
}

// ── Getting ready (lab tests, clinics) ───────────────────────────────────────

/** How to get ready for the services, once each ("12 hours fasting. Water is fine."). */
export const prepNotes = (items) => [...new Set((items || []).map(m => String(m?.prep || '').trim()).filter(Boolean))]

/** "These services start by 10:30 AM." for a fasting test; '' when any time is fine. */
export function bookByLine(reply, tr = (x) => x) {
    const v = reply?.latest_start
    if (typeof v !== 'string' || !v.includes(':')) return ''
    const [h, m] = v.split(':').map(Number)
    return tr('These services start by {0}.').replace('{0}', `${h % 12 || 12}:${String(m).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`)
}


// Book again: the last visit's services travel in the link (?again=3,7), so the place page opens with
// them chosen and only a time is left to tap. Same rules as the customer app.

/** The place page link for Book again: the same services or jobs as the booking, when it lists them. */
export function bookAgainLink(booking) {
    const ids = (Array.isArray(booking?.items) ? booking.items : []).map(i => i?.id).filter(id => Number.isInteger(id))
    const path = `/places/${booking?.place_id}`
    return ids.length ? `${path}?again=${ids.join(',')}` : path
}

/** The ids a Book again link carries; junk is dropped. */
/** A confirm link from an AI assistant (backend McpServer::linkQuery): ?s=1,2&day=&at=&fn=&meals=&guests=&until=.
 *  Returns the booking assistant's reply shape ({ prefill, missing }) to fill the page in, { expired: true }
 *  once `until` (unix seconds) has passed, or null when the page was not opened from such a link. */
export function linkFill(query, nowMs = Date.now()) {
    const one = (k) => { const v = query?.[k]; return Array.isArray(v) ? v[0] : v }
    const until = Number(one('until'))
    if (!one('day') || !Number.isFinite(until)) return null
    if (until * 1000 < nowMs) return { expired: true }
    const day = String(one('day'))
    if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) return null
    const prefill = { date: day }
    const services = againIds(one('s'))
    if (services.length) prefill.services = services
    const at = String(one('at') ?? '')
    if (/^\d{2}:\d{2}$/.test(at) || at === 'urgent') prefill.time = at
    if (one('fn')) prefill.function = String(one('fn')).slice(0, 40)
    const meals = String(one('meals') ?? '').split(',').filter(m => ['breakfast', 'lunch', 'dinner'].includes(m))
    if (meals.length) prefill.meals = meals
    const guests = Number(one('guests'))
    if (Number.isInteger(guests) && guests > 0 && guests <= 20000) prefill.guests = guests
    return { prefill, missing: [] }
}

export const againIds = (raw) => String(raw ?? '').split(',').map(s => Number(s.trim())).filter(n => Number.isInteger(n) && n > 0)

/** What is already chosen when the place page opens: the Book again services still on the menu (at most
 *  max), else the only item when the menu has just one. */
export function startPicks(menu, again, max = maxServices) {
    const onMenu = new Set(menu.map(m => m?.id).filter(id => id != null).map(Number))
    const kept = []
    for (const id of again) if (onMenu.has(id) && !kept.includes(id) && kept.length < max) kept.push(id)
    if (kept.length) return kept
    return menu.length === 1 && onMenu.size ? [[...onMenu][0]] : []
}
