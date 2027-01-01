// Words and checks for the admin Bookings and Money pages (docs/admin/DASHBOARD.md, PR 9).
// The server checks every refund again; these only keep a wrong form from being sent.

export const BOOKING_KINDS = {
    hourly: 'Court time', day: 'Day booking', appointment: 'Appointment', visit: 'Home visit',
}
export const bookingKind = (type) => BOOKING_KINDS[type] || (type ? type[0].toUpperCase() + type.slice(1) : 'Booking')

/** [tone for StatusBadge, words] for a booking. */
export function bookingState(b, now = new Date()) {
    if (!b) return ['draft', '']
    if (b.status === 'cancelled') return ['suspended', 'Cancelled']
    const end = new Date(String(b.end_time || b.start_time).replace(' ', 'T'))
    if (!Number.isNaN(end.getTime()) && end < now) return ['paused', 'Done']
    return ['live', 'Upcoming']
}

/** How the booking is paid, in words. */
export function paidWord(b) {
    if (!b) return ''
    if (b.paid_online) return 'Paid online'
    if (['cash', 'external_upi', 'card'].includes(b.collection_method) || b.payment_status === 'paid') return 'Paid at the business'
    if (b.collection_method === 'pay_at_venue') return 'Pays at the business'
    return 'Not paid'
}

export const PAYMENT_STATES = {
    paid: ['live', 'Received'], refund_pending: ['pending_review', 'Refund on the way'], failed: ['suspended', 'Failed'],
    demo: ['draft', 'Test'], pending: ['draft', 'Not finished'], created: ['draft', 'Not finished'],
}
export const paymentState = (status) => PAYMENT_STATES[status] || ['draft', status || '']

const REFUND_TONES = {
    success: 'live', simulated: 'live', manual_review: 'licence', failed: 'suspended',
    queued: 'pending_review', submitting: 'pending_review', retry_wait: 'pending_review', pending: 'pending_review',
}
export const refundTone = (status) => REFUND_TONES[status] || 'draft'

export const REFUND_REASONS = {
    cancellation: 'Booking cancelled', admin_refund: 'Refund by KoCourt', unfulfilled_slots: 'Times were taken first',
    activation_failed: 'Plan could not start', fulfilment_failed: 'Booking could not be made', balance_not_due: 'Balance was not due',
    entry_unfulfilled: 'Entry could not be made', entry_rejected: 'Entry turned down',
}
export const refundReason = (reason) => REFUND_REASONS[reason] || String(reason || '').replace(/_/g, ' ')

/**
 * The refund form: { ok, error, body }. amount is rupees with up to 2 places, above 0 and
 * at most what is left; the reason is 5 to 200 letters, for the log.
 */
export function refundForm(amount, reason, left) {
    const text = String(amount ?? '').trim().replace(/,/g, '')
    if (!/^\d+(\.\d{1,2})?$/.test(text)) return { ok: false, error: 'Give the amount in rupees, like 250 or 99.50' }
    const value = Number(text)
    if (!(value > 0)) return { ok: false, error: 'The amount must be above 0' }
    if (left != null && Math.round(value * 100) > Math.round(Number(left) * 100)) return { ok: false, error: `At most ₹${Number(left).toLocaleString('en-IN', { maximumFractionDigits: 2 })} is left to refund` }
    const why = String(reason || '').trim()
    if (why.length < 5) return { ok: false, error: 'Say why you are refunding it (at least 5 letters)' }
    if (why.length > 200) return { ok: false, error: 'Keep the reason under 200 letters' }
    return { ok: true, error: null, body: { amount: value, reason: why } }
}

/** ₹1,234.50 with paise only when there are any. */
export function money(n) {
    const v = Number(n) || 0
    const whole = Math.round(v * 100) % 100 === 0
    return `₹${v.toLocaleString('en-IN', { minimumFractionDigits: whole ? 0 : 2, maximumFractionDigits: 2 })}`
}

/** What a cancel by KoCourt does, before the admin confirms. */
export function cancelWords(b) {
    if (!b) return ''
    const paidOnline = (b.payments || []).some(p => ['paid', 'refund_pending'].includes(p.status))
    const whole = b.type === 'day' && (b.sessions || []).length > 1 ? ` This cancels all ${b.sessions.length} sessions of the order.` : ''
    if (!paidOnline) return `The booking is cancelled and the customer is told. Nothing was paid online, so there is nothing to refund.${whole}`
    const refundedBefore = (b.payments || []).some(p => (p.refunds || []).length)
    if (refundedBefore) return `The booking is cancelled as if the business cancelled it: the customer gets back what is left after the earlier refunds, through Cashfree.${whole}`
    return `The booking is cancelled as if the business cancelled it: the customer gets the whole amount back through Cashfree, KoCourt's fee included.${whole}`
}
