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
    const t = day(today)
    const first = firstFeeDay(b, t)
    const when = first.getTime() === t.getTime() ? 'today' : `on ${friendlyDay(first, t)}`
    return `Pay ${rupees(fee)} at the class ${when}, then on the ${ordinal(Math.min(first.getDate(), 28))} of each month.`
}

/** The body for POST /batches/:id/join, or what is wrong with it. */
export function joinBody({ student, age }) {
    const s = String(student || '').trim().replace(/\s+/g, ' ')
    if (s.length < 2 || s.length > 60) return { body: null, error: "Enter the student's name" }
    const a = String(age || '').trim()
    const n = a === '' ? null : (/^\d+$/.test(a) ? Number(a) : NaN)
    if (a !== '' && (Number.isNaN(n) || n < 2 || n > 99)) return { body: null, error: 'Age: 2 to 99, or leave it out' }
    return { body: { student_name: s, student_age: n }, error: null }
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
        case 'first': return `First fee ${rupees(s.fee)} due ${on}`
        case 'due': return `Fee ${rupees(s.fee)} due ${on}`
        case 'overdue': return `Fee ${rupees(s.fee)} overdue since ${on}`
        default: return ''
    }
}

/** In the batch / Fee due / Fee overdue / Left / Removed. */
export function classState(s) {
    if (s?.state === 'left') return 'Left'
    if (s?.state === 'removed') return 'Removed'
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
        ...(Array.isArray(reply?.past) ? reply.past : []).filter(Boolean).map(s => row(s, false)),
    ]
}
