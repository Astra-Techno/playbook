/* KoCourt web push. Shows pushes while the site is closed or in the background; while it is
   open and in front, hands them to the page, which shows a banner instead. A tap opens the
   page the push is about (the page works that out from the push's data). */
self.addEventListener('install', () => self.skipWaiting())
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()))

const windows = () => self.clients.matchAll({ type: 'window', includeUncontrolled: true })

self.addEventListener('push', (event) => {
    let payload = {}
    try { payload = event.data ? event.data.json() : {} } catch { payload = {} }
    const note = payload.notification || {}
    const data = payload.data || {}
    event.waitUntil(windows().then((list) => {
        const front = list.find((c) => c.visibilityState === 'visible' && c.focused)
        if (front) {
            front.postMessage({ kind: 'kocourt-push', title: note.title || '', body: note.body || '', data })
            return undefined
        }
        return self.registration.showNotification(note.title || 'KoCourt', {
            body: note.body || '',
            icon: 'icon-192.png',
            badge: 'favicon-32x32.png',
            data,
        })
    }))
})

self.addEventListener('notificationclick', (event) => {
    event.notification.close()
    const data = event.notification.data || {}
    event.waitUntil(windows().then((list) => {
        const open = list.find((c) => 'focus' in c)
        if (open) {
            open.postMessage({ kind: 'kocourt-push-open', data })
            return open.focus()
        }
        return self.clients.openWindow(`${self.registration.scope}notifications?push=${encodeURIComponent(JSON.stringify(data))}`)
    }))
})
