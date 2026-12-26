// Number words for the admin dashboard, Indian style: 1,20,000 in full, 1.2L and 3.4Cr compact.

const full = new Intl.NumberFormat('en-IN', { maximumFractionDigits: 0 })

export const count = (n) => full.format(Math.round(Number(n) || 0))

export function compact(n) {
    const v = Number(n) || 0
    const a = Math.abs(v)
    const trim = (x) => (Math.round(x * 10) / 10).toString().replace(/\.0$/, '')
    if (a >= 1e7) return `${trim(v / 1e7)}Cr`
    if (a >= 1e5) return `${trim(v / 1e5)}L`
    if (a >= 1e4) return `${trim(v / 1e3)}K`
    return count(v)
}

export const rupees = (n) => `₹${count(n)}`
export const rupeesCompact = (n) => `₹${compact(n)}`

/** Change against an earlier value: { pct, up, flat, text }. No earlier value reads as "new". */
export function change(now, before) {
    const a = Number(now) || 0
    const b = Number(before) || 0
    if (b === 0) return { pct: null, up: a > 0, flat: a === 0, text: a === 0 ? 'No change' : 'New' }
    const pct = ((a - b) / b) * 100
    const flat = Math.abs(pct) < 0.5
    return { pct, up: pct > 0, flat, text: flat ? 'No change' : `${pct > 0 ? '+' : '−'}${Math.abs(pct) >= 10 ? Math.round(Math.abs(pct)) : Math.abs(pct).toFixed(1)}%` }
}

const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
/** 2026-12-05 as "5 Dec". */
export function day(iso) {
    if (!iso) return ''
    const [, m, d] = String(iso).slice(0, 10).split('-')
    return `${Number(d)} ${months[Number(m) - 1]}`
}
/** A date and time as "5 Dec 2026, 3:40 PM". */
export function when(iso) {
    if (!iso) return ''
    const t = new Date(String(iso).replace(' ', 'T'))
    if (Number.isNaN(t.getTime())) return String(iso)
    return t.toLocaleString('en-IN', { day: 'numeric', month: 'short', year: 'numeric', hour: 'numeric', minute: '2-digit' })
}

/** Clean axis ticks from 0 to a round top covering max. */
export function ticks(max, n = 4) {
    if (!(max > 0)) return [0, 1]
    const raw = max / n
    const mag = 10 ** Math.floor(Math.log10(raw))
    const step = [1, 2, 2.5, 5, 10].map(s => s * mag).find(s => s >= raw)
    const top = Math.ceil(max / step) * step
    const out = []
    for (let v = 0; v <= top + step / 2; v += step) out.push(Math.round(v * 100) / 100)
    return out
}
