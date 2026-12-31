<script setup>
// One section of Home (Halls, Wedding services, Beauty, Classes…), laid out like Sports and
// like the app: the menu, a search, what is free today / tomorrow / this weekend, the
// customer's bookings and enquiries, popular in the section, each kind as an icon tile,
// sorts, picture cards, then the places not on KoCourt yet. Sports stays on /sports.
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { MapPin, Users, Search, X, CalendarDays, MessagesSquare, ChevronRight } from 'lucide-vue-next'
import SectionMenu from '../components/home/SectionMenu.vue'
import GhostList from '../components/home/GhostList.vue'
import UpcomingStrip from '../components/home/UpcomingStrip.vue'
import { sections, loadSections, SECTION_TABS, sectionIcon, sectionTint } from '../utils/sections'
import { findSpot } from '../utils/where'
import { useAuthStore } from '../stores/auth'
import { rupees } from '../utils/format'
import { t, label } from '../i18n'
import {
    kindIcon, freeWhen, nearPrice, nearKind, ratingLine, placesMatching,
    FREE_DAYS, dayChip, freeTitle, hasFreeRow, SORTS, sortLabel,
} from '../utils/near'

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const spot = ref(null)
const kind = ref(null)
const places = ref(null)
const failed = ref(false)
const query = ref('')
const sort = ref('nearby')

const key = computed(() => String(route.params.key || ''))
const section = computed(() => sections.value.find(s => s.key === key.value) || null)
const kinds = computed(() => (section.value?.kinds || []).filter(k => k.key))
const title = computed(() => (section.value ? label(section.value) : t(SECTION_TABS[key.value] || key.value)))

onMounted(async () => {
    spot.value = await findSpot()
    await loadSections(spot.value)
})

watch([key, kinds], () => {
    if (!kinds.value.some(k => k.key === kind.value)) kind.value = kinds.value[0]?.key || null
}, { immediate: true })
watch(key, () => { query.value = ''; sort.value = 'nearby'; day.value = 'today' })

// The list: one kind at a time, sorted as chosen (GET /places).
async function load() {
    if (!kind.value) { places.value = []; return }
    places.value = null
    failed.value = false
    try {
        const res = await axios.get('/places', { params: { category: kind.value, sort: sort.value, ...(spot.value || {}) } })
        places.value = res.data?.places || []
    } catch { places.value = []; failed.value = true }
}
watch([kind, spot, sort], load)
const shown = computed(() => placesMatching(places.value || [], query.value))

// Free and popular in this section (GET /explore/near?section=&day=).
const day = ref('today')
const near = ref({ popular: [], free_now: [] })
const nearLoading = ref(true)
let nearRequest = 0
async function loadNear() {
    if (!key.value) return
    const request = ++nearRequest
    nearLoading.value = true
    try {
        const res = await axios.get('/explore/near', { params: { section: key.value, day: day.value, ...(spot.value || {}) } })
        if (request !== nearRequest) return
        near.value = { popular: res.data?.popular || [], free_now: res.data?.free_now || [] }
    } catch {
        if (request === nearRequest) near.value = { popular: [], free_now: [] }
    } finally {
        if (request === nearRequest) nearLoading.value = false
    }
}
watch([key, spot, day], loadNear, { immediate: true })

const distance = (p) => (p.distance_km == null ? '' : `${Number(p.distance_km) < 10 ? Number(p.distance_km).toFixed(1) : Math.round(p.distance_km)} ${t('km away')}`)
const kindTitle = computed(() => {
    if (key.value === 'learning') return t('Classes near you')
    if (key.value === 'home') return t('They come to you')
    if (key.value === 'venues') return t('Book a place for your event')
    if (key.value === 'events') return t('Services for your event')
    return t('Book a time')
})
const open = (p) => router.push(`/places/${p.id}`)
</script>

<template>
    <div class="min-h-full bg-surface pb-8">
        <!-- Search first, under the greeting, as on Sports: narrows the list below -->
        <!-- Slim, the same as the app, so the section cards and what is free show sooner -->
        <label v-if="kinds.length" class="mx-4 mb-0.5 mt-1 flex h-[42px] items-center gap-2.5 rounded-full border border-outline-variant bg-white px-3.5">
            <Search :size="18" class="shrink-0 text-outline" />
            <input v-model="query" type="search" :placeholder="t('Search {0}…').replace('{0}', title.toLowerCase())"
                class="min-w-0 flex-1 bg-transparent text-[13.5px] font-medium outline-none placeholder:text-outline" />
            <button v-if="query" type="button" :aria-label="t('Clear')" class="text-outline" @click="query = ''"><X :size="18" /></button>
        </label>
        <SectionMenu :spot="spot" />
        <UpcomingStrip v-if="auth.isLoggedIn" />

        <div v-if="section && !kinds.length" class="px-5 pt-3">
            <h1 class="text-[22px] font-bold leading-tight text-on-surface">{{ title }}</h1>
            <p class="mt-1 text-[14px] text-on-surface-variant">{{ t('Nothing here takes bookings on KoCourt near you yet.') }}</p>
        </div>

        <template v-if="kinds.length">
            <h1 class="sr-only">{{ title }}</h1>

            <!-- Free today / tomorrow / this weekend -->
            <template v-if="hasFreeRow(key)">
                <h2 class="px-5 pt-5 text-[20px] font-extrabold text-on-surface">{{ freeTitle(day) }}</h2>
                <div class="flex gap-2 overflow-x-auto px-5 pt-2 scrollbar-hide" role="radiogroup" :aria-label="freeTitle(day)">
                    <button v-for="d in FREE_DAYS" :key="d" type="button" role="radio" :aria-checked="day === d"
                        class="h-9 shrink-0 rounded-full border px-4 text-[13.5px] font-bold"
                        :class="day === d ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface'"
                        @click="day = d">{{ dayChip(d) }}</button>
                </div>
                <p v-if="!near.free_now.length" class="px-5 pt-3 text-[14px] text-on-surface-variant">
                    {{ nearLoading ? t('Checking who is free…') : t('Nothing free nearby on that day. Try another day.') }}</p>
                <!-- Big cards, as on Sports' "Free right now": swipe through up to five -->
                <div v-else class="flex snap-x snap-mandatory gap-3 overflow-x-auto px-5 pb-1 pt-3 scrollbar-hide">
                    <button v-for="(x, i) in near.free_now.slice(0, 5)" :key="x.id" type="button"
                        class="w-[calc(100%-1.5rem)] max-w-[360px] shrink-0 snap-center overflow-hidden rounded-[26px] border border-outline-variant bg-white text-left active:scale-[0.99]"
                        @click="open(x)">
                        <span class="relative block h-[150px]" :style="{ background: sectionTint(key).bg }">
                            <span class="absolute inset-0 flex items-center justify-center pb-6" :style="{ color: sectionTint(key).fg }">
                                <component :is="sectionIcon(key)" :size="48" :stroke-width="1.6" />
                            </span>
                            <img v-photo v-if="x.image_url" :src="x.image_url" alt="" loading="lazy" class="absolute inset-0 h-full w-full object-cover" @error="$event.target.remove()" />
                            <span class="absolute inset-x-0 bottom-0 h-[70px] bg-gradient-to-b from-white/0 to-white"></span>
                            <span class="absolute left-3 top-3 flex items-center gap-1.5 rounded-[13px] bg-white/90 px-2.5 py-1 text-[12px] font-extrabold text-[#047857]">
                                <span class="h-[7px] w-[7px] rounded-full bg-[#10B981]"></span>{{ [freeWhen(x), `${i + 1} of ${Math.min(near.free_now.length, 5)}`].filter(Boolean).join(' · ') }}
                            </span>
                            <span v-if="nearKind(x)" class="absolute right-3 top-3 max-w-[45%] -skew-x-6 truncate rounded-md px-2 py-0.5 text-[11px] font-black uppercase italic tracking-wide"
                                :style="{ background: sectionTint(key).bg, color: sectionTint(key).fg }">{{ nearKind(x) }}</span>
                        </span>
                        <span class="flex items-end gap-2.5 px-4 pb-3.5">
                            <span class="min-w-0 flex-1">
                                <span class="line-clamp-2 text-[21px] font-extrabold leading-[1.15] text-on-surface">{{ x.name }}</span>
                                <span class="mt-1 block truncate text-[13px] font-semibold text-on-surface-variant">{{ [ratingLine(x), nearPrice(x), x.distance_km != null ? `${x.distance_km} km` : x.location].filter(Boolean).join(' · ') }}</span>
                            </span>
                            <span class="flex h-[42px] shrink-0 items-center rounded-full bg-primary px-[18px] text-[14px] font-bold text-white">{{ t('View') }}</span>
                        </span>
                    </button>
                </div>
            </template>

            <!-- The customer's own bookings and enquiries, in Sports' "Games, events and classes" place -->
            <div v-if="auth.isLoggedIn" class="space-y-2 px-5 pt-4">
                <button v-for="tile in [
                    { to: '/bookings', icon: CalendarDays, title: 'Your bookings', line: 'Times and payments' },
                    { to: '/enquiries', icon: MessagesSquare, title: 'Your enquiries', line: 'Prices and replies' },
                ]" :key="tile.to" type="button"
                    class="flex w-full items-center gap-3 rounded-2xl border border-outline-variant bg-white px-3.5 py-3 text-left active:scale-[0.99]"
                    @click="router.push(tile.to)">
                    <span class="flex h-9 w-9 shrink-0 items-center justify-center rounded-[11px] bg-primary/10 text-primary"><component :is="tile.icon" :size="19" /></span>
                    <span class="min-w-0 flex-1">
                        <span class="block text-[14px] font-extrabold text-on-surface">{{ t(tile.title) }}</span>
                        <span class="block truncate text-[12px] text-on-surface-variant">{{ t(tile.line) }}</span>
                    </span>
                    <ChevronRight :size="18" class="shrink-0 text-outline" />
                </button>
            </div>

            <!-- Popular in the section -->
            <template v-if="near.popular.length">
                <h2 class="px-5 pb-1 pt-6 text-[19px] font-extrabold text-on-surface">{{ t('Popular in {0}').replace('{0}', title) }}</h2>
                <button v-for="x in near.popular.slice(0, 4)" :key="`p${x.id}`" type="button" class="flex w-full items-center gap-3.5 px-5 py-[7px] text-left" @click="open(x)">
                    <span class="relative flex h-[72px] w-[72px] shrink-0 items-center justify-center overflow-hidden rounded-2xl" :style="{ background: sectionTint(key).fg }">
                        <component :is="sectionIcon(key)" :size="30" class="text-white" />
                        <img v-photo v-if="x.image_url" :src="x.image_url" alt="" class="absolute inset-0 h-full w-full object-cover" @error="$event.target.remove()" />
                    </span>
                    <span class="min-w-0 flex-1">
                        <span class="block truncate text-[11px] font-extrabold uppercase tracking-[0.8px]" :style="{ color: sectionTint(key).fg }">{{ nearKind(x) }}</span>
                        <span class="block truncate text-[16px] font-bold text-on-surface">{{ x.name }}</span>
                        <span class="mt-0.5 block truncate text-[13px] text-on-surface-variant">{{ [ratingLine(x), x.distance_km != null ? t('{0} km away').replace('{0}', x.distance_km) : '', nearPrice(x)].filter(Boolean).join(' · ') }}</span>
                    </span>
                </button>
            </template>

            <!-- Each kind as an icon tile, like the sport tiles -->
            <div class="flex gap-2 overflow-x-auto px-5 pt-5 scrollbar-hide" role="tablist" :aria-label="title">
                <button v-for="k in kinds" :key="k.key" type="button" role="tab" :aria-selected="kind === k.key"
                    class="flex h-[84px] w-[100px] shrink-0 flex-col justify-between rounded-[18px] p-2.5 text-left transition-colors"
                    :class="kind === k.key ? 'bg-primary text-white' : 'bg-primary/[0.08] text-primary'"
                    @click="kind = k.key">
                    <component :is="kindIcon(k.icon, key)" :size="24" />
                    <span class="line-clamp-2 text-[11.5px] font-extrabold leading-[1.15]">{{ label(k) }}</span>
                </button>
            </div>

            <h2 class="px-5 pt-5 text-[20px] font-extrabold text-on-surface">{{ kindTitle }}</h2>
            <div class="flex gap-2 overflow-x-auto px-5 pt-2 scrollbar-hide" role="radiogroup" :aria-label="t('Sort')">
                <button v-for="s in SORTS" :key="s" type="button" role="radio" :aria-checked="sort === s"
                    class="h-9 shrink-0 rounded-full border px-4 text-[13.5px] font-bold"
                    :class="sort === s ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface'"
                    @click="sort = s">{{ sortLabel(s) }}</button>
            </div>

            <div v-if="places === null" class="mt-3 space-y-3 px-5">
                <div v-for="i in 3" :key="i" class="h-60 animate-pulse rounded-[18px] bg-surface-container" />
            </div>
            <div v-else-if="failed" class="mx-5 mt-3 rounded-2xl bg-surface-container-low p-4 text-[14px]">
                {{ t('This business could not be loaded.') }}
                <button type="button" class="ml-2 font-bold text-primary" @click="load">{{ t('Try again') }}</button>
            </div>
            <p v-else-if="!places.length" class="mx-5 mt-3 rounded-2xl bg-surface-container-low p-4 text-[14px] text-on-surface-variant">{{ t('Nothing found nearby.') }}</p>
            <p v-else-if="!shown.length" class="mx-5 mt-3 rounded-2xl bg-surface-container-low p-4 text-center text-[14px] text-on-surface-variant">{{ t('Nothing matches “{0}”.').replace('{0}', query.trim()) }}</p>
            <ul v-else class="mt-3 space-y-3 px-5">
                <li v-for="p in shown" :key="p.id">
                    <!-- Picture card, as on Sports: price and rating on the photo, when it is next free -->
                    <button type="button" class="w-full overflow-hidden rounded-[18px] border border-outline-variant bg-white text-left transition active:scale-[0.99]" @click="open(p)">
                        <span class="relative block h-[150px] bg-gradient-to-br from-primary/15 to-primary/5">
                            <span class="absolute inset-0 flex items-center justify-center text-primary/60">
                                <component :is="kindIcon(kinds.find(k => k.key === p.category)?.icon, key)" :size="44" :stroke-width="1.6" />
                            </span>
                            <img v-photo v-if="p.image_url" :src="p.image_url" alt="" loading="lazy" class="absolute inset-0 h-full w-full object-cover" @error="p.image_url = null" />
                            <span v-if="Number(p.from_price) > 0" class="absolute bottom-3 left-3 rounded-[10px] bg-white px-2.5 py-1 text-[13px] font-extrabold text-on-surface shadow">{{ t('From') }} {{ rupees(p.from_price) }}</span>
                            <span v-if="ratingLine(p)" class="absolute right-3 top-3 rounded-[10px] bg-white px-2 py-0.5 text-[12px] font-extrabold text-[#B45309]">{{ ratingLine(p) }}</span>
                        </span>
                        <span class="block px-3.5 pb-3.5 pt-3">
                            <span class="flex items-center gap-2">
                                <span class="min-w-0 flex-1 truncate text-[18px] font-extrabold text-on-surface">{{ p.name }}</span>
                                <span v-if="p.instant_booking" class="shrink-0 rounded-full bg-secondary/10 px-2 py-0.5 text-[11px] font-extrabold text-secondary">{{ key === 'learning' ? t('Join now') : t('Book now') }}</span>
                            </span>
                            <span class="mt-0.5 flex items-center gap-1 truncate text-[13px] text-on-surface-variant">
                                <MapPin :size="12" class="shrink-0" />{{ [p.location, distance(p)].filter(Boolean).join(' · ') }}
                            </span>
                            <span class="mt-1.5 flex items-center gap-3 text-[13px]">
                                <span v-if="freeWhen(p)" class="flex items-center gap-1.5 font-extrabold text-[#15803D]"><span class="h-2 w-2 rounded-full bg-[#16A34A]"></span>{{ freeWhen(p) }}</span>
                                <span v-if="p.capacity" class="inline-flex items-center gap-1 text-on-surface-variant"><Users :size="13" />{{ p.capacity }}</span>
                            </span>
                        </span>
                    </button>
                </li>
            </ul>
        </template>

        <GhostList v-if="key" :section="key" :spot="spot" />
    </div>
</template>
