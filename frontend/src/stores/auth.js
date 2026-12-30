import { defineStore } from 'pinia'
import { ref, computed } from 'vue'
import axios from 'axios'
import { savedPushToken, forgetWebPush } from '../utils/webPush'

const safeParseUser = () => {
    try {
        const str = localStorage.getItem('user')
        if (!str || str === 'undefined' || str === 'null') return null
        return JSON.parse(str)
    } catch {
        localStorage.removeItem('user')
        return null
    }
}

export const useAuthStore = defineStore('auth', () => {
    const user = ref(safeParseUser())
    const token = ref(localStorage.getItem('token') || null)

    const isLoggedIn = computed(() => !!token.value && !!user.value)
    const isAdmin    = computed(() => user.value?.role === 'admin')
    // Full admins and admin staff: the admin dashboard and the admin bar. What staff may do
    // there comes from GET /admin/me; the server checks every call.
    const isAdminTeam = computed(() => ['admin', 'admin_staff'].includes(user.value?.role))

    function setAuth(userData, tokenData) {
        user.value = userData
        token.value = tokenData
        localStorage.setItem('user', JSON.stringify(userData))
        localStorage.setItem('token', tokenData)
        if (typeof window.__kocourtApplyAuthHeaders === 'function') {
            window.__kocourtApplyAuthHeaders(tokenData)
        } else {
            axios.defaults.headers.common['Authorization'] = `Bearer ${tokenData}`
            axios.defaults.headers.common['X-Authorization'] = `Bearer ${tokenData}`
            axios.defaults.headers.common['X-Auth-Token'] = tokenData
        }

        // Sync user identity to AppifyWeb24 push system (works when running inside Android app)
        if (window.SaaS) {
            try {
                window.SaaS.updateUserIdentity(
                    String(userData.id    || ''),
                    String(userData.phone || userData.email || ''),
                    String(userData.name  || '')
                )
                const tags = [userData.role, userData.city].filter(Boolean)
                if (tags.length) window.SaaS.setUserTags(JSON.stringify(tags))

                // Request FCM token and save to backend for server-side push
                window.onSaaS_FCMToken = async (fcmToken) => {
                    window.onSaaS_FCMToken = null
                    if (fcmToken) {
                        try { await axios.post('/auth/fcm-token', { token: fcmToken, app: 'web', platform: 'android' }) } catch {}
                    }
                }
                window.SaaS.requestFCMToken()
            } catch { /* not in Android WebView — ignore */ }
        }
    }

    function logout() {
        // Clear push identity before wiping credentials
        if (window.SaaS) {
            try { window.SaaS.clearUserIdentity() } catch { /* not in Android WebView — ignore */ }
        }
        // This browser stops getting the account's pushes (the request goes out with the old sign-in).
        const pushToken = savedPushToken()
        if (pushToken && token.value) {
            axios.post('/auth/logout', { push_token: pushToken }).catch(() => { /* signed out here either way */ })
        }
        forgetWebPush()

        user.value = null
        token.value = null
        localStorage.removeItem('user')
        localStorage.removeItem('token')
        if (typeof window.__kocourtApplyAuthHeaders === 'function') {
            window.__kocourtApplyAuthHeaders(null)
        } else {
            delete axios.defaults.headers.common['Authorization']
            delete axios.defaults.headers.common['X-Authorization']
            delete axios.defaults.headers.common['X-Auth-Token']
        }
    }

    function updateAvatar(url) {
        if (!user.value) return
        user.value = { ...user.value, avatar_url: url }
        localStorage.setItem('user', JSON.stringify(user.value))
    }

    async function refreshUser() {
        if (!user.value?.id) return
        try {
            const res = await axios.get(`/auth/profile?user_id=${user.value.id}`)
            const fresh = res.data.user
            if (fresh) {
                user.value = fresh
                localStorage.setItem('user', JSON.stringify(fresh))
            }
        } catch { /* silent — use cached user on failure */ }
    }

    return { user, token, isLoggedIn, isAdmin, isAdminTeam, setAuth, logout, updateAvatar, refreshUser }
})
