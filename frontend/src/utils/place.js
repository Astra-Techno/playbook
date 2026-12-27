// The business page's words, same rules as the customer app
// (kocourt_flutter/lib/screens/places/places_logic.dart and licence_badge.dart).

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

const OPTIONS = {
    'ac.none': 'No air conditioning',
    'ac.partial': 'Partly air-conditioned',
    'ac.full': 'Fully air-conditioned',
    'own_catering.optional': 'Hall catering available',
    'own_catering.mandatory': 'Hall catering only',
    'decoration.allowed': 'Your own decoration allowed',
    'decoration.in_house': 'Decoration by the hall only',
    'decoration.not_allowed': 'No decoration',
    'food.veg': 'Veg',
    'food.non_veg': 'Non-veg',
    'food.both': 'Veg and non-veg',
}

/** An option of a detail as a full phrase, or null when it says nothing worth showing. */
export const optionLine = (key, option) => OPTIONS[`${key}.${option}`] || null

/** A business's details as lines, by the fields its kind has (GET /places/categories). `tr` puts
 * a label or phrase into the page's language (the page passes i18n's t). */
export function detailLines(details, fields, tr = (x) => x) {
    const d = details && typeof details === 'object' && !Array.isArray(details) ? details : {}
    const out = []
    for (const f of Array.isArray(fields) ? fields : []) {
        const v = d[f?.key]
        if (v === null || v === undefined || v === '') continue
        if (f.type === 'bool' && v === true) out.push(tr(f.label))
        else if (f.type === 'number' && Number(v) > 0) out.push(`${tr(f.label)}: ${Math.round(Number(v))}`)
        else if (f.type === 'enum') { const w = optionLine(f.key, String(v)); if (w) out.push(tr(w)) }
    }
    return out
}

/** "25% advance to book · balance 7 days before", in English or Tamil. */
export function termsLine(profile, tamil = false) {
    const pct = Number(profile?.advance_percent)
    if (profile?.advance_percent == null || Number.isNaN(pct)) return ''
    if (pct >= 100) return tamil ? 'முழுத் தொகை செலுத்தி முன்பதிவு' : 'Pay in full to book'
    const days = profile?.balance_due_days == null ? null : Number(profile.balance_due_days)
    if (tamil) {
        const due = days == null ? '' : days === 0 ? ' · மீதி அன்றே' : ` · மீதி ${days} நாள் முன்பு`
        return `முன்பதிவுக்கு ${Math.round(pct)}% முன்பணம்${due}`
    }
    const due = days == null ? '' : days === 0 ? ' · balance on the day' : ` · balance ${days} ${days === 1 ? 'day' : 'days'} before`
    return `${Math.round(pct)}% advance to book${due}`
}

/** What the licence badge says, or null when there is no licence KoCourt has checked. */
export function licenceLine(licence) {
    if (!licence || licence.checked !== true) return null
    const parts = [`No. ${licence.number}`, licence.holder_name, licence.issued_by].filter(Boolean)
    const until = licence.valid_until ? new Date(`${licence.valid_until}T00:00:00`) : null
    if (until && !Number.isNaN(until.getTime())) parts.push(`valid until ${until.getDate()} ${MONTHS[until.getMonth()]} ${until.getFullYear()}`)
    return parts.join(' · ')
}

/** How the business takes bookings: session (halls), quote, appointment, visit, class or slot. */
export function bookingModel(data) {
    if (data?.class) return 'class'
    if (data?.visit) return 'visit'
    if (data?.appointment) return 'appointment'
    if (data?.service) return 'quote'
    return data?.category?.model || 'session'
}
