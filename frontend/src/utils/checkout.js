// Paying online for halls, services, quotes and balances: quote → review sheet → order →
// Cashfree (skipped in demo mode) → verify. Same steps as the app's PaymentService; the sports
// page keeps its own. The review sheet is components/PayReview.vue, mounted once in App.vue.
import { reactive } from 'vue'
import axios from 'axios'
import { dayTermLines } from './hall'

export const review = reactive({ open: false, quote: null, type: '', summary: [], terms: [], resolve: null })

const loadCashfree = () => new Promise((resolve) => {
    if (window.Cashfree) { resolve(true); return }
    const s = document.createElement('script')
    s.src = 'https://sdk.cashfree.com/js/v3/cashfree.js'
    s.onload = () => resolve(true)
    s.onerror = () => resolve(false)
    document.head.appendChild(s)
})

const failure = (e, fallback) => e?.response?.data?.message || e?.response?.data?.error || fallback

/** Asks the customer to accept the price; true to pay. */
function ask(quote, type, summary, eventStart) {
    const policy = quote.snapshot?.policy || {}
    const terms = eventStart && (quote.snapshot?.day || type === 'balance') ? dayTermLines(policy, eventStart, new Date()) : []
    return new Promise((resolve) => Object.assign(review, { open: true, quote, type, summary, terms, resolve }))
}

export function closeReview(accepted) {
    const done = review.resolve
    Object.assign(review, { open: false, resolve: null })
    done?.(accepted)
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

async function payOnce({ type, payload, summary = [], eventStart = null }) {
    let quote
    try {
        quote = (await axios.post('/payments/quote', { type, payload })).data
    } catch (e) { return { ok: false, error: failure(e, 'The price could not be worked out. Try again.') } }

    if (!(await ask(quote, type, summary, eventStart))) return { ok: false, cancelled: true }

    let order
    try {
        order = await createOrder({ amount: quote.amount, type, payload, quote_hash: quote.quote_hash, idempotency_key: idempotencyKey() })
    } catch (e) { return { ok: false, error: failure(e, 'The payment could not be started. Nothing was charged.') } }

    if (!order.demo) {
        if (!(await loadCashfree())) return { ok: false, error: 'The payment page could not open. Check your internet.' }
        const result = await window.Cashfree({ mode: order.env }).checkout({ paymentSessionId: order.payment_session_id, redirectTarget: '_modal' })
            .catch(() => ({ error: { message: 'Payment window closed' } }))
        if (result?.error) return { ok: false, cancelled: true, error: result.error.message }
    }
    try {
        const verified = (await axios.post('/payments/verify', { order_id: order.order_id })).data
        return { ok: true, verified, demo: !!order.demo }
    } catch (e) { return { ok: false, error: failure(e, 'The payment is being checked. If money left your account, it is booked or refunded.') } }
}
