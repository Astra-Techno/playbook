// Where a tapped push (or a notice) opens on the website. The website serves customers and
// businesses, so a push says which side it is for ("for": business | customer), as the apps do.
const num = (v) => {
    const n = parseInt(String(v ?? ''), 10)
    return n > 0 ? n : null
}

export function noticeRoute(n = {}) {
    const court = num(n.court_id)
    const type = String(n.type || '')
    if (type === 'help') return num(n.help_id) ? `/help/${num(n.help_id)}` : '/help'
    if (type === 'payment_alert') return '/admin'

    if (n.for === 'business') {
        if (!court) return '/my-venues'
        switch (type) {
            case 'booking':
            case 'cancellation': return `/my-venues/${court}/calendar`
            case 'membership':
            case 'subscription': return `/my-venues/${court}/members`
            case 'enquiry': return `/my-venues/${court}/enquiries`
            case 'licence': return `/my-venues/${court}/licence`
            // "Did Raju come?" and the morning note: the bookings list, where Came / No-show are.
            case 'checkin':
            case 'owner_day': return '/my-venues?tab=bookings'
            default: return `/my-venues/${court}`
        }
    }

    switch (type) {
        case 'booking':
        case 'booking_invite':
        case 'squad_payment':
            return num(n.booking_id) ? `/booking-confirmation/${num(n.booking_id)}` : '/bookings'
        case 'cancellation':
        case 'invite':
        case 'slot_chat':
        case 'refund':
        case 'message':
            return '/bookings'
        case 'match_join': return '/matches'
        case 'enquiry': return '/enquiries'
        case 'balance': return num(n.payment_id) ? `/hall-booking/${num(n.payment_id)}` : '/bookings'
        case 'chat':
        case 'chat_group':
        case 'chat_message':
            return num(n.group_id) ? `/chats/${num(n.group_id)}` : '/chats'
        case 'membership':
        case 'subscription': return '/subscriptions'
        case 'appointment': return num(n.appointment_id) ? `/appointments/${num(n.appointment_id)}` : '/bookings'
        case 'visit': return num(n.visit_id) ? `/visits/${num(n.visit_id)}` : '/bookings'
    }
    return court ? `/courts/${court}` : '/notifications'
}
