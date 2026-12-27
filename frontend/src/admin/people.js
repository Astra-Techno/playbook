// Words and checks for the admin Users, Reports, Admin team and Admin log pages
// (docs/admin/DASHBOARD.md, PR 10). The server checks everything again.

/** A reason or note for the log: 5 to 300 letters. Returns the error, or '' when fine. */
export function noteError(text, what = 'blocking it') {
    const t = String(text || '').trim()
    if (t.length < 5) return `Say why you are ${what} (at least 5 letters)`
    if (t.length > 300) return 'Keep it under 300 letters'
    return ''
}

/** [tone for StatusBadge, words] for an account. */
export function accountState(u) {
    if (!u) return ['draft', '']
    if (u.blocked || u.suspended_at) return ['suspended', 'Blocked']
    if (u.role === 'admin') return ['pending_review', 'Full admin']
    if (u.role === 'admin_staff') return ['pending_review', 'Admin staff']
    return ['live', 'Active']
}

export const REPORT_REASONS = {
    spam: 'Spam', abuse: 'Abuse or bullying', harassment: 'Harassment', fake: 'Fake account', scam: 'Scam or fraud', other: 'Something else',
}
export const reportReason = (r) => REPORT_REASONS[r] || String(r || '').replace(/_/g, ' ')
export const reportState = (s) => s === 'open' ? ['licence', 'Open'] : s === 'actioned' ? ['suspended', 'Account blocked'] : ['paused', 'Closed']

/**
 * The access form: { ok, error, body }. A full admin may do everything; admin staff get
 * view plus what is ticked (adding staff stays with full admins); "No access" removes it.
 */
export function accessBody(role, ticked) {
    if (!['admin', 'admin_staff', 'user'].includes(role)) return { ok: false, error: 'Choose full admin, admin staff or no access' }
    if (role !== 'admin_staff') return { ok: true, error: null, body: { role, permissions: [] } }
    const keep = ['businesses', 'bookings', 'refunds', 'users'].filter(k => (ticked || []).includes(k))
    return { ok: true, error: null, body: { role, permissions: keep } }
}

const DETAIL_KEYS = { reason: 'Why', note: 'Note', amount: 'Amount', what: null, path: null, role: null, permissions: null, was: null, report: null, payment: null, refund: null, now: null }

/** One line of extra detail for a log entry, or ''. */
export function logLine(l) {
    const d = l?.detail
    if (!d || typeof d !== 'object') return ''
    const parts = []
    if (d.reason || d.note) parts.push(`“${d.reason || d.note}”`)
    if (d.amount != null) parts.push(`₹${Number(d.amount).toLocaleString('en-IN', { maximumFractionDigits: 2 })}`)
    if (l.action?.startsWith('staff_') && d.role) parts.push(d.role === 'admin' ? 'Full admin' : d.role === 'admin_staff' ? `Admin staff: ${String(d.permissions || 'view').split(',').join(', ')}` : 'No access')
    for (const [k, v] of Object.entries(d)) if (!(k in DETAIL_KEYS) && (typeof v === 'string' || typeof v === 'number')) parts.push(`${k}: ${v}`)
    return parts.join(' · ')
}
