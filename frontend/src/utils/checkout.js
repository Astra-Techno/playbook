// Paying online for halls, services, quotes and balances: quote → review sheet → order →
// Cashfree (skipped in demo mode) → verify. Same steps as the app's PaymentService; the sports
// page keeps its own. The review sheet is components/PayReview.vue, mounted once in App.vue.
import { reactive } from 'vue'
import axios from 'axios'
import { dayTermLines } from './hall'

// A note over the page while the order is made and the payment page opens (PayReview shows it).
export const payNote = reactive({ text: '' })
export const review = reactive({ open: false, quote: null, type: '', payload: null, summary: [], terms: [], place: null, start: null, end: null, resolve: null })

// Loaded once; a failed load is tried again next time.
let sdkLoad = null
const loadCashfree = () => sdkLoad || (sdkLoad = new Promise((resolve) => {
    if (window.Cashfree) { resolve(true); return }
    const s = document.createElement('script')
    s.src = 'https://sdk.cashfree.com/js/v3/cashfree.js'
    s.onload = () => resolve(true)
    s.onerror = () => { sdkLoad = null; resolve(false) }
    document.head.appendChild(s)
}))

const failure = (e, fallback) => e?.response?.data?.message || e?.response?.data?.error || fallback

/** A sports slot's or a membership's refund terms, the same lines as the app's. */
export function refundTermLines(policy, membership = false) {
    const lines = []
    if (membership) lines.push('Membership cancellations are reviewed by support.')
    else if (policy['cancellation.enabled']) {
        lines.push(`Full refund up to ${policy['cancellation.full_hours']} h before play`)
        lines.push(`${policy['cancellation.partial_percent']}% refund up to ${policy['cancellation.partial_hours']} h before`)
        lines.push(Number(policy['cancellation.late_percent']) === 0 ? 'No refund after that' : `${policy['cancellation.late_percent']}% refund after that`)
    } else lines.push('This venue does not allow cancellations by players')
    lines.push('If the venue cancels, you get the full amount back')
    if (policy['refund.expected_days']) lines.push(`Refunds reach your payment method in about ${policy['refund.expected_days']} working days`)
    return lines
}

/**
 * Asks the customer to accept the price. Resolves false, or { quote, payload } to pay: the
 * offers sheet may change both (an offer, a code, points). place: { name, kind, area, photo }
 * for the card on top; start and end: the booking's time for the date block.
 */
export function ask(quote, type, summary, eventStart, { place = null, start = null, end = null, payload = null } = {}) {
    const policy = quote.snapshot?.policy || {}
    const terms = eventStart && (quote.snapshot?.day || type === 'balance')
        ? dayTermLines(policy, eventStart, new Date())
        : refundTermLines(policy, type === 'subscription')
    return new Promise((resolve) => Object.assign(review, { open: true, quote, type, payload, summary, terms, place, start: start || eventStart, end, resolve }))
}

/** The price again with a changed payload (an offer, a code, points); the sheet shows the new one. */
export async function requote(change) {
    const payload = { ...(review.payload || {}), ...change }
    const quote = (await axios.post('/payments/quote', { type: review.type, payload })).data
    Object.assign(review, { quote, payload })
    return quote
}

export function closeReview(accepted) {
    const done = review.resolve
    const answer = accepted ? { quote: review.quote, payload: review.payload } : false
    Object.assign(review, { open: false, resolve: null })
    done?.(answer)
}

/**
 * Pays for something; resolves { ok: true, verified } or { ok: false, error, cancelled }.
 * type: 'day' (a hall's advance, or a quote with enquiry_id) or 'balance' ({ installment_id }).
 */
/** A fresh key for one checkout: the server gives back the same order for the same key. */
export function idempotencyKey() {
    const bytes = window.crypto.getRandomValues(new Uint8Array(12))
    return Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('')
}

/** create-order, asked again once with the same key when the answer was lost on the way. */
export async function createOrder(data) {
    try {
        return (await axios.post('/payments/create-order', data)).data
    } catch (e) {
        if (e.response) throw e
        return (await axios.post('/payments/create-order', data)).data
    }
}

let busy = false

export async function pay(args) {
    // A double tap on Pay never opens two payments.
    if (busy) return { ok: false, cancelled: true }
    busy = true
    try { return await payOnce(args) } finally { busy = false }
}

async function payOnce({ type, payload, summary = [], eventStart = null, place = null, start = null, end = null }) {
    let quote
    try {
        quote = (await axios.post('/payments/quote', { type, payload })).data
    } catch (e) { return { ok: false, error: failure(e, 'The price could not be worked out. Try again.') } }

    // Cashfree's script downloads while the customer reads the price, not after they tap Pay.
    const sdk = loadCashfree()
    const accepted = await ask(quote, type, summary, eventStart, { place, start, end, payload })
    if (!accepted) return { ok: false, cancelled: true }
    quote = accepted.quote

    payNote.text = 'Opening secure payment…'
    try {
        let order
        try {
            order = await createOrder({ amount: quote.amount, type, payload: accepted.payload, quote_hash: quote.quote_hash, idempotency_key: idempotencyKey() })
        } catch (e) { return { ok: false, error: failure(e, 'The payment could not be started. Nothing was charged.') } }

        if (!order.demo) {
            if (!(await sdk)) return { ok: false, error: 'The payment page could not open. Check your internet.' }
            payNote.text = '' // Cashfree's window covers the page from here
            const result = await window.Cashfree({ mode: order.env }).checkout({ paymentSessionId: order.payment_session_id, redirectTarget: '_modal' })
                .catch(() => ({ error: { message: 'Payment window closed' } }))
            if (result?.error) return { ok: false, cancelled: true, error: result.error.message }
        }
        payNote.text = 'Confirming your payment…'
        try {
            const verified = (await axios.post('/payments/verify', { order_id: order.order_id })).data
            return { ok: true, verified, demo: !!order.demo }
        } catch (e) { return { ok: false, error: failure(e, 'The payment is being checked. If money left your account, it is booked or refunded.') } }
    } finally {
        payNote.text = ''
    }
}
