<script setup>
// One appointment (/appointments/:id) or home visit (/visits/:id): when, what, the total paid
// at the shop or after the work, where, and cancel while the business still allows it.
// To change the time, the customer cancels and books again, as in the app.
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { Navigation, Phone, Truck, CalendarPlus, Store, RefreshCw } from 'lucide-vue-next'
import KoTicket from '../components/ticket/KoTicket.vue'
import TicketActions from '../components/ticket/TicketActions.vue'
import TicketHello from '../components/ticket/TicketHello.vue'
import { ticketTime, ticketWeekday, ticketDate, ticketTimeRange, ticketBadge, seeYouWhen, calendarLink, loadPass, fill } from '../utils/ticket'
import { rupees, clock } from '../utils/format'
import { appointmentState, visitState, durationWord, readyLine, tokenQueueLine, prepNotes, bookAgainLink } from '../utils/timeslots'
import { t } from '../i18n'
import { useToastStore } from '../stores/toast'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const visit = computed(() => route.name === 'visit')
const item = ref(null)
const failed = ref(false)
const busy = ref(false)

const pass = ref({ payload: null, code: null })
// Every 3 or 6 months: stop the reminder for the next visit.
async function stopRepeat() {
    busy.value = true
    try {
        item.value = (await axios.post(`/visits/${item.value.id}/repeat`, { months: 0 })).data?.visit || item.value
        toast.success(t('You will not be reminded.'))
    } catch (e) { toast.error(e.response?.data?.message || t('Could not change it.')) } finally { busy.value = false }
}
async function load() {
    failed.value = false
    try {
        const res = await axios.get(`/${visit.value ? 'visits' : 'appointments'}/${route.params.id}`)
        item.value = (visit.value ? res.data?.visit : res.data?.appointment) || null
        if (!item.value) failed.value = true
    } catch { failed.value = true }
    // The shop scans an appointment's QR; a home visit has nothing to scan.
    if (item.value && !visit.value && item.value.status === 'confirmed') pass.value = await loadPass(item.value.id)
}
onMounted(load)

const state = computed(() => (item.value ? (visit.value ? visitState(item.value) : appointmentState(item.value)) : ''))
const start = computed(() => ticketTime(item.value?.start))
const end = computed(() => ticketTime(item.value?.end))
const facts = computed(() => [
    ...(start.value ? [{ label: ticketWeekday(start.value), value: ticketDate(start.value) }] : []),
    // A clinic's token: its number and the estimated time, as the app's ticket.
    ...(item.value?.token ? [{ label: t('Token'), value: String(item.value.token.no) }, { label: t('About'), value: clock(ticketTime(item.value.token.estimate) || start.value) }] : []),
    // A vehicle: when it is dropped off and when it will be ready, as the app's ticket.
    ...(start.value && item.value?.dropoff === true
        ? [{ label: t('Drop off'), value: clock(start.value) }, ...(readyLine(item.value, t) ? [{ label: t('Ready'), value: readyLine(item.value, t) }] : [])]
        : start.value && !item.value?.token ? [{ label: item.value?.urgent ? t('Urgent') : visit.value ? t('Arrives') : t('Time'), value: ticketTimeRange(start.value, end.value) }] : []),
    ...(item.value?.repeat_months ? [{ label: t('Repeat'), value: t('{0} months').replace('{0}', item.value.repeat_months) }] : []),
    ...(item.value?.person ? [{ label: t('With'), value: item.value.person.name }] : []),
    { label: t('To pay'), value: item.value?.token && !Number(item.value?.total) ? t('At the clinic') : rupees(item.value?.total) },
])
const actions = computed(() => {
    const it = item.value || {}
    return [
        ...(start.value && it.status !== 'cancelled' ? [{ icon: CalendarPlus, label: t('Calendar'), href: calendarLink({ title: it.place, start: start.value, end: end.value, where: visit.value ? it.address : it.location }) }] : []),
        ...(it.contact_phone ? [{ icon: Phone, label: t('Call'), href: `tel:${it.contact_phone}` }] : []),
        ...(!visit.value && directions.value ? [{ icon: Navigation, label: t('Directions'), href: directions.value }] : []),
        ...(it.place_id ? [{ icon: Store, label: visit.value ? t('Their page') : t('Shop page'), onClick: () => router.push(`/places/${it.place_id}`) }] : []),
    ]
})
const stampClass = computed(() => ({
    Cancelled: 'bg-error/10 text-error', Missed: 'bg-error/10 text-error', Done: 'bg-surface-container text-on-surface-variant',
    Past: 'bg-surface-container text-on-surface-variant', 'On the way': 'bg-amber-100 text-amber-800',
}[state.value] || 'bg-secondary/10 text-secondary'))
const canCancel = computed(() => item.value?.can_cancel && item.value.status !== 'cancelled' && ['Booked'].includes(state.value))
const directions = computed(() => (item.value?.lat && item.value?.lng ? `https://www.google.com/maps/dir/?api=1&destination=${item.value.lat},${item.value.lng}` : ''))

async function cancel() {
    if (!window.confirm(t(visit.value ? 'Cancel this visit?' : 'Cancel this appointment?'))) return
    busy.value = true
    try {
        const res = await axios.post(`/${visit.value ? 'visits' : 'appointments'}/${route.params.id}/cancel`, {})
        toast.success(res.data?.message || t('Cancelled.'))
        await load()
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || t('Could not cancel. Try again.'))
    } finally { busy.value = false }
}
</script>

<template>
    <div class="page-gutter min-h-full bg-cream pb-28 pt-3">
        <Teleport to="#header-subject">{{ t('Your ticket') }}</Teleport>

        <div v-if="failed" class="rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ t('Could not open this booking.') }}</p>
            <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="!item" class="space-y-3"><div v-for="i in 3" :key="i" class="h-24 animate-pulse rounded-2xl bg-surface-container" /></div>

        <template v-else>
            <TicketHello v-if="start" :text="item.status === 'cancelled' ? t('Cancelled') : seeYouWhen(start)" :cancelled="item.status === 'cancelled'" />
            <KoTicket :name="item.place" :photo="item.photo" :kind="item.kind" :area="visit ? item.address : item.location"
                :badge="ticketBadge(item.status, start, end) || ''" :facts="facts" :dimmed="item.status === 'cancelled'"
                :qr-payload="pass.payload || ''" :code="pass.code || ''"
                :no-qr="visit ? t('They come to your address') : fill('Show booking #{0} at the desk', [item.id])"
                :footer="`#${item.id} · ${visit ? t('Pay after the work') : item.token ? t('Pay at the clinic') : t('Pay at the shop')}${visit ? '' : ` · ${t('show this at the desk')}`}`" />
            <p v-if="item.token && item.status === 'confirmed'" class="mt-3 flex items-center justify-between gap-3 rounded-xl bg-white p-3 text-[14px] font-bold text-on-surface">
                <span>{{ item.token.session ? `${t(item.token.session)} · ` : '' }}{{ tokenQueueLine(item.token, t) }}</span>
                <button type="button" class="shrink-0 rounded-full border border-surface-variant/60 px-3 py-1 text-[12.5px]" @click="load">{{ t('Refresh') }}</button>
            </p>
            <div v-if="!visit && item.status === 'confirmed' && prepNotes(item.items).length" class="mt-3 rounded-xl bg-amber-brand/15 p-3 text-[14px] text-on-surface">
                <p class="font-bold">{{ t('How to get ready') }}</p>
                <p v-for="n in prepNotes(item.items)" :key="n">{{ n }}</p>
            </div>
            <div v-if="visit && item.next_due" class="mt-3 flex items-center gap-2 rounded-xl bg-amber-brand/15 p-3 text-[13.5px] text-on-surface">
                <RefreshCw :size="16" class="shrink-0" />
                <span class="flex-1">{{ t('Every {0} months').replace('{0}', item.repeat_months) }}. {{ t('Next one due {0}; we remind you a week before.').replace('{0}', ticketDate(ticketTime(item.next_due + ' 00:00:00'))) }}</span>
                <button type="button" class="shrink-0 rounded-full border border-surface-variant/60 bg-white px-3 py-1 text-[12.5px] font-bold" :disabled="busy" @click="stopRepeat">{{ t('Stop') }}</button>
            </div>
            <TicketActions :actions="actions" />
            <span class="mt-4 inline-block rounded-full px-2.5 py-1 text-[11.5px] font-bold uppercase tracking-wide" :class="stampClass">{{ t(state) }}</span>
            <p v-if="state === 'On the way'" class="mt-2 flex items-center gap-2 rounded-xl bg-amber-50 p-2.5 text-[13.5px] font-semibold text-amber-800"><Truck :size="16" />{{ t('They are on the way to you.') }}</p>

            <h2 class="mb-2 mt-6 text-[16px] font-bold text-on-surface">{{ visit ? t('The work') : t('Services') }}</h2>
            <ul class="rounded-2xl bg-white p-4 text-[14px]">
                <li v-for="m in item.items || []" :key="m.id" class="flex justify-between py-1">
                    <span class="text-on-surface">{{ m.name }} <span v-if="m.minutes" class="text-on-surface-variant">· {{ durationWord(m.minutes) }}</span></span>
                    <span class="font-semibold text-on-surface">{{ rupees(m.price) }}</span>
                </li>
                <li class="mt-2 flex justify-between border-t border-surface-variant/50 pt-2 font-bold">
                    <span>{{ t('Total') }}</span><span>{{ rupees(item.total) }}</span>
                </li>
                <li v-if="item.status !== 'cancelled'" class="mt-1 text-[12.5px] text-on-surface-variant">{{ item.pay === 'after_work' ? t('Pay after the work is done.') : t('Pay at the shop after the service.') }}</li>
            </ul>

            <template v-if="visit">
                <h2 class="mb-2 mt-6 text-[16px] font-bold text-on-surface">{{ t('Where') }}</h2>
                <p class="rounded-2xl bg-surface-container-low p-4 text-[14px] text-on-surface">{{ item.address }}</p>
            </template>
            <p v-if="item.note" class="mt-3 text-[13.5px] text-on-surface-variant">{{ t('Your note') }}: {{ item.note }}</p>
            <p v-if="item.pickup" class="mt-2 text-[13.5px] text-on-surface-variant">{{ t('Pickup from {0}').replace('{0}', item.pickup.address) }}<template v-if="item.pickup.drop"> · {{ t('Brought back when ready') }}</template></p>

            <template v-if="canCancel">
                <p class="mt-6 text-[12.5px] text-on-surface-variant">{{ t('To change the time, cancel and book again.') }}</p>
                <button type="button" class="mt-2 h-12 w-full rounded-2xl border border-error/40 text-[14.5px] font-bold text-error disabled:opacity-50" :disabled="busy" @click="cancel">{{ visit ? t('Cancel visit') : t('Cancel appointment') }}</button>
            </template>
            <button v-if="item.status !== 'confirmed' && item.place_id" type="button" class="btn-primary mt-6 h-12 w-full" @click="router.push(bookAgainLink(item))">{{ t('Book again') }}</button>
        </template>
    </div>
</template>
