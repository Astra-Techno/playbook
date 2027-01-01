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
import { classState, feeLine, payFee, freezeBody } from '../utils/classes'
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
        badge: active ? ticketBadge('confirmed', start, end) || '' : s.value?.state === 'finished' ? t('Course finished') : t('Left the batch'),
        facts: [
            ...(start ? [{ label: fill('Next · {0}', [ticketWeekday(start)]), value: ticketDate(start) }, { label: t('Time'), value: ticketTimeRange(start, end) }] : []),
            s.value?.course
                ? { label: t('Classes done'), value: `${s.value.course.done} / ${s.value.course.sessions}` }
                : Number(s.value?.plan_months) > 1
                ? { label: t('Plan'), value: t('{0} months').replace('{0}', s.value.plan_months) }
                : { label: t('Fee'), value: Number(s.value?.fee) > 0 ? rupees(s.value.fee) : t('Free') },
        ],
    }
})
const actions = computed(() => [
    ...(ticket.value.start && s.value?.state === 'active' ? [{ icon: CalendarPlus, label: t('Calendar'), href: calendarLink({ title: `${s.value.batch} · ${s.value.place}`, start: ticket.value.start, end: ticket.value.end, where: s.value.location }) }] : []),
    ...(s.value?.contact_phone ? [{ icon: Phone, label: t('Call'), href: `tel:${s.value.contact_phone}` }] : []),
    ...(directions.value && s.value?.mode !== 'online' ? [{ icon: Navigation, label: t('Directions'), href: directions.value }] : []),
    ...(s.value?.place_id ? [{ icon: Store, label: t('Their page'), onClick: () => router.push(`/places/${s.value.place_id}`) }] : []),
])

// A paid member can freeze: from today or tomorrow, for some days; the paid-until day moves on.
const freezing = ref(false)
const fz = ref({ tomorrow: false, days: 7 })
const left = computed(() => Number(s.value?.freeze?.left) || 0)
const freezeChoices = computed(() => [...new Set([3, 7, 15, 30, left.value].filter(d => d >= 1 && d <= left.value))].sort((a, b) => a - b))
function openFreeze() { fz.value = { tomorrow: false, days: Math.min(7, left.value) }; freezing.value = true }
const ymd = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
async function freeze() {
    const from = new Date(); if (fz.value.tomorrow) from.setDate(from.getDate() + 1)
    const r = freezeBody({ from: ymd(from), days: fz.value.days, left: left.value })
    if (r.error) { toast.error(r.error); return }
    busy.value = true
    try {
        s.value = (await axios.post(`/students/${route.params.id}/freeze`, r.body)).data?.student || s.value
        toast.success(t('Frozen.'))
        freezing.value = false
    } catch (e) { toast.error(e.response?.data?.message || t('Could not freeze it.')) } finally { busy.value = false }
}
const progress = computed(() => {
    const c = s.value?.course
    if (!c) return ''
    if (s.value.state === 'finished') return t('Finished: all {0} classes').replace('{0}', c.sessions)
    return t('{0} of {1} classes done · {2} left').replace('{0}', c.done).replace('{1}', c.sessions).replace('{2}', c.left)
})
const frozenWords = computed(() => {
    const f = s.value?.freeze
    if (!f?.until) return ''
    return f.on || !f.from ? t('Frozen until {0}').replace('{0}', friendlyDay(f.until)) : t('Frozen {0} to {1}').replace('{0}', friendlyDay(f.from)).replace('{1}', friendlyDay(f.until))
})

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
            <p v-if="progress" class="mt-3 text-[15px] font-bold text-on-surface">{{ progress }}</p>
            <p v-if="s.course?.note" class="text-[13.5px] text-on-surface-variant">{{ s.course.note }}</p>

            <template v-if="s.state === 'active'">
                <h2 class="mb-2 mt-6 text-[16px] font-bold text-on-surface">{{ t('Fee') }}</h2>
                <div class="rounded-2xl p-4" :class="['due', 'overdue'].includes(s.fee_state) ? 'bg-amber-50' : 'bg-surface-container-low'">
                    <p class="flex items-center gap-2 text-[15px] font-bold text-on-surface"><Wallet :size="16" />{{ s.course ? t('{0} for {1} classes').replace('{0}', rupees(s.fee)).replace('{1}', s.course.sessions) : Number(s.plan_months) > 1 ? `${rupees(payFee(s))} · ${t('{0} months').replace('{0}', s.plan_months)}` : feeWord(s.fee) }}</p>
                    <p v-if="feeLine(s)" class="mt-1 text-[13.5px] text-on-surface-variant">{{ feeLine(s) }}</p>
                    <p class="mt-1 text-[12.5px] text-on-surface-variant">{{ t('Pay at the class. They mark it paid.') }}</p>
                    <p v-if="frozenWords" class="mt-2 text-[14px] font-bold text-on-surface">{{ frozenWords }}</p>
                </div>
                <button v-if="s.can_freeze" type="button" class="mt-3 h-11 w-full rounded-2xl border border-surface-variant/70 text-[14px] font-bold text-on-surface" :disabled="busy" @click="openFreeze">{{ t('Freeze (up to {0} days)').replace('{0}', left) }}</button>
            </template>
            <p v-else class="mt-5 text-[13.5px] text-on-surface-variant">{{ t('Joined') }} {{ friendlyDay(s.joined_on) }}<template v-if="s.reason"> · {{ s.reason }}</template></p>

            <Teleport to="body">
                <div v-if="freezing" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="freezing = false">
                    <form role="dialog" aria-modal="true" aria-labelledby="fz-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="freeze">
                        <h2 id="fz-h" class="text-[20px] font-bold text-on-surface">{{ t('Freeze your membership?') }}</h2>
                        <p class="mt-1 text-[13.5px] text-on-surface-variant">{{ t('Up to {0} days. Your paid-until day moves on by the days you freeze.').replace('{0}', left) }}</p>
                        <p class="mt-4 text-[13px] font-semibold text-on-surface-variant">{{ t('From') }}</p>
                        <div class="mt-1 flex gap-2">
                            <button v-for="o in [[false, 'Today'], [true, 'Tomorrow']]" :key="o[1]" type="button" :aria-pressed="fz.tomorrow === o[0]" class="h-9 rounded-full border px-3.5 text-[13px] font-semibold"
                                :class="fz.tomorrow === o[0] ? 'border-primary bg-primary text-white' : 'border-surface-variant/60 text-on-surface'" @click="fz.tomorrow = o[0]">{{ t(o[1]) }}</button>
                        </div>
                        <p class="mt-3 text-[13px] font-semibold text-on-surface-variant">{{ t('For') }}</p>
                        <div class="mt-1 flex flex-wrap gap-2">
                            <button v-for="d in freezeChoices" :key="d" type="button" :aria-pressed="fz.days === d" class="h-9 rounded-full border px-3.5 text-[13px] font-semibold"
                                :class="fz.days === d ? 'border-primary bg-primary text-white' : 'border-surface-variant/60 text-on-surface'" @click="fz.days = d">{{ t('{0} days').replace('{0}', d) }}</button>
                        </div>
                        <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ t('Freeze {0} days').replace('{0}', fz.days) }}</button>
                    </form>
                </div>
            </Teleport>
            <button v-if="s.can_leave" type="button" class="mt-8 h-12 w-full rounded-2xl border border-error/40 text-[14.5px] font-bold text-error disabled:opacity-50" :disabled="busy" @click="leave">{{ t('Leave the batch') }}</button>
        </template>
    </div>
</template>
