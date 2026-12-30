// Classes on the web: joining a batch, a student's fee and next class, and the students as
// My Bookings rows. Same rules as the customer app
// (kocourt_flutter/lib/screens/places/class_logic.dart).
import { rupees, friendlyDay, clockRange } from './format'

const int = (v) => Math.trunc(Number(v) || 0)
const day = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate())
const at = (v) => (v ? new Date(String(v).replace(' ', 'T')) : null)
const dateOnly = (v) => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(v || '')); return m ? new Date(+m[1], +m[2] - 1, +m[3]) : null }

/** The batches of a business page reply that take students now. */
export const openBatches = (page) => (Array.isArray(page?.class?.batches) ? page.class.batches.filter(b => b?.status === 'open') : [])

/** "12 seats left", "1 seat left" or "Full". */
export const seatsLeft = (b) => { const left = int(b?.left); return left <= 0 ? 'Full' : left === 1 ? '1 seat left' : `${left} seats left` }

/** "₹1,300 a month", or "Free" for no fee. */
export const monthlyFee = (fee) => ((Number(fee) || 0) <= 0 ? 'Free' : `${rupees(fee)} a month`)

/** The first fee falls today, or on the batch's start date if it starts later. */
export function firstFeeDay(b, today = new Date()) {
    const t = day(today)
    const start = dateOnly(b?.starts_on)
    return start && start > t ? start : t
}

const ordinal = (n) => (n >= 11 && n <= 13 ? `${n}th` : `${n}${{ 1: 'st', 2: 'nd', 3: 'rd' }[n % 10] || 'th'}`)

/** "Pay ₹1,300 at the class today, then on the 25th of each month." */
export function joinFeeLine(b, today = new Date()) {
    const fee = Number(b?.fee) || 0
    if (fee <= 0) return 'There is no fee for this batch.'
    if (b?.course) return `Pay ${rupees(fee)} at the class, once, for ${b.course.sessions} classes.`
    const t = day(today)
    const first = firstFeeDay(b, t)
    const when = first.getTime() === t.getTime() ? 'today' : `on ${friendlyDay(first, t)}`
    return `Pay ${rupees(fee)} at the class ${when}, then on the ${ordinal(Math.min(first.getDate(), 28))} of each month.`
}

/** The body for POST /batches/:id/join, or what is wrong with it. */
export function joinBody({ student, age, plan = 1 }) {
    const s = String(student || '').trim().replace(/\s+/g, ' ')
    if (s.length < 2 || s.length > 60) return { body: null, error: "Enter the student's name" }
    const a = String(age || '').trim()
    const n = a === '' ? null : (/^\d+$/.test(a) ? Number(a) : NaN)
    if (a !== '' && (Number.isNaN(n) || n < 2 || n > 99)) return { body: null, error: 'Age: 2 to 99, or leave it out' }
    return { body: { student_name: s, student_age: n, ...(plan > 1 ? { plan_months: plan } : {}) }, error: null }
}

/** The next class of a batch or a student: "Mon 28 Dec, 5–6 PM". */
export function nextClassLine(row, now = new Date()) {
    const start = at(row?.next?.start), end = at(row?.next?.end)
    if (!start || !end) return ''
    return `${friendlyDay(start, now)}, ${clockRange(start, end)}`
}

/** "today" and "tomorrow" mid-line; other days as they are. */
const dayInLine = (d, now) => { const w = friendlyDay(d, now); return w === 'Today' || w === 'Tomorrow' ? w.toLowerCase() : w }

/** A student's fee in words. */
export function feeLine(s, now = new Date()) {
    const due = dateOnly(s?.due_on)
    const on = due ? dayInLine(due, now) : ''
    switch (String(s?.fee_state)) {
        case 'paid': return due ? `Fee paid until ${on}` : 'Fee paid'
        case 'first': return `First fee ${rupees(payFee(s))} due ${on}`
        case 'due': return `Fee ${rupees(payFee(s))} due ${on}`
        case 'overdue': return `Fee ${rupees(payFee(s))} overdue since ${on}`
        default: return ''
    }
}

/** In the batch / Fee due / Fee overdue / Left / Removed. */
export function classState(s) {
    if (s?.state === 'left') return 'Left'
    if (s?.state === 'removed') return 'Removed'
    if (s?.state === 'finished') return 'Finished'
    return { due: 'Fee due', overdue: 'Fee overdue' }[s?.fee_state] || 'In the batch'
}

/** GET /classes/mine as My Bookings rows: active ones by their next class, the rest past. */
export function classRows(reply) {
    const row = (s, active) => ({
        kind: 'class', class: s, status: active ? 'confirmed' : 'cancelled',
        start_time: active ? (s.next?.start || '') : `${s.joined_on || ''} 00:00:00`,
        end_time: active ? (s.next?.end || '') : `${s.joined_on || ''} 00:00:00`,
    })
    return [
        ...(Array.isArray(reply?.active) ? reply.active : []).filter(Boolean).map(s => row(s, true)),
        // A booked trial: a class row too, with its day as the next class.
        ...(Array.isArray(reply?.trials) ? reply.trials : []).filter(Boolean).map(tr => ({
            kind: 'class', class: { ...tr, trial: true, student: tr.name, state: 'active', next: { start: tr.start, end: tr.end } },
            status: 'confirmed', start_time: tr.start || '', end_time: tr.end || '',
        })),
        ...(Array.isArray(reply?.past) ? reply.past : []).filter(Boolean).map(s => row(s, false)),
    ]
}

// ── Gym plans by months, freezing and trials ─────────────────────────────────

/** What one payment is: the plan's price for 3, 6 or 12 months, or the monthly fee. */
export const payFee = (s) => (Number(s?.plan_months) > 1 && s?.plan_fee != null ? Number(s.plan_fee) : Number(s?.fee) || 0)

/** A batch's longer plans: [{months, fee, per_month}]. */
export const plansOf = (b) => (Array.isArray(b?.plans) ? b.plans.filter(p => p && p.months) : [])

/** "Trial ₹100", "Free trial", or '' with none (English; the page translates). */
export function trialWords(b) {
    if (!b?.trial || typeof b.trial !== 'object') return ''
    return Number(b.trial.fee) > 0 ? `Trial ${rupees(b.trial.fee)}` : 'Free trial'
}

/** The body for POST /batches/:id/trial, or what is wrong. */
export function trialBody({ date, name }) {
    if (!date) return { body: null, error: 'Choose a day' }
    const n = String(name || '').trim().replace(/\s+/g, ' ')
    if (n.length < 2 || n.length > 60) return { body: null, error: 'Enter the name of who is coming' }
    return { body: { date, name: n }, error: null }
}

/** The freeze body {from, days}, or what is wrong: `left` days are allowed. */
export function freezeBody({ from, days, left }) {
    const d = Number(days)
    if (!Number.isInteger(d) || d < 1 || d > left) return { body: null, error: `Freeze for 1 to ${left} days` }
    return { body: { from, days: d }, error: null }
}

// ── Courses of a set number of classes ──────────────────────────────────────

/** A batch's price: "₹4,500 for 15 classes" for a course, else "₹1,300 a month" (English; the page translates). */
export function batchFee(b) {
    const fee = Number(b?.fee) || 0
    if (!b?.course) return fee > 0 ? `${rupees(fee)} a month` : 'Free'
    return fee > 0 ? `${rupees(fee)} for ${b.course.sessions} classes` : `${b.course.sessions} classes, free`
}

/** A student's course: "4 of 15 classes done · 11 left", "Finished: all 15 classes", or ''. */
export function courseProgress(s) {
    const c = s?.course
    if (!c) return ''
    if (s.state === 'finished') return `Finished: all ${c.sessions} classes`
    return `${c.done} of ${c.sessions} classes done · ${c.left} left`
}

