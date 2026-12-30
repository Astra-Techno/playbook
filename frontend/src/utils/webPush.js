import { ref } from 'vue'
import axios from 'axios'
import { noticeRoute } from './noticeRoute'

// Browser push through Firebase. The settings come in at build time; without them, or in the
// Android wrapper (which has its own push), or in a browser without push, this stays off.
const config = {
    apiKey: import.meta.env.VITE_FIREBASE_API_KEY,
    appId: import.meta.env.VITE_FIREBASE_APP_ID,
    messagingSenderId: import.meta.env.VITE_FIREBASE_SENDER_ID,
    projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID,
}
const vapidKey = import.meta.env.VITE_FIREBASE_VAPID_KEY

const browserHasPush = typeof window !== 'undefined' && 'serviceWorker' in navigator && 'PushManager' in window
    && 'Notification' in window && !window.SaaS
export const webPushAvailable = browserHasPush && Object.values(config).every(Boolean) && !!vapidKey
export const pushPermission = ref(browserHasPush ? window.Notification.permission : 'unsupported')

const TOKEN_KEY = 'push_token'
export const savedPushToken = () => localStorage.getItem(TOKEN_KEY)

/** Turn push on for this browser. With ask=false it only renews a permission already given. */
export async function enableWebPush({ ask = false } = {}) {
    if (!webPushAvailable) return false
    if (window.Notification.permission === 'default' && ask) pushPermission.value = await window.Notification.requestPermission()
    if (window.Notification.permission !== 'granted') return false
    try {
        const registration = await navigator.serviceWorker.register(`${import.meta.env.BASE_URL}push-sw.js`)
        const { initializeApp } = await import('firebase/app')
        const { getMessaging, getToken } = await import('firebase/messaging')
        const token = await getToken(getMessaging(initializeApp(config)), { vapidKey, serviceWorkerRegistration: registration })
        if (!token) return false
        if (token !== savedPushToken()) {
            await axios.post('/auth/fcm-token', { token, app: 'web', platform: 'web' })
            localStorage.setItem(TOKEN_KEY, token)
        }
        return true
    } catch {
        return false // blocked, or Firebase not reachable: the site works without push
    }
}

/** Sign-out: the server stops sending to this browser (the token goes with the logout call). */
export const forgetWebPush = () => localStorage.removeItem(TOKEN_KEY)

/** A push while the site is in front shows as a banner; a tapped one opens its page. */
export function listenForPushes(router, onBanner) {
    if (!browserHasPush) return
    navigator.serviceWorker.addEventListener('message', (event) => {
        const msg = event.data || {}
        if (msg.kind === 'kocourt-push') onBanner?.(msg.title, msg.body, noticeRoute(msg.data))
        if (msg.kind === 'kocourt-push-open') router.push(noticeRoute(msg.data))
    })
}
