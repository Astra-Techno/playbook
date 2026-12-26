// Where the customer is: the position Home saved (kocourt_gps_cache, 6 hours), else ask the browser.
const KEY = 'kocourt_gps_cache'
const TTL = 6 * 60 * 60 * 1000

export function savedSpot() {
    try {
        const { lat, lng, ts } = JSON.parse(localStorage.getItem(KEY) || 'null') || {}
        if (lat && lng && Date.now() - ts < TTL) return { lat: Number(lat), lng: Number(lng) }
    } catch { /* a broken cache reads as none */ }
    return null
}

/** The saved spot, or the browser's (saved for next time), or null when it is refused or slow. */
export function findSpot(timeout = 8000) {
    const saved = savedSpot()
    if (saved || !navigator.geolocation) return Promise.resolve(saved)
    return new Promise((resolve) => {
        navigator.geolocation.getCurrentPosition(
            ({ coords }) => {
                const spot = { lat: coords.latitude, lng: coords.longitude }
                localStorage.setItem(KEY, JSON.stringify({ ...spot, ts: Date.now() }))
                resolve(spot)
            },
            () => resolve(null),
            { timeout, maximumAge: TTL },
        )
    })
}

/** Distance in km between two points (haversine), for "2.4 km away". */
export function kmBetween(a, b) {
    if (!a || !b || a.lat == null || b.lat == null) return null
    const r = (d) => (Number(d) * Math.PI) / 180
    const dLat = r(b.lat - a.lat), dLng = r(b.lng - a.lng)
    const h = Math.sin(dLat / 2) ** 2 + Math.cos(r(a.lat)) * Math.cos(r(b.lat)) * Math.sin(dLng / 2) ** 2
    return 6371 * 2 * Math.asin(Math.sqrt(h))
}
