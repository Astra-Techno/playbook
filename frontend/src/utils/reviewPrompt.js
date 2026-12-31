// One "Rate your experience" prompt per visit, on whichever page asks first (App.vue on any page,
// My Bookings on its own): the same booking rules and the same "reviewed" / "not now" lists for both.
import { isSportsRow } from './bookingRows'

const parseLocal = (dt) => { const [d, t] = String(dt).split(' '); return new Date(`${d}T${t || '00:00:00'}`) }
const DAY = 24 * 60 * 60 * 1000

/** The first past sports booking of the last 30 days that was neither reviewed nor put off. */
export function reviewTarget(bookings, reviewed, dismissed, now = new Date()) {
    const cutoff = new Date(now.getTime() - 30 * DAY)
    return (bookings || []).find((b) =>
        isSportsRow(b) &&
        b.status !== 'cancelled' &&
        parseLocal(b.start_time) < now &&
        parseLocal(b.start_time) >= cutoff &&
        !reviewed.has(String(b.id)) &&
        !dismissed.has(String(b.id)) &&
        // The server marks places already reviewed (one review per place), from any page or phone.
        b.reviewed !== true) || null
}

const shownKey = (userId) => `review_prompt_shown_${userId}`
/** Whether a prompt was already shown in this visit (this tab). */
export const promptShown = (userId) => window.sessionStorage.getItem(shownKey(userId)) === '1'
/** Claims this visit's one prompt. False when another page already showed one. */
export function claimPrompt(userId) {
    if (promptShown(userId)) return false
    window.sessionStorage.setItem(shownKey(userId), '1')
    return true
}
