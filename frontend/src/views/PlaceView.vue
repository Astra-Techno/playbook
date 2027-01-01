<script setup>
// A business page for every kind that is not a sports venue: hall, caterer, salon, AC service,
// tuition… What it offers, how to reach it, its licence, and the part its booking model needs
// (sessions, a price on request, a menu by time, home visits or class batches).
// Booking on the web comes in later PRs (docs/admin/DASHBOARD.md); until then the page sends
// the customer to the app. Sports venues keep their own page at /courts/:id.
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { BadgeCheck, Clock, Home, Zap, Smartphone, IndianRupee, Mail, Wallet } from 'lucide-vue-next'
import { rupees, clockRange, clock } from '../utils/format'
import { hhmm, weekday } from '../utils/when'
import { detailLines, termsLine, licenceLine, bookingModel } from '../utils/place'
import { t, label, lang } from '../i18n'
import HallBooking from '../components/place/HallBooking.vue'
import ServiceBooking from '../components/place/ServiceBooking.vue'
import TimeBooking from '../components/place/TimeBooking.vue'
import ClassBooking from '../components/place/ClassBooking.vue'
import PlaceHero from '../components/place/PlaceHero.vue'
import PlaceReviews from '../components/place/PlaceReviews.vue'
import PlaceKnow from '../components/place/PlaceKnow.vue'
import PlaceBookBar from '../components/place/PlaceBookBar.vue'
import { placeStats, capacityStat, sharePlace, comingDates } from '../utils/placePage'
import { calendarDays, ym } from '../utils/hall'

const route = useRoute()
const router = useRouter()
const data = ref(null)
const fields = ref([])
const failed = ref(false)

const place = computed(() => data.value?.place || {})
const category = computed(() => data.value?.category || {})
const profile = computed(() => data.value?.profile || {})
const model = computed(() => bookingModel(data.value))
const broken = ref([])
// Cover first, then the gallery, without repeats (the cover is often the gallery's first photo too).
const photos = computed(() => [...new Set([place.value.image_url, ...(place.value.photos || []).map(p => p?.url || p)])].filter(src => src && !broken.value.includes(src)))
const details = computed(() => detailLines(profile.value.details, fields.value, t))
const terms = computed(() => termsLine(profile.value, lang.value === 'ta'))
const licence = computed(() => licenceLine(place.value.licence))
const hours = computed(() => data.value?.appointment || data.value?.visit || null)
const menu = computed(() => (hours.value?.menu || []).filter(m => m.active !== false))
const sessions = computed(() => data.value?.sessions || [])
const batches = computed(() => data.value?.class?.batches || [])
// Only courses (like 15 driving classes): their fee is paid once, not each month.
const onlyCourses = computed(() => batches.value.length > 0 && batches.value.every(b => b.course))

async function load() {
    data.value = null
    failed.value = false
    try {
        const res = await axios.get(`/places/${route.params.id}`)
        // A sports venue has its own page, with slots to book.
        if (res.data?.category?.model === 'slot') { router.replace(`/courts/${route.params.id}`); return }
        data.value = res.data
        try {
            const cats = await axios.get('/places/categories')
            fields.value = (cats.data?.categories || []).find(c => c.key === res.data?.category?.key)?.details || []
        } catch { fields.value = [] }
    } catch (e) {
        // /places serves every kind but sports; a sports venue's link opens its own page.
        if (e.response?.status === 404) {
            try {
                await axios.get(`/courts/${route.params.id}`)
                router.replace(`/courts/${route.params.id}`)
                return
            } catch { /* not a sports venue either */ }
        }
        failed.value = true
    }
}
onMounted(load)
watch(() => route.params.id, (id) => { if (id) load() })

const closedDays = computed(() => (hours.value?.closed_days || []).map(weekday).join(', '))
const sessionTime = (s) => (s.starts_day_before
    ? `${clock(`2000-01-01 ${s.start_time}`)} ${t('the day before')} – ${clock(`2000-01-01 ${s.end_time}`)}`
    : clockRange(`2000-01-01 ${s.start_time}`, `2000-01-01 ${s.end_time}`) + (s.ends_next_day ? ` ${t('(next day)')}` : ''))
const booksHere = computed(() => (model.value === 'session' && sessions.value.length > 0) || model.value === 'quote'
    || ((model.value === 'appointment' || model.value === 'visit') && menu.value.length > 0)
    || (model.value === 'class' && batches.value.length > 0))

// The top and the bottom bar, as in the app: the kind's own number, its lowest price and the next step.
const lowest = (list) => list.map(Number).filter(n => n > 0).sort((a, b) => a - b)[0] || null
const fromPrice = computed(() => ({
    session: lowest(sessions.value.map(s => s.price)),
    quote: lowest([data.value?.service?.price_from]),
    appointment: lowest(menu.value.map(m => m.price)),
    visit: lowest(menu.value.map(m => m.price)),
    class: lowest(batches.value.map(b => b.fee)),
}[model.value] || null))
const middle = computed(() => {
    if (model.value === 'session' || model.value === 'quote') return capacityStat(profile.value.capacity, category.value.capacity_label, t)
    if (model.value === 'class') return batches.value.length ? { value: String(batches.value.length), label: batches.value.length === 1 ? t('batch open') : t('batches open') } : null
    return fromPrice.value ? { value: rupees(fromPrice.value), label: t('starting price') } : null
})
const stats = computed(() => placeStats(data.value?.summary, middle.value, t))
const where = computed(() => (model.value === 'visit'
    ? [t('Comes to your address'), hours.value?.area_km ? t('Travels up to {0} km').replace('{0}', hours.value.area_km) : ''].filter(Boolean).join(' · ')
    : place.value.location || ''))
const bar = computed(() => ({
    session: { unit: t('a session'), note: profile.value.instant_booking ? t('Book online') : t('Free to enquire'), label: t('Check dates') },
    quote: { unit: '', note: t('Free to enquire'), label: t('Check dates') },
    appointment: hours.value?.tokens ? { unit: '', note: t('Pay at the clinic'), label: t('Take a token') } : { unit: '', note: t('Pay at the shop'), label: t('Book a time') },
    visit: { unit: '', note: t('Pay after the work'), label: t('Book a visit') },
    class: { unit: onlyCourses.value ? t('for the course') : t('a month'), note: t('Pay at the class'), label: t('See batches') },
}[model.value] || null))
const know = computed(() => {
    const rows = []
    if (model.value === 'session' || model.value === 'quote') {
        if (terms.value) rows.push({ icon: IndianRupee, title: terms.value })
        rows.push(profile.value.instant_booking && model.value === 'session'
            ? { icon: Zap, title: t('Book online right away'), sub: t('Or ask the place first') }
            : { icon: Mail, title: t('Send an enquiry first'), sub: model.value === 'quote' ? t('They reply with a price') : t('The place replies with its price') })
        if (model.value === 'session' && sessions.value.length) rows.push({ icon: Clock, title: t('Sessions'), sub: [...new Set(sessions.value.map(s => `${s.name} ${sessionTime(s)}`))].join(' · ') })
        if (model.value === 'quote' && data.value?.service?.area_km) rows.push({ icon: Home, title: t('Serves within') + ` ${data.value.service.area_km} km` })
    }
    if ((model.value === 'appointment' || model.value === 'visit') && hours.value) {
        rows.push({ icon: Clock, title: `${hhmm(hours.value.open_time)} – ${hhmm(hours.value.close_time)}`, sub: closedDays.value ? `${t('Closed on')} ${closedDays.value}` : '' })
        rows.push(model.value === 'visit'
            ? { icon: Wallet, title: t('Pay after the work'), sub: t('Pick a day and when they should arrive') }
            : hours.value?.tokens ? { icon: Wallet, title: t('Pay at the clinic'), sub: t('Take a token in the app') } : { icon: Wallet, title: t('Pay at the shop'), sub: t('Book a time in the app') })
    }
    if (model.value === 'class') rows.push({ icon: Wallet, title: t('Pay the fee at the class'), sub: onlyCourses.value ? t('Once for the course, to the teacher') : t('Each month, to the teacher') })
    return rows
})
const bookAt = ref(null)
const hall = ref(null)

// A hall's next dates (this month and next) for the strip under the highlights, as in the app.
const soon = ref({})
async function loadSoon() {
    soon.value = {}
    if (model.value !== 'session') return
    const now = new Date()
    const out = {}
    for (const m of [new Date(now.getFullYear(), now.getMonth(), 1), new Date(now.getFullYear(), now.getMonth() + 1, 1)]) {
        try {
            const res = await axios.get(`/places/${route.params.id}/calendar`, { params: { month: ym(m), ...(data.value?.spaces?.[0]?.id ? { sub_court_id: data.value.spaces[0].id } : {}) } })
            Object.assign(out, calendarDays(res.data))
        } catch { /* the calendar below says what went wrong */ }
    }
    soon.value = out
}
watch(data, (d) => { if (d) loadSoon() })
const dates = computed(() => comingDates(soon.value, new Date(), t))
const DAYS = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT']
const dayOf = (d) => t(DAYS[new Date(`${d}T00:00:00`).getDay()])
const pickDate = (d) => { hall.value?.openDate(d); toBooking() }
const toBooking = () => bookAt.value?.scrollIntoView({ behavior: 'smooth', block: 'start' })
const share = () => sharePlace(place.value.name, `/places/${route.params.id}`)

const howToPay = computed(() => ({
    appointment: t('Pay at the shop after the service.'),
    visit: t('Pay after the work is done.'),
    quote: t('Send your date and get a price.'),
}[model.value] || terms.value))
</script>

<template>
    <div class="min-h-full bg-cream pb-28">
        <Teleport v-if="data" to="#header-subject">{{ place.name }}</Teleport>

        <div v-if="failed" class="px-5 py-16 text-center">
            <p class="text-[15px] text-on-surface-variant">{{ t('This business could not be loaded.') }}</p>
            <button type="button" class="btn-secondary mt-4" @click="load">{{ t('Try again') }}</button>
        </div>

        <div v-else-if="!data" class="space-y-3 px-5 pt-4" aria-busy="true">
            <div class="h-52 animate-pulse rounded-3xl bg-surface-container" />
            <div class="h-6 w-2/3 animate-pulse rounded bg-surface-container" />
            <div class="h-4 w-1/2 animate-pulse rounded bg-surface-container" />
        </div>

        <template v-else>
            <PlaceHero :photos="photos" :kind="label(category)" :name="place.name" :where="where" :stats="stats"
                :place="place" :show-directions="model !== 'visit'" :save-id="place.id"
                :verified="!!place.is_verified" :place-id="place.id" @share="share" />

            <!-- Licence -->
            <div v-if="licence" class="mx-5 mt-5 flex gap-3 rounded-2xl border border-secondary/30 bg-secondary/5 p-3.5">
                <BadgeCheck :size="22" class="shrink-0 text-secondary" />
                <div>
                    <p class="text-[14px] font-bold text-on-surface">{{ t('Licence checked by Reservd') }}</p>
                    <p class="mt-0.5 text-[13px] text-on-surface-variant">{{ licence }}</p>
                </div>
            </div>

            <section v-if="details.length" class="place-block">
                <h2 class="place-h">{{ t('Highlights') }}</h2>
                <ul class="flex flex-wrap gap-2">
                    <li v-for="d in details" :key="d" class="rounded-full border border-outline-variant bg-white px-3 py-1.5 text-[13px] font-semibold text-on-surface">{{ d }}</li>
                </ul>
            </section>

            <section v-if="dates.length" class="mt-6">
                <div class="flex items-end justify-between px-5">
                    <h2 class="place-h">{{ t('Coming dates') }}</h2>
                    <button type="button" class="mb-2.5 text-[14px] font-bold text-primary" @click="toBooking">{{ t('Full calendar') }}</button>
                </div>
                <div class="flex gap-2 overflow-x-auto px-5 scrollbar-hide">
                    <button v-for="d in dates" :key="d.date" type="button" :disabled="d.state === 'full'" @click="pickDate(d.date)"
                        class="flex h-[84px] w-[76px] shrink-0 flex-col items-center justify-center rounded-[14px] border-[1.5px]"
                        :class="d.state === 'full' ? 'border-[#EFE9DC] bg-[#EFE9DC]' : d.state === 'free' ? 'border-secondary bg-white' : 'border-outline-variant bg-white'">
                        <span class="text-[11px] font-bold text-on-surface-variant">{{ dayOf(d.date) }}</span>
                        <span class="text-[20px] font-extrabold" :class="d.state === 'full' ? 'text-on-surface-variant' : 'text-on-surface'">{{ Number(d.date.slice(8)) }}</span>
                        <span class="max-w-full truncate px-1 text-[11px] font-extrabold" :class="d.state === 'full' ? 'text-on-surface-variant' : d.state === 'free' ? 'text-secondary' : 'text-[#B45309]'">{{ d.word }}</span>
                    </button>
                </div>
            </section>

            <!-- Booking, by its booking model -->
            <div ref="bookAt" class="scroll-mt-20">

                <section v-if="(model === 'appointment' || model === 'visit') && hours && !menu.length" class="place-block">
                    <p class="rounded-2xl bg-[#FFF4E5] p-3.5 text-[13.5px] text-on-surface">{{ t('No services listed yet. Call them to book.') }}</p>
                </section>

                <ClassBooking v-if="model === 'class' && batches.length" :place="place" :batches="batches" />

                <!-- Booking on the web: halls by the session, services by the date -->
                <HallBooking v-if="model === 'session' && sessions.length" ref="hall" :place="place" :spaces="data.spaces || []" :instant="!!profile.instant_booking" :look="{ kind: label(category), photo: photos[0] || '' }" />
                <ServiceBooking v-if="model === 'quote'" :place="place" :kind="category.key || ''" :site-visit="data?.service?.site_visit === true" />
                <TimeBooking v-if="(model === 'appointment' || model === 'visit') && hours && (menu.length || hours.tokens)" :place="place" :hours="hours" :visit="model === 'visit'" />
            </div>

            <section v-if="place.description" class="place-block">
                <h2 class="place-h">{{ t('About') }}</h2>
                <p class="whitespace-pre-line text-[14.5px] leading-relaxed text-on-surface-variant">{{ place.description }}</p>
            </section>
            <PlaceReviews v-if="data.summary?.reviews" :summary="data.summary" class="place-block" />
            <PlaceKnow :rows="know" :place="model === 'visit' ? null : place" class="place-block" />
        </template>

        <PlaceBookBar v-if="data && booksHere && bar" :price="fromPrice ? rupees(fromPrice) : ''" :unit="bar.unit" :note="bar.note" :label="bar.label" @go="toBooking" />

        <!-- Booking in the app, for the kinds the web can't book yet -->
        <div v-if="data && !booksHere" class="fixed inset-x-0 bottom-0 z-30 mx-auto max-w-[430px] border-t border-surface-variant/40 bg-white/95 px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 backdrop-blur">
            <p v-if="howToPay" class="mb-2 flex items-center gap-1.5 text-[12.5px] text-on-surface-variant">
                <Zap v-if="profile.instant_booking" :size="13" class="text-secondary" />{{ howToPay }}
            </p>
            <button type="button" class="btn-primary flex w-full items-center justify-center gap-2" @click="router.push('/download')">
                <Smartphone :size="18" />{{ t('Book on the Reservd app') }}
            </button>
            <p class="mt-1.5 text-center text-[11.5px] text-on-surface-variant">{{ t('Booking on the website is coming soon. Book now in the Reservd app.') }}</p>
        </div>
    </div>
</template>

<style scoped>
.place-block { @apply mt-6 px-5; }
.place-h { @apply mb-2.5 text-[19px] font-extrabold text-on-surface; }
</style>
