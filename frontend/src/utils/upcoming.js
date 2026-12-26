// What an Upcoming card on Home says, from GET /explore/upcoming. Same rules as the customer
// app (kocourt_flutter/lib/screens/home/sections_logic.dart, upcomingCard). Kinds without
// their own web page yet (classes) open the business page.
import { rupees, friendlyDay, clockRange } from './format'
import { t } from '../i18n'

const at = (v) => (v ? new Date(String(v).replace(' ', 'T')) : null)
const join = (parts) => parts.filter(Boolean).join(' · ')
const place = (i) => (i.court_id ? `/places/${i.court_id}` : '/bookings')

export const upcomingRows = (reply) => (Array.isArray(reply?.items) ? reply.items.filter(i => i && i.kind) : [])

export function upcomingCard(item, now = new Date()) {
    const start = at(item.start), end = at(item.end)
    const venue = item.venue || ''
    const when = start ? friendlyDay(start, now) : ''
    const days = (d) => (d - now) / 86400000
    switch (item.kind) {
        case 'quote': {
            const until = at(item.expires_at)
            return { top: t('Price ready · pay to book'), title: venue, urgent: true, route: '/enquiries',
                line: join([item.price != null && rupees(item.price), until && `held until ${friendlyDay(until, now)}`]) }
        }
        case 'day': {
            const balance = item.balance || null
            const due = at(balance?.due_at)
            const dueSoon = !!due && days(due) < 7
            const sessions = Number(item.sessions || 1)
            const service = item.model === 'quote'
            const unit = service ? (sessions === 1 ? 'date' : 'dates') : (sessions === 1 ? 'session' : 'sessions')
            return {
                top: balance && dueSoon ? (due < now ? 'Balance overdue' : `${t('Balance due')} ${friendlyDay(due, now)}`) : when,
                title: venue,
                line: join([String(item.event_type || '').trim(), sessions > 1 ? `${sessions} ${unit}` : clockRange(start, end), balance && `${rupees(balance.amount)} balance`]),
                urgent: !!(balance && dueSoon),
                route: item.payment_id ? `/hall-booking/${item.payment_id}` : place(item),
            }
        }
        case 'appointment':
            return { top: when, title: venue, urgent: false, route: item.appointment_id ? `/appointments/${item.appointment_id}` : place(item),
                line: join([clockRange(start, end), item.services, item.total != null && `${rupees(item.total)} at the shop`]) }
        case 'visit':
            return { top: item.attendance === 'on_the_way' ? t('On the way now') : when, title: venue,
                urgent: item.attendance === 'on_the_way', route: item.visit_id ? `/visits/${item.visit_id}` : place(item),
                line: join([start && end && `arrives ${clockRange(start, end)}`, item.services, item.total != null && `${rupees(item.total)} after the work`]) }
        case 'class': {
            const due = at(item.due_on)
            const fee = String(item.fee_state)
            const owing = fee === 'due' || fee === 'overdue' || (!!due && days(due) < 2 && fee !== 'paid')
            return {
                top: fee === 'overdue' ? 'Fee overdue' : owing && due ? `${t('Fee due')} ${friendlyDay(due, now)}` : when,
                title: venue,
                line: join([item.batch, item.student, owing && item.fee != null ? `${rupees(item.fee)} at the class` : clockRange(start, end)]),
                urgent: fee === 'overdue',
                route: item.place_id ? `/places/${item.place_id}` : place(item),
            }
        }
        default:
            return { top: when, title: venue, urgent: false, line: clockRange(start, end),
                route: item.booking_id ? `/booking-confirmation/${item.booking_id}` : '/bookings' }
    }
}
