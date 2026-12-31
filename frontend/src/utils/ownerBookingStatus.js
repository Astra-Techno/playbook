// The business's view of a booking, the same rule as the business app (walk_in_fields.dart):
// a booking that is over reads "Completed" only once the business marked that the customer came.
// Unmarked, it reads "Not marked", with Came / No-show to record what happened (up to a week after).

const at = (dt) => {
    if (!dt) return null
    const [d, t] = String(dt).split(' ')
    const v = new Date(`${d}T${t || '00:00:00'}`)
    return Number.isNaN(v.getTime()) ? null : v
}

export function ownerBookingStatus(b, now = new Date()) {
    const status = String(b?.status || 'confirmed')
    if (status !== 'confirmed' && status !== 'paid') return status
    const mark = String(b?.attendance || '')
    if (mark === 'no_show') return 'no_show'
    const end = at(b?.end_time)
    if (end && end <= now) return mark === 'checked_in' || mark === 'done' ? 'completed' : 'not_marked'
    return status
}

/** The business can still mark a booking that ended: up to a week after (the server's rule). */
export function lateMarkOpen(b, now = new Date()) {
    const end = at(b?.end_time)
    return !!end && end <= now && now < new Date(end.getTime() + 7 * 24 * 3600 * 1000)
}

/** Came / No-show straight from a list: a court booking that ended with nobody marking it. */
export function asksMark(b, now = new Date()) {
    return ownerBookingStatus(b, now) === 'not_marked' && String(b?.type || 'hourly') === 'hourly' && lateMarkOpen(b, now)
        && (!b?.can || b.can.attendance === true)
}

export const statusWords = {
    confirmed: 'Confirmed', paid: 'Paid', completed: 'Completed', not_marked: 'Not marked', no_show: 'No-show',
    cancelled: 'Cancelled', pending: 'Pending', failed: 'Failed', pay_at_venue: 'Pay at venue',
}
export const statusWord = (s) => statusWords[s] || (s ? s[0].toUpperCase() + s.slice(1).replace(/_/g, ' ') : '')

/** The tag classes, as the app's tones: green for live, amber to act on, red for lost, grey for done. */
export const statusTag = (s) => (['confirmed', 'paid'].includes(s) ? 'tag-free'
    : ['pending', 'pay_at_venue', 'not_marked'].includes(s) ? 'tag-ending'
        : ['cancelled', 'failed', 'no_show'].includes(s) ? 'tag-due' : 'tag-muted')
