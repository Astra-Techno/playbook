<script setup>
import { t, lang } from '../../i18n'
// The business's day (/my-venues/:id/day): a salon's or garage's appointments, or a home
// service's visits, for a chosen date. The team marks each one (arrived, done, no-show; on the
// way, done, no one home), cancels, and adds bookings taken by phone or at the door. Same as the
// Partner app's day screens (GET /places/:id/appointments|visits?date).
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import axios from 'axios'
import { Phone, Plus, X, MapPin } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import { ymd, freeTimes, windowsOf, timeGroups, noTimesReason, noWindowsReason, durationWord } from '../../utils/timeslots'
import { phoneBookingBody, phoneVisitBody, marksNow, visitMarksNow, attendanceWord, visitMarkWord, visitMapLink, clockOf, readyByValue } from '../../utils/businessDay'
import { readyLine } from '../../utils/timeslots'
import { queueLine } from '../../utils/businessDay'
import { rupees, clockRange } from '../../utils/format'

const route = useRoute()
const toast = useToastStore()
const id = computed(() => route.params.id)
const kind = ref(null)
const placeName = ref('')
const failed = ref('')
const reply = ref(null)
const busy = ref(false)
const visits = computed(() => kind.value?.model === 'visit')
const days = Array.from({ length: 14 }, (_, i) => { const d = new Date(); d.setDate(d.getDate() + i - 1); return d })
const date = ref(ymd(new Date()))
const rows = computed(() => (visits.value ? reply.value?.visits : reply.value?.appointments) || [])
const now = ref(new Date())

async function loadDay() {
    reply.value = null
    now.value = new Date()
    try { reply.value = (await axios.get(`/places/${id.value}/${visits.value ? 'visits' : 'appointments'}`, { params: { date: date.value } })).data }
    catch (e) { failed.value = e.response?.status === 404 || e.response?.status === 403 ? 'Only the owner and staff can see the day.' : 'Could not load the day.' }
}
onMounted(async () => {
    try {
        const r = (await axios.get(`/places/${id.value}`)).data
        kind.value = r.category
        placeName.value = r.place?.name || ''
    } catch { failed.value = 'Could not load the business.'; return }
    if (!['appointment', 'visit'].includes(kind.value?.model)) { failed.value = 'This page is for salons, garages and home services.'; return }
    await loadDay()
})
watch(date, loadDay)

const fail = (e, fallback) => toast.error(e.response?.data?.message || e.response?.data?.error || fallback)
const dayWord = (d) => (ymd(d) === ymd(new Date()) ? 'Today' : d.toLocaleDateString('en-IN', { weekday: 'short' }))
const marks = (r) => (visits.value ? visitMarksNow(r, now.value) : marksNow(r, now.value))
const markWord = (m, r = null) => (visits.value ? visitMarkWord(m) : attendanceWord(m, r?.dropoff === true))
const statusWord = (r) => (r.status === 'cancelled' ? 'Cancelled' : (visits.value ? visitMarkWord(r.attendance) : attendanceWord(r.attendance, r.dropoff === true)) || 'Booked')
const pickupMap = (r) => `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(r.pickup?.address || '')}`
const tone = (r) => (r.status === 'cancelled' ? 'bg-slate-100 text-slate-600' : r.attendance === 'done' ? 'bg-secondary/10 text-secondary' : ['no_show', 'no_access'].includes(r.attendance) ? 'bg-error/10 text-error' : 'bg-primary/10 text-primary')

async function mark(r, as) {
    busy.value = true
    try { await axios.post(`/${visits.value ? 'visits' : 'appointments'}/${r.id}/mark`, { as }); toast.success(as === 'ready' ? t('The customer is told it is ready.') : `Marked ${markWord(as, r).toLowerCase()}.`); await loadDay() }
    catch (e) { fail(e, 'Could not mark it.') } finally { busy.value = false }
}
// A vehicle: the business says when it will be ready; the customer is told.
async function setReadyBy(r) {
    const typed = window.prompt(t('Ready by what time? For example 17:30 or 5:30 PM. A time before the drop-off means the next day.'), '')
    if (typed === null) return
    const value = readyByValue(r.start, typed)
    if (!value) { toast.error(t('Enter a time like 17:30')); return }
    busy.value = true
    try { await axios.post(`/appointments/${r.id}/ready-by`, { ready_by: value }); toast.success(t('The customer is told.')); await loadDay() }
    catch (e) { fail(e, 'Could not save.') } finally { busy.value = false }
}
// A clinic that gives tokens: each session's queue, Call next, and a token for a walk-in.
const queues = computed(() => (Array.isArray(reply.value?.queues) ? reply.value.queues : []))
const past = computed(() => date.value < ymd(new Date()))
async function callNext(q) {
    busy.value = true
    try { const r = await axios.post(`/places/${id.value}/tokens/next`, { date: date.value, session: q.no }); toast.success(r.data?.message || t('Saved.')); await loadDay() }
    catch (e) { fail(e, t('Could not call the next token.')) } finally { busy.value = false }
}
async function walkIn(q) {
    const name = window.prompt(t('Token {0} for a walk-in').replace('{0}', q.next_token) + '. ' + t('Patient name'), '')
    if (name === null) return
    if (name.trim().length < 2) { toast.error(t('Patient name')); return }
    busy.value = true
    try {
        const r = await axios.post(`/places/${id.value}/tokens`, { date: date.value, session: q.no, customer_name: name.trim() })
        toast.success(t('Token {0} given.').replace('{0}', r.data?.appointment?.token?.no ?? ''))
        await loadDay()
    } catch (e) { fail(e, t('Could not give a token.')) } finally { busy.value = false }
}
async function cancel(r) {
    const reason = window.prompt('Cancel this booking? The customer is told. Reason (optional):', '')
    if (reason === null) return
    busy.value = true
    try { await axios.post(`/${visits.value ? 'visits' : 'appointments'}/${r.id}/cancel`, { reason: reason.trim() }); toast.success('Booking cancelled.'); await loadDay() }
    catch (e) { fail(e, 'Could not cancel it.') } finally { busy.value = false }
}

// ── Adding a booking taken by phone or at the door ──────────────────────────
const sheet = ref(false)
const menu = ref([])
const picks = ref([])
const times = ref(null)
const entry = reactive({ time: '', window: '', name: '', phone: '', address: '', note: '' })
async function openAdd() {
    Object.assign(entry, { time: '', window: '', name: '', phone: '', address: '', note: '' })
    picks.value = []
    times.value = null
    sheet.value = true
    try { menu.value = ((await axios.get(`/places/${id.value}/menu`)).data?.menu || []).filter(m => m.active) }
    catch { menu.value = [] }
}
async function loadTimes() {
    entry.time = ''; entry.window = ''
    if (!picks.value.length) { times.value = null; return }
    try { times.value = (await axios.get(`/places/${id.value}/${visits.value ? 'windows' : 'slots'}`, { params: { date: date.value, services: picks.value.join(',') } })).data }
    catch { times.value = { times: [], windows: [] } }
}
function togglePick(mid) { picks.value = picks.value.includes(mid) ? picks.value.filter(x => x !== mid) : [...picks.value, mid]; loadTimes() }
const groups = computed(() => timeGroups(freeTimes(times.value)))
const windows = computed(() => windowsOf(times.value).filter(w => w.free))
const noneReason = computed(() => (visits.value ? noWindowsReason(times.value) : noTimesReason(times.value)))
async function saveEntry() {
    const base = { date: date.value, serviceIds: picks.value, name: entry.name, phone: entry.phone, note: entry.note }
    const r = visits.value ? phoneVisitBody({ ...base, window: entry.window, address: entry.address }) : phoneBookingBody({ ...base, time: entry.time })
    if (r.error) { toast.error(r.error); return }
    busy.value = true
    try {
        await axios.post(`/places/${id.value}/${visits.value ? 'visits' : 'appointments'}`, r.body)
        toast.success(visits.value ? 'Visit added.' : 'Booking added.')
        sheet.value = false
        await loadDay()
    } catch (e) { fail(e, 'Could not add the booking.') } finally { busy.value = false }
}
const twelve = (hhmm) => clockOf(`2000-01-01 ${hhmm}:00`)
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="placeName">{{ placeName }}</span></Teleport>
        <div v-if="failed" class="rounded-2xl bg-surface-container-low p-6 text-center"><p class="text-[15px] font-semibold text-on-surface">{{ failed }}</p></div>

        <template v-else-if="kind">
            <div class="flex items-center justify-between">
                <h1 class="text-[22px] font-bold text-on-surface">{{ visits ? t('Visits') : t('Appointments') }}</h1>
                <button v-if="!queues.length" type="button" class="bd-btn" @click="openAdd"><Plus :size="15" />{{ visits ? t('Add a visit') : t('Add a booking') }}</button>
            </div>
            <div class="-mx-5 mt-3 flex gap-1.5 overflow-x-auto px-5 pb-1" role="listbox" :aria-label="t('Day')">
                <button v-for="d in days" :key="ymd(d)" type="button" role="option" :aria-selected="date === ymd(d)"
                    class="flex h-14 w-14 shrink-0 flex-col items-center justify-center rounded-2xl border text-[12px]" :class="date === ymd(d) ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70 text-on-surface'"
                    @click="date = ymd(d)"><span class="font-semibold">{{ t(dayWord(d)) }}</span><span class="text-[16px] font-bold">{{ d.getDate() }}</span></button>
            </div>

            <div v-if="!reply" class="mt-4 space-y-2"><div v-for="i in 3" :key="i" class="h-24 animate-pulse rounded-2xl bg-surface-container" /></div>
            <template v-else>
                <p class="mt-3 text-[13.5px] text-on-surface-variant">
                    <template v-if="reply.closed">{{ t('Closed on this day.') }}</template>
                    <template v-else-if="reply.blocked">{{ t('Not taking bookings on this day.') }}</template>
                    <template v-else>{{ reply.count }} {{ reply.count === 1 ? t('booking') : t('bookings') }}<template v-if="reply.count"> · {{ rupees(reply.total) }} · {{ t('done') }}: {{ reply.done }}</template></template>
                </p>
                <div v-for="q in queues" :key="q.no" class="mt-3 rounded-2xl border border-surface-variant/50 bg-white p-3.5">
                    <p class="text-[15px] font-bold text-on-surface">{{ t(q.name) }} · {{ clockRange(q.start, q.end) }}</p>
                    <p class="text-[13.5px] text-on-surface-variant">{{ queueLine(q, t) }}</p>
                    <div v-if="!past && q.state !== 'closed'" class="mt-2.5 flex gap-2">
                        <button type="button" class="bd-btn flex-1 justify-center border-primary bg-primary text-white" :disabled="busy" @click="callNext(q)">{{ t('Call next') }}</button>
                        <button type="button" class="bd-btn flex-1 justify-center" :disabled="busy || q.state === 'full'" @click="walkIn(q)">{{ t('Walk-in') }}</button>
                    </div>
                </div>
                <p v-if="!rows.length" class="mt-3 rounded-2xl bg-surface-container-low p-6 text-center text-[14px] text-on-surface-variant">{{ t('Nothing booked on this day.') }}</p>
                <ul v-else class="mt-3 space-y-2.5">
                    <li v-for="r in rows" :key="r.id" class="rounded-2xl border border-surface-variant/50 p-3.5 text-[13.5px]" :class="r.status === 'cancelled' && 'opacity-60'">
                        <div class="flex items-start justify-between gap-3">
                            <p class="text-[15px] font-bold text-on-surface">{{ visits ? r.window?.split(', ').pop() : r.token ? `${t('Token {0}').replace('{0}', r.token.no)} · ${t('about {0}').replace('{0}', clockOf(r.start))}` : r.dropoff ? t('Drop-off {0}').replace('{0}', clockOf(r.start)) : `${clockOf(r.start)} – ${clockOf(r.end)}` }}</p>
                            <span class="shrink-0 rounded-full px-2 py-0.5 text-[11.5px] font-bold" :class="tone(r)">{{ t(statusWord(r)) }}</span>
                        </div>
                        <p class="font-semibold text-on-surface">{{ r.customer?.name || t('Customer') }}<template v-if="r.source && r.source !== 'app'"> {{ t('· taken by the team') }}</template></p>
                        <p v-if="r.person" class="font-semibold text-on-surface">{{ t('with {0}').replace('{0}', r.person.name) }}</p>
                        <p class="text-on-surface-variant">{{ r.services }}<template v-if="r.total != null"> · {{ rupees(r.total) }}</template></p>
                        <p v-if="r.urgent || r.repeat_months" class="font-bold" :class="r.urgent ? 'text-error' : 'text-on-surface'">{{ [r.urgent ? t('Urgent') : '', r.repeat_months ? t('Every {0} months').replace('{0}', r.repeat_months) : ''].filter(Boolean).join(' · ') }}</p>
                        <p v-if="visits && r.address" class="text-on-surface-variant">{{ r.address }}</p>
                        <p v-if="r.dropoff && r.status !== 'cancelled'" class="font-semibold text-on-surface">{{ readyLine(r, t) }}</p>
                        <p v-if="r.pickup" class="text-on-surface-variant">{{ t('Pick up from {0}').replace('{0}', r.pickup.address) }}<template v-if="r.pickup.drop"> · {{ t('drop back when ready') }}</template></p>
                        <p v-if="r.note" class="mt-1 italic text-on-surface-variant">“{{ r.note }}”</p>
                        <div class="mt-2 flex flex-wrap gap-2">
                            <a v-if="r.customer?.phone" :href="`tel:${r.customer.phone}`" class="bd-btn"><Phone :size="14" />{{ t('Call') }}</a>
                            <a v-if="visits && r.status === 'confirmed'" :href="visitMapLink(r)" target="_blank" rel="noopener" class="bd-btn"><MapPin :size="14" />{{ t('Map') }}</a>
                            <a v-if="r.pickup && r.status === 'confirmed'" :href="pickupMap(r)" target="_blank" rel="noopener" class="bd-btn"><MapPin :size="14" />{{ t('Directions') }}</a>
                            <button v-if="r.dropoff && r.status === 'confirmed' && r.attendance !== 'done'" type="button" class="bd-btn" :disabled="busy" @click="setReadyBy(r)">{{ t(r.ready_set ? 'Change ready-by' : 'Set ready-by') }}</button>
                            <button v-for="m in marks(r)" :key="m" type="button" class="bd-btn" :class="m === 'done' && 'border-on-surface bg-on-surface text-white'" :disabled="busy" @click="mark(r, m)">{{ t(markWord(m, r)) }}</button>
                            <button v-if="r.status === 'confirmed' && r.attendance !== 'done'" type="button" class="bd-btn text-error" :disabled="busy" @click="cancel(r)">{{ t('Cancel') }}</button>
                        </div>
                    </li>
                </ul>
            </template>
        </template>

        <Teleport to="body">
            <div v-if="sheet" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="sheet = false">
                <form role="dialog" aria-modal="true" aria-labelledby="bd-h" class="max-h-[92vh] w-full max-w-[430px] overflow-y-auto rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="saveEntry">
                    <div class="flex items-start justify-between">
                        <h2 id="bd-h" class="text-[20px] font-bold text-on-surface">{{ visits ? t('Add a visit') : t('Add a booking') }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="sheet = false"><X :size="20" /></button>
                    </div>
                    <p class="text-[13px] text-on-surface-variant">{{ new Date(`${date}T00:00:00`).toLocaleDateString(lang === 'ta' ? 'ta-IN' : 'en-IN', { weekday: 'long', day: 'numeric', month: 'long' }) }} · {{ t('Taken by phone or at the door.') }}</p>
                    <p class="bd-l mt-3">{{ visits ? t('Jobs') : t('Services') }}</p>
                    <p v-if="!menu.length" class="mt-1 text-[13px] text-on-surface-variant">{{ t('Add services to your menu first.') }}</p>
                    <div class="mt-1 flex flex-wrap gap-1.5">
                        <button v-for="m in menu" :key="m.id" type="button" :aria-pressed="picks.includes(m.id)" class="bd-chip" :class="picks.includes(m.id) && 'bd-chip-on'" @click="togglePick(m.id)">{{ m.name }} · {{ t(durationWord(m.minutes)) }}</button>
                    </div>
                    <template v-if="times">
                        <p class="bd-l mt-3">{{ visits ? t('Arrival window') : t('Time') }}</p>
                        <p v-if="visits ? !windows.length : !groups.length" class="mt-1 text-[13px] text-on-surface-variant">{{ noneReason || t('No free time left on this day.') }}</p>
                        <div v-if="visits" class="mt-1 flex flex-wrap gap-1.5">
                            <button v-for="w in windows" :key="w.from" type="button" :aria-pressed="entry.window === w.from" class="bd-chip" :class="entry.window === w.from && 'bd-chip-on'" @click="entry.window = w.from">{{ twelve(w.from) }} – {{ twelve(w.to) }}</button>
                        </div>
                        <div v-else class="mt-1 space-y-1.5">
                            <div v-for="[label, list] in groups" :key="label" class="flex flex-wrap items-center gap-1.5">
                                <span class="w-[4.5rem] text-[12px] text-on-surface-variant">{{ label }}</span>
                                <button v-for="tb in list" :key="tb" type="button" :aria-pressed="entry.time === tb" class="bd-chip" :class="entry.time === tb && 'bd-chip-on'" @click="entry.time = tb">{{ twelve(tb) }}</button>
                            </div>
                        </div>
                    </template>
                    <div class="mt-3 grid grid-cols-2 gap-3">
                        <label class="bd-l">{{ t('Customer\'s name') }}<input v-model="entry.name" class="input-field mt-1" maxlength="60" /></label>
                        <label class="bd-l">{{ t('Mobile (optional)') }}<input v-model="entry.phone" class="input-field mt-1" inputmode="tel" maxlength="14" /></label>
                    </div>
                    <label v-if="visits" class="bd-l mt-3 block">{{ t('Address') }}<input v-model="entry.address" class="input-field mt-1" maxlength="200" :placeholder="t('House, street and area')" /></label>
                    <label class="bd-l mt-3 block">{{ t('Note (optional)') }}<input v-model="entry.note" class="input-field mt-1" maxlength="300" /></label>
                    <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ busy ? t('Adding…') : t('Add') }}</button>
                </form>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.bd-btn { @apply inline-flex h-9 items-center gap-1 rounded-full border border-surface-variant/70 px-3.5 text-[13px] font-bold disabled:opacity-40; }
.bd-l { @apply text-[12.5px] font-semibold text-on-surface-variant; }
.bd-chip { @apply h-9 rounded-full border border-surface-variant/70 px-3 text-[13px] font-semibold text-on-surface; }
.bd-chip-on { @apply border-on-surface bg-on-surface text-white; }
</style>
