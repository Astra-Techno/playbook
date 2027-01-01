<script setup>
// A wedding or event service (caterer, decorator, photographer…): pick the dates and hours of
// the event, say where it is, and send an enquiry; up to two more of the same kind can get it
// too, to compare prices. They reply with a price; the customer pays it from My enquiries.
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { ChevronLeft, ChevronRight, X } from 'lucide-vue-next'
import { useAuthStore } from '../../stores/auth'
import { useToastStore } from '../../stores/toast'
import { friendlyDay } from '../../utils/format'
import { monthWeeks, calendarDays, serviceDayState, serviceEnquiryBody, hoursLine, eventSessions, eventSessionOf, eventTypes, bookedHalls, myEnquiries, otherChoices, maxSeveral, ym, ymd, visitWindows, siteVisitDays } from '../../utils/hall'
import { savedSpot } from '../../utils/where'
import { t, lang } from '../../i18n'

const props = defineProps({ place: { type: Object, required: true }, kind: { type: String, default: '' }, siteVisit: { type: Boolean, default: false } })
const auth = useAuthStore()
const toast = useToastStore()
const route = useRoute()
const router = useRouter()

const today = new Date()
const month = ref(new Date(today.getFullYear(), today.getMonth(), 1))
const days = ref({})
const dates = ref([]) // [{ date, from, to }]
const sheet = ref(false)
const busy = ref(false)
const form = ref({ event: '', guests: '', where: '', message: '' })
// Painters, masons, CCTV, solar…: the job is at the customer's site, which the business may want to see first.
const homeWork = computed(() => props.siteVisit)
const visit = ref({ on: false, date: '', window: 'morning' })
const visitDays = computed(() => (dates.value.length ? siteVisitDays([...dates.value].map(d => d.date).sort()[0]) : []))
const halls = ref([])
const hall = ref(null)
const others = ref([])
const also = ref([])

const weeks = computed(() => monthWeeks(month.value))
const monthName = computed(() => month.value.toLocaleString(lang.value === 'ta' ? 'ta-IN' : 'en-IN', { month: 'long', year: 'numeric' }))
const canGoBack = computed(() => month.value > new Date(today.getFullYear(), today.getMonth(), 1))
const times = Array.from({ length: 48 }, (_, i) => `${String(Math.floor(i / 2)).padStart(2, '0')}:${i % 2 ? '30' : '00'}`)

async function load() {
    try {
        const res = await axios.get(`/places/${props.place.id}/calendar`, { params: { month: ym(month.value) } })
        days.value = calendarDays(res.data)
    } catch { days.value = {} }
}
onMounted(load)
watch(month, load)

const shift = (n) => { month.value = new Date(month.value.getFullYear(), month.value.getMonth() + n, 1) }
const state = (d) => (d ? serviceDayState(days.value[ymd(d)]) : 'none')
const isPicked = (d) => dates.value.some(x => x.date === ymd(d))
function toggle(d) {
    if (state(d) !== 'free') return
    const key = ymd(d)
    if (isPicked(d)) dates.value = dates.value.filter(x => x.date !== key)
    else if (dates.value.length >= 7) toast.error('Choose up to 7 dates')
    else {
        // A new date starts with the hours of the last one chosen: most events keep the same times.
        const last = dates.value.at(-1)
        dates.value = [...dates.value, { date: key, from: last?.from ?? '06:00', to: last?.to ?? '22:00', custom: last?.custom ?? false }].sort((a, b) => a.date.localeCompare(b.date))
    }
}
const sessionOf = (d) => (d.custom ? null : eventSessionOf(d.from, d.to))
function useSession(d, s) { d.from = s[2]; d.to = s[3]; d.custom = false }

async function next() {
    if (!auth.isLoggedIn) { router.push({ path: '/login', query: { back: route.fullPath } }); return }
    sheet.value = true
    visit.value = { on: false, date: visitDays.value[1] || visitDays.value[0] || '', window: 'morning' }
    if (homeWork.value) return
    const wanted = new Set(dates.value.map(d => d.date))
    try {
        const res = await axios.get('/enquiries/mine')
        halls.value = bookedHalls(myEnquiries(res.data)).sort((a, b) => Number(b.dates.some(x => wanted.has(x))) - Number(a.dates.some(x => wanted.has(x))))
        hall.value ??= halls.value.find(h => h.dates.some(x => wanted.has(x)))?.placeId ?? null
    } catch { halls.value = [] }
    if (!props.kind) return
    const spot = savedSpot() || (props.place.lat ? { lat: props.place.lat, lng: props.place.lng } : {})
    try {
        const res = await axios.get('/places', { params: { category: props.kind, date: dates.value[0].date, ...spot } })
        others.value = otherChoices(res.data, props.place.id)
    } catch { others.value = [] }
}

function toggleAlso(id) {
    if (also.value.includes(id)) also.value = also.value.filter(x => x !== id)
    else if (also.value.length < maxSeveral - 1) also.value = [...also.value, id]
}

async function send() {
    const r = serviceEnquiryBody({ dates: dates.value, eventType: form.value.event, guests: form.value.guests, message: form.value.message, venueCourtId: homeWork.value ? null : hall.value, venueText: form.value.where,
        homeWork: homeWork.value, siteVisit: homeWork.value && visit.value.on && visit.value.date ? { date: visit.value.date, window: visit.value.window } : null })
    if (r.error) { toast.error(r.error); return }
    busy.value = true
    try {
        if (!also.value.length) {
            await axios.post(`/places/${props.place.id}/enquiries`, r.body)
            toast.success('Enquiry sent. They will reply with a price.')
        } else {
            const res = await axios.post('/enquiries/several', { ...r.body, place_ids: [props.place.id, ...also.value] })
            toast.success(res.data?.message || 'Enquiries sent.')
            const refused = (res.data?.refused || []).map(x => `${x.place}: ${x.message}`)
            if (refused.length) toast.error(refused.join('\n'))
        }
        sheet.value = false
        dates.value = []
        router.push('/enquiries')
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || 'The enquiry could not be sent.')
    } finally { busy.value = false }
}
</script>

<template>
    <section class="mt-6 px-5" aria-labelledby="sv-h">
        <h2 id="sv-h" class="mb-2.5 text-[17px] font-bold text-on-surface">{{ t('Pick your dates') }}</h2>
        <div class="rounded-2xl border border-surface-variant/50 p-3">
            <div class="mb-2 flex items-center justify-between">
                <button type="button" class="sv-nav" :disabled="!canGoBack" aria-label="Previous month" @click="shift(-1)"><ChevronLeft :size="18" /></button>
                <p class="text-[15px] font-bold text-on-surface">{{ monthName }}</p>
                <button type="button" class="sv-nav" aria-label="Next month" @click="shift(1)"><ChevronRight :size="18" /></button>
            </div>
            <table class="w-full table-fixed text-center">
                <thead><tr><th v-for="(d, i) in ['M', 'T', 'W', 'T', 'F', 'S', 'S']" :key="i" class="pb-1 text-[11px] font-semibold text-on-surface-variant">{{ d }}</th></tr></thead>
                <tbody>
                    <tr v-for="(w, i) in weeks" :key="i">
                        <td v-for="(d, j) in w" :key="j" class="p-0.5">
                            <button v-if="d" type="button" class="sv-day" :class="[state(d), { sel: isPicked(d) }]" :disabled="state(d) !== 'free'"
                                :aria-pressed="isPicked(d)" :aria-label="`${d.getDate()} ${monthName}, ${state(d)}`" @click="toggle(d)">{{ d.getDate() }}</button>
                        </td>
                    </tr>
                </tbody>
            </table>
            <p class="mt-2 flex gap-3 text-[11.5px] text-on-surface-variant">
                <span class="inline-flex items-center gap-1"><i class="inline-block h-2.5 w-2.5 rounded-sm bg-secondary/30" />{{ t('Free') }}</span>
                <span class="inline-flex items-center gap-1"><i class="inline-block h-2.5 w-2.5 rounded-sm bg-surface-container" />{{ t('Booked') }}</span>
            </p>
        </div>

        <ul v-if="dates.length" class="mt-3 space-y-2">
            <li v-for="d in dates" :key="d.date" class="flex flex-wrap items-center gap-2 rounded-2xl border border-surface-variant/50 p-3">
                <p class="w-full text-[14.5px] font-bold text-on-surface sm:w-auto sm:flex-1">{{ friendlyDay(`${d.date} 00:00:00`) }}</p>
                <!-- One tap for the usual parts of the day; "Other time" opens the two clocks. -->
                <div class="flex w-full flex-wrap gap-1.5">
                    <button v-for="s in eventSessions" :key="s[0]" type="button" class="sv-chip" :class="{ on: sessionOf(d) === s[0] }" :aria-pressed="sessionOf(d) === s[0]" @click="useSession(d, s)">{{ t(s[1]) }}</button>
                    <button type="button" class="sv-chip" :class="{ on: sessionOf(d) === null }" :aria-pressed="sessionOf(d) === null" @click="d.custom = true">{{ t('Other time') }}</button>
                </div>
                <template v-if="sessionOf(d) === null">
                    <select v-model="d.from" class="sv-time" :aria-label="`From, ${d.date}`"><option v-for="x in times" :key="x" :value="x">{{ hoursLine(x, x).split(' – ')[0] }}</option></select>
                    <span class="text-[13px] text-on-surface-variant">{{ t('to') }}</span>
                    <select v-model="d.to" class="sv-time" :aria-label="`To, ${d.date}`"><option v-for="x in times" :key="x" :value="x">{{ hoursLine(x, x).split(' – ')[0] }}</option></select>
                    <span v-if="d.to <= d.from" class="text-[12px] text-on-surface-variant">{{ t('(next day)') }}</span>
                </template>
                <span v-else class="text-[12px] text-on-surface-variant">{{ hoursLine(d.from, d.to) }}</span>
                <button type="button" class="ml-auto rounded-full p-1.5 hover:bg-surface-container" :aria-label="`Remove ${d.date}`" @click="dates = dates.filter(x => x.date !== d.date)"><X :size="16" /></button>
            </li>
        </ul>
    </section>

    <div v-if="dates.length" class="fixed inset-x-0 bottom-0 z-30 mx-auto flex max-w-[430px] items-center gap-3 border-t border-surface-variant/40 bg-white/95 px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 backdrop-blur">
        <div class="min-w-0 flex-1">
            <p class="text-[15px] font-bold text-on-surface">{{ dates.length === 1 ? t('1 date') : `${dates.length} ${t('dates')}` }}</p>
            <p class="text-[12px] text-on-surface-variant">{{ t('They reply with a price') }}</p>
        </div>
        <button type="button" class="btn-primary shrink-0" @click="next">{{ t('Send enquiry') }}</button>
    </div>

    <Teleport to="body">
        <div v-if="sheet" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="sheet = false">
            <form role="dialog" aria-modal="true" aria-labelledby="sve-h" class="max-h-[92vh] w-full max-w-[430px] overflow-y-auto rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl"
                @submit.prevent="send">
                <div class="flex items-start justify-between">
                    <h2 id="sve-h" class="text-[20px] font-bold text-on-surface">{{ homeWork ? t('Your work') : t('Your event') }}</h2>
                    <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" aria-label="Close" @click="sheet = false"><X :size="20" /></button>
                </div>
                <p v-for="d in dates" :key="d.date" class="mt-0.5 text-[13.5px] text-on-surface-variant">{{ friendlyDay(`${d.date} 00:00:00`) }} · {{ hoursLine(d.from, d.to) }}</p>

                <template v-if="homeWork">
                <label class="sv-label">{{ t('What work?') }}<input v-model="form.event" class="input-field mt-1" maxlength="60" :placeholder="t('Paint a 2BHK house, tile the kitchen…')" required /></label>
                <label class="sv-label">{{ t('Address of the site') }}<input v-model="form.where" class="input-field mt-1" maxlength="200" :placeholder="t('House or shop address, town')" required /></label>
                <label class="mt-4 flex items-start gap-3 rounded-2xl border border-surface-variant/70 p-3">
                    <input v-model="visit.on" type="checkbox" class="mt-1 h-5 w-5 accent-[#16284C]" :disabled="!visitDays.length" />
                    <span><span class="block text-[14.5px] font-bold text-on-surface">{{ t('Visit my place first') }}</span>
                        <span class="block text-[13px] text-on-surface-variant">{{ t('They come to see the site, then send the price. Free, no booking yet.') }}</span></span>
                </label>
                <template v-if="visit.on">
                    <div class="mt-3 flex flex-wrap gap-2">
                        <button v-for="d in visitDays" :key="d" type="button" class="sv-chip" :class="{ on: visit.date === d }" @click="visit.date = d">{{ friendlyDay(`${d} 00:00:00`) }}</button>
                    </div>
                    <div class="mt-2 flex flex-wrap gap-2">
                        <button v-for="[key, hours] in visitWindows" :key="key" type="button" class="sv-chip" :class="{ on: visit.window === key }" @click="visit.window = key"><span class="capitalize">{{ t(key) }}</span> · {{ hours }}</button>
                    </div>
                </template>
                </template>
                <template v-else>
                <div class="mt-4 flex flex-wrap gap-2">
                    <button v-for="e in eventTypes" :key="e" type="button" class="sv-chip" :class="{ on: form.event === e }" @click="form.event = e">{{ t(e) }}</button>
                </div>
                <label class="sv-label">{{ t('Event') }}<input v-model="form.event" class="input-field mt-1" maxlength="60" :placeholder="t('Wedding, engagement, puja…')" required /></label>
                <label class="sv-label">{{ t('Guests (optional)') }}<input v-model="form.guests" class="input-field mt-1" inputmode="numeric" pattern="[0-9]*" /></label>

                <p class="sv-label">{{ t('Where is the event?') }}</p>
                <div v-if="halls.length" class="mt-1 flex flex-wrap gap-2">
                    <button v-for="h in halls" :key="h.placeId" type="button" class="sv-chip" :class="{ on: hall === h.placeId }" @click="hall = h.placeId">{{ h.name }}</button>
                    <button type="button" class="sv-chip" :class="{ on: hall === null }" @click="hall = null">{{ t('Another place') }}</button>
                </div>
                <input v-if="hall === null" v-model="form.where" class="input-field mt-2" maxlength="200" :placeholder="t('Hall name or house address, town')" :aria-label="t('Address of the event')" />
                </template>

                <label class="sv-label">{{ t('Message (optional)') }}<textarea v-model="form.message" class="input-field mt-1 min-h-[84px]" maxlength="500" :placeholder="homeWork ? t('Rooms, size, anything they should know…') : t('Menu, style, anything they should know…')" /></label>

                <template v-if="others.length">
                    <p class="sv-label">{{ t('Ask others too') }}</p>
                    <p class="mt-0.5 text-[12.5px] text-on-surface-variant">{{ t('Compare prices: up to 2 more get the same enquiry. When you pay one, the others are told and your dates there are freed.') }}</p>
                    <div class="mt-2 flex flex-wrap gap-2">
                        <button v-for="p in others" :key="p.id" type="button" class="sv-chip" :class="{ on: also.includes(p.id) }"
                            :disabled="!also.includes(p.id) && also.length >= maxSeveral - 1" :aria-pressed="also.includes(p.id)" @click="toggleAlso(p.id)">
                            {{ p.name }}<template v-if="p.distance_km != null"> · {{ p.distance_km }} km</template>
                        </button>
                    </div>
                </template>

                <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">
                    {{ busy ? t('Please wait…') : also.length ? `${t('Send to')} ${also.length + 1}` : t('Send enquiry') }}
                </button>
            </form>
        </div>
    </Teleport>
</template>

<style scoped>
.sv-nav { @apply flex h-9 w-9 items-center justify-center rounded-full hover:bg-surface-container disabled:opacity-30; }
.sv-day { @apply mx-auto flex h-10 w-full max-w-[44px] items-center justify-center rounded-xl text-[14px] font-semibold text-on-surface-variant/30; }
.sv-day.free { @apply bg-secondary/10 text-secondary; }
.sv-day.full { @apply bg-surface-container text-on-surface-variant/60 line-through; }
.sv-day.sel { @apply bg-primary text-white no-underline; }
.sv-time { @apply h-9 rounded-lg border border-surface-variant/60 bg-white px-2 text-[13.5px] font-semibold; }
.sv-chip { @apply h-9 shrink-0 rounded-full border border-surface-variant/60 bg-surface-container-lowest px-3.5 text-[13px] font-semibold text-on-surface-variant disabled:opacity-40; }
.sv-chip.on { @apply border-on-surface bg-on-surface text-white; }
.sv-label { @apply mt-3 block text-[13px] font-semibold text-on-surface-variant; }
</style>
