<script setup>
import { t } from '../i18n'
import { ref, onMounted, computed } from 'vue'
import axios from 'axios'
import { useRouter } from 'vue-router'
import { useAuthStore } from '../stores/auth'
import { useToastStore } from '../stores/toast'
import {
    CheckCircle2, XCircle, AlertCircle,
    Trophy, Star, X, Loader2, Share2, MessageCircle
} from 'lucide-vue-next'
import { ChevronRight, MessagesSquare } from 'lucide-vue-next'
import { myEnquiries, enquiriesLine, canPayQuote } from '../utils/hall'
import ChatSheet from '../components/ChatSheet.vue'
import { foldHallBookings, isSportsRow, bookingCard } from '../utils/bookingRows'
import { classRows } from '../utils/classes'
import KoCard from '../components/KoCard.vue'
import NextTicket from '../components/ticket/NextTicket.vue'
import TicketStub from '../components/ticket/TicketStub.vue'
import { walletEntry } from '../utils/ticket'

const router = useRouter()
const auth = useAuthStore()
const toast = useToastStore()

const bookings = ref([])
const refunds = ref([])
const refundError = ref('')
const allRefunds = ref(false)
async function refreshRefunds() {
    try { refunds.value = (await axios.get('/payments/refunds')).data.records || []; refundError.value = '' }
    catch { refundError.value = 'Could not load refund status. Please retry.' }
}
const loading = ref(true)
// Enquiries and quotes (halls, caterers, decorators): a bar that opens them, as in the app.
const enquiries = ref([])
const quoteToPay = computed(() => enquiries.value.some((e) => canPayQuote(e)))
const activeFilter = ref('upcoming')
const cancellingId = ref(null)

// Persist reviewed/dismissed booking IDs in localStorage so we don't nag again
const lsKey     = () => `reviewed_bookings_${auth.user?.id}`
const lsDismiss = () => `dismissed_reviews_${auth.user?.id}`
const storedReviewed  = () => new Set(JSON.parse(localStorage.getItem(lsKey())     || '[]'))
const storedDismissed = () => new Set(JSON.parse(localStorage.getItem(lsDismiss()) || '[]'))
const saveReviewed  = (id) => { const s = storedReviewed();  s.add(id); localStorage.setItem(lsKey(),     JSON.stringify([...s])) }
const saveDismissed = (id) => { const s = storedDismissed(); s.add(id); localStorage.setItem(lsDismiss(), JSON.stringify([...s])) }

const reviewedIds = ref(storedReviewed())
const ratingModal = ref({ show: false, booking: null, rating: 0, comment: '', loading: false, auto: false })

const bookingMoment = (booking) => {
    const text = String(booking?.start_time ?? '').trim()
    if (!text) return null
    const parsed = text.includes('T')
        ? new Date(text)
        : parseLocal(text)
    return Number.isNaN(parsed.getTime()) ? null : parsed
}

// A booking is upcoming until it ends (a hall day, a home visit window), soonest first;
// past ones newest first. A class in progress stays upcoming by its next class.
const endMoment = (b) => (b?.end_time ? parseLocal(b.end_time) : null)
const byStart = (a, b) => (bookingMoment(a)?.getTime() ?? Infinity) - (bookingMoment(b)?.getTime() ?? Infinity)
const upcoming = computed(() => {
    const now = new Date()
    return bookings.value.filter(b => {
        if (b.status === 'cancelled') return false
        const when = isSportsRow(b) ? bookingMoment(b) : (endMoment(b) || bookingMoment(b))
        return when == null || Number.isNaN(when.getTime()) || when >= now
    }).sort(byStart)
})
const past = computed(() => {
    const upcomingSet = new Set(upcoming.value)
    return bookings.value.filter(b => !upcomingSet.has(b)).sort((a, b) => byStart(b, a))
})
const rowKey = (b) => `${b.kind || b.type || 'hourly'}-${b.kind === 'class' ? b.class.id : b.id}`
const stateClass = (state) => ({
    Cancelled: 'text-due bg-due-container', Missed: 'text-due bg-due-container', Removed: 'text-due bg-due-container', 'Fee overdue': 'text-due bg-due-container',
    'Fee due': 'text-ending bg-ending-container', 'On the way': 'text-ending bg-ending-container',
    Done: 'text-on-surface-variant bg-surface-container', Past: 'text-on-surface-variant bg-surface-container', Left: 'text-on-surface-variant bg-surface-container',
}[state] || 'text-free bg-free-container')
const displayedBookings = computed(() =>
    activeFilter.value === 'upcoming' ? upcoming.value : past.value
)

const statusConfig = {
    confirmed: { label: 'Confirmed', icon: CheckCircle2, cls: 'text-free bg-free-container' },
    pending:   { label: 'Pending',   icon: AlertCircle,  cls: 'text-ending bg-ending-container' },
    cancelled: { label: 'Cancelled', icon: XCircle,      cls: 'text-due bg-due-container' },
}
const getStatus = (s) => statusConfig[s] || statusConfig.pending

// Parse "YYYY-MM-DD HH:MM:SS" as local time — avoids browser UTC timezone shift
const parseLocal = (dt) => { const [d, t] = String(dt).split(' '); return new Date(`${d}T${t || '00:00:00'}`) }
const formatDate = (dt) => parseLocal(dt).toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short' })
const formatTime = (dt) => parseLocal(dt).toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit', hour12: true })
const formatHour = (dt) => parseLocal(dt).toLocaleTimeString('en-IN', { hour: 'numeric', hour12: true }).toUpperCase()

// Matchday card parts
const cardKicker = (b) => {
    if (b.status === 'cancelled') return 'Cancelled'
    if (activeFilter.value === 'past') return 'Played'
    const day = parseLocal(b.start_time)
    const today = new Date(); today.setHours(0, 0, 0, 0)
    const diff = Math.round((new Date(day.getFullYear(), day.getMonth(), day.getDate()) - today) / 86400000)
    return diff === 0 ? 'Today' : diff === 1 ? 'Tomorrow' : day.toLocaleDateString('en-IN', { weekday: 'long' })
}
const cardStats = (b) => {
    const mins = Math.round((parseLocal(b.end_time) - parseLocal(b.start_time)) / 60000)
    const out = []
    if (mins > 0) out.push({ value: String(mins), label: 'minutes' })
    if (Number(b.total_price) > 0) out.push({ value: `₹${Math.round(Number(b.total_price))}`, label: b.status === 'cancelled' ? 'booked' : 'paid' })
    return out
}

onMounted(async () => {
    if (!auth.isLoggedIn) { router.push('/login'); return }
    try {
        const res = await axios.get(`/bookings?user_id=${auth.user?.id}`)
        // Every kind in one list: a hall booking's sessions as one card, and the classes.
        let classes = []
        try { classes = classRows((await axios.get('/classes/mine')).data) } catch { /* bookings still show */ }
        try { enquiries.value = myEnquiries((await axios.get('/enquiries/mine')).data) } catch { /* bookings still show */ }
        bookings.value = [...foldHallBookings(res.data.records || []), ...classes]
        autoPromptReview()
    } catch (err) {
        bookings.value = []
        toast.error(err.response?.data?.message || 'Could not load bookings')
    } finally {
        loading.value = false
        await refreshRefunds()
    }
})

// Auto-show rating prompt for first unreviewed, non-dismissed past booking (within 30 days)
const autoPromptReview = () => {
    const reviewed  = storedReviewed()
    const dismissed = storedDismissed()
    const now       = new Date()
    const cutoff    = new Date(now.getTime() - 30 * 24 * 60 * 60 * 1000)
    const target    = bookings.value.find(b =>
        isSportsRow(b) &&
        b.status !== 'cancelled' &&
        parseLocal(b.start_time) < now &&
        parseLocal(b.start_time) >= cutoff &&
        !reviewed.has(String(b.id)) &&
        !dismissed.has(String(b.id)) &&
        // The server marks places already reviewed (one review per place), from any page or phone.
        b.reviewed !== true
    )
    if (!target) return
    setTimeout(() => {
        ratingModal.value = { show: true, booking: target, rating: 0, comment: '', loading: false, auto: true }
    }, 1200)
}

// ── Cancel ────────────────────────────────────────────────────────────────────

const cancelBooking = async (booking) => {
    if (cancellingId.value === booking.id) return   // prevent double-tap
    if (!confirm(`Cancel booking at ${booking.court_name}? This cannot be undone.`)) return
    cancellingId.value = booking.id
    try {
        const res = await axios.delete(`/bookings/${booking.id}`, { data: { user_id: auth.user?.id } })
        toast.success(res.data.message || 'Booking cancelled')
        booking.status = 'cancelled'
        if (res?.data?.refund) { booking.refund_status = res.data.refund.status; booking.refund_amount_paise = res.data.refund.amount * 100; booking.refund_reference = res.data.refund.reference }
    } catch (err) {
        const msg = err.response?.data?.message || ''
        if (msg.toLowerCase().includes('already cancelled') || err.response?.status === 404) {
            // Already cancelled in DB — just reflect it in UI
            booking.status = 'cancelled'
        } else {
            toast.error(msg || 'Could not cancel booking')
        }
    } finally {
        cancellingId.value = null
    }
}

// ── Rating ────────────────────────────────────────────────────────────────────

const openRatingModal = (booking) => {
    ratingModal.value = { show: true, booking, rating: 0, comment: '', loading: false }
}

const submitRating = async () => {
    const { booking, rating, comment } = ratingModal.value
    if (!rating) return
    ratingModal.value.loading = true
    try {
        await axios.post('/reviews', {
            court_id: booking.court_id, user_id: auth.user?.id,
            booking_id: booking.id, rating, comment,
        })
        toast.success('Thanks for your review!')
        saveReviewed(String(booking.id))
        reviewedIds.value = storedReviewed()
        ratingModal.value.show = false
    } catch (err) {
        toast.error(err.response?.data?.message || 'Failed to submit review')
    } finally {
        ratingModal.value.loading = false
    }
}

const dismissModal = () => {
    const { booking } = ratingModal.value
    if (booking) saveDismissed(String(booking.id))
    ratingModal.value.show = false
}

// ── Chat ──────────────────────────────────────────────────────────────────────
const chat = ref({ show: false, bookingId: null, ownerId: null, ownerName: '', courtName: '' })
const openChat = (booking) => {
    chat.value = {
        show: true,
        bookingId: booking.id,
        ownerId: booking.owner_id,
        ownerName: booking.owner_name || 'Owner',
        courtName: booking.court_name || '',
    }
}
</script>

<template>
    <div class="min-h-full bg-surface">
        <!-- Teleport contents to Global Header -->
        <Teleport to="#header-extra">
            <!-- Upcoming and past, as the app's switch -->
            <div class="bg-surface px-5 pb-2.5 pt-1">
                <div class="grid grid-cols-2 gap-1 rounded-2xl bg-surface-container p-1" role="tablist">
                    <button type="button" role="tab" :aria-selected="activeFilter === 'upcoming'" @click="activeFilter = 'upcoming'"
                        class="h-10 rounded-xl text-[14px] font-bold transition-all"
                        :class="activeFilter === 'upcoming' ? 'bg-white text-on-surface shadow-sm' : 'text-on-surface-variant'">
                        {{ t('Upcoming') }}<template v-if="upcoming.length"> · {{ upcoming.length }}</template>
                    </button>
                    <button type="button" role="tab" :aria-selected="activeFilter === 'past'" @click="activeFilter = 'past'"
                        class="h-10 rounded-xl text-[14px] font-bold transition-all"
                        :class="activeFilter === 'past' ? 'bg-white text-on-surface shadow-sm' : 'text-on-surface-variant'">
                        {{ t('Past') }}
                    </button>
                </div>
            </div>
        </Teleport>

        <section v-if="refunds.length || refundError" class="mx-5 mt-4 border rounded-xl p-4 text-sm space-y-2">
            <h2 class="font-bold">{{ t('Your refunds') }}</h2>
            <button class="underline" @click="refreshRefunds">{{ t('Refresh status') }}</button>
            <p v-if="refundError" role="alert">{{ refundError }}</p>
            <p v-for="refund in (allRefunds ? refunds : refunds.slice(0, 3))" :key="refund.id" class="break-all">INR {{ Number(refund.amount).toFixed(2) }} · {{ refund.status.replaceAll('_',' ') }}<span class="block text-xs text-on-surface-variant">{{ refund.reference }}</span></p>
            <button v-if="refunds.length > 3" type="button" class="underline" @click="allRefunds = !allRefunds">{{ allRefunds ? 'Show fewer' : `Show all ${refunds.length}` }}</button>
        </section>
        <button v-if="enquiries.length" type="button" data-test="bookings-enquiries" @click="router.push('/enquiries')"
            class="mx-5 mt-4 w-[calc(100%-2.5rem)] flex items-center gap-3 rounded-2xl px-4 py-3 text-left ring-1"
            :class="quoteToPay ? 'bg-amber-brand/15 ring-amber-brand' : 'bg-white ring-slate-200'">
            <MessagesSquare :size="20" class="text-primary shrink-0" />
            <span class="flex-1 min-w-0">
                <span class="block text-[15px] font-extrabold text-on-surface">{{ t('Your enquiries') }}</span>
                <span class="block text-[13px] font-semibold" :class="quoteToPay ? 'text-on-surface' : 'text-on-surface-variant'">{{ enquiriesLine(enquiries, t) }}</span>
            </span>
            <ChevronRight :size="18" class="text-outline shrink-0" />
        </button>
        <!-- Content -->
        <div class="px-5 py-5 pb-4">
            <!-- Loading -->
            <div v-if="loading" class="space-y-4">
                <div v-for="i in 3" :key="i" class="card p-4 animate-pulse">
                    <div class="flex gap-3">
                        <div class="w-12 h-12 bg-slate-200 rounded-xl shrink-0"></div>
                        <div class="flex-1 space-y-2">
                            <div class="h-4 bg-slate-200 rounded w-2/3"></div>
                            <div class="h-3 bg-slate-200 rounded w-1/2"></div>
                        </div>
                    </div>
                </div>
            </div>

            <!-- Empty State -->
            <div v-else-if="displayedBookings.length === 0" class="text-center py-16">
                <div class="w-16 h-16 bg-white rounded-2xl flex items-center justify-center mx-auto mb-4 shadow-sm border border-gray-100">
                    <Trophy :size="32" :stroke-width="2" class="text-gray-300" />
                </div>
                <p class="font-semibold text-on-surface-variant">
                    {{ activeFilter === 'upcoming' ? 'No upcoming bookings' : 'No past bookings' }}
                </p>
                <p class="text-sm text-outline mt-1 mb-5">
                    {{ activeFilter === 'upcoming' ? 'Courts, halls, salons, home services, classes: book from Home' : 'Your past bookings will appear here' }}
                </p>
                <button v-if="activeFilter === 'upcoming'" @click="router.push('/')" class="btn-primary text-sm px-6 py-2.5">
                    {{ t('Explore') }}
                </button>
            </div>

            <!-- Coming up: the next booking as a navy ticket with its QR, the rest as stubs (as in the app) -->
            <div v-else-if="activeFilter === 'upcoming'">
                <template v-for="(booking, i) in displayedBookings" :key="rowKey(booking)">
                    <NextTicket v-if="i === 0" :entry="walletEntry(booking)" />
                    <template v-else>
                        <p v-if="i === 1" class="mb-2 ml-0.5 mt-4 text-[12px] font-extrabold uppercase tracking-[0.08em] text-on-surface-variant">{{ t('Coming up') }}</p>
                        <TicketStub :entry="walletEntry(booking)" />
                    </template>
                </template>
            </div>

            <!-- Booking Cards -->
            <div v-else class="space-y-4">
                <template v-for="booking in displayedBookings" :key="rowKey(booking)">
                <!-- Halls and services, appointments, home visits, classes: one plain card each -->
                <button v-if="!isSportsRow(booking)" type="button" class="card flex w-full items-center gap-3 p-4 text-left" @click="router.push(bookingCard(booking).route)">
                    <div class="min-w-0 flex-1">
                        <p class="text-[11px] font-bold uppercase tracking-wide text-on-surface-variant">{{ bookingCard(booking).kind }}</p>
                        <p class="mt-0.5 truncate text-[16px] font-bold text-on-surface">{{ bookingCard(booking).title }}</p>
                        <p v-if="bookingCard(booking).when" class="mt-0.5 text-[13.5px] text-on-surface">{{ bookingCard(booking).when }}</p>
                        <p v-if="bookingCard(booking).line" class="mt-0.5 truncate text-[12.5px] text-on-surface-variant">{{ bookingCard(booking).line }}</p>
                        <span :class="[stateClass(bookingCard(booking).state), 'tag mt-2 inline-flex']">{{ bookingCard(booking).state }}</span>
                    </div>
                    <ChevronRight :size="18" class="shrink-0 text-outline" />
                </button>
                <KoCard v-else
                    :sport="booking.status === 'cancelled' ? null : booking.court_type"
                    :kicker="cardKicker(booking)"
                    :title="booking.court_name || 'Court booking'"
                    :meta="`${formatDate(booking.start_time)} · ${formatTime(booking.start_time)} – ${formatTime(booking.end_time)}`"
                    :badge="formatHour(booking.start_time)"
                    :stats="cardStats(booking)"
                    :action="booking.status === 'cancelled' ? null : (activeFilter === 'upcoming' ? 'Show pass' : 'Book again')"
                    @action="activeFilter === 'upcoming' ? router.push(`/booking-confirmation/${booking.id}`) : router.push(`/courts/${booking.court_id}`)">
                    <div class="flex flex-wrap items-center gap-2">
                        <span :class="[getStatus(booking.status).cls, 'tag shrink-0']">
                            <component :is="getStatus(booking.status).icon" :size="10" />
                            {{ getStatus(booking.status).label }}
                        </span>
                        <template v-if="booking.status !== 'cancelled'">
                            <button v-if="activeFilter === 'upcoming'"
                                @click="cancelBooking(booking)"
                                :disabled="cancellingId === booking.id"
                                class="flex items-center gap-1 text-xs font-semibold px-3 py-2 rounded-xl bg-white text-due border border-outline-variant transition-colors disabled:opacity-50">
                                <Loader2 v-if="cancellingId === booking.id" :size="11" class="animate-spin" />
                                <XCircle v-else :size="11" />
                                {{ t('Cancel booking') }}
                            </button>
                            <template v-else>
                                <button v-if="!reviewedIds.has(String(booking.id)) && booking.reviewed !== true"
                                    @click="openRatingModal(booking)"
                                    class="flex items-center gap-1 text-xs font-semibold px-3 py-2 rounded-xl bg-white text-ending border border-outline-variant">
                                    <Star :size="11" /> {{ t('Rate court') }}
                                </button>
                                <span v-else class="text-[11px] font-semibold text-on-surface flex items-center gap-1 px-1">
                                    <Star :size="11" class="fill-amber-400 text-ending" /> {{ t('Reviewed') }}
                                </span>
                                <button
                                    @click="router.push(`/post/create?booking_id=${booking.id}&court_id=${booking.court_id}&court_name=${encodeURIComponent(booking.court_name)}`)"
                                    class="flex items-center gap-1 text-xs font-semibold px-3 py-2 rounded-xl bg-white text-on-surface border border-outline-variant">
                                    <Share2 :size="11" /> {{ t('Share a recap') }}
                                </button>
                            </template>
                            <button v-if="booking.owner_id"
                                @click="openChat(booking)"
                                class="flex items-center gap-1 text-xs font-semibold px-3 py-2 rounded-xl bg-white text-on-surface-variant border border-outline-variant">
                                <MessageCircle :size="11" /> {{ t('Message') }}
                            </button>
                        </template>
                    </div>
                    <p v-if="booking.refund_status" class="mt-2 text-xs text-on-surface-variant" role="status">Refund: {{ booking.refund_status.replaceAll('_', ' ') }}<template v-if="Number(booking.refund_amount_paise) > 0"> · INR {{ (booking.refund_amount_paise / 100).toFixed(2) }}</template><span v-if="booking.refund_reference" class="block break-all">{{ booking.refund_reference }}</span></p>
                </KoCard>
                </template>
            </div>
        </div>

    </div>

    <!-- Chat Sheet -->
    <ChatSheet
        v-model="chat.show"
        :booking-id="chat.bookingId"
        :receiver-id="chat.ownerId"
        :receiver-name="chat.ownerName"
        :court-name="chat.courtName"
    />

    <!-- Rating Bottom Sheet — teleported into app-root so it respects the 430px container -->
    <Teleport to="#app-root">
        <Transition
            enter-active-class="transition duration-250 ease-out"
            enter-from-class="opacity-0"
            enter-to-class="opacity-100"
            leave-active-class="transition duration-150 ease-in"
            leave-from-class="opacity-100"
            leave-to-class="opacity-0">
            <div v-if="ratingModal.show" class="absolute inset-0 bg-black/50 z-[200] flex items-end" @click.self="dismissModal">
                <div class="bg-white w-full rounded-t-3xl px-5 pt-5 pb-10">
                    <div class="flex items-center justify-between mb-1">
                        <div>
                            <p v-if="ratingModal.auto" class="font-score text-[10px] font-bold text-on-surface uppercase tracking-[0.08em] mb-0.5">{{ t('How was your session?') }}</p>
                            <h3 class="font-bold text-on-surface text-base">{{ t('Rate Your Experience') }}</h3>
                        </div>
                        <button @click="dismissModal" class="w-8 h-8 rounded-full bg-gray-100 flex items-center justify-center">
                            <X :size="16" class="text-on-surface-variant" />
                        </button>
                    </div>
                    <p class="text-sm text-on-surface-variant mb-5">{{ ratingModal.booking?.court_name }}</p>

                    <!-- Stars -->
                    <div class="flex gap-2 justify-center mb-5">
                        <button v-for="n in 5" :key="n" @click="ratingModal.rating = n" class="active:scale-90 transition-transform">
                            <Star :size="40"
                                :class="n <= ratingModal.rating ? 'text-ending fill-amber-400' : 'text-slate-200 fill-slate-200'" />
                        </button>
                    </div>

                    <textarea v-model="ratingModal.comment" :placeholder="t('Share your experience (optional)...')" class="input-field resize-none mb-4" rows="3" />

                    <div class="flex gap-3">
                        <button @click="dismissModal" class="btn-ghost flex-1">{{ t('Not Now') }}</button>
                        <button @click="submitRating" :disabled="!ratingModal.rating || ratingModal.loading"
                            class="btn-primary flex-1 flex items-center justify-center gap-2">
                            <Loader2 v-if="ratingModal.loading" :size="16" class="animate-spin" />
                            <template v-else>{{ t('Submit Review') }}</template>
                        </button>
                    </div>
                </div>
            </div>
        </Transition>
    </Teleport>
</template>
