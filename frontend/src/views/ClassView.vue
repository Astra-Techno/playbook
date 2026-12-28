<script setup>
// One student in a class (/classes/:id): the batch, when, the next class, the fee, where, and
// leaving while the student is in the batch. Fees are paid at the class.
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { Navigation, Phone, Wallet, CalendarPlus, Store } from 'lucide-vue-next'
import KoTicket from '../components/ticket/KoTicket.vue'
import TicketActions from '../components/ticket/TicketActions.vue'
import { ticketTime, ticketWeekday, ticketDate, ticketTimeRange, ticketBadge, calendarLink, fill } from '../utils/ticket'
import { classState, feeLine } from '../utils/classes'
import { friendlyDay } from '../utils/format'
import { t } from '../i18n'
import { rupees } from '../utils/format'
import { useToastStore } from '../stores/toast'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const feeWord = (fee) => (Number(fee) > 0 ? `${rupees(fee)} ${t('a month')}` : t('Free'))
const s = ref(null)
const failed = ref(false)
const busy = ref(false)

async function load() {
    failed.value = false
    try {
        s.value = (await axios.get(`/students/${route.params.id}`)).data?.student || null
        if (!s.value) failed.value = true
    } catch { failed.value = true }
}
onMounted(load)

const state = computed(() => (s.value ? classState(s.value) : ''))
const stampClass = computed(() => ({
    Left: 'bg-surface-container text-on-surface-variant', Removed: 'bg-error/10 text-error',
    'Fee due': 'bg-amber-100 text-amber-800', 'Fee overdue': 'bg-error/10 text-error',
}[state.value] || 'bg-secondary/10 text-secondary'))
const directions = computed(() => (s.value?.lat && s.value?.lng ? `https://www.google.com/maps/dir/?api=1&destination=${s.value.lat},${s.value.lng}` : ''))

const ticket = computed(() => {
    const start = ticketTime(s.value?.next?.start)
    const end = ticketTime(s.value?.next?.end)
    const active = s.value?.state === 'active'
    return {
        start, end,
        badge: active ? ticketBadge('confirmed', start, end) || '' : t('Left the batch'),
        facts: [
            ...(start ? [{ label: fill('Next · {0}', [ticketWeekday(start)]), value: ticketDate(start) }, { label: t('Time'), value: ticketTimeRange(start, end) }] : []),
            { label: t('Fee'), value: Number(s.value?.fee) > 0 ? rupees(s.value.fee) : t('Free') },
        ],
    }
})
const actions = computed(() => [
    ...(ticket.value.start && s.value?.state === 'active' ? [{ icon: CalendarPlus, label: t('Calendar'), href: calendarLink({ title: `${s.value.batch} · ${s.value.place}`, start: ticket.value.start, end: ticket.value.end, where: s.value.location }) }] : []),
    ...(s.value?.contact_phone ? [{ icon: Phone, label: t('Call'), href: `tel:${s.value.contact_phone}` }] : []),
    ...(directions.value && s.value?.mode !== 'online' ? [{ icon: Navigation, label: t('Directions'), href: directions.value }] : []),
    ...(s.value?.place_id ? [{ icon: Store, label: t('Their page'), onClick: () => router.push(`/places/${s.value.place_id}`) }] : []),
])

async function leave() {
    if (!window.confirm(t('Leave this batch? Your seat goes to someone else.'))) return
    busy.value = true
    try {
        const res = await axios.post(`/students/${route.params.id}/leave`, {})
        toast.success(res.data?.message || t('You have left the batch.'))
        await load()
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || t('Could not leave. Try again.'))
    } finally { busy.value = false }
}
</script>

<template>
    <div class="page-gutter min-h-full bg-cream pb-28 pt-3">
        <Teleport to="#header-subject">{{ t('Your ticket') }}</Teleport>

        <div v-if="failed" class="rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ t('Could not open this class.') }}</p>
            <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="!s" class="space-y-3"><div v-for="i in 3" :key="i" class="h-24 animate-pulse rounded-2xl bg-surface-container" /></div>

        <template v-else>
            <KoTicket :name="s.place" :photo="s.photo" :kind="s.kind" :area="s.mode === 'online' ? t('Online') : s.location" :badge="ticket.badge" :facts="ticket.facts"
                :no-qr="[s.batch, s.student].filter(Boolean).join(' · ')" :footer="s.when" :dimmed="s.state !== 'active'" />
            <TicketActions :actions="actions" />
            <span class="mt-4 inline-block rounded-full px-2.5 py-1 text-[11.5px] font-bold uppercase tracking-wide" :class="stampClass">{{ t(state) }}</span>

            <template v-if="s.state === 'active'">
                <h2 class="mb-2 mt-6 text-[16px] font-bold text-on-surface">{{ t('Fee') }}</h2>
                <div class="rounded-2xl p-4" :class="['due', 'overdue'].includes(s.fee_state) ? 'bg-amber-50' : 'bg-surface-container-low'">
                    <p class="flex items-center gap-2 text-[15px] font-bold text-on-surface"><Wallet :size="16" />{{ feeWord(s.fee) }}</p>
                    <p v-if="feeLine(s)" class="mt-1 text-[13.5px] text-on-surface-variant">{{ feeLine(s) }}</p>
                    <p class="mt-1 text-[12.5px] text-on-surface-variant">{{ t('Pay at the class. They mark it paid.') }}</p>
                </div>
            </template>
            <p v-else class="mt-5 text-[13.5px] text-on-surface-variant">{{ t('Joined') }} {{ friendlyDay(s.joined_on) }}<template v-if="s.reason"> · {{ s.reason }}</template></p>

            <button v-if="s.can_leave" type="button" class="mt-8 h-12 w-full rounded-2xl border border-error/40 text-[14.5px] font-bold text-error disabled:opacity-50" :disabled="busy" @click="leave">{{ t('Leave the batch') }}</button>
        </template>
    </div>
</template>
