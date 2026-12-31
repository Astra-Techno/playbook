<script setup>
import { t, lang } from './i18n'
import { ref, watch, useTemplateRef, onMounted } from 'vue'
import { RouterView, RouterLink, useRoute, useRouter } from 'vue-router'
import {
    CalendarDays, User, Search,
    CheckCircle2, XCircle, Info,
    House, MessageCircle,
    Star, X, Loader2
} from 'lucide-vue-next'
import axios from 'axios'
import { useAuthStore } from './stores/auth'
import { useToastStore } from './stores/toast'
import PayReview from './components/PayReview.vue'
import { useNotificationsStore } from './stores/notifications'
import { useNewOrdersStore } from './stores/newOrders'
import NewOrderBanner from './components/NewOrderBanner.vue'
import { enableWebPush, listenForPushes } from './utils/webPush'
import AppHeader from './components/AppHeader.vue'
import AdminBar from './components/AdminBar.vue'

const auth          = useAuthStore()
const toastStore    = useToastStore()
const notifications = useNotificationsStore()

// Fetch notifications when user logs in; clear on logout
watch(() => auth.user?.id, async (uid) => {
    if (uid) {
        enableWebPush() // renews this browser's push if it was turned on before; never asks
        await notifications.fetch(uid)
        notifications.venueAlerts.filter(n => !n.read_at).forEach(n => {
            toastStore.info(n.type === 'booking_invite' ? '🏸 ' + n.title : n.title)
            notifications.markRead(n.id)
        })
    } else {
        notifications.clear()
    }
}, { immediate: true })

const route   = useRoute()
const router  = useRouter()
// A push while the site is in front: a banner, and the bell's count refreshes.
// On a business page the new-order popup shows it instead, so it never shows twice.
const newOrders = useNewOrdersStore()
listenForPushes(router, (title, body) => {
    if (auth.user?.id) notifications.fetch(auth.user.id)
    if (newOrders.active) { newOrders.checkNow(); return }
    toastStore.info(body ? `${title}: ${body}` : title)
})
// The business pages watch for new orders (bookings, enquiries, payments) every few seconds.
const isBusinessPage = (path) => path.startsWith('/my-venues') || path.startsWith('/ledger')
watch([() => route.path, () => auth.user?.id], ([path, uid]) => {
    if (uid && isBusinessPage(path)) newOrders.start(uid, (to) => router.push(to))
    else newOrders.stop()
}, { immediate: true })
const mainEl  = useTemplateRef('mainEl')
const pageMotion = ref('page-fade')
const tabPaths = new Set(['/', '/feed', '/matches', '/bookings', '/profile'])
let pendingDirection = 'forward'

if (typeof router.options.history.listen === 'function') {
    router.options.history.listen((_to, _from, info) => {
        pendingDirection = info?.direction === 'back' ? 'back' : 'forward'
    })
}

router.beforeEach((to, from) => {
    if (to.path === from.path) {
        pageMotion.value = 'page-none'
    } else if (tabPaths.has(to.path) && tabPaths.has(from.path)) {
        pageMotion.value = 'page-fade'
    } else if (pendingDirection === 'back') {
        pageMotion.value = 'page-back'
    } else {
        pageMotion.value = 'page-forward'
    }
    pendingDirection = 'forward'
})

// Refresh user data from server on load so avatar/profile changes made on
// other devices are picked up immediately (localStorage is device-local)
onMounted(() => { if (auth.isLoggedIn) auth.refreshUser() })

watch(() => route.path, () => {
    if (mainEl.value) mainEl.value.scrollTop = 0
    navShown.value = true
})

// Like the big booking apps: the bottom bar hides while the page scrolls down, and shows again
// on scrolling up, when scrolling stops, and always near the top.
const navShown = ref(true)
let lastTop = 0
let navTimer = null
function onMainScroll(e) {
    const top = e.target.scrollTop
    const delta = top - lastTop
    lastTop = top
    clearTimeout(navTimer)
    if (top <= 80 || delta < -2) { navShown.value = true; return }
    if (delta > 2) navShown.value = false
    navTimer = setTimeout(() => { navShown.value = true }, 450)
}

const isActive = (path) =>
    path === '/' ? route.path === '/' || route.path === '/sports' || route.name === 'section' : route.path.startsWith(path)

const toastIcon = { success: CheckCircle2, error: XCircle, info: Info }
const toastBg   = { success: 'bg-free', error: 'bg-red-600', info: 'bg-primary' }

// ── Global review prompt ──────────────────────────────────────────────────────

const reviewPrompt = ref({ show: false, booking: null, rating: 0, comment: '', loading: false })
let sessionChecked = false   // only fetch once per page load

const parseLocal = (dt) => { const [d, t] = String(dt).split(' '); return new Date(`${d}T${t || '00:00:00'}`) }

const lsReviewed  = () => `reviewed_bookings_${auth.user?.id}`
const lsDismissed = () => `dismissed_reviews_${auth.user?.id}`
const getSet      = (key) => new Set(JSON.parse(localStorage.getItem(key) || '[]'))
const addToSet    = (key, id) => { const s = getSet(key); s.add(String(id)); localStorage.setItem(key, JSON.stringify([...s])) }

const checkReviewPrompt = async () => {
    if (sessionChecked || !auth.isLoggedIn || auth.isAdminTeam || route.path.startsWith('/admin')) return
    // /bookings page already handles it
    if (route.path === '/bookings') { sessionChecked = true; return }
    sessionChecked = true

    try {
        const res = await axios.get(`/bookings?user_id=${auth.user?.id}`)
        const now     = new Date()
        const cutoff  = new Date(now.getTime() - 30 * 24 * 60 * 60 * 1000)
        const reviewed  = getSet(lsReviewed())
        const dismissed = getSet(lsDismissed())
        const target = (res.data.records || []).find(b =>
            b.status !== 'cancelled' &&
            parseLocal(b.start_time) < now &&
            parseLocal(b.start_time) >= cutoff &&
            !reviewed.has(String(b.id)) &&
            !dismissed.has(String(b.id))
        )
        if (!target) return
        setTimeout(() => {
            // Not over the admin dashboard, nor for the admin team (their role may arrive late).
            if (auth.isAdminTeam || route.path.startsWith('/admin')) return
            reviewPrompt.value = { show: true, booking: target, rating: 0, comment: '', loading: false }
        }, 2000)
    } catch { /* silent */ }
}

// Trigger once after first route navigation when logged in
watch(() => route.path, () => {
    if (!sessionChecked) checkReviewPrompt()
}, { immediate: true })

// Also re-arm when user logs in mid-session
watch(() => auth.user?.id, (id) => { if (id) { sessionChecked = false; checkReviewPrompt() } })

const dismissPrompt = () => {
    const { booking } = reviewPrompt.value
    if (booking) addToSet(lsDismissed(), booking.id)
    reviewPrompt.value.show = false
}

const submitPromptRating = async () => {
    const { booking, rating, comment } = reviewPrompt.value
    if (!rating) return
    reviewPrompt.value.loading = true
    try {
        await axios.post('/reviews', {
            court_id: booking.court_id, user_id: auth.user?.id,
            booking_id: booking.id, rating, comment,
        })
        toastStore.success('Thanks for your review!')
        addToSet(lsReviewed(), booking.id)
        reviewPrompt.value.show = false
    } catch (err) {
        toastStore.error(err.response?.data?.message || 'Failed to submit review')
    } finally {
        reviewPrompt.value.loading = false
    }
}
</script>

<template>
    <div class="flex w-full flex-1 min-h-0 justify-center overflow-hidden bg-surface-container-low">
    <div id="app-root" class="relative flex w-full mx-auto flex-1 min-h-0 flex-col overflow-hidden bg-surface" :class="route.meta.wide ? '' : 'max-w-[430px]'">

        <!-- Toast overlay -->
        <div class="absolute z-[200] space-y-2 pointer-events-none top-[max(1rem,calc(env(safe-area-inset-top,0px)+0.5rem))]"
            :class="route.meta.wide ? 'right-4 left-4 sm:left-auto sm:w-96' : 'inset-x-4'">
            <NewOrderBanner />
            <TransitionGroup
                enter-active-class="transition duration-250 ease-out"
                enter-from-class="opacity-0 -translate-y-2 scale-95"
                enter-to-class="opacity-100 translate-y-0 scale-100"
                leave-active-class="transition duration-150 ease-in"
                leave-from-class="opacity-100"
                leave-to-class="opacity-0 scale-95">
                <div v-for="tst in toastStore.toasts" :key="tst.id"
                    :class="[toastBg[tst.type], 'flex items-center gap-3 px-4 py-3 rounded-2xl shadow-xl text-white text-sm font-semibold pointer-events-auto']">
                    <component :is="toastIcon[tst.type]" :size="17" class="shrink-0" />
                    <span class="flex-1">{{ tst.message }}</span>
                    <button v-if="tst.action" type="button" class="-my-2 -mr-2 min-h-11 shrink-0 rounded-xl px-3 font-extrabold underline-offset-2 hover:underline" @click="tst.action.run">{{ t(tst.action.label) }}</button>
                </div>
            </TransitionGroup>
        </div>

        <!-- Global Header (hidden on profile & court detail — they use in-page headers) -->
        <AppHeader v-if="!route.meta.hideHeader" />
        <AdminBar />

        <!-- Page content -->
        <main ref="mainEl" @scroll.passive="onMainScroll" class="relative flex-1 min-h-0 scrollbar-hide overscroll-y-contain touch-pan-y overflow-x-clip"
            :class="[
                route.meta.fullScreen ? 'overflow-hidden' : 'overflow-y-auto',
                auth.isLoggedIn && !route.meta.fullScreen && !route.meta.hideBottomNav
                    ? 'pb-[calc(5.5rem+env(safe-area-inset-bottom,0px))]'
                    : ''
            ]">
            <RouterView v-slot="{ Component, route: page }">
                <Transition :name="pageMotion">
                    <component :is="Component" :key="page.path" />
                </Transition>
            </RouterView>

            <!-- Public compliance links: visible without an account and crawlable by payment providers. -->
            <footer v-if="!auth.isLoggedIn && !route.meta.fullScreen" class="border-t border-gray-100 bg-white px-5 py-5 text-center">
                <p class="mb-3 text-xs font-semibold text-on-surface-variant">KoCourt sports venue booking</p>
                <div class="flex flex-wrap justify-center gap-x-4 gap-y-2 text-xs font-semibold text-on-surface-variant">
                    <RouterLink to="/terms" class="underline underline-offset-4">Terms</RouterLink>
                    <RouterLink to="/privacy" class="underline underline-offset-4">Privacy</RouterLink>
                    <RouterLink to="/refund-policy" class="underline underline-offset-4">Refund & Cancellation</RouterLink>
                    <RouterLink to="/contact" class="underline underline-offset-4">Contact</RouterLink>
                    <RouterLink to="/download" class="underline underline-offset-4">Download App</RouterLink>
                </div>
                <a href="tel:+919994439081" class="mt-3 inline-block text-xs font-bold text-primary">Support: +91 99944 39081</a>
            </footer>
        </main>

        <!-- Bottom nav: a round glass pill floating over the page, the open tab on its own pill (as in the customer app) -->
        <nav v-if="auth.isLoggedIn && !route.meta.hideBottomNav"
            class="absolute inset-x-4 z-50 flex h-[68px] items-center justify-around rounded-full border border-white/90 bg-[#F4F4F6]/[0.78] px-1.5 backdrop-blur-xl
                   shadow-[0_10px_28px_rgba(0,0,0,0.12)] transition-transform duration-200 ease-out"
            :class="navShown ? 'translate-y-0' : 'translate-y-[160%]'"
            :style="{ bottom: 'max(0.625rem, env(safe-area-inset-bottom, 0px))' }">

            <RouterLink v-for="item in [
                { to: '/',         icon: House,         label: 'Home'     },
                { to: '/bookings', icon: CalendarDays,  label: 'Bookings' },
                { to: '/search',   icon: Search,        label: 'Search'   },
                { to: '/chats',    icon: MessageCircle, label: 'Chats'    },
                { to: '/profile',  icon: User,          label: 'Profile'  },
            ]" :key="item.to" :to="item.to"
                class="mx-px my-1.5 flex h-[54px] min-w-0 flex-1 flex-col items-center justify-center gap-1 rounded-full transition-all active:scale-90"
                :class="isActive(item.to) ? 'bg-[#D9D9E0] text-primary' : 'text-on-surface'">
                <component :is="item.icon" :size="22"
                    :stroke-width="isActive(item.to) ? 2.4 : 1.8" />
                <span class="max-w-full truncate px-0.5" :class="[isActive(item.to) ? 'font-bold' : 'font-semibold', lang === 'ta' ? 'text-[9.5px]' : 'text-[11.5px]']">{{ t(item.label) }}</span>
            </RouterLink>

        </nav>

        <!-- Global Review Prompt -->
        <Transition
            enter-active-class="transition duration-300 ease-out"
            enter-from-class="opacity-0"
            enter-to-class="opacity-100"
            leave-active-class="transition duration-200 ease-in"
            leave-from-class="opacity-100"
            leave-to-class="opacity-0">
            <div v-if="reviewPrompt.show" class="absolute inset-0 bg-black/50 z-[300] flex items-end" @click.self="dismissPrompt">
                <div class="w-full rounded-t-3xl bg-white px-5 pt-5 pb-[max(2.5rem,calc(env(safe-area-inset-bottom,0px)+1.5rem))]">
                    <div class="flex items-center justify-between mb-1">
                        <div>
                            <p class="text-[10px] font-bold text-on-surface uppercase tracking-wider mb-0.5">How was your session?</p>
                            <h3 class="font-bold text-on-surface text-base">Rate Your Experience</h3>
                        </div>
                        <button @click="dismissPrompt" class="w-8 h-8 rounded-full bg-gray-100 flex items-center justify-center">
                            <X :size="16" class="text-on-surface-variant" />
                        </button>
                    </div>
                    <p class="text-sm text-on-surface-variant mb-5">{{ reviewPrompt.booking?.court_name }}</p>

                    <!-- Stars -->
                    <div class="flex gap-2 justify-center mb-5">
                        <button v-for="n in 5" :key="n" @click="reviewPrompt.rating = n" class="active:scale-90 transition-transform">
                            <Star :size="40"
                                :class="n <= reviewPrompt.rating ? 'text-ending fill-amber-400' : 'text-slate-200 fill-slate-200'" />
                        </button>
                    </div>

                    <textarea v-model="reviewPrompt.comment" placeholder="Share your experience (optional)..." class="input-field resize-none mb-4" rows="3" />

                    <div class="flex gap-3">
                        <button @click="dismissPrompt" class="btn-ghost flex-1">Not Now</button>
                        <button @click="submitPromptRating" :disabled="!reviewPrompt.rating || reviewPrompt.loading"
                            class="btn-primary flex-1 flex items-center justify-center gap-2">
                            <Loader2 v-if="reviewPrompt.loading" :size="16" class="animate-spin" />
                            <template v-else>Submit Review</template>
                        </button>
                    </div>
                </div>
            </div>
        </Transition>

    </div>
        <PayReview />
    </div>
</template>

<style>
.page-forward-enter-active,
.page-back-leave-active {
    z-index: 2;
}
.page-forward-leave-active,
.page-back-enter-active,
.page-fade-leave-active {
    position: absolute;
    inset: 0;
    z-index: 1;
    width: 100%;
    overflow: hidden;
    pointer-events: none;
}
.page-forward-enter-active,
.page-forward-leave-active,
.page-back-enter-active,
.page-back-leave-active {
    transition: transform 0.32s cubic-bezier(0.22, 1, 0.36, 1);
}
.page-forward-enter-from { transform: translate3d(100%, 0, 0); }
.page-forward-leave-to { transform: translate3d(-24%, 0, 0); }
.page-back-enter-from { transform: translate3d(-24%, 0, 0); }
.page-back-leave-to { transform: translate3d(100%, 0, 0); }
.page-fade-enter-active,
.page-fade-leave-active { transition: opacity 0.18s ease; }
.page-fade-enter-from,
.page-fade-leave-to { opacity: 0; }

@media (prefers-reduced-motion: reduce) {
    .page-forward-enter-active,
    .page-forward-leave-active,
    .page-back-enter-active,
    .page-back-leave-active,
    .page-fade-enter-active,
    .page-fade-leave-active {
        transition: none;
    }
}
</style>
