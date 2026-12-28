// Stale-while-revalidate: show what this device saw last time at once, then refresh in the
// background. Kept in localStorage per signed-in person; anything older than a day is dropped.
const PREFIX = 'kocourt_swr:'
const DAY = 24 * 60 * 60 * 1000

const keyFor = (key) => {
    let who = 'guest'
    try { who = JSON.parse(localStorage.getItem('user') || 'null')?.id ?? 'guest' } catch { /* guest */ }
    return `${PREFIX}${who}:${key}`
}

/** The value saved under key, or undefined when none or too old. */
export function recall(key, maxAge = DAY) {
    try {
        const raw = localStorage.getItem(keyFor(key))
        if (!raw) return undefined
        const { at, value } = JSON.parse(raw)
        return Date.now() - at > maxAge ? undefined : value
    } catch { return undefined }
}

/** Saves value under key for next time. Quietly does nothing when storage is full or blocked. */
export function remember(key, value) {
    try { localStorage.setItem(keyFor(key), JSON.stringify({ at: Date.now(), value })) } catch { /* storage full or off */ }
}
