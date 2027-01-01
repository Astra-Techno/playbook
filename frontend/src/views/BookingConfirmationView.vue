<script setup>
import SkeletonBlock from '../components/ui/SkeletonBlock.vue'
import { t } from '../i18n'
import { rupees } from '../utils/format'
import { ref, computed, onMounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { CalendarPlus, Navigation, Share2, LifeBuoy } from 'lucide-vue-next'
import CancelNowLine from '../components/trust/CancelNowLine.vue'
import KoTicket from '../components/ticket/KoTicket.vue'
import TicketActions from '../components/ticket/TicketActions.vue'
import TicketHello from '../components/ticket/TicketHello.vue'
import { ticketTime, ticketWeekday, ticketDate, ticketTimeRange, ticketBadge, seeYouWhen, calendarLink, directionsLink, loadPass, fill } from '../utils/ticket'
import KoCard from '../components/KoCard.vue'
import JerseyRow from '../components/JerseyRow.vue'
import { useAuthStore } from '../stores/auth'
import { useToastStore } from '../stores/toast'
import { sportTint } from '../utils/sport'

const route  = useRoute()
const router = useRouter()

const booking  = ref(null)
const loading  = ref(true)
const notFound = ref(false)
const auth  = useAuthStore()
const toast = useToastStore()

// Matchday squad (same as the app's pass): GET /booking-players → players + open_match.
const squad = ref([])
const openMatch = ref(null)
const askSpots = ref(0) // > 0 while the "Need players" stepper is open
const isBooker = computed(() => booking.value && String(booking.value.user_id) === String(auth.user?.id))
const live = computed(() => booking.value?.status === 'confirmed')
const players = computed(() => squad.value.length + 1)
const openSpots = computed(() => Number(openMatch.value?.spots_left || 0))
const perHead = computed(() => {
    const total = Number(booking.value?.total_price || 0)
    return total > 0 ? Math.ceil(total / (players.value + openSpots.value)) : null
})
const bookerName = computed(() => (isBooker.value ? (auth.user?.name || 'You') : (booking.value?.user_name || 'Booker')))
const squadNote = computed(() => [
    perHead.value != null ? `₹${perHead.value} each` : null,
    openSpots.value > 0 ? `${openSpots.value} spot${openSpots.value === 1 ? '' : 's'} open` : null,
].filter(Boolean).join(' · ') || null)

const loadSquad = async () => {
    try {
        const res = await axios.get('/booking-players', { params: { booking_id: route.params.bookingId } })
        squad.value = res.data.players || []
        openMatch.value = res.data.open_match || null
    } catch { /* the pass works without the squad */ }
}

const inviteText = () => {
    const b = booking.value
    const where = [b.court_name, b.court_location].filter(Boolean).join(', ')
    return [
        `Game on: ${b.court_name}${b.space_name ? ` (${b.space_name})` : ''}`,
        `${fmtDate(b.start_time)} · ${fmtTime(b.start_time)} – ${fmtTime(b.end_time)}`,
        [`${players.value} in${openSpots.value > 0 ? `, ${openSpots.value} spot${openSpots.value === 1 ? '' : 's'} open` : ''}`, perHead.value != null ? `₹${perHead.value} each` : null].filter(Boolean).join(' · '),
        `Map: https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(where)}`,
        payLink.value && perHead.value ? `Pay me ₹${perHead.value} on UPI: ${payLink.value}` : null,
        `Join on Reservd: https://www.kocourt.com/courts/${b.court_id}`,
    ].filter(Boolean).join('\n')
}
// Track who owes: the booker paid in full; squad mates pay them back directly.
// Dues split among who is actually in (same as the server's reminder amount).
const dueEach = computed(() => {
    const total = Number(booking.value?.total_price || 0)
    return total > 0 ? Math.ceil(total / players.value) : null
})
const myRow = computed(() => squad.value.find((p) => String(p.id) === String(auth.user?.id)) || null)
const readUpi = () => { try { return localStorage.getItem('kocourt_upi_id') || '' } catch { return '' } }
const upiId = ref(readUpi())
const upiDraft = ref('')
const editingUpi = ref(false)
const isUpiId = (v) => /^[A-Za-z0-9.\-_]{2,256}@[A-Za-z]{2,64}$/.test(String(v || '').trim())
const saveUpi = () => {
    if (!isUpiId(upiDraft.value)) { toast.error('Enter a UPI ID like name@bank'); return }
    upiId.value = upiDraft.value.trim()
    try { localStorage.setItem('kocourt_upi_id', upiId.value) } catch { /* private window: keep for this visit */ }
    editingUpi.value = false
}
const payLink = computed(() => {
    if (!isBooker.value || !isUpiId(upiId.value) || !perHead.value) return null
    const q = new URLSearchParams({ pa: upiId.value, pn: auth.user?.name || 'Reservd player', am: String(perHead.value), cu: 'INR', tn: 'Reservd game share' })
    return `upi://pay?${q.toString()}`
})
const markPaid = async (p, paid) => {
    try { await axios.put('/booking-players/paid', { booking_id: booking.value.id, user_id: p.id, paid }); loadSquad() }
    catch (e) { toast.error(e.response?.data?.message || 'Could not update.') }
}
const remind = async (p) => {
    try { const r = await axios.post('/booking-players/remind', { booking_id: booking.value.id, user_id: p.id }); toast.info(r.data?.message || 'Reminder sent') }
    catch (e) { toast.error(e.response?.data?.message || 'Could not send a reminder.') }
}

const whatsappUrl = computed(() => (booking.value ? `https://wa.me/?text=${encodeURIComponent(inviteText())}` : '#'))

const postOpenSpots = async () => {
    try {
        await axios.post('/match-requests', { booking_id: booking.value.id, players_needed: askSpots.value })
        toast.success('Posted to Matches')
        askSpots.value = 0
        loadSquad()
    } catch (e) {
        toast.error(e.response?.data?.message || 'Could not post this game.')
    }
}

const parseLocal = (dt) => { const [d, t] = String(dt).split(' '); return new Date(`${d}T${t || '00:00:00'}`) }
const fmtDate = (dt) => parseLocal(dt).toLocaleDateString('en-IN', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })
const fmtTime = (dt) => parseLocal(dt).toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit', hour12: true })

// The ticket: the QR the desk scans, the facts, and Calendar, Directions, Share.
const pass = ref({ payload: null, code: null })
const start = computed(() => ticketTime(booking.value?.start_time))
const end = computed(() => ticketTime(booking.value?.end_time))
const cancelled = computed(() => booking.value?.status === 'cancelled')
const upcoming = computed(() => !cancelled.value && !!start.value && start.value > new Date())
const spaceName = computed(() => booking.value?.sub_court_name || booking.value?.space_name || '')
const facts = computed(() => (start.value ? [
    { label: ticketWeekday(start.value), value: ticketDate(start.value) },
    { label: t('Time'), value: ticketTimeRange(start.value, end.value) },
    ...(spaceName.value ? [{ label: t('Space'), value: spaceName.value }] : []),
] : []))
const paidLine = computed(() => {
    const b = booking.value || {}
    const paid = ['paid', 'demo'].includes(String(b.payment_status))
    return `${rupees(b.total_price)} ${paid ? t('paid') : t('payment pending')}`
})
const share = async () => {
    const text = inviteText()
    try {
        if (navigator.share) await navigator.share({ text })
        else { await navigator.clipboard.writeText(text); toast.success(t('Copied. Paste it in any chat.')) }
    } catch { /* closed the share sheet */ }
}
const actions = computed(() => {
    const b = booking.value || {}
    return [
        ...(start.value && !cancelled.value ? [{ icon: CalendarPlus, label: t('Calendar'), href: calendarLink({ title: b.court_name, start: start.value, end: end.value, where: b.court_location, details: spaceName.value }) }] : []),
        { icon: Navigation, label: t('Directions'), href: directionsLink({ lat: b.latitude || b.lat, lng: b.longitude || b.lng, query: [b.court_name, b.court_location].filter(Boolean).join(', ') }) },
        ...(!cancelled.value ? [{ icon: Share2, label: t('Share'), onClick: share }] : []),
    ]
})
// Step 6: what comes back if cancelled now, for the booker of a booking still to come.
const cancelInfo = computed(() => (isBooker.value && upcoming.value && booking.value?.cancel && typeof booking.value.cancel === 'object' ? booking.value.cancel : null))
const cancelling = ref(false)
const cancelBooking = async () => {
    if (!window.confirm(fill('Cancel booking at {0}? This cannot be undone.', [booking.value.court_name]))) return
    cancelling.value = true
    try {
        const res = await axios.delete(`/bookings/${booking.value.id}`)
        toast.success(res.data?.message || t('Booking cancelled'))
        booking.value = { ...booking.value, status: 'cancelled' }
        pass.value = { payload: null, code: null }
    } catch (e) {
        toast.error(e.response?.data?.message || t('Could not cancel booking'))
    } finally { cancelling.value = false }
}

onMounted(async () => {
    try {
        const res = await axios.get(`/bookings/${route.params.bookingId}`)
        booking.value = res.data.booking
        loadSquad()
        if (booking.value?.status === 'confirmed') pass.value = await loadPass(booking.value.id)
    } catch {
        notFound.value = true
    } finally {
        loading.value = false
    }
})
</script>

<template>
    <div class="min-h-full bg-cream flex flex-col items-center justify-start pt-4 px-5 pb-8">

        <!-- Loading -->
        <SkeletonBlock v-if="loading" kind="page" />

        <!-- Not Found -->
        <div v-else-if="notFound" class="text-center py-16">
            <p class="font-bold text-on-surface-variant mb-3">{{ t('Booking not found') }}</p>
            <button @click="router.replace('/')" class="btn-primary text-sm px-6 py-2.5">{{ t('Back to Home') }}</button>
        </div>

        <template v-else-if="booking">
            <TicketHello v-if="start" class="w-full" :text="cancelled ? t('Cancelled') : `${t('Booked!')} ${seeYouWhen(start)}${auth.user?.name ? `, ${auth.user.name.split(' ')[0]}` : ''}`" :cancelled="cancelled" />
            <KoTicket class="w-full" :name="booking.court_name" :photo="booking.photo" :kind="booking.kind" :area="booking.court_location"
                :badge="ticketBadge(booking.status, start, end) || ''" :facts="facts" :dimmed="cancelled"
                :qr-payload="pass.payload || ''" :code="pass.code || ''" :no-qr="fill('Show booking #{0} at the desk', [booking.id])"
                :footer="`#${booking.id} · ${paidLine} · ${t('show this at the desk')}`" />
            <TicketActions class="w-full" :class="cancelInfo ? 'mb-3' : 'mb-6'" :actions="actions" />
            <CancelNowLine v-if="cancelInfo" :cancel="cancelInfo" class="mb-6 w-full" />

            <!-- Matchday squad card -->
            <KoCard class="w-full mb-6"
                :sport="booking.court_type"
                kicker="Squad"
                :title="`${players} player${players === 1 ? '' : 's'}${openSpots > 0 ? ` · need ${openSpots}` : ''}`"
                :meta="isBooker ? 'You booked this game' : `Booked by ${bookerName}`"
                :badge="perHead != null ? `₹${perHead}` : null">
                <JerseyRow :names="[bookerName, ...squad.map((p) => p.name)]" :open="openSpots" :tone="sportTint(booking.court_type).fg" :note="squadNote" :max="7" />
                <div v-if="isBooker && live" class="mt-3">
                    <button v-if="!askSpots" type="button" class="text-sm font-bold text-primary" @click="askSpots = openSpots || 1">
                        {{ openMatch ? 'Change open spots' : 'Need players? Post to Matches' }}
                    </button>
                    <div v-else class="flex flex-wrap items-center gap-2">
                        <button type="button" class="h-8 w-8 rounded-full border border-outline-variant font-bold disabled:opacity-30" :disabled="askSpots <= 1" :aria-label="t('One fewer')" @click="askSpots--">−</button>
                        <span class="w-6 text-center font-score text-lg font-bold">{{ askSpots }}</span>
                        <button type="button" class="h-8 w-8 rounded-full border border-primary font-bold text-primary disabled:opacity-30" :disabled="askSpots >= 20" :aria-label="t('One more')" @click="askSpots++">+</button>
                        <button type="button" class="rounded-xl bg-primary px-3 py-2 text-sm font-bold text-on-primary" @click="postOpenSpots">Post "Need {{ askSpots }}"</button>
                        <button type="button" class="text-sm text-on-surface-variant" @click="askSpots = 0">{{ t('Cancel') }}</button>
                    </div>
                </div>
                <!-- Who owes the booker (booker sees everyone; a squad mate sees only their own) -->
                <div v-if="dueEach && squad.length" class="mt-3 space-y-1.5">
                    <template v-if="isBooker">
                        <div v-for="p in squad" :key="p.id" class="flex items-center gap-2 text-sm">
                            <span class="min-w-0 flex-1 truncate font-semibold">{{ p.name }}</span>
                            <template v-if="p.paid">
                                <span class="font-extrabold text-free">{{ t('Paid ✓') }}</span>
                                <button type="button" class="text-xs font-bold text-primary" @click="markPaid(p, false)">{{ t('Undo') }}</button>
                            </template>
                            <template v-else>
                                <span class="font-score text-base font-bold">Owes {{ rupees(dueEach) }}</span>
                                <button type="button" class="text-xs font-bold text-primary" @click="markPaid(p, true)">{{ t('Mark paid') }}</button>
                                <button type="button" class="text-xs font-bold text-primary" @click="remind(p)">{{ t('Remind') }}</button>
                            </template>
                        </div>
                        <div class="pt-1 text-xs">
                            <template v-if="!editingUpi">
                                <button type="button" class="font-bold text-primary" @click="upiDraft = upiId; editingUpi = true">
                                    {{ upiId ? `UPI: ${upiId} (change)` : 'Add your UPI ID for pay-me links' }}
                                </button>
                            </template>
                            <div v-else class="flex items-center gap-2">
                                <input v-model="upiDraft" id="upi-id" type="text" placeholder="name@okaxis" :aria-label="t('Your UPI ID')" class="min-w-0 flex-1 rounded-lg border border-outline-variant px-2 py-1.5" />
                                <button type="button" class="font-bold text-primary" @click="saveUpi">{{ t('Save') }}</button>
                                <button type="button" class="text-on-surface-variant" @click="editingUpi = false">{{ t('Cancel') }}</button>
                            </div>
                            <p class="mt-1 text-[11px] text-outline">{{ t('Saved in this browser only.') }}</p>
                        </div>
                    </template>
                    <p v-else-if="myRow" class="text-sm font-bold" :class="myRow.paid ? 'text-free' : 'text-on-surface'">
                        {{ myRow.paid ? `You paid ${bookerName} back ✓` : `You owe ${bookerName.split(' ')[0]} ₹${dueEach}. Pay them directly.` }}
                    </p>
                </div>
                <a v-if="live" :href="whatsappUrl" target="_blank" rel="noopener"
                    class="mt-3 block w-full rounded-[14px] bg-primary py-3.5 text-center text-[15px] font-bold text-on-primary">{{ t('Invite on WhatsApp') }}</a>
            </KoCard>

            <!-- Actions -->
            <div class="w-full flex flex-col gap-3">
                <button v-if="isBooker && upcoming" type="button" class="w-full rounded-xl border border-error/40 py-3 text-sm font-bold text-error disabled:opacity-50" :disabled="cancelling" @click="cancelBooking">
                    {{ t('Cancel booking') }}
                </button>
                <button v-if="isBooker" type="button" class="flex w-full items-center justify-center gap-2 rounded-xl border border-outline-variant bg-white py-3 text-sm font-bold text-primary" @click="router.push(`/help?booking=${booking.id}`)">
                    <LifeBuoy :size="18" />{{ t('Get help with this booking') }}
                </button>
                <button @click="router.replace('/bookings')" class="btn-primary w-full py-3.5 text-sm font-bold">
                    {{ t('View My Bookings') }}
                </button>
                <button @click="router.replace('/')" class="btn-ghost w-full py-3.5 text-sm font-bold">
                    {{ t('Back to Home') }}
                </button>
            </div>
        </template>

    </div>
</template>
