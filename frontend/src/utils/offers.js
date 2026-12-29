// Offers and points, the same rules as the app (kocourt_flutter offers_here.dart and
// rewards_screen.dart) and the server (backend/src/Offers.php).
import { t, label } from '../i18n'
import { fill } from './ticket'

/** "2 more games, then one free". */
export function stampLine(have, need) {
    const left = need - have
    if (left <= 0) return t('Your next game is free')
    return left === 1 ? t('1 more game, then one free') : fill('{0} more games, then one free', [left])
}

/** The points card's line under the bar. */
export function tierLine(tier) {
    const next = tier?.next
    if (!next) return fill('You are {0}: thank you for playing with us', [label(tier, 'name')])
    const more = Math.round(Number(next.more) || 0)
    return more === 1 ? fill('1 more booking to {0}', [label(next, 'name')]) : fill('{0} more bookings to {1}', [more, label(next, 'name')])
}

export const formatCount = (v) => Math.round(Number(v) || 0).toLocaleString('en-IN')

/** Whether an offer covers a slot on date ('YYYY-MM-DD') at this hour. */
export function offerCovers(o, date, hour, minute = 0) {
    if (o.starts_on && date < o.starts_on) return false
    if (o.ends_on && date > o.ends_on) return false
    const d = new Date(`${date}T00:00:00`)
    if (Number.isNaN(d.getTime())) return false
    const days = String(o.days || '1111111')
    if (days.length !== 7 || days[(d.getDay() + 6) % 7] !== '1') return false
    if (o.start_minute == null) return true
    const m = hour * 60 + minute
    return m >= Number(o.start_minute) && m < Number(o.end_minute)
}

/**
 * The price the slot grid shows with the best offer anyone gets by itself (% or ₹ off for
 * everyone), or null when none covers the hour. The same rule as the server's Offers::slotPrice.
 */
export function offerHourPrice(offers, date, hour, price) {
    let best = null
    for (const o of offers || []) {
        if (o.audience !== 'everyone' || !(o.kind === 'percent' || o.kind === 'flat') || !offerCovers(o, date, hour)) continue
        const value = Number(o.value) || 0
        let off = o.kind === 'percent' ? (price * value) / 100 : value
        if (o.kind === 'percent' && o.max_off != null && off > Number(o.max_off)) off = Number(o.max_off)
        if (off > price) off = price
        const p = Math.round((price - Math.floor(off)) * 100) / 100
        if (best === null || p < best) best = p
    }
    return best !== null && best < price ? best : null
}

/** The small tag on an "Offers here" coupon. */
export const offerTag = (o) => (o.kind === 'nth_free' ? t('STAMP') : o.kind === 'first_visit' || o.audience === 'new' ? t('NEW') : t('AUTO'))
