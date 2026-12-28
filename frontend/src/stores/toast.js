import { defineStore } from 'pinia'
import { ref } from 'vue'

export const useToastStore = defineStore('toast', () => {
    const toasts = ref([])

    function show(message, type = 'success', duration = 3500) {
        const id = Date.now() + Math.random()
        toasts.value.push({ id, message, type })
        setTimeout(() => {
            toasts.value = toasts.value.filter(t => t.id !== id)
        }, duration)
    }

    const success = (msg) => show(msg, 'success')
    const error = (msg) => show(msg, 'error')
    const info = (msg) => show(msg, 'info')

    /**
     * Something that can be taken back, instead of an "are you sure?" pop-up: hide() runs at
     * once, a toast offers Undo for five seconds, and commit() runs when it goes. Undo calls
     * restore() and nothing reaches the server; a failed commit() restores and says failed.
     * Only for things safe to delay: never money, never what other people are told at once.
     */
    function undo(message, { hide, restore, commit, failed = 'That did not work. It is back.' }) {
        const id = Date.now() + Math.random()
        hide()
        let settled = false
        const finish = async () => {
            if (settled) return
            settled = true
            toasts.value = toasts.value.filter(t => t.id !== id)
            try { await commit() } catch { restore(); error(failed) }
        }
        const timer = setTimeout(finish, 5000)
        toasts.value.push({
            id, message, type: 'info',
            action: {
                label: 'Undo',
                run: () => {
                    if (settled) return
                    settled = true
                    clearTimeout(timer)
                    toasts.value = toasts.value.filter(t => t.id !== id)
                    restore()
                },
            },
        })
        // Leaving the site inside the five seconds still sends it.
        window.addEventListener('pagehide', finish, { once: true })
    }

    return { toasts, success, error, info, undo }
})
