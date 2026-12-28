<script setup>
// A hall's month (GET /places/:id/calendar): pick dates and sessions, then say what the event
// is and send an enquiry, or pay the advance when the place takes instant bookings.
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { ChevronLeft, ChevronRight, X } from 'lucide-vue-next'
import { useAuthStore } from '../../stores/auth'
import { useToastStore } from '../../stores/toast'
import { rupees, friendlyDay, clockRange } from '../../utils/format'
import { monthWeeks, calendarDays, dayState, dayLabel, sessionWord, listedTotal, enquiryBody, eventTypes, ym, ymd } from '../../utils/hall'
import { pay } from '../../utils/checkout'
import { t, lang } from '../../i18n'

const props = defineProps({ place: { type: Object, required: true }, spaces: { type: Array, default: () => [] }, instant: Boolean, look: { type: Object, default: () => ({}) } })
const auth = useAuthStore()
const toast = useToastStore()
const route = useRoute()
const router = useRouter()

const today = new Date()
const month = ref(new Date(today.getFullYear(), today.getMonth(), 1))
const days = ref({})
const loading = ref(false)
const spaceId = ref(props.spaces[0]?.id || null)
const date = ref(null)
const picked = ref({}) // by session start
const sheet = ref(false)
const busy = ref(false)
const form = ref({ event: '', guests: '', message: '' })

const weeks = computed(() => monthWeeks(month.value))
const monthName = computed(() => month.value.toLocaleString(lang.value === 'ta' ? 'ta-IN' : 'en-IN', { month: 'long', year: 'numeric' }))
const canGoBack = computed(() => month.value > new Date(today.getFullYear(), today.getMonth(), 1))
const chosen = computed(() => Object.values(picked.value).sort((a, b) => String(a.start).localeCompare(String(b.start))))
const total = computed(() => listedTotal(chosen.value))
const daySessions = computed(() => (date.value ? days.value[date.value]?.sessions || [] : []))
const lines = computed(() => {
    const byDate = new Map()
    for (const s of chosen.value) { const d = String(s.start).slice(0, 10); byDate.set(d, [...(byDate.get(d) || []), s.name]) }
    return [...byDate].map(([d, names]) => `${friendlyDay(`${d} 00:00:00`)} · ${names.join(', ')}`)
})

async function load() {
    loading.value = true
    try {
        const res = await axios.get(`/places/${props.place.id}/calendar`, { params: { month: ym(month.value), ...(spaceId.value ? { sub_court_id: spaceId.value } : {}) } })
        days.value = calendarDays(res.data)
    } catch { days.value = {} } finally { loading.value = false }
}
onMounted(load)
watch([month, spaceId], load)
watch(spaceId, () => { picked.value = {}; date.value = null })

const shift = (n) => { month.value = new Date(month.value.getFullYear(), month.value.getMonth() + n, 1) }
const state = (d) => (d ? dayState(days.value[ymd(d)]) : 'none')
const pickedOn = (d) => chosen.value.some(s => String(s.start).startsWith(ymd(d)))
function openDay(d) {
    const s = state(d)
    if (s === 'none' || s === 'past') return
    date.value = ymd(d)
}
// The page's coming-dates strip opens a date here.
function openDate(ymdText) {
    const d = new Date(`${ymdText}T00:00:00`)
    if (Number.isNaN(d.getTime())) return
    month.value = new Date(d.getFullYear(), d.getMonth(), 1)
    date.value = ymdText
}
defineExpose({ openDate })

function toggle(s) {
    if (s.status !== 'free') return
    const next = { ...picked.value }
    if (next[s.start]) delete next[s.start]
    else next[s.start] = s
    picked.value = next
}
const sessionTime = (s) => {
    const a = new Date(String(s.start).replace(' ', 'T')), b = new Date(String(s.end).replace(' ', 'T'))
    return clockRange(a, b) + (a.getDate() !== b.getDate() ? ' (next day)' : '')
}

function next() {
    if (!auth.isLoggedIn) { router.push({ path: '/login', query: { back: route.fullPath } }); return }
    sheet.value = true
}

function body() {
    const r = enquiryBody({ sessions: chosen.value, eventType: form.value.event, guests: form.value.guests, message: form.value.message, spaceId: spaceId.value })
    if (r.error) toast.error(r.error)
    return r.body || null
}

async function send() {
    const b = body()
    if (!b) return
    busy.value = true
    try {
        await axios.post(`/places/${props.place.id}/enquiries`, b)
        toast.success('Enquiry sent. The place will reply with a price.')
        sheet.value = false
        picked.value = {}
        router.push('/enquiries')
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || 'The enquiry could not be sent.')
    } finally { busy.value = false }
}

async function payAdvance() {
    const b = body()
    if (!b) return
    delete b.message
    busy.value = true
    sheet.value = false
    const r = await pay({
        type: 'day',
        payload: { court_id: props.place.id, ...b },
        summary: [props.place.name, ...lines.value],
        eventStart: new Date(String(chosen.value[0].start).replace(' ', 'T')),
        place: { name: props.place.name, kind: props.look.kind || '', area: props.place.location || '', photo: props.look.photo || '' },
    })
    busy.value = false
    if (r.ok) {
        toast.success('Booked. Your advance is paid.')
        picked.value = {}
        const id = r.verified?.payment_id
        router.push(id ? `/hall-booking/${id}` : '/bookings')
    } else if (!r.cancelled) {
        toast.error(r.error || 'Payment did not go through. Nothing was booked.')
        load()
    } else sheet.value = true
}
</script>

<template>
    <section class="mt-6 px-5" aria-labelledby="cal-h">
        <h2 id="cal-h" class="mb-2.5 text-[17px] font-bold text-on-surface">{{ t('Choose your dates') }}</h2>

        <div v-if="spaces.length > 1" class="mb-3 flex gap-2 overflow-x-auto pb-1 scrollbar-hide">
            <button v-for="s in spaces" :key="s.id" type="button" class="hb-chip" :class="{ on: spaceId === s.id }" @click="spaceId = s.id">{{ s.name }}</button>
        </div>

        <div class="rounded-2xl border border-surface-variant/50 p-3" :aria-busy="loading">
            <div class="mb-2 flex items-center justify-between">
                <button type="button" class="hb-nav" :disabled="!canGoBack" aria-label="Previous month" @click="shift(-1)"><ChevronLeft :size="18" /></button>
                <p class="text-[15px] font-bold text-on-surface">{{ monthName }}</p>
                <button type="button" class="hb-nav" aria-label="Next month" @click="shift(1)"><ChevronRight :size="18" /></button>
            </div>
            <table class="w-full table-fixed text-center">
                <thead><tr><th v-for="(d, i) in ['M', 'T', 'W', 'T', 'F', 'S', 'S']" :key="i" class="pb-1 text-[11px] font-semibold text-on-surface-variant">{{ d }}</th></tr></thead>
                <tbody>
                    <tr v-for="(w, i) in weeks" :key="i">
                        <td v-for="(d, j) in w" :key="j" class="p-0.5">
                            <button v-if="d" type="button" class="hb-day" :class="[state(d), { sel: date === ymd(d), mine: pickedOn(d) }]"
                                :disabled="state(d) === 'none' || state(d) === 'past'" :aria-label="`${d.getDate()} ${monthName}, ${state(d)}`" @click="openDay(d)">
                                {{ d.getDate() }}
                                <span v-if="dayLabel(days[ymd(d)])" class="absolute right-1 top-1 h-1.5 w-1.5 rounded-full bg-amber-500" />
                            </button>
                        </td>
                    </tr>
                </tbody>
            </table>
            <p class="mt-2 flex flex-wrap gap-x-3 gap-y-1 text-[11.5px] text-on-surface-variant">
                <span class="inline-flex items-center gap-1"><i class="hb-key free" />{{ t('Free') }}</span>
                <span class="inline-flex items-center gap-1"><i class="hb-key some" />{{ t('Some free') }}</span>
                <span class="inline-flex items-center gap-1"><i class="hb-key full" />{{ t('Booked') }}</span>
                <span class="inline-flex items-center gap-1"><span class="h-1.5 w-1.5 rounded-full bg-amber-500" />{{ t('Auspicious day') }}</span>
            </p>
        </div>

        <div v-if="date" class="mt-3">
            <p class="mb-2 text-[14px] font-bold text-on-surface">{{ friendlyDay(`${date} 00:00:00`) }}<span v-if="dayLabel(days[date])" class="ml-2 font-semibold text-amber-700">{{ dayLabel(days[date]) }}</span></p>
            <ul class="space-y-2">
                <li v-for="s in daySessions" :key="s.start">
                    <button type="button" class="flex w-full items-center justify-between gap-3 rounded-2xl border p-3.5 text-left transition"
                        :class="picked[s.start] ? 'border-primary bg-primary/5' : s.status === 'free' ? 'border-surface-variant/60' : 'border-surface-variant/40 opacity-60'"
                        :disabled="s.status !== 'free'" :aria-pressed="!!picked[s.start]" @click="toggle(s)">
                        <span>
                            <span class="block text-[15px] font-bold text-on-surface">{{ s.name }}</span>
                            <span class="block text-[13px] text-on-surface-variant">{{ sessionTime(s) }}<template v-if="s.status !== 'free'"> · {{ t(sessionWord(s.status)) }}</template></span>
                        </span>
                        <span class="text-[15px] font-bold text-on-surface">{{ s.price ? rupees(s.price) : '' }}</span>
                    </button>
                </li>
            </ul>
        </div>
    </section>

    <!-- Chosen sessions -->
    <div v-if="chosen.length" class="fixed inset-x-0 bottom-0 z-30 mx-auto flex max-w-[430px] items-center gap-3 border-t border-surface-variant/40 bg-white/95 px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 backdrop-blur">
        <div class="min-w-0 flex-1">
            <p class="text-[15px] font-bold text-on-surface">{{ chosen.length === 1 ? t('1 session') : `${chosen.length} ${t('sessions')}` }} · {{ rupees(total) }}</p>
            <p class="text-[12px] text-on-surface-variant">{{ instant ? t('Listed price') : t('The place confirms the price') }}</p>
        </div>
        <button type="button" class="btn-primary shrink-0" :disabled="busy" @click="next">{{ instant ? t('Continue') : t('Send enquiry') }}</button>
    </div>

    <!-- The event -->
    <Teleport to="body">
        <div v-if="sheet" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="sheet = false">
            <form role="dialog" aria-modal="true" aria-labelledby="ev-h" class="max-h-[92vh] w-full max-w-[430px] overflow-y-auto rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl"
                @submit.prevent="send">
                <div class="flex items-start justify-between">
                    <h2 id="ev-h" class="text-[20px] font-bold text-on-surface">{{ t('Your event') }}</h2>
                    <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" aria-label="Close" @click="sheet = false"><X :size="20" /></button>
                </div>
                <p v-for="l in lines" :key="l" class="mt-0.5 text-[13.5px] text-on-surface-variant">{{ l }}</p>

                <div class="mt-4 flex flex-wrap gap-2">
                    <button v-for="e in eventTypes" :key="e" type="button" class="hb-chip" :class="{ on: form.event === e }" @click="form.event = e">{{ t(e) }}</button>
                </div>
                <label class="hb-label">{{ t('Event') }}
                    <input v-model="form.event" class="input-field mt-1" maxlength="60" :placeholder="t('Wedding, birthday, shoot…')" required />
                </label>
                <label class="hb-label">{{ t('Guests (optional)') }}
                    <input v-model="form.guests" class="input-field mt-1" inputmode="numeric" pattern="[0-9]*" />
                </label>
                <label class="hb-label">{{ t('Message to the place (optional)') }}
                    <textarea v-model="form.message" class="input-field mt-1 min-h-[84px]" maxlength="500" :placeholder="t('Parking, food, decoration…')" />
                </label>

                <template v-if="instant">
                    <button type="button" class="btn-primary mt-5 w-full" :disabled="busy" @click="payAdvance">{{ t('Book and pay the advance') }}</button>
                    <button type="submit" class="btn-secondary mt-2 w-full" :disabled="busy">{{ t('Ask the place first') }}</button>
                </template>
                <button v-else type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ busy ? t('Please wait…') : t('Send enquiry') }}</button>
            </form>
        </div>
    </Teleport>
</template>

<style scoped>
.hb-chip { @apply h-9 shrink-0 rounded-full border border-surface-variant/60 bg-surface-container-lowest px-3.5 text-[13px] font-semibold text-on-surface-variant; }
.hb-chip.on { @apply border-on-surface bg-on-surface text-white; }
.hb-nav { @apply flex h-9 w-9 items-center justify-center rounded-full hover:bg-surface-container disabled:opacity-30; }
.hb-day { @apply relative mx-auto flex h-10 w-full max-w-[44px] items-center justify-center rounded-xl text-[14px] font-semibold text-on-surface; }
.hb-day.free { @apply bg-secondary/10 text-secondary; }
.hb-day.some { @apply bg-amber-100 text-amber-800; }
.hb-day.full { @apply bg-surface-container text-on-surface-variant/60 line-through; }
.hb-day.past, .hb-day.none { @apply text-on-surface-variant/30; }
.hb-day.mine { @apply ring-2 ring-primary/50; }
.hb-day.sel { @apply bg-primary text-white no-underline; }
.hb-key { @apply inline-block h-2.5 w-2.5 rounded-sm; }
.hb-key.free { @apply bg-secondary/30; }
.hb-key.some { @apply bg-amber-200; }
.hb-key.full { @apply bg-surface-container; }
.hb-label { @apply mt-3 block text-[13px] font-semibold text-on-surface-variant; }
</style>
