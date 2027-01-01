// Ticket words and times, the same as the app's ko_ticket.dart and wallet.dart.
import axios from 'axios'
import { t } from '../i18n'
import { feeLine } from './classes'

const WEEKDAYS = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT']
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

export const fill = (template, values) => values.reduce((s, v, i) => s.replaceAll(`{${i}}`, String(v ?? '')), t(template))

/** "2026-12-29 18:00:00" (or ISO) as a local time; null when it does not read. */
export function ticketTime(sql) {
    if (!sql) return null
    const s = String(sql).replace(' ', 'T')
    const d = new Date(s.length === 10 ? `${s}T00:00:00` : s)
    return Number.isNaN(d.getTime()) ? null : d
}

export const ticketWeekday = (d) => t(WEEKDAYS[d.getDay()])
export const ticketDate = (d) => `${d.getDate()} ${t(MONTHS[d.getMonth()])}`

function clock(d, meridiem = true) {
    const h = d.getHours() % 12 === 0 ? 12 : d.getHours() % 12
    const m = d.getMinutes() === 0 ? '' : `:${String(d.getMinutes()).padStart(2, '0')}`
    return meridiem ? `${h}${m} ${d.getHours() < 12 ? 'AM' : 'PM'}` : `${h}${m}`
}

/** "6–7 PM", "9:30–10:15 AM", "11 AM–1 PM". */
export function ticketTimeRange(start, end) {
    if (!end || end <= start) return clock(start)
    const sameHalf = (start.getHours() < 12) === (end.getHours() < 12) && end - start < 12 * 3600e3 && end.getDate() === start.getDate()
    return sameHalf ? `${clock(start, false)}–${clock(end)}` : `${clock(start)}–${clock(end)}`
}

/** "Starts in 1d 2h", "Starts in 2h 10m", "Starts in 25m". */
export function ticketCountdown(start, now = new Date()) {
    const left = start - now
    if (left < 0) return ''
    const mins = Math.floor(left / 60000)
    const hours = Math.floor(mins / 60)
    const days = Math.floor(hours / 24)
    if (days >= 1) return fill('Starts in {0}', [`${days}d ${hours % 24}h`])
    if (hours >= 1) return fill('Starts in {0}', [`${hours}h ${mins % 60}m`])
    return fill('Starts in {0}', [`${Math.min(Math.max(mins, 1), 59)}m`])
}

/** The pill on a ticket's photo: Cancelled, a countdown, On now, or none once over. */
export function ticketBadge(status, start, end, now = new Date()) {
    if (status === 'cancelled') return t('Cancelled')
    if (!start) return null
    if (now < start) return ticketCountdown(start, now)
    if (end && now < end) return t('On now')
    return null
}

export function seeYouWhen(start, now = new Date()) {
    const day = new Date(start.getFullYear(), start.getMonth(), start.getDate())
    const today = new Date(now.getFullYear(), now.getMonth(), now.getDate())
    const gap = Math.round((day - today) / 86400e3)
    if (gap === 0) return t('See you today')
    if (gap === 1) return t('See you tomorrow')
    return fill('See you on {0}', [ticketDate(start)])
}

/** A Google Calendar link that adds the booking. */
export function calendarLink({ title, start, end, where, details }) {
    const utc = (d) => d.toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '')
    const q = new URLSearchParams({ action: 'TEMPLATE', text: title, dates: `${utc(start)}/${utc(end || new Date(+start + 3600e3))}` })
    if ((where || '').trim()) q.set('location', where.trim())
    if ((details || '').trim()) q.set('details', details.trim())
    return `https://calendar.google.com/calendar/render?${q}`
}

export const directionsLink = ({ lat, lng, query }) =>
    lat && lng ? `https://www.google.com/maps/dir/?api=1&destination=${lat},${lng}`
        : query ? `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(query)}` : ''

/** The QR payload and 8-letter code for a booking, or nulls when there is no pass. */
export async function loadPass(bookingId) {
    try {
        const res = await axios.get(`/bookings/${bookingId}/check-in-code`)
        return { payload: res.data?.payload || null, code: res.data?.code || null }
    } catch {
        return { payload: null, code: null }
    }
}

const text = (v) => String(v ?? '').trim()
const isClass = (b) => b?.kind === 'class' && b?.class && typeof b.class === 'object'
const isHall = (b) => b?.type === 'day' && b?.hall_sessions != null

/** Any row of My bookings (sports, hall, appointment, visit or class) as one ticket entry. */
export function walletEntry(b) {
    if (isClass(b)) {
        const s = b.class
        const owing = s.fee_state === 'overdue' || s.fee_state === 'due'
        return {
            name: text(s.place), route: s.trial ? `/places/${s.place_id}` : `/classes/${s.id}`,
            start: ticketTime(s.next?.start), end: ticketTime(s.next?.end), kind: text(s.kind),
            line: [text(s.batch), text(s.student)].filter(Boolean).join(' · '),
            chip: s.trial ? t('Trial') : owing ? feeLine(s) || t('Fee due') : t('In the batch'), tone: owing ? 'warn' : 'good',
            photo: text(s.photo), passId: null,
        }
    }
    const start = ticketTime(b.start_time)
    const end = ticketTime(b.end_time)
    const times = start ? ticketTimeRange(start, end) : ''
    const base = { name: text(b.court_name) || t('Your booking'), start, end, kind: text(b.kind), photo: text(b.photo) }
    if (isHall(b)) {
        const n = Number(b.hall_sessions) || 1
        return {
            ...base, route: b.payment_id ? `/hall-booking/${b.payment_id}` : '/bookings',
            line: [text(b.event_type), n === 1 ? t('1 session') : fill('{0} sessions', [n]), b.guests ? fill('{0} guests', [b.guests]) : ''].filter(Boolean).join(' · '),
            chip: t('Booked'), tone: 'good', passId: b.id,
        }
    }
    if (b.type === 'appointment') {
        return { ...base, route: `/appointments/${b.id}`, line: [times, text(b.event_type)].filter(Boolean).join(' · '), chip: t('Pay at the shop'), tone: 'plain', passId: b.id }
    }
    if (b.type === 'visit') {
        return { ...base, route: `/visits/${b.id}`, line: times ? fill('Comes home {0}', [times]) : t('Comes to your address'), chip: t('Pay after the work'), tone: 'plain', passId: null }
    }
    const space = text(b.sub_court_name) || text(b.space_name)
    return { ...base, route: `/booking-confirmation/${b.id}`, line: [times, space].filter(Boolean).join(' · '), chip: t('Confirmed'), tone: 'good', passId: b.id, sports: true }
}

/** "TODAY · IN 2H 10M", "TOMORROW · 6 PM", "WED 30 DEC · 9:30 AM". */
export function nextKicker(start, now = new Date()) {
    if (!start) return t('Coming up').toUpperCase()
    const day = new Date(start.getFullYear(), start.getMonth(), start.getDate())
    const today = new Date(now.getFullYear(), now.getMonth(), now.getDate())
    const gap = Math.round((day - today) / 86400e3)
    const left = start - now
    if (left >= 0 && left < 12 * 3600e3 && gap === 0) {
        const mins = Math.floor(left / 60000)
        const h = Math.floor(mins / 60)
        const m = mins % 60
        return `${t('Today')} · ${fill('in {0}', [h > 0 ? `${h}h ${m}m` : `${Math.min(Math.max(m, 1), 59)}m`])}`.toUpperCase()
    }
    if (left < 0) return t('On now').toUpperCase()
    const when = gap === 0 ? t('Today') : gap === 1 ? t('Tomorrow') : `${ticketWeekday(start)} ${ticketDate(start)}`
    return `${when} · ${clock(start)}`.toUpperCase()
}
