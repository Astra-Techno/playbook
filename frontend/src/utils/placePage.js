// The parts every business page shares on the web, as in the app (place_page.dart):
// the numbers under the photo, the review bars, and how a page is shared.
import { dayState } from './hall'

/** "4.8" from the page's summary, or null when nobody has reviewed it yet. */
export function summaryRating(summary) {
    const r = Number(summary?.rating)
    const n = Number(summary?.reviews) || 0
    return summary?.rating == null || Number.isNaN(r) || n === 0 ? null : r.toFixed(1)
}

/** "1 review" or "31 reviews", through the page's translator. */
export const reviewsWord = (n, t) => (n === 1 ? t('1 review') : t('{0} reviews').replace('{0}', n))

/** 1200 → "1,200"; 100000 → "1,00,000". */
export function grouped(n) {
    const s = String(Math.round(Number(n) || 0))
    return s.length > 3 ? `${s.slice(0, -3).replace(/\B(?=(\d{2})+(?!\d))/g, ',')},${s.slice(-3)}` : s
}

/**
 * The numbers under the photo: rating, the kind's own number, bookings this month.
 * A number the place does not have is left out.
 */
export function placeStats(summary, middle, t) {
    const rating = summaryRating(summary)
    const booked = Number(summary?.booked_month) || 0
    return [
        rating && { value: rating, label: reviewsWord(Number(summary.reviews), t), star: true },
        middle || null,
        booked > 0 && { value: String(booked), label: booked === 1 ? t('booking this month') : t('booked this month'), green: true },
    ].filter(Boolean)
}

/** The middle number for places counted by people: "1,200" over "seats". */
export function capacityStat(capacity, capacityLabel, t) {
    const n = Number(capacity) || 0
    if (n <= 0) return null
    const word = { Seating: t('seats'), Guests: t('guests'), 'Guests served': t('guests'), People: t('people') }[capacityLabel] || t('people')
    return { value: grouped(n), label: word }
}

/** Bars for 5 stars down to 1, each as a share of the biggest. */
export function starBars(summary) {
    const stars = (summary?.stars || []).slice(0, 5).map(n => Number(n) || 0)
    const most = Math.max(0, ...stars)
    return stars.map((n, i) => ({ star: 5 - i, count: n, width: most ? Math.round((n / most) * 100) : 0 }))
}

/** Opens the phone's share sheet, or WhatsApp where there is none. */
export async function sharePlace(name, path) {
    const url = `${window.location.origin}${path}`
    if (navigator.share) {
        try { await navigator.share({ title: name, text: name, url }) } catch { /* closed */ }
        return
    }
    window.open(`https://wa.me/?text=${encodeURIComponent(`${name} ${url}`)}`, '_blank', 'noopener')
}

/** Chat on WhatsApp with the place, with a first line ready. */
export function whatsAppLink(phone, name, t) {
    const digits = String(phone || '').replace(/\D/g, '').slice(-10)
    if (digits.length !== 10) return null
    return `https://wa.me/91${digits}?text=${encodeURIComponent(t('Hi, I found {0} on KoCourt.').replace('{0}', name))}`
}

export function callLink(phone) {
    const digits = String(phone || '').replace(/\D/g, '').slice(-10)
    return digits.length === 10 ? `tel:+91${digits}` : null
}

export function directionsLink(lat, lng, address) {
    const la = Number(lat), ln = Number(lng)
    if (lat != null && lng != null && !Number.isNaN(la) && !Number.isNaN(ln) && (la || ln)) return `https://www.google.com/maps/dir/?api=1&destination=${la},${ln}`
    return address?.trim() ? `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(address.trim())}` : null
}

/**
 * A hall's coming dates for the strip: from today on, free, partly free and full; past and
 * closed days left out. One free session left shows its name. At most [max].
 */
export function comingDates(days, today, t, max = 8) {
    const from = `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, '0')}-${String(today.getDate()).padStart(2, '0')}`
    const out = []
    for (const key of Object.keys(days || {}).sort()) {
        if (key < from) continue
        const state = dayState(days[key])
        if (!['free', 'some', 'full'].includes(state)) continue
        let word = { free: t('Free'), full: t('Full'), some: t('Some free') }[state]
        if (state === 'some') {
            const open = (days[key].sessions || []).filter(s => s?.status === 'free')
            if (open.length === 1 && String(open[0].name || '').trim()) word = open[0].name
        }
        out.push({ date: key, state, word })
        if (out.length >= max) break
    }
    return out
}
