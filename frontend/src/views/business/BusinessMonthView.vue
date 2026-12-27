<script setup>
import { t } from '../../i18n'
// The business's month (/my-venues/:id/month): for a place booked by the session, who has each
// session; for a service priced per job (caterers, photographers…), the jobs on each date. The
// owner adds bookings or jobs taken by phone (the diary), removes diary entries, and blocks or
// opens dates. Same as the Partner app's month screens (GET/POST /places/:id/diary).
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import axios from 'axios'
import { ChevronLeft, ChevronRight, Plus, X, Phone, Ban, Trash2 } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import { monthWeeks, ymd } from '../../utils/hall'
import { ym, daysByDate, dayState, serviceDayState, statusWord, eventHours, nextDayStart, diaryBody, serviceDiaryBody, categoryOf, untilWords } from '../../utils/business'
import { rupees } from '../../utils/format'

const route = useRoute()
const toast = useToastStore()
const id = computed(() => route.params.id)
const setup = ref(null)
const month = ref(new Date(new Date().getFullYear(), new Date().getMonth(), 1))
const reply = ref(null)
const failed = ref('')
const busy = ref(false)
const picked = ref('')
const space = ref('')

const model = computed(() => categoryOf(setup.value, setup.value?.category)?.model)
const service = computed(() => model.value === 'quote')
const days = computed(() => daysByDate(reply.value))
const weeks = computed(() => monthWeeks(month.value))
const today = ymd(new Date())
const state = (d) => (service.value ? serviceDayState(days.value[d]) : dayState(days.value[d]))
const day = computed(() => (picked.value ? days.value[picked.value] : null))
const title = computed(() => month.value.toLocaleString('en-IN', { month: 'long', year: 'numeric' }))
const fail = (e, fallback) => toast.error(e.response?.data?.message || e.response?.data?.error || fallback)

async function loadMonth() {
    try {
        const params = { month: ym(month.value), ...(space.value ? { sub_court_id: space.value } : {}) }
        reply.value = (await axios.get(`/places/${id.value}/diary`, { params })).data
    } catch (e) { reply.value = null; fail(e, 'Could not load the month.') }
}
async function load() {
    failed.value = ''
    try { setup.value = (await axios.get(`/places/${id.value}/setup`)).data }
    catch (e) { failed.value = e.response?.status === 403 ? 'Only the owner and staff can see the diary.' : 'Could not load the business.'; return }
    if (model.value !== 'session' && model.value !== 'quote') { failed.value = 'The calendar and diary are for halls and services. Use Bookings for this business.'; return }
    await loadMonth()
}
onMounted(load)
watch([month, space], loadMonth)
const shift = (by) => { month.value = new Date(month.value.getFullYear(), month.value.getMonth() + by, 1); picked.value = '' }

const run = async (fn, ok, bad) => {
    busy.value = true
    try { await fn(); if (ok) toast.success(ok); await loadMonth() } catch (e) { fail(e, bad) } finally { busy.value = false }
}
const block = (start, end) => run(() => axios.post('/blocked-slots', { court_id: Number(id.value), ...(space.value ? { sub_court_id: Number(space.value) } : {}), start_time: start, end_time: end, reason: 'Not available', block_kind: 'private_event' }), 'Blocked.', 'Could not block it.')
const unblock = (blockId) => run(() => axios.delete(`/blocked-slots/${blockId}`), 'Open again.', 'Could not open it again.')
const removeDiary = (group) => { if (window.confirm('Remove this booking from your diary?')) run(() => axios.post(`/places/${id.value}/diary/${group}/cancel`, {}), 'Removed from the diary.', 'Could not remove the booking.') }

// ── Adding a booking (place) or a job (service) taken by phone ─────────────
const sheet = ref(null)
const blank = () => ({ name: '', phone: '', event: '', guests: '', venue: '', total: '', advance: '', method: '', notes: '' })
const entry = reactive(blank())
const sessionIds = ref([])
const jobDates = ref([])
const extraDate = ref('')
function openAdd(preselect = []) {
    Object.assign(entry, blank())
    sessionIds.value = [...preselect]
    jobDates.value = service.value ? [{ date: picked.value, from: '06:00', to: '22:00' }] : []
    sheet.value = true
}
function addJobDate() {
    if (!extraDate.value || jobDates.value.some(d => d.date === extraDate.value)) return
    if (jobDates.value.length >= 7) { toast.error('Up to 7 dates in one job'); return }
    jobDates.value = [...jobDates.value, { date: extraDate.value, from: '06:00', to: '22:00' }]
    extraDate.value = ''
}
const freeSessions = computed(() => (day.value?.sessions || []).filter(s => s.status === 'free'))
function toggleSession(sid) { sessionIds.value = sessionIds.value.includes(sid) ? sessionIds.value.filter(x => x !== sid) : [...sessionIds.value, sid] }
async function saveEntry() {
    const r = service.value
        ? serviceDiaryBody({ ...entry, method: entry.method || null, dates: jobDates.value })
        : diaryBody({ ...entry, method: entry.method || null, date: picked.value, sessionIds: sessionIds.value, spaceId: space.value ? Number(space.value) : null })
    if (r.error) { toast.error(r.error); return }
    busy.value = true
    try {
        await axios.post(`/places/${id.value}/diary`, r.body)
        toast.success(service.value ? 'Job added to the calendar.' : 'Booking added to the calendar.')
        sheet.value = null
        await loadMonth()
    } catch (e) { fail(e, service.value ? 'Could not add the job.' : 'Could not add the booking.') } finally { busy.value = false }
}
const hours = Array.from({ length: 24 }, (_, h) => `${String(h).padStart(2, '0')}:00`)
const longDay = (d) => new Date(`${d}T00:00:00`).toLocaleDateString('en-IN', { weekday: 'long', day: 'numeric', month: 'long' })
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="setup">{{ setup.place?.name }}</span></Teleport>

        <div v-if="failed" class="rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ failed }}</p>
        </div>
        <div v-else-if="!setup" class="h-80 animate-pulse rounded-2xl bg-surface-container" />

        <template v-else>
            <h1 class="text-[22px] font-bold text-on-surface">{{ t('Calendar and diary') }}</h1>
            <p class="text-[13px] text-on-surface-variant">{{ service ? t('Your jobs by date. Add the ones taken by phone.') : t('Who has each session. Add bookings taken by phone.') }}</p>

            <select v-if="!service && setup.spaces?.length" v-model="space" class="input-field mt-3" :aria-label="t('Hall or space')">
                <option value="">{{ t('The whole place') }}</option>
                <option v-for="s in setup.spaces" :key="s.id" :value="String(s.id)">{{ s.name }}</option>
            </select>

            <section class="mt-4 rounded-3xl border border-surface-variant/60 p-3" :aria-label="t('Month')">
                <div class="mb-2 flex items-center justify-between px-1">
                    <button type="button" class="bm-nav" :aria-label="t('Previous month')" @click="shift(-1)"><ChevronLeft :size="18" /></button>
                    <p class="text-[15px] font-bold text-on-surface">{{ title }}</p>
                    <button type="button" class="bm-nav" :aria-label="t('Next month')" @click="shift(1)"><ChevronRight :size="18" /></button>
                </div>
                <div class="grid grid-cols-7 gap-1 text-center text-[11px] font-semibold text-on-surface-variant">
                    <span v-for="(w, i) in ['M', 'T', 'W', 'T', 'F', 'S', 'S']" :key="i">{{ w }}</span>
                </div>
                <div v-for="(w, wi) in weeks" :key="wi" class="mt-1 grid grid-cols-7 gap-1">
                    <template v-for="(d, di) in w" :key="di">
                        <span v-if="!d" />
                        <button v-else type="button" class="bm-day" :class="[`bm-${state(ymd(d))}`, picked === ymd(d) && 'bm-sel', ymd(d) === today && 'bm-today']"
                            :aria-pressed="picked === ymd(d)" :aria-label="`${ymd(d)}: ${state(ymd(d))}`" @click="picked = ymd(d)">{{ d.getDate() }}</button>
                    </template>
                </div>
                <div class="mt-2 flex flex-wrap gap-x-3 gap-y-1 px-1 text-[11px] text-on-surface-variant">
                    <span><i class="bm-dot bm-free" />{{ service ? t('Nothing booked') : t('All free') }}</span>
                    <span><i class="bm-dot bm-some" />{{ service ? t('Room for more') : t('Some free') }}</span>
                    <span><i class="bm-dot bm-full" />{{ t('Fully booked') }}</span>
                    <span v-if="service"><i class="bm-dot bm-blocked" />{{ t('Not taking work') }}</span>
                </div>
            </section>

            <!-- The chosen day -->
            <section v-if="day" class="mt-5" aria-live="polite">
                <h2 class="text-[16px] font-bold text-on-surface">{{ longDay(picked) }}</h2>

                <template v-if="!service">
                    <ul class="mt-2 space-y-2">
                        <li v-for="s in day.sessions" :key="s.session_id" class="rounded-2xl border border-surface-variant/50 p-3.5">
                            <div class="flex items-start justify-between gap-3">
                                <div>
                                    <p class="text-[15px] font-semibold text-on-surface">{{ s.name }} <span class="text-[12.5px] font-normal text-on-surface-variant">· {{ eventHours(s.start, s.end) }}</span></p>
                                    <p class="text-[12.5px] text-on-surface-variant">{{ rupees(s.price) }}<template v-if="s.label"> · {{ s.label }}</template></p>
                                </div>
                                <span class="bm-tag" :class="`bm-t-${s.status}`">{{ t(statusWord(s.status)) }}</span>
                            </div>
                            <div v-if="s.booking" class="mt-2 rounded-xl bg-surface-container-low p-2.5 text-[13.5px]">
                                <p class="font-semibold text-on-surface">{{ s.booking.customer }}<template v-if="s.booking.event_type"> · {{ s.booking.event_type }}</template><template v-if="s.booking.guests"> · {{ s.booking.guests }} {{ t('guests') }}</template></p>
                                <p class="text-[12.5px] text-on-surface-variant">{{ s.booking.source === 'diary' ? t('From your diary') : t('Booked in the app') }}</p>
                                <div class="mt-1.5 flex gap-2">
                                    <a v-if="s.booking.phone" :href="`tel:${s.booking.phone}`" class="bm-btn"><Phone :size="14" />{{ t('Call') }}</a>
                                    <button v-if="s.booking.source === 'diary' && s.booking.group" type="button" class="bm-btn text-error" :disabled="busy" @click="removeDiary(s.booking.group)"><Trash2 :size="14" />{{ t('Remove') }}</button>
                                </div>
                            </div>
                            <p v-else-if="s.quote" class="mt-2 rounded-xl bg-amber-50 p-2.5 text-[13px] text-amber-900">{{ t('Held for') }} {{ s.quote.customer }}<template v-if="s.quote.event_type"> ({{ s.quote.event_type }})</template> {{ t('until their quote ends.') }}</p>
                            <div v-else-if="s.status === 'free'" class="mt-2 flex gap-2">
                                <button type="button" class="bm-btn" :disabled="busy" @click="openAdd([s.session_id])"><Plus :size="14" />{{ t('Add booking') }}</button>
                                <button type="button" class="bm-btn" :disabled="busy" @click="block(s.start, s.end)"><Ban :size="14" />{{ t('Block') }}</button>
                            </div>
                            <button v-else-if="s.status === 'blocked' && s.block" type="button" class="bm-btn mt-2" :disabled="busy" @click="unblock(s.block.id)">{{ t('Open again') }}</button>
                        </li>
                    </ul>
                    <button v-if="freeSessions.length > 1" type="button" class="btn-secondary mt-3 w-full" @click="openAdd(freeSessions.map(s => s.session_id))">{{ t('Add a booking for several sessions') }}</button>
                </template>

                <template v-else>
                    <p class="mt-1 text-[13px] text-on-surface-variant">{{ day.status === 'blocked' ? t('Not taking work on this date.') : `Room for ${day.left} more ${day.left === 1 ? 'event' : 'events'}.` }}</p>
                    <ul class="mt-2 space-y-2">
                        <li v-for="e in day.events" :key="e.id" class="rounded-2xl border border-surface-variant/50 p-3.5 text-[13.5px]">
                            <p class="text-[15px] font-semibold text-on-surface">{{ e.customer }}<template v-if="e.event_type"> · {{ e.event_type }}</template></p>
                            <p class="text-on-surface-variant">{{ eventHours(e.start, e.end) }}<template v-if="e.guests"> · {{ e.guests }} {{ t('guests') }}</template><template v-if="e.total"> · {{ rupees(e.total) }}</template></p>
                            <p v-if="e.venue" class="text-on-surface-variant">{{ t('At') }} {{ e.venue }}</p>
                            <p class="text-[12.5px] text-on-surface-variant">{{ e.source === 'diary' ? t('From your diary') : t('Booked in the app') }}</p>
                            <div class="mt-1.5 flex gap-2">
                                <a v-if="e.phone" :href="`tel:${e.phone}`" class="bm-btn"><Phone :size="14" />{{ t('Call') }}</a>
                                <button v-if="e.source === 'diary' && e.group" type="button" class="bm-btn text-error" :disabled="busy" @click="removeDiary(e.group)"><Trash2 :size="14" />{{ t('Remove') }}</button>
                            </div>
                        </li>
                        <li v-for="q in day.quotes" :key="`q${q.enquiry_id}`" class="rounded-2xl bg-amber-50 p-3.5 text-[13.5px] text-amber-900">
                            {{ t('Quote sent to') }} {{ q.customer }}<template v-if="q.event_type"> ({{ q.event_type }})</template> · {{ t('held until') }} {{ untilWords(q.expires_at) }}
                        </li>
                    </ul>
                    <div class="mt-3 flex flex-wrap gap-2">
                        <button v-if="day.status !== 'blocked' && day.status !== 'past' && day.left > 0" type="button" class="bm-btn" :disabled="busy" @click="openAdd()"><Plus :size="14" />{{ t('Add a job') }}</button>
                        <button v-if="!day.block && day.status !== 'past'" type="button" class="bm-btn" :disabled="busy" @click="block(`${picked} 00:00:00`, nextDayStart(picked))"><Ban :size="14" />{{ t('Stop work on this date') }}</button>
                        <button v-if="day.block" type="button" class="bm-btn" :disabled="busy" @click="unblock(day.block.id)">{{ t('Take work on this date again') }}</button>
                    </div>
                </template>
            </section>
            <p v-else class="mt-5 text-[13.5px] text-on-surface-variant">{{ t('Tap a date to see it.') }}</p>
        </template>

        <!-- Add a booking or a job taken by phone -->
        <Teleport to="body">
            <div v-if="sheet" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="sheet = null">
                <form role="dialog" aria-modal="true" aria-labelledby="bmd-h" class="max-h-[92vh] w-full max-w-[430px] overflow-y-auto rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="saveEntry">
                    <div class="flex items-start justify-between">
                        <h2 id="bmd-h" class="text-[20px] font-bold text-on-surface">{{ service ? t('Add a job') : t('Add a booking') }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="sheet = null"><X :size="20" /></button>
                    </div>

                    <template v-if="!service">
                        <p class="bm-l mt-3">{{ longDay(picked) }}: {{ t('sessions') }}</p>
                        <div class="mt-1 flex flex-wrap gap-1.5">
                            <button v-for="s in freeSessions" :key="s.session_id" type="button" :aria-pressed="sessionIds.includes(s.session_id)" class="bm-chip" :class="sessionIds.includes(s.session_id) && 'bm-chip-on'" @click="toggleSession(s.session_id)">{{ s.name }}</button>
                        </div>
                    </template>
                    <template v-else>
                        <p class="bm-l mt-3">{{ t('Dates and hours') }}</p>
                        <div v-for="(d, i) in jobDates" :key="d.date" class="mt-1.5 flex items-center gap-2 text-[13.5px]">
                            <span class="w-[5.5rem] shrink-0 font-semibold">{{ untilWords(d.date) }}</span>
                            <select v-model="d.from" class="input-field h-10 min-w-0 flex-1 px-2.5 py-0 text-[14px]" :aria-label="t('From')"><option v-for="h in hours" :key="h" :value="h">{{ h }}</option></select>
                            <select v-model="d.to" class="input-field h-10 min-w-0 flex-1 px-2.5 py-0 text-[14px]" :aria-label="t('To')"><option v-for="h in hours" :key="h" :value="h">{{ h === '00:00' ? 'midnight' : h }}</option></select>
                            <button v-if="jobDates.length > 1" type="button" class="bm-nav shrink-0" :aria-label="t('Remove this date')" @click="jobDates.splice(i, 1)"><X :size="15" /></button>
                        </div>
                        <div class="mt-2 flex gap-2">
                            <input v-model="extraDate" type="date" class="input-field h-10" :aria-label="t('Another date')" />
                            <button type="button" class="bm-btn shrink-0" @click="addJobDate"><Plus :size="14" />{{ t('Date') }}</button>
                        </div>
                    </template>

                    <div class="mt-3 grid grid-cols-2 gap-3">
                        <label class="bm-l">{{ t('Customer\'s name') }}<input v-model="entry.name" class="input-field mt-1" maxlength="80" /></label>
                        <label class="bm-l">{{ t('Phone') }}<input v-model="entry.phone" class="input-field mt-1" inputmode="tel" maxlength="15" /></label>
                        <label class="bm-l">{{ t('Event') }}<input v-model="entry.event" class="input-field mt-1" maxlength="60" :placeholder="t('Wedding')" /></label>
                        <label class="bm-l">{{ t('Guests') }}<input v-model="entry.guests" class="input-field mt-1" inputmode="numeric" /></label>
                    </div>
                    <label v-if="service" class="bm-l mt-3 block">{{ t('Where is the event') }}<input v-model="entry.venue" class="input-field mt-1" maxlength="200" :placeholder="t('The hall or the address')" /></label>
                    <div class="mt-3 grid grid-cols-2 gap-3">
                        <label class="bm-l">{{ t('Total agreed ₹') }}<input v-model="entry.total" class="input-field mt-1" inputmode="numeric" /></label>
                        <label class="bm-l">{{ t('Advance paid ₹') }}<input v-model="entry.advance" class="input-field mt-1" inputmode="numeric" placeholder="0" /></label>
                    </div>
                    <div v-if="Number(entry.advance) > 0" class="mt-2 flex gap-2" role="radiogroup" :aria-label="t('Advance paid by')">
                        <button v-for="m in [['cash', 'Cash'], ['external_upi', 'UPI']]" :key="m[0]" type="button" role="radio" :aria-checked="entry.method === m[0]" class="bm-chip" :class="entry.method === m[0] && 'bm-chip-on'" @click="entry.method = m[0]">{{ m[1] }}</button>
                    </div>
                    <label class="bm-l mt-3 block">{{ t('Notes') }}<textarea v-model="entry.notes" class="input-field mt-1 min-h-[60px]" maxlength="300" /></label>
                    <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ busy ? t('Saving…') : t('Add to the calendar') }}</button>
                </form>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.bm-nav { @apply flex h-9 w-9 items-center justify-center rounded-full hover:bg-surface-container; }
.bm-day { @apply h-11 rounded-xl text-[14px] font-semibold text-on-surface; }
.bm-free { @apply bg-emerald-50; }
.bm-some { @apply bg-amber-100; }
.bm-full { @apply bg-rose-100 text-rose-900; }
.bm-blocked { @apply bg-slate-200 text-slate-500; }
.bm-past, .bm-none { @apply text-slate-300; }
.bm-sel { @apply ring-2 ring-on-surface; }
.bm-today { @apply underline decoration-2 underline-offset-4; }
.bm-dot { @apply mr-1 inline-block h-2.5 w-2.5 rounded-full align-middle; }
.bm-tag { @apply shrink-0 rounded-full px-2 py-0.5 text-[11.5px] font-bold; }
.bm-t-free { @apply bg-emerald-50 text-emerald-800; }
.bm-t-booked { @apply bg-rose-100 text-rose-900; }
.bm-t-held { @apply bg-amber-100 text-amber-900; }
.bm-t-blocked, .bm-t-past { @apply bg-slate-100 text-slate-600; }
.bm-btn { @apply inline-flex h-9 items-center gap-1 rounded-full border border-surface-variant/70 px-3 text-[13px] font-bold text-on-surface disabled:opacity-40; }
.bm-l { @apply text-[12.5px] font-semibold text-on-surface-variant; }
.bm-chip { @apply h-9 rounded-full border border-surface-variant/70 px-3.5 text-[13px] font-semibold text-on-surface; }
.bm-chip-on { @apply border-on-surface bg-on-surface text-white; }
</style>
