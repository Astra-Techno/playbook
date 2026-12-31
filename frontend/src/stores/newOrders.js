// New-order popup for the business pages of the website, the same as the business app's: while a
// business page is open it asks the server every 20 seconds (every minute while the tab is hidden)
// for notices newer than the last one seen. New ones pop up at the top with a chime; while the tab
// is hidden they also show as a browser notification when the business allowed that.
import { defineStore } from 'pinia'
import { ref } from 'vue'
import axios from 'axios'
import { noticeRoute } from '../utils/noticeRoute'
import { t } from '../i18n'

const OPEN_EVERY = 20_000
const AWAY_EVERY = 60_000
const QUIET = new Set(['chat']) // group chats have their own page and badge

/** The rows worth a popup: unread, and anything but group chat lines. */
export const popupNotices = (rows = []) =>
    rows.filter(r => r && typeof r === 'object' && !QUIET.has(String(r.type || '')) && !r.read_at && String(r.is_read) !== '1')

/** Where View opens on the website: the business side of the notice. */
export const businessRoute = (n) => noticeRoute({ ...n, for: 'business' })

/** A short two-note chime, made in the browser so there is no sound file to load. */
function chime() {
    try {
        const Ctx = window.AudioContext || window.webkitAudioContext
        if (!Ctx) return
        const ctx = new Ctx()
        ;[[880, 0], [1320, 0.16]].forEach(([freq, at]) => {
            const osc = ctx.createOscillator()
            const gain = ctx.createGain()
            osc.type = 'sine'
            osc.frequency.value = freq
            gain.gain.setValueAtTime(0.0001, ctx.currentTime + at)
            gain.gain.exponentialRampToValueAtTime(0.25, ctx.currentTime + at + 0.02)
            gain.gain.exponentialRampToValueAtTime(0.0001, ctx.currentTime + at + 0.35)
            osc.connect(gain).connect(ctx.destination)
            osc.start(ctx.currentTime + at)
            osc.stop(ctx.currentTime + at + 0.4)
        })
        setTimeout(() => ctx.close(), 1000)
    } catch { /* no sound on this browser */ }
}

export const useNewOrdersStore = defineStore('newOrders', () => {
    const showing = ref([])
    const active = ref(false)
    let userId = null
    let lastId = null
    let timer = null
    let asking = false
    let openRoute = () => {}

    const key = () => `new_orders_last_${userId}`
    const hidden = () => typeof document !== 'undefined' && document.visibilityState === 'hidden'

    const schedule = () => {
        clearInterval(timer)
        timer = active.value ? setInterval(checkNow, hidden() ? AWAY_EVERY : OPEN_EVERY) : null
    }
    const onVisibility = () => { schedule(); if (!hidden()) checkNow() }

    /** Starts watching for [uid] (a business page is open); [open] goes to a page. */
    const start = (uid, open) => {
        if (open) openRoute = open
        if (!uid) return stop()
        if (active.value && uid === userId) return
        if (uid !== userId) { lastId = null; showing.value = [] }
        userId = uid
        active.value = true
        document.addEventListener('visibilitychange', onVisibility)
        schedule()
        checkNow()
    }

    const stop = () => {
        active.value = false
        clearInterval(timer)
        timer = null
        document.removeEventListener('visibilitychange', onVisibility)
    }

    /** Asks the server now (a push that arrives while a business page is open calls this too). */
    const checkNow = async () => {
        const uid = userId
        if (!active.value || !uid || asking) return
        asking = true
        try {
            if (lastId === null) {
                const saved = parseInt(localStorage.getItem(key()) || '', 10)
                lastId = saved >= 0 ? saved : null
            }
            const after = lastId
            const { data } = await axios.get('/notifications/list', { params: after === null ? {} : { after_id: after } })
            if (uid !== userId) return
            const rows = Array.isArray(data?.notifications) ? data.notifications : []
            if (after === null) {
                // First time in this browser: start from now, without popping up old notices.
                lastId = Number(data?.latest_id) || 0
                localStorage.setItem(key(), String(lastId))
                return
            }
            lastId = rows.reduce((best, r) => Math.max(best, Number(r.id) || 0), after)
            localStorage.setItem(key(), String(lastId))
            if (rows.length >= 20) setTimeout(checkNow, 0) // a rush: fetch the rest straight away
            const fresh = popupNotices(rows)
            if (!fresh.length) return
            showing.value = [...showing.value, ...fresh].slice(-20)
            chime()
            if (hidden() && 'Notification' in window && window.Notification.permission === 'granted') {
                const n = fresh[fresh.length - 1]
                const note = new window.Notification(fresh.length > 1 ? t('{0} new for your business').replace('{0}', fresh.length) : n.title, {
                    body: fresh.length > 1 ? n.title : (n.body || ''), tag: `notice-${n.id}`,
                })
                note.onclick = () => { window.focus(); view(n); note.close() }
            }
        } catch { /* offline or the server is busy: the next tick asks again */ } finally {
            asking = false
        }
    }

    const dismiss = () => { showing.value = [] }

    /** Opens what the notice is about, marks it read and hides the popup. */
    const view = (n) => {
        if (n?.id) axios.put(`/notifications/${n.id}/read`).catch(() => {})
        dismiss()
        openRoute(businessRoute(n))
    }

    /** The browser's own notifications, for when this tab is hidden; asked only on a click. */
    const canAskAlerts = () => typeof window !== 'undefined' && 'Notification' in window && window.Notification.permission === 'default'
    const askAlerts = async () => { try { await window.Notification.requestPermission() } catch { /* ignore */ } }

    return { showing, active, start, stop, checkNow, dismiss, view, canAskAlerts, askAlerts }
})
