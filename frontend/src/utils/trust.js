// Step 6, trust and help (docs/trust/TRUST.md): the same words and rules as the app's
// kocourt_shared/lib/widgets/trust.dart and help_logic.dart.
import { t } from '../i18n'
import { fill } from './ticket'
import { clock, rupees } from './format'

const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

const parse = (at) => {
    const s = String(at ?? '').trim()
    if (!s) return null
    const d = new Date(s.length <= 10 ? `${s}T00:00:00` : s.replace(' ', 'T'))
    return Number.isNaN(d.getTime()) ? null : d
}
const dayGap = (d, n) => Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(n.getFullYear(), n.getMonth(), n.getDate())) / 86400000)
const dayName = (d) => `${t(DAYS[d.getDay()])} ${d.getDate()} ${t(MONTHS[d.getMonth()])}`

/** "Today 6 PM", "Tomorrow 7 AM", "Sat 9 Jan 6 PM", from the server's "2027-01-09 18:00". */
export function cancelWhen(at, now = new Date()) {
    const d = parse(at)
    if (!d) return ''
    const gap = dayGap(d, now)
    const day = gap === 0 ? t('Today') : gap === 1 ? t('Tomorrow') : dayName(d)
    return `${day} ${clock(d)}`
}

/** "Today", "Tomorrow", "Sat 9 Jan": the day without the time. */
export function cancelDay(at, now = new Date()) {
    const d = parse(at)
    if (!d) return ''
    const gap = dayGap(d, now)
    if (gap === 0) return t('Today')
    if (gap === 1) return t('Tomorrow')
    if (gap === -1) return t('Yesterday')
    return d.getFullYear() === now.getFullYear() ? dayName(d) : `${dayName(d)} ${d.getFullYear()}`
}

export const cancelSteps = (cancel) => (Array.isArray(cancel?.steps) ? cancel.steps.filter((s) => s && typeof s === 'object') : [])

/** "Free till Tue 6 PM", or '' when nothing comes back in full any more. */
export function freeTill(cancel, now = new Date()) {
    const first = cancelSteps(cancel)[0]
    if (!first || Number(first.percent) !== 100 || !first.until) return ''
    return fill('Free till {0}', [cancelWhen(first.until, now)])
}

/** One step of the bar: its words and colours. */
export function stepLook(step, now = new Date()) {
    const p = Number(step?.percent) || 0
    const name = p >= 100 ? t('All back') : p > 0 ? (p === 50 ? t('Half back') : fill('{0}% back', [p])) : t('Nothing back')
    const tone = p >= 100 ? 'all' : p > 0 ? 'part' : 'none'
    return { name, tone, till: step?.until ? fill('Till {0}', [cancelWhen(step.until, now)]) : t('After that'), wide: !!step?.until }
}

/** The ticket's line: what comes back now, and when that changes. */
export function cancelNow(cancel, now = new Date()) {
    if (!cancel || cancel.enabled === false) return null
    const paise = Number(cancel.now?.paise) || 0
    const first = cancelSteps(cancel)[0]
    let ends = ''
    const until = first?.until ? parse(first.until) : null
    if (until && until > now) {
        const ms = until - now
        const hours = Math.floor(ms / 3600000)
        const days = Math.floor(ms / 86400000)
        const left = hours < 1 ? t('less than an hour') : hours === 1 ? t('1 hour') : hours < 48 ? fill('{0} hours', [hours]) : fill('{0} days', [days])
        const when = cancelWhen(first.until, now)
        ends = Number(first.percent) === 100 ? fill('Free cancellation ends in {0} ({1}).', [left, when]) : fill('This amount drops in {0} ({1}).', [left, when])
    }
    return {
        good: paise > 0,
        title: paise > 0 ? fill('Cancel now and {0} comes back', [rupees(paise / 100)]) : t('Cancelling now gives nothing back'),
        ends,
    }
}

// Help

export const HELP_TOPICS = ['refund', 'closed', 'charge', 'change', 'other']

export function topicLabel(topic) {
    return {
        refund: t('My refund has not come'),
        closed: t('The place was closed or not ready'),
        charge: t('I was charged the wrong amount'),
        change: t('Change or cancel this booking'),
    }[topic] || t('Something else')
}
export const topicHint = (topic) => (topic === 'refund' ? t('See where it is, or ask us') : '')

/** Bookings to ask about: upcoming soonest first, then the last 30 days newest first. */
export function helpBookings(rows, now = new Date(), max = 8) {
    const up = []
    const past = []
    for (const r of Array.isArray(rows) ? rows : []) {
        const start = parse(r?.start_time)
        if (!start || !Number.isInteger(Number(r?.id))) continue
        if (start > now) up.push([start, r])
        else if ((now - start) / 86400000 <= 30) past.push([start, r])
    }
    up.sort((a, b) => a[0] - b[0])
    past.sort((a, b) => b[0] - a[0])
    return [...up, ...past].slice(0, max).map((e) => e[1])
}

export function refundStageLabel(stage) {
    return { done: t('Refund in your account'), problem: t('Refund needs a look'), asked: t('Refund asked') }[stage] || t('Refund sent')
}

export function helpSideName(side, placeName) {
    if (side === 'kocourt') return t('Reservd help')
    if (side === 'business') return placeName || t('The place')
    return t('You')
}

export const quickAnswers = () => [
    [t('When does my refund come?'), t('A refund goes back to how you paid. Banks take 5 to 7 working days after Reservd sends it. Pick the booking above, then "My refund has not come" to see where it is.')],
    [t('How do I cancel?'), t('In Bookings, tap the booking, then Cancel booking. Its ticket shows how much comes back if you cancel now.')],
    [t('Show my ticket'), t('Your tickets are in Bookings. Show the QR code at the desk.')],
]
