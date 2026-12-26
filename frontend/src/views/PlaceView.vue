<script setup>
// A business page for every kind that is not a sports venue: hall, caterer, salon, AC service,
// tuition… What it offers, how to reach it, its licence, and the part its booking model needs
// (sessions, a price on request, a menu by time, home visits or class batches).
// Booking on the web comes in later PRs (docs/admin/DASHBOARD.md); until then the page sends
// the customer to the app. Sports venues keep their own page at /courts/:id.
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { MapPin, Phone, Navigation, BadgeCheck, Users, Clock, Home, Zap, Smartphone, CalendarDays } from 'lucide-vue-next'
import { rupees, clockRange, friendlyDay } from '../utils/format'
import { hhmm, weekday } from '../utils/when'
import { detailLines, termsLine, licenceLine, bookingModel } from '../utils/place'
import { t, label, lang } from '../i18n'
import HallBooking from '../components/place/HallBooking.vue'
import ServiceBooking from '../components/place/ServiceBooking.vue'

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
const photos = computed(() => [place.value.image_url, ...(place.value.photos || []).map(p => p?.url || p)].filter(src => src && !broken.value.includes(src)))
const details = computed(() => detailLines(profile.value.details, fields.value))
const terms = computed(() => termsLine(profile.value, lang.value === 'ta'))
const licence = computed(() => licenceLine(place.value.licence))
const hours = computed(() => data.value?.appointment || data.value?.visit || null)
const menu = computed(() => (hours.value?.menu || []).filter(m => m.active !== false))
const sessions = computed(() => data.value?.sessions || [])
const batches = computed(() => data.value?.class?.batches || [])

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

const tel = computed(() => (place.value.contact_phone ? `tel:${String(place.value.contact_phone).replace(/[^\d+]/g, '')}` : null))
const maps = computed(() => (place.value.lat && place.value.lng ? `https://www.google.com/maps/dir/?api=1&destination=${place.value.lat},${place.value.lng}` : null))
const closedDays = computed(() => (hours.value?.closed_days || []).map(weekday).join(', '))
const sessionTime = (s) => clockRange(`2000-01-01 ${s.start_time}`, `2000-01-01 ${s.end_time}`) + (s.ends_next_day ? ' (next day)' : '')
const seatsLeft = (n) => (n > 0 ? `${n} ${n === 1 ? t('seat left') : t('seats left')}` : t('Full'))
const booksHere = computed(() => (model.value === 'session' && sessions.value.length > 0) || model.value === 'quote')
const howToPay = computed(() => ({
    appointment: t('Pay at the shop after the service.'),
    visit: t('Pay after the work is done.'),
    quote: t('Send your date and get a price.'),
}[model.value] || terms.value))
</script>

<template>
    <div class="min-h-full bg-white pb-28">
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
            <!-- Photos -->
            <div v-if="photos.length" class="mt-2 flex snap-x snap-mandatory gap-2 overflow-x-auto px-5 scrollbar-hide">
                <img v-for="(src, i) in photos" :key="i" :src="src" :alt="i === 0 ? place.name : ''" :loading="i ? 'lazy' : 'eager'"
                    class="h-52 w-full shrink-0 snap-center rounded-3xl object-cover" :class="photos.length > 1 ? 'w-[88%]' : ''" @error="broken.push(src)" />
            </div>

            <!-- Name, kind, where -->
            <div class="px-5 pt-4">
                <p class="text-[12.5px] font-bold uppercase tracking-wide text-primary">{{ label(category) }}</p>
                <h1 class="mt-0.5 text-[24px] font-bold leading-tight text-on-surface">{{ place.name }}</h1>
                <p v-if="place.location" class="mt-1 flex items-start gap-1 text-[14px] text-on-surface-variant">
                    <MapPin :size="15" class="mt-0.5 shrink-0" />{{ place.location }}<template v-if="place.landmark">, {{ place.landmark }}</template>
                </p>
                <div class="mt-3 flex flex-wrap gap-2">
                    <a v-if="tel" :href="tel" class="place-act"><Phone :size="15" />{{ t('Call') }}</a>
                    <a v-if="maps" :href="maps" target="_blank" rel="noopener" class="place-act"><Navigation :size="15" />{{ t('Directions') }}</a>
                </div>
            </div>

            <!-- Licence -->
            <div v-if="licence" class="mx-5 mt-4 flex gap-3 rounded-2xl border border-secondary/30 bg-secondary/5 p-3.5">
                <BadgeCheck :size="22" class="shrink-0 text-secondary" />
                <div>
                    <p class="text-[14px] font-bold text-on-surface">{{ t('Licence checked by KoCourt') }}</p>
                    <p class="mt-0.5 text-[13px] text-on-surface-variant">{{ licence }}</p>
                </div>
            </div>

            <!-- What it offers, by its booking model -->
            <section v-if="model === 'session' && sessions.length" class="place-block">
                <h2 class="place-h">{{ t('Halls and spaces') }}</h2>
                <p v-if="profile.capacity" class="mb-2 flex items-center gap-1.5 text-[14px] text-on-surface-variant"><Users :size="15" />{{ profile.capacity }} {{ t('guests') }}</p>
                <ul class="divide-y divide-surface-variant/40 rounded-2xl border border-surface-variant/50">
                    <li v-for="s in sessions" :key="s.id" class="flex items-center justify-between gap-3 p-3.5">
                        <div>
                            <p class="text-[15px] font-bold text-on-surface">{{ s.name }}</p>
                            <p class="text-[13px] text-on-surface-variant">{{ sessionTime(s) }}</p>
                        </div>
                        <p v-if="s.price" class="text-[15px] font-bold text-on-surface">{{ rupees(s.price) }}</p>
                    </li>
                </ul>
            </section>

            <section v-if="model === 'quote'" class="place-block">
                <div class="grid grid-cols-2 gap-3">
                    <div v-if="data.service?.price_from" class="place-stat">
                        <p class="place-stat-k">{{ t('From') }}</p>
                        <p class="place-stat-v">{{ rupees(data.service.price_from) }}</p>
                    </div>
                    <div v-if="data.service?.area_km" class="place-stat">
                        <p class="place-stat-k">{{ t('Serves within') }}</p>
                        <p class="place-stat-v">{{ data.service.area_km }} km</p>
                    </div>
                    <div v-if="profile.capacity" class="place-stat">
                        <p class="place-stat-k">{{ category.capacity_label || t('guests') }}</p>
                        <p class="place-stat-v">{{ profile.capacity }}</p>
                    </div>
                </div>
            </section>

            <section v-if="(model === 'appointment' || model === 'visit') && hours" class="place-block">
                <div class="grid grid-cols-2 gap-3">
                    <div class="place-stat">
                        <p class="place-stat-k flex items-center gap-1"><Clock :size="13" />{{ t('Open') }}</p>
                        <p class="place-stat-v">{{ hhmm(hours.open_time) }} – {{ hhmm(hours.close_time) }}</p>
                    </div>
                    <div v-if="closedDays" class="place-stat">
                        <p class="place-stat-k">{{ t('Closed on') }}</p>
                        <p class="place-stat-v">{{ closedDays }}</p>
                    </div>
                    <div v-if="model === 'visit' && hours.area_km" class="place-stat">
                        <p class="place-stat-k flex items-center gap-1"><Home :size="13" />{{ t('Comes to you within') }}</p>
                        <p class="place-stat-v">{{ hours.area_km }} km</p>
                    </div>
                </div>
                <h2 v-if="menu.length" class="place-h mt-5">{{ t('Menu and prices') }}</h2>
                <ul v-if="menu.length" class="divide-y divide-surface-variant/40 rounded-2xl border border-surface-variant/50">
                    <li v-for="m in menu" :key="m.id" class="flex items-center justify-between gap-3 p-3.5">
                        <div>
                            <p class="text-[15px] font-semibold text-on-surface">{{ m.name }}</p>
                            <p v-if="m.minutes" class="text-[12.5px] text-on-surface-variant">{{ m.minutes }} {{ t('min') }}</p>
                        </div>
                        <p class="text-[15px] font-bold text-on-surface">{{ rupees(m.price) }}</p>
                    </li>
                </ul>
            </section>

            <section v-if="model === 'class' && batches.length" class="place-block">
                <h2 class="place-h">{{ t('Batches') }}</h2>
                <ul class="space-y-3">
                    <li v-for="b in batches" :key="b.id" class="rounded-2xl border border-surface-variant/50 p-3.5">
                        <div class="flex items-start justify-between gap-3">
                            <div class="min-w-0">
                                <p class="text-[15px] font-bold text-on-surface">{{ b.name }}</p>
                                <p v-if="b.for_whom" class="text-[13px] text-on-surface-variant">{{ b.for_whom }}</p>
                            </div>
                            <p v-if="b.fee" class="shrink-0 text-right text-[15px] font-bold text-on-surface">{{ rupees(b.fee) }}<span class="block text-[11.5px] font-medium text-on-surface-variant">{{ t('a month') }}</span></p>
                        </div>
                        <p class="mt-2 flex flex-wrap gap-x-3 gap-y-1 text-[13px] text-on-surface-variant">
                            <span class="inline-flex items-center gap-1"><CalendarDays :size="13" />{{ b.when }}</span>
                            <span>{{ b.mode === 'online' ? t('Online') : t('In person') }}</span>
                            <span v-if="b.starts_on">{{ t('Starts') }} {{ friendlyDay(b.starts_on) }}</span>
                            <span :class="b.left > 0 ? 'font-semibold text-secondary' : 'font-semibold text-error'">{{ seatsLeft(b.left) }}</span>
                        </p>
                    </li>
                </ul>
            </section>

            <!-- Booking on the web: halls by the session, services by the date -->
            <HallBooking v-if="model === 'session' && sessions.length" :place="place" :spaces="data.spaces || []" :instant="!!profile.instant_booking" />
            <ServiceBooking v-if="model === 'quote'" :place="place" :kind="category.key || ''" />

            <!-- About and details -->
            <section v-if="place.description" class="place-block">
                <h2 class="place-h">{{ t('About') }}</h2>
                <p class="whitespace-pre-line text-[14.5px] leading-relaxed text-on-surface-variant">{{ place.description }}</p>
            </section>
            <section v-if="details.length" class="place-block">
                <h2 class="place-h">{{ t('Details') }}</h2>
                <ul class="flex flex-wrap gap-2">
                    <li v-for="d in details" :key="d" class="rounded-full bg-surface-container px-3 py-1.5 text-[13px] font-medium text-on-surface">{{ d }}</li>
                </ul>
            </section>
        </template>

        <!-- Booking in the app, for the kinds the web can't book yet -->
        <div v-if="data && !booksHere" class="fixed inset-x-0 bottom-0 z-30 mx-auto max-w-[430px] border-t border-surface-variant/40 bg-white/95 px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 backdrop-blur">
            <p v-if="howToPay" class="mb-2 flex items-center gap-1.5 text-[12.5px] text-on-surface-variant">
                <Zap v-if="profile.instant_booking" :size="13" class="text-secondary" />{{ howToPay }}
            </p>
            <button type="button" class="btn-primary flex w-full items-center justify-center gap-2" @click="router.push('/download')">
                <Smartphone :size="18" />{{ t('Book on the KoCourt app') }}
            </button>
            <p class="mt-1.5 text-center text-[11.5px] text-on-surface-variant">{{ t('Booking on the website is coming soon. Book now in the KoCourt app.') }}</p>
        </div>
    </div>
</template>

<style scoped>
.place-act { @apply inline-flex h-10 items-center gap-1.5 rounded-full border border-surface-variant/60 px-4 text-[14px] font-bold text-on-surface; }
.place-block { @apply mt-6 px-5; }
.place-h { @apply mb-2.5 text-[17px] font-bold text-on-surface; }
.place-stat { @apply rounded-2xl bg-surface-container-low p-3.5; }
.place-stat-k { @apply text-[12px] font-semibold text-on-surface-variant; }
.place-stat-v { @apply mt-0.5 text-[16px] font-bold text-on-surface; }
</style>
