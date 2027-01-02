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
import { monthWeeks, calendarDays, serviceDayState, serviceEnquiryBody, hoursLine, mealTimes, functionPlans, functionPlan, serviceDate, toggleMeal, syncHours, planNote, eventTypes, bookedHalls, myEnquiries, otherChoices, maxSeveral, ym, ymd, visitWindows, siteVisitDays } from '../../utils/hall'
import { savedSpot } from '../../utils/where'
import { linkFill } from '../../utils/timeslots'
import { t, lang } from '../../i18n'
import AskBox from './AskBox.vue'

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
onMounted(async () => {
    await load()
    // Opened from an AI assistant's confirm link: fill in its choices (the customer still sends the enquiry).
    const fromLink = linkFill(route.query)
    if (fromLink?.expired) toast.info(t('This link has expired. Pick below.'))
    else if (fromLink) applyAsk(fromLink)
})
watch(month, load)

const shift = (n) => { month.value = new Date(month.value.getFullYear(), month.value.getMonth() + n, 1) }
const state = (d) => (d ? serviceDayState(days.value[ymd(d)]) : 'none')
const isPicked = (d) => dates.value.some(x => x.date === ymd(d))
// The function chosen first ("Wedding"…), which plans the dates and meals; null for none.
const fn = ref(null)
const open = (key) => key >= ymd(today) && (!days.value[key] || serviceDayState(days.value[key]) === 'free')
function plan(main) { dates.value = functionPlan(fn.value, main, open) }
function toggle(d) {
    if (state(d) !== 'free' && !isPicked(d)) return
    const key = ymd(d)
    if (isPicked(d)) dates.value = dates.value.filter(x => x.date !== key)
    // The first date of a known function brings the whole plan (a wedding adds the reception).
    else if (!dates.value.length && functionPlans[fn.value]) plan(key)
    else if (dates.value.length >= 7) toast.error('Choose up to 7 dates')
    else {
        // A new date starts with the meals (or hours) of the last one chosen: most events keep them.
        const last = dates.value.at(-1)
        const next = !last ? serviceDate(key) : last.meals.length ? serviceDate(key, last.meals) : { date: key, meals: [], part: '', from: last.from, to: last.to }
        dates.value = [...dates.value, next].sort((a, b) => a.date.localeCompare(b.date))
    }
}
function pickFunction(f) {
    fn.value = fn.value === f ? null : f
    // Dates already chosen are planned again around the main (last) date.
    if (dates.value.length && functionPlans[fn.value]) plan(dates.value.map(x => x.date).sort().at(-1))
}
function mealTap(d, key) { if (!d.meals.length) { d.meals = [key]; syncHours(d) } else toggleMeal(d, key) }

// The booking assistant's reply: the function, its dates and meals, and guests; then the enquiry, once a
// free date is chosen. What it could not tell is left to pick on the page.
async function applyAsk(reply) {
    const fill = reply?.prefill || {}
    if (fill.function && functionPlans[fill.function]) fn.value = fill.function
    if (fill.guests) form.value.guests = String(fill.guests)
    const date = typeof fill.date === 'string' ? fill.date : null
    if (!date) { toast.info(t('Pick the date below.')); return }
    const [y, m] = date.split('-').map(Number)
    if (y !== month.value.getFullYear() || m !== month.value.getMonth() + 1) { month.value = new Date(y, m - 1, 1); await load() }
    if (!open(date)) { toast.info(t('That date is not free. Pick another below.')); return }
    if (functionPlans[fn.value]) plan(date)
    else dates.value = [serviceDate(date)]
    // Meals they named are for the main date; the plan keeps the rest.
    const meals = Array.isArray(fill.meals) ? fill.meals.filter(x => mealTimes.some(mt => mt[0] === x)) : []
    if (meals.length) {
        const main = dates.value.find(x => x.date === date)
        if (main) { main.meals = meals; syncHours(main) }
    }
    await next()
}

async function next() {
    if (!auth.isLoggedIn) { router.push({ path: '/login', query: { back: route.fullPath } }); return }
    sheet.value = true
    if (fn.value) form.value.event = fn.value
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
    const r = serviceEnquiryBody({ dates: dates.value, eventType: form.value.event, guests: form.value.guests, message: [planNote(dates.value, t, (x) => friendlyDay(`${x} 00:00:00`)), form.value.message.trim()].filter(Boolean).join('\n'), venueCourtId: homeWork.value ? null : hall.value, venueText: form.value.where,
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
        <AskBox :place-id="place.id" :hint="homeWork ? t('e.g. paint 2 rooms on 10 Jan') : t('e.g. wedding catering for 300 on 27 Jan')" @reply="applyAsk" />
        <template v-if="!homeWork">
            <h2 class="mb-2.5 text-[17px] font-bold text-on-surface">{{ t("What's the function?") }}</h2>
            <div class="mb-5 flex flex-wrap gap-1.5">
                <button v-for="f in Object.keys(functionPlans)" :key="f" type="button" class="sv-chip" :class="{ on: fn === f }" :aria-pressed="fn === f" @click="pickFunction(f)">{{ t(f) }}</button>
            </div>
        </template>
        <h2 id="sv-h" class="text-[17px] font-bold text-on-surface">{{ fn === 'Wedding' ? t('Pick the muhurtham date') : fn ? t('Pick the date') : t('Pick your dates') }}</h2>
        <p class="mb-2.5 text-[13px] text-on-surface-variant">{{ fn === 'Wedding' ? t('We add the reception the evening before. Change any meal below.') : fn ? t('We fill in the usual meals. Change them below if needed.') : t('Tap the dates of your event, then send one enquiry. They reply with a price.') }}</p>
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
                <p class="w-full text-[14.5px] font-bold text-on-surface sm:w-auto sm:flex-1">{{ friendlyDay(`${d.date} 00:00:00`) }}<template v-if="d.part"> · {{ t(d.part) }}</template></p>
                <!-- Meals on or off (a day can have breakfast and lunch); "Other time" opens the clocks. -->
                <div class="flex w-full flex-wrap gap-1.5">
                    <button v-for="m in mealTimes" :key="m[0]" type="button" class="sv-chip" :class="{ on: d.meals.includes(m[0]) }" :aria-pressed="d.meals.includes(m[0])" @click="mealTap(d, m[0])">{{ t(m[1]) }}</button>
                    <button type="button" class="sv-chip" :class="{ on: !d.meals.length }" :aria-pressed="!d.meals.length" @click="d.meals = []">{{ t('Other time') }}</button>
                </div>
                <template v-if="!d.meals.length">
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
