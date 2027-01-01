// My Bookings on the web lists every kind: sports slots (their own cards), and halls and
// services, appointments, home visits and classes (one plain card each, below). Same rules as
// the customer app's Bookings tab (bookings_screen.dart, places_logic.dart foldHallBookings).
import { rupees, friendlyDay, clockRange, clock } from './format'
import { appointmentState, visitState } from './timeslots'
import { classState, feeLine, nextClassLine, courseProgress } from './classes'

const at = (v) => (v ? new Date(String(v).replace(' ', 'T')) : null)

/** A hall or service booking's sessions as one row: the first start, the last end, the sum. */
export function foldHallBookings(rows) {
    const out = []
    const byGroup = new Map()
    for (const r of rows) {
        if (r.type !== 'day') { out.push(r); continue }
        const group = r.booking_group ? String(r.booking_group) : `b${r.id}`
        const seen = byGroup.get(group)
        if (!seen) {
            const first = { ...r, hall_sessions: 1, total_price: Number(r.total_price) || 0 }
            byGroup.set(group, first); out.push(first); continue
        }
        seen.hall_sessions += 1
        seen.total_price += Number(r.total_price) || 0
        if (String(r.start_time) < String(seen.start_time)) seen.start_time = r.start_time
        if (String(r.end_time) > String(seen.end_time)) seen.end_time = r.end_time
        // One cancelled session does not cancel the booking.
        if (r.status === 'confirmed') seen.status = 'confirmed'
    }
    return out
}

/** Sports slots keep their own cards; everything else gets a plain card. */
export const isSportsRow = (b) => b?.kind !== 'class' && (!b?.type || b.type === 'hourly')

/** A plain card for a hall, appointment, visit or class row: kind, title, when, line, state, route. */
export function bookingCard(b, now = new Date()) {
    if (b.kind === 'class') {
        const s = b.class
        const next = nextClassLine(s, now)
        // A trial has no page of its own: its place's page, where it can be cancelled.
        if (s.trial) return { kind: 'Trial', title: s.place, state: 'Trial', route: `/places/${s.place_id}`, when: next, line: [s.batch, s.student].filter(Boolean).join(' · ') }
        return {
            kind: 'Class', title: s.place, state: classState(s), route: `/classes/${s.id}`,
            when: next ? `Next: ${next}` : s.when,
            line: [s.batch, s.student, courseProgress(s), feeLine(s, now)].filter(Boolean).join(' · '),
        }
    }
    const start = at(b.start_time), end = at(b.end_time)
    const range = start && end ? clockRange(start, end) : ''
    const when = start ? `${friendlyDay(start, now)}${range ? ` · ${range}` : ''}` : ''
    if (b.type === 'appointment') {
        const a = { status: b.status, attendance: b.attendance, end: b.end_time }
        return { kind: 'Appointment', title: b.court_name, state: appointmentState(a, now), route: `/appointments/${b.id}`, when,
            line: [b.event_type, Number(b.total_price) > 0 && rupees(b.total_price)].filter(Boolean).join(' · ') }
    }
    if (b.type === 'visit') {
        const v = { status: b.status, attendance: b.attendance, end: b.end_time }
        return { kind: 'Home visit', title: b.court_name, state: visitState(v, now), route: `/visits/${b.id}`,
            when: start ? `${friendlyDay(start, now)} · arrives ${range}` : '',
            line: [b.event_type, Number(b.total_price) > 0 && rupees(b.total_price)].filter(Boolean).join(' · ') }
    }
    // Halls and services, by the day: a session can run past midnight.
    const past = end && end < now
    const nextDay = start && end && end.toDateString() !== start.toDateString()
    const dayWhen = start ? `${friendlyDay(start, now)}${end ? ` · ${clock(start)} – ${clock(end)}${nextDay ? ' (next day)' : ''}` : ''}` : ''
    const sessions = b.hall_sessions > 1 ? `${b.hall_sessions} sessions` : ''
    return {
        kind: 'Booking by the day', title: b.court_name,
        state: b.status === 'cancelled' ? 'Cancelled' : past ? 'Done' : 'Booked',
        route: b.payment_id ? `/hall-booking/${b.payment_id}` : `/places/${b.court_id}`, when: dayWhen,
        line: [b.event_type, sessions, Number(b.total_price) > 0 && rupees(b.total_price)].filter(Boolean).join(' · '),
    }
}
