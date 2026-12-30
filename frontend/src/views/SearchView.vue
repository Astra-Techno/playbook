<script setup>
// One search for every section, the same as the app's SearchScreen (step 5 Search, Results and Filters boards).
// Empty: recent searches (kept in this browser), trending near you, browse by section.
// Typing: kinds and places as you type. Submitted: results with quick chips, a sort and a filters sheet.
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import GhostList from '../components/home/GhostList.vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { ArrowLeft, ChevronDown, History, MapPin, Search, SlidersHorizontal, TrendingUp, X } from 'lucide-vue-next'
import { t, label, lang } from '../i18n'
import { sections, loadSections, sectionIcon, sectionTint, sectionArt, SECTION_TABS } from '../utils/sections'
import { findSpot } from '../utils/where'
import ResultCard from '../components/saved/ResultCard.vue'
import {
    RECENT_KEY, loadRecent, addRecent, SORTS, SPORT_FEATURES, DISTANCES, PRICES, QUICK,
    noFilters, filterCount, filterParams, quickOn, quickToggle, quickLabel, sortLabel, featureLabel,
    priceBandLabel, matchParts,
} from '../utils/search'

const route = useRoute()
const router = useRouter()
const tab = (key) => t(SECTION_TABS[key] || key)
// The bottom bar's Search tab; a search opened from a page (?q= or ?section=) gets a back arrow.
const asTab = !route.query.q && !route.query.section
// What people search for most, and the section each belongs to (the same as the app's).
const POPULAR = [
    { label: 'Haircut', section: 'beauty' },
    { label: 'AC service', section: 'home' },
    { label: 'Wedding hall', section: 'venues' },
    { label: 'Badminton', section: 'sports' },
    { label: 'Bike service', section: 'vehicles' },
    { label: 'Caterer', section: 'events' },
]

const input = ref(null)
const text = ref('')
const spot = ref(null)
const where = () => (spot.value ? { lat: spot.value.lat, lng: spot.value.lng } : {})

const recent = ref(loadRecent())
const trending = ref([])

// As the customer types.
const suggestFor = ref('')
const kinds = ref([])
const places = ref([])
let typing = null

// Once they search.
const query = ref(null)
const section = ref(null)
const filters = ref(noFilters())
const results = ref(null)
const total = ref(0)
// Places on Google Maps that match but are not on KoCourt yet, below the results.
const google = ref([])
const failed = ref(false)
let asked = 0

const typed = computed(() => text.value.trim())
const mode = computed(() => (query.value != null ? 'results' : typed.value.length >= 2 ? 'suggest' : 'start'))

const remember = (q) => {
    recent.value = addRecent(recent.value, q)
    localStorage.setItem(RECENT_KEY, JSON.stringify(recent.value))
}
const forgetRecent = () => {
    recent.value = []
    localStorage.removeItem(RECENT_KEY)
}

const onType = () => {
    // Typing again goes back to suggestions.
    query.value = null
    clearTimeout(typing)
    const q = typed.value
    if (q.length < 2) { suggestFor.value = ''; kinds.value = []; places.value = []; return }
    typing = setTimeout(() => suggest(q), 250)
}

const suggest = async (q) => {
    try {
        const res = await axios.get('/search/suggest', { params: { q, ...where() } })
        if (typed.value !== q) return
        suggestFor.value = q
        kinds.value = res.data?.kinds || []
        places.value = res.data?.places || []
    } catch { /* no suggestions: the customer can still press search */ }
}

const params = (f) => ({
    ...(query.value ? { q: query.value } : {}),
    ...(section.value ? { section: section.value } : {}),
    ...filterParams(f),
    ...where(),
})

const load = async () => {
    const ask = ++asked
    results.value = null
    failed.value = false
    try {
        const res = await axios.get('/search', { params: params(filters.value) })
        if (ask !== asked) return
        results.value = res.data?.results || []
        google.value = res.data?.google || []
        total.value = Number(res.data?.total) || results.value.length
    } catch {
        if (ask === asked) failed.value = true
    }
}

const search = (q, { inSection = null, keep = true } = {}) => {
    clearTimeout(typing)
    const s = String(q || '').trim()
    if (!s && !(inSection || section.value)) return
    if (keep && s) remember(s)
    text.value = s
    query.value = s
    if (inSection) section.value = inSection
    input.value?.blur()
    router.replace({ query: { ...(s ? { q: s } : {}), ...(section.value ? { section: section.value } : {}) } })
    load()
}

const setFilters = (f) => { filters.value = f; load() }

const clearAll = () => {
    text.value = ''
    query.value = null
    section.value = null
    results.value = null
    suggestFor.value = ''
    kinds.value = []
    places.value = []
    filters.value = noFilters()
    router.replace({ query: {} })
    input.value?.focus()
}

const openPlace = (p) => {
    remember(p.name)
    router.push(p.page === 'court' ? `/courts/${p.id}` : `/places/${p.id}`)
}

const heading = computed(() => [query.value, section.value ? tab(section.value) : ''].filter(Boolean).join(' · '))
const trendSub = (x) => (tab(x.section) === label(x) ? '' : tab(x.section))
const kindSub = (k) => [tab(k.section), k.count != null ? t('{0} near you').replace('{0}', k.count) : ''].filter(Boolean).join(' · ')
const placeSub = (p) => [p.location, p.distance_km != null ? `${p.distance_km} km` : '', label(p, 'kind')].filter(Boolean).join(' · ')
const placesLine = (n) => (n === 1 ? t('1 place') : t('{0} places').replace('{0}', n))

// ── Filters sheet ──
const sheet = ref(null)
const sheetCount = ref(null)
let sheetAsk = 0
let sheetWait = null
const sports = computed(() => !section.value || section.value === 'sports')
const recount = async () => {
    const ask = ++sheetAsk
    try {
        const res = await axios.get('/search', { params: params(sheet.value) })
        if (ask === sheetAsk) sheetCount.value = Number(res.data?.total)
    } catch { if (ask === sheetAsk) sheetCount.value = null }
}
const openSheet = () => { sheet.value = { ...filters.value, features: [...filters.value.features] }; sheetCount.value = null; recount() }
const setSheet = (patch) => {
    sheet.value = { ...sheet.value, ...patch }
    clearTimeout(sheetWait)
    sheetWait = setTimeout(recount, 300)
}
const toggleFeature = (x) => setSheet({ features: sheet.value.features.includes(x) ? sheet.value.features.filter(f => f !== x) : [...sheet.value.features, x] })
const samePrice = (band) => sheet.value.minPrice === band[0] && sheet.value.maxPrice === band[1]
const showLine = computed(() => (sheetCount.value == null || Number.isNaN(sheetCount.value) ? t('Show places') : sheetCount.value === 1 ? t('Show 1 place') : t('Show {0} places').replace('{0}', sheetCount.value)))
const applySheet = () => { const f = sheet.value; sheet.value = null; setFilters(f) }
const onKey = (e) => { if (e.key === 'Escape' && sheet.value) sheet.value = null }

onMounted(async () => {
    window.addEventListener('keydown', onKey)
    const q = String(route.query.q || '').trim()
    const s = String(route.query.section || '').trim()
    spot.value = await findSpot(4000)
    if (q || s) {
        text.value = q
        section.value = s || null
        query.value = q
        load()
    } else {
        input.value?.focus()
    }
    if (!sections.value.length) loadSections(spot.value).catch(() => {})
    try {
        const res = await axios.get('/search/trending', { params: where() })
        trending.value = res.data?.trending || []
    } catch { /* trending is a nicety */ }
})
onUnmounted(() => { window.removeEventListener('keydown', onKey); clearTimeout(typing); clearTimeout(sheetWait) })
watch(lang, () => { if (query.value != null) load() })
</script>

<template>
    <div class="min-h-full bg-cream pb-28">
        <!-- The Search tab: its title, then the box. Opened from a page (?q= or ?section=), a back arrow instead. -->
        <h1 v-if="asTab" class="px-5 pt-[max(0.875rem,env(safe-area-inset-top))] text-[22px] font-extrabold text-primary">{{ t('Search') }}</h1>
        <div class="sticky top-0 z-20 flex items-center gap-1 bg-cream pb-2" :class="asTab ? 'px-5 pt-2' : 'px-2 pt-[max(0.5rem,env(safe-area-inset-top))]'">
            <button v-if="!asTab" type="button" class="flex h-11 w-11 shrink-0 items-center justify-center rounded-full text-primary" :aria-label="t('Back')" @click="router.back()">
                <ArrowLeft :size="22" />
            </button>
            <div class="flex h-12 flex-1 items-center gap-2.5 rounded-2xl border-[1.5px] border-primary bg-white px-3.5">
                <Search :size="20" class="shrink-0 text-primary" />
                <input ref="input" v-model="text" type="text" inputmode="search" enterkeyhint="search" autocomplete="off" :aria-label="t('Search')"
                    class="min-w-0 flex-1 border-0 bg-transparent p-0 text-[16px] font-semibold text-on-surface outline-none placeholder:font-normal placeholder:text-[#6B7280] focus:ring-0"
                    :placeholder="t('Badminton, salon, wedding hall…')" @input="onType" @keydown.enter.prevent="search(text)" />
                <button v-if="text || section" type="button" class="flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-on-surface-variant" :aria-label="t('Clear')" @click="clearAll">
                    <X :size="20" />
                </button>
            </div>
        </div>

        <!-- Before typing -->
        <div v-if="mode === 'start'" class="px-5 pt-2">
            <template v-if="recent.length">
                <div class="flex items-center justify-between">
                    <h2 class="text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('Recent') }}</h2>
                    <button type="button" class="px-2 py-2 text-[14px] font-bold text-primary" @click="forgetRecent">{{ t('Clear') }}</button>
                </div>
                <div class="flex flex-wrap gap-2">
                    <button v-for="r in recent" :key="r" type="button" class="flex items-center gap-1.5 rounded-full border border-outline-variant bg-white px-3.5 py-2 text-[14px] font-semibold text-on-surface" @click="search(r)">
                        <History :size="16" class="text-on-surface-variant" />{{ r }}
                    </button>
                </div>
            </template>
            <template v-if="trending.length">
                <h2 class="mb-2 mt-6 text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('Trending near you') }}</h2>
                <div class="overflow-hidden rounded-[18px] border border-outline-variant bg-white">
                    <button v-for="(x, i) in trending" :key="x.label" type="button" class="flex min-h-14 w-full items-center gap-3 border-outline-variant px-4 py-2.5 text-left [&:not(:first-child)]:border-t" @click="search(label(x), { inSection: x.section })">
                        <span class="w-7 text-[18px] font-extrabold text-primary">{{ i + 1 }}</span>
                        <span class="min-w-0 flex-1">
                            <span class="block truncate text-[15px] font-semibold text-on-surface">{{ label(x) }}</span>
                            <span v-if="trendSub(x)" class="block truncate text-[12.5px] text-on-surface-variant">{{ trendSub(x) }}</span>
                        </span>
                        <TrendingUp :size="18" class="text-secondary" />
                    </button>
                </div>
            </template>
            <h2 class="mb-2 mt-6 text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('Popular searches') }}</h2>
            <div class="grid grid-cols-2 gap-2.5">
                <button v-for="q in POPULAR" :key="q.label" type="button" class="flex min-h-[60px] items-center gap-2.5 rounded-[14px] border border-outline-variant bg-white p-2.5 text-left" @click="search(t(q.label), { inSection: q.section })">
                    <span class="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl p-1.5" :style="{ background: sectionTint(q.section).bg }">
                        <img v-if="sectionArt(q.section)" :src="sectionArt(q.section)" alt="" class="h-full w-full object-contain" />
                        <component :is="sectionIcon(q.section)" v-else :size="20" :style="{ color: sectionTint(q.section).fg }" />
                    </span>
                    <span class="line-clamp-2 text-[13.5px] font-bold text-primary">{{ t(q.label) }}</span>
                </button>
            </div>
            <h2 class="mb-2.5 mt-6 text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('All sections') }}</h2>
            <div class="grid grid-cols-4 gap-x-2 gap-y-3">
                <button v-for="s in sections" :key="s.key" type="button" class="flex flex-col items-center gap-1.5 text-center active:scale-95" @click="search('', { inSection: s.key, keep: false })">
                    <span class="flex aspect-square w-full items-center justify-center rounded-[18px] p-2.5" :style="{ background: sectionTint(s.key).bg }">
                        <img v-if="sectionArt(s.key)" :src="sectionArt(s.key)" alt="" class="h-full w-full object-contain" />
                        <component :is="sectionIcon(s.key)" v-else :size="24" :style="{ color: sectionTint(s.key).fg }" />
                    </span>
                    <span class="line-clamp-2 w-full font-semibold leading-[1.2] text-primary" :class="lang === 'ta' ? 'text-[9.5px]' : 'text-[12px]'">{{ tab(s.key) }}</span>
                </button>
            </div>
        </div>

        <!-- While typing -->
        <div v-else-if="mode === 'suggest'" class="px-5 pt-1">
            <div class="overflow-hidden rounded-[18px] border border-outline-variant bg-white">
                <button type="button" class="flex min-h-14 w-full items-center gap-3 px-4 py-2.5 text-left" @click="search(typed)">
                    <Search :size="20" class="text-primary" />
                    <span class="truncate text-[15px] font-extrabold text-on-surface">{{ t('Search for “{0}”').replace('{0}', typed) }}</span>
                </button>
                <button v-for="k in kinds" :key="k.key" type="button" class="flex min-h-14 w-full items-center gap-3 border-t border-outline-variant px-4 py-2.5 text-left" @click="search(label(k), { inSection: k.section })">
                    <component :is="sectionIcon(k.section)" :size="20" :style="{ color: sectionTint(k.section).fg }" />
                    <span class="min-w-0 flex-1">
                        <span class="block truncate text-[15px] text-on-surface"><span v-for="([p, b], i) in matchParts(label(k), typed)" :key="i" :class="b ? 'font-extrabold' : 'font-medium'">{{ p }}</span></span>
                        <span class="block truncate text-[12.5px] text-on-surface-variant">{{ kindSub(k) }}</span>
                    </span>
                </button>
                <button v-for="p in places" :key="`p${p.id}`" type="button" class="flex min-h-14 w-full items-center gap-3 border-t border-outline-variant px-4 py-2.5 text-left" @click="openPlace(p)">
                    <MapPin :size="20" class="text-on-surface-variant" />
                    <span class="min-w-0 flex-1">
                        <span class="block truncate text-[15px] text-on-surface"><span v-for="([part, b], i) in matchParts(p.name, typed)" :key="i" :class="b ? 'font-extrabold' : 'font-medium'">{{ part }}</span></span>
                        <span class="block truncate text-[12.5px] text-on-surface-variant">{{ placeSub(p) }}</span>
                    </span>
                </button>
            </div>
            <p v-if="suggestFor === typed && !kinds.length && !places.length" class="mt-4 text-[13.5px] text-on-surface-variant">{{ t('No match yet. Press search to look everywhere.') }}</p>
        </div>

        <!-- Results -->
        <div v-else>
            <div class="flex gap-2 overflow-x-auto px-5 py-1 scrollbar-hide">
                <button type="button" class="flex min-h-9 shrink-0 items-center gap-1.5 whitespace-nowrap rounded-full border px-3.5 text-[13.5px] font-bold"
                    :class="filterCount(filters) ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface'" :aria-pressed="filterCount(filters) > 0" @click="openSheet">
                    <SlidersHorizontal :size="16" />{{ filterCount(filters) ? t('Filters · {0}').replace('{0}', filterCount(filters)) : t('Filters') }}
                </button>
                <button v-for="c in QUICK" :key="c" type="button" class="min-h-9 shrink-0 whitespace-nowrap rounded-full border px-3.5 text-[13.5px] font-bold"
                    :class="quickOn(filters, c) ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface'" :aria-pressed="quickOn(filters, c)" @click="setFilters(quickToggle(filters, c))">
                    {{ quickLabel(c) }}
                </button>
            </div>
            <div class="flex items-center justify-between pl-5 pr-2 pt-1.5">
                <p class="truncate text-[14px] font-extrabold text-on-surface">{{ results == null ? heading : placesLine(total) }}</p>
                <label class="relative flex items-center gap-0.5 px-3 py-2.5 text-[13.5px] font-bold text-primary">
                    <span>{{ sortLabel(filters.sort) }}</span><ChevronDown :size="18" />
                    <select class="absolute inset-0 cursor-pointer opacity-0" :aria-label="t('Sort')" :value="filters.sort" @change="setFilters({ ...filters, sort: $event.target.value })">
                        <option v-for="s in SORTS" :key="s" :value="s">{{ sortLabel(s) }}</option>
                    </select>
                </label>
            </div>
            <div class="px-5">
                <div v-if="failed" class="py-16 text-center">
                    <p class="text-[15px] text-on-surface-variant">{{ t("Couldn't load. Check your connection.") }}</p>
                    <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
                </div>
                <div v-else-if="results == null" class="space-y-2.5">
                    <div v-for="i in 4" :key="i" class="h-[110px] animate-pulse rounded-[18px] bg-white/70"></div>
                </div>
                <div v-else-if="!results.length && !google.length" class="py-16 text-center">
                    <p class="text-[15px] text-on-surface-variant">{{ filterCount(filters) ? t('Nothing matches these filters.') : t('Nothing found near you. Try another word.') }}</p>
                    <button v-if="filterCount(filters)" type="button" class="btn-secondary mt-3" @click="setFilters({ ...noFilters(), sort: filters.sort })">{{ t('Clear filters') }}</button>
                </div>
                <div v-else class="space-y-2.5">
                    <ResultCard v-for="x in results" :key="x.id" :x="x" />
                    <p v-if="total > results.length" class="py-2 text-center text-[13px] text-on-surface-variant">
                        {{ t('Showing {0} of {1}. Add a filter to see fewer.').replace('{0}', results.length).replace('{1}', total) }}
                    </p>
                    <!-- Not bookable here yet: call them, get directions, or ask them to join -->
                    <GhostList v-if="google.length && !filterCount(filters)" class="!mt-4 !px-0" :list="google"
                        :title="t('On Google Maps')" :line="t('Not on KoCourt yet. Call them, or ask them to join so you can book here.')" />
                </div>
            </div>
        </div>

        <!-- Filters sheet -->
        <div v-if="sheet" class="fixed inset-0 z-50 flex items-end justify-center bg-black/40" @click.self="sheet = null">
            <div class="flex max-h-[88vh] w-full max-w-[430px] flex-col rounded-t-3xl bg-cream" role="dialog" :aria-label="t('Filters')">
                <div class="flex items-center justify-between pl-5 pr-2 pt-4">
                    <h2 class="text-[20px] font-extrabold text-on-surface">{{ t('Filters') }}</h2>
                    <button type="button" class="px-3 py-2 text-[14px] font-bold text-primary disabled:text-[#9CA3AF]" :disabled="!filterCount(sheet) && sheet.sort === 'near'" @click="setSheet(noFilters())">{{ t('Clear all') }}</button>
                </div>
                <div class="overflow-y-auto px-5 pb-3">
                    <h3 class="mb-2 mt-3.5 text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('When') }}</h3>
                    <div class="flex flex-wrap gap-2">
                        <button type="button" class="chip-f" :class="{ on: sheet.openNow }" :aria-pressed="sheet.openNow" @click="setSheet({ openNow: !sheet.openNow })">{{ t('Open now') }}</button>
                    </div>
                    <h3 class="mb-2 mt-3.5 text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('How far') }}</h3>
                    <div class="flex flex-wrap gap-2">
                        <button v-for="km in DISTANCES" :key="km" type="button" class="chip-f" :class="{ on: sheet.km === km }" :aria-pressed="sheet.km === km" @click="setSheet({ km: sheet.km === km ? null : km })">{{ km }} km</button>
                        <button type="button" class="chip-f" :class="{ on: sheet.km == null }" :aria-pressed="sheet.km == null" @click="setSheet({ km: null })">{{ t('Any') }}</button>
                    </div>
                    <h3 class="mb-2 mt-3.5 text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('Price') }}</h3>
                    <div class="flex flex-wrap gap-2">
                        <button v-for="band in PRICES" :key="band.join('-')" type="button" class="chip-f" :class="{ on: samePrice(band) }" :aria-pressed="samePrice(band)"
                            @click="setSheet(samePrice(band) ? { minPrice: null, maxPrice: null } : { minPrice: band[0], maxPrice: band[1] })">{{ priceBandLabel(band) }}</button>
                    </div>
                    <h3 class="mb-2 mt-3.5 text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('More') }}</h3>
                    <div class="flex flex-wrap gap-2">
                        <button type="button" class="chip-f" :class="{ on: sheet.offers }" :aria-pressed="sheet.offers" @click="setSheet({ offers: !sheet.offers })">{{ t('Has offers') }}</button>
                        <button type="button" class="chip-f" :class="{ on: sheet.minRating === 4 }" :aria-pressed="sheet.minRating === 4" @click="setSheet({ minRating: sheet.minRating === 4 ? null : 4 })">{{ t('4+ ★') }}</button>
                        <template v-if="sports">
                            <button v-for="x in SPORT_FEATURES" :key="x" type="button" class="chip-f" :class="{ on: sheet.features.includes(x) }" :aria-pressed="sheet.features.includes(x)" @click="toggleFeature(x)">{{ featureLabel(x) }}</button>
                        </template>
                    </div>
                    <h3 class="mb-2 mt-3.5 text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('Sort') }}</h3>
                    <div class="flex flex-wrap gap-2">
                        <button v-for="s in SORTS" :key="s" type="button" class="chip-f" :class="{ on: sheet.sort === s }" :aria-pressed="sheet.sort === s" @click="setSheet({ sort: s })">{{ sortLabel(s) }}</button>
                    </div>
                </div>
                <div class="px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-1">
                    <button type="button" class="h-[52px] w-full rounded-2xl bg-amber-brand text-[16px] font-extrabold text-primary" @click="applySheet">{{ showLine }}</button>
                </div>
            </div>
        </div>
    </div>
</template>

<style scoped>
.chip-f {
    @apply min-h-9 rounded-full border border-outline-variant bg-white px-3.5 text-[13.5px] font-bold text-on-surface;
}
.chip-f.on {
    @apply border-primary bg-primary text-white;
}
</style>
