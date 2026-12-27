<script setup>
// Home, "For you": the approved home design (purple header with search, a swiping banner,
// upcoming bookings, sections, free right now, picture cards by need, popular near you).
// Sports, which used to be Home, is /sports; the other sections are /sections/:key.
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import axios from 'axios'
import {
    MapPin, ChevronDown, Bell, Search, LayoutGrid, X, Heart, Wrench, Flower2, Trophy,
    PartyPopper, House, GraduationCap,
} from 'lucide-vue-next'
import { useAuthStore } from '../stores/auth'
import { useNotificationsStore } from '../stores/notifications'
import { t, label, lang } from '../i18n'
import { sections, loadSections, sectionIcon, sectionTint, SECTION_TABS, searchSections } from '../utils/sections'
import { findSpot } from '../utils/where'
import { rupees } from '../utils/format'
import { playTarget, ensureStrips, strips, nextFreeHour, hourLabel } from '../utils/playTime'
import UpcomingStrip from '../components/home/UpcomingStrip.vue'
import LangSwitch from '../components/LangSwitch.vue'

const router = useRouter()
const auth = useAuthStore()
const notifications = useNotificationsStore()

const place = ref('')
const spot = ref(null)
const courts = ref([])

const first = computed(() => (auth.isLoggedIn ? (auth.user?.name || '').split(' ')[0] : ''))
const greeting = computed(() => (first.value ? t('What do you need today, {0}?').replace('{0}', first.value) : t('What do you need today?')))
const tab = (key) => t(SECTION_TABS[key] || key)
const open = (key) => router.push(key === 'sports' ? '/sports' : `/sections/${key}`)

const quick = [
    { label: 'Haircut', section: 'beauty' },
    { label: 'AC service', section: 'home' },
    { label: 'Wedding hall', section: 'venues' },
    { label: 'Badminton', section: 'sports' },
]

// ── Banner: one slide per section near the customer (sports always) ──
const ALL_SLIDES = [
    { badge: 'WEDDING SEASON', title: 'Book your hall for the big day', line: 'See free dates and send one enquiry', cta: 'See halls', section: 'venues', icon: PartyPopper, bg: 'linear-gradient(135deg,#A78BFA,#6D28D9 45%,#2E1065)' },
    { badge: 'PLAY TONIGHT', title: 'Courts free near you', line: 'Badminton, turf and cricket nets by the hour', cta: 'See courts', section: 'sports', icon: Trophy, bg: 'linear-gradient(135deg,#8B5CF6,#5B21B6 45%,#1E0A4A)' },
    { badge: 'AT YOUR DOOR', title: 'AC service, plumber, electrician', line: 'They come to you; pay after the work', cta: 'Book a visit', section: 'home', icon: House, bg: 'linear-gradient(135deg,#C084FC,#7C3AED 45%,#3B0764)' },
    { badge: 'NEW TERM', title: 'Classes for every age', line: 'Dance, music, tuition and more, by the month', cta: 'See classes', section: 'learning', icon: GraduationCap, bg: 'linear-gradient(135deg,#A5B4FC,#4F46E5 45%,#1E1B4B)' },
]
const slides = computed(() => {
    const have = new Set(sections.value.map(s => s.key))
    const shown = ALL_SLIDES.filter(s => have.has(s.section))
    return shown.length ? shown : [ALL_SLIDES[1]]
})
const slide = ref(0)
const track = ref(null)
const onTrack = () => {
    const el = track.value
    if (el) slide.value = Math.round(el.scrollLeft / el.clientWidth)
}
const goSlide = (i) => track.value?.scrollTo({ left: i * track.value.clientWidth, behavior: 'smooth' })
let timer = null

// ── Sections grid ──
const grid = computed(() => {
    const all = sections.value
    return all.length > 8 ? all.slice(0, 7) : all
})
const showAll = ref(false)

// ── Search across sections and kinds ──
const searching = ref(false)
const query = ref('')
const hits = computed(() => searchSections(sections.value, query.value, { tab, label, ta: lang.value === 'ta' }))
const openHit = (h) => { searching.value = false; query.value = ''; open(h.section) }

// ── Planning cards ──
const PLANS = [
    { title: 'A wedding or function', line: 'Hall, food, decor, photos', section: 'venues', icon: Heart, bg: 'linear-gradient(135deg,#F472B6,#9D174D)' },
    { title: 'Fix something at home', line: 'AC, plumber, electrician', section: 'home', icon: Wrench, bg: 'linear-gradient(135deg,#FBBF24,#C2410C)' },
    { title: 'Look after yourself', line: 'Salon, doctor, gym', section: 'beauty', icon: Flower2, bg: 'linear-gradient(135deg,#8B5CF6,#4C1D95)' },
    { title: 'Play and learn', line: 'Courts and classes', section: 'sports', icon: Trophy, bg: 'linear-gradient(135deg,#34D399,#047857)' },
]

// ── Courts: free right now, popular ──
const target = computed(() => playTarget('now'))
const freeNow = computed(() => courts.value.slice(0, 8)
    .map(c => ({ c, h: nextFreeHour(strips.value[target.value.date]?.[String(c.id)] ?? null, target.value.hour) }))
    .filter(x => x.h != null)
    .sort((a, b) => a.h - b.h)
    .slice(0, 6))
const rateOf = (c) => c.from_rate ?? c.hourly_rate
const photoOf = (c) => c.image_url || ''
const sportName = (c) => {
    const s = `${c.type || ''}`
    return s && s !== 'other' ? t(s[0].toUpperCase() + s.slice(1)) : ''
}

// ── Every section: popular and free today (GET /explore/near) ──
const near = ref({ popular: [], free_now: [] })
const fetchNear = async () => {
    try {
        const params = spot.value ? { lat: spot.value.lat, lng: spot.value.lng } : {}
        const res = await axios.get('/explore/near', { params })
        near.value = { popular: res.data.popular || [], free_now: res.data.free_now || [] }
    } catch { near.value = { popular: [], free_now: [] } }
}
const clock = (hhmm) => {
    const [h, m] = `${hhmm}`.split(':').map(Number)
    if (Number.isNaN(h)) return ''
    return `${h % 12 || 12}${m ? ':' + String(m).padStart(2, '0') : ''} ${h < 12 ? 'AM' : 'PM'}`
}
const freeWhen = (x) => {
    const f = x.free || {}
    const at = f.at ? clock(f.at) : ''
    if (Number(f.day) === 1) return at ? t('Tomorrow {0}').replace('{0}', at) : t('Free tomorrow')
    return at ? t('Free {0}').replace('{0}', at) : t('Free today')
}
const nearPrice = (x) => {
    if (!(Number(x.from_price) > 0)) return ''
    const r = rupees(x.from_price)
    return ({ hour: t('{0} an hour'), visit: t('{0} a visit'), month: t('{0} a month') }[x.unit] || t('from {0}')).replace('{0}', r)
}
const nearKind = (x) => (lang.value === 'ta' && x.kind_ta) || x.kind || ''
const nearLink = (x) => (x.page === 'court' ? `/courts/${x.id}` : `/places/${x.id}`)
// Courts with a free hour first (their own strips), then places and services of every section.
const freeCards = computed(() => [
    ...freeNow.value.slice(0, 3).map(x => ({
        key: `c${x.c.id}`, when: `${t('Free')} ${hourLabel(x.h)}`, kind: sportName(x.c) || t('Sports'), name: x.c.name,
        line: rateOf(x.c) != null ? t('{0} an hour').replace('{0}', rupees(rateOf(x.c))) : x.c.location, to: `/courts/${x.c.id}`,
    })),
    ...near.value.free_now.map(x => ({ key: `p${x.id}`, when: freeWhen(x), kind: nearKind(x), name: x.name, line: nearPrice(x) || x.location, to: nearLink(x) })),
].slice(0, 8))
const popularCards = computed(() => near.value.popular.length
    ? near.value.popular.slice(0, 6).map(x => ({
        key: `n${x.id}`, kind: nearKind(x), name: x.name, section: x.section || 'sports', photo: x.image_url || '',
        line: [x.rating != null ? `★ ${x.rating}` : '', x.distance_km != null ? t('{0} km away').replace('{0}', x.distance_km) : '', nearPrice(x)].filter(Boolean).join(' · '),
        to: nearLink(x),
    }))
    : courts.value.slice(0, 4).map(c => ({
        key: `c${c.id}`, kind: [t('Sports'), sportName(c)].filter(Boolean).join(' · '), name: c.name, section: 'sports', photo: photoOf(c),
        line: [c.location, rateOf(c) != null ? t('from {0}').replace('{0}', rupees(rateOf(c))) : ''].filter(Boolean).join(' · '), to: `/courts/${c.id}`,
    })))

const fetchCourts = async () => {
    try {
        const params = spot.value ? { lat: spot.value.lat, lng: spot.value.lng, radius: 25 } : {}
        const res = await axios.get('/courts', { params })
        courts.value = res.data.records || []
        ensureStrips(target.value.date, courts.value.slice(0, 8).map(c => c.id))
    } catch { courts.value = [] }
}

onMounted(async () => {
    timer = setInterval(() => {
        if (window.matchMedia?.('(prefers-reduced-motion: reduce)').matches) return
        if (slides.value.length > 1) goSlide((slide.value + 1) % slides.value.length)
    }, 6000)
    const s = await findSpot(4000)
    spot.value = s || null
    loadSections(s)
    fetchCourts()
    fetchNear()
    if (s) {
        try {
            const res = await fetch(`https://nominatim.openstreetmap.org/reverse?lat=${s.lat}&lon=${s.lng}&format=json`, { headers: { 'Accept-Language': 'en' } })
            const a = (await res.json()).address || {}
            place.value = a.city || a.town || a.village || a.suburb || a.county || ''
        } catch { /* keep blank */ }
    }
})
onUnmounted(() => clearInterval(timer))
</script>

<template>
    <div class="min-h-full bg-surface pb-28">
        <!-- Purple header -->
        <header class="rounded-b-[28px] bg-primary-dark px-5 pb-5 text-white" :style="{ paddingTop: 'max(1rem, env(safe-area-inset-top, 0px))' }">
            <div class="flex items-center gap-2">
                <button type="button" class="flex min-h-[44px] min-w-0 flex-1 items-center gap-1.5 text-left" @click="router.push('/sports')">
                    <MapPin :size="17" class="shrink-0 text-[#C4B5FD]" />
                    <span class="truncate text-[14px] font-bold">{{ place || t('Near you') }}</span>
                    <ChevronDown :size="17" class="shrink-0 text-[#C4B5FD]" />
                </button>
                <LangSwitch class="shrink-0" />
                <button v-if="auth.isLoggedIn" type="button" :aria-label="t('Open notifications')"
                    class="relative flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-white/10" @click="router.push('/notifications')">
                    <Bell :size="20" />
                    <span v-if="notifications.count > 0" class="absolute right-2 top-2 h-2.5 w-2.5 rounded-full border-2 border-primary-dark bg-red-500"></span>
                </button>
                <button v-if="auth.isLoggedIn" type="button" :aria-label="t('Profile')"
                    class="flex h-11 w-11 shrink-0 items-center justify-center overflow-hidden rounded-full bg-white text-[17px] font-extrabold text-primary-dark" @click="router.push('/profile')">
                    <img v-if="auth.user?.avatar_url" :src="auth.user.avatar_url" alt="" class="h-full w-full object-cover" />
                    <span v-else>{{ (first || '?')[0].toUpperCase() }}</span>
                </button>
                <button v-else type="button" class="h-11 shrink-0 rounded-full bg-white px-4 text-[14px] font-extrabold text-primary-dark" @click="router.push('/login')">{{ t('Sign in') }}</button>
            </div>
            <h1 class="mt-1.5 text-[26px] font-extrabold leading-[1.2] tracking-[-0.4px]">{{ greeting }}</h1>
            <button type="button" class="mt-3.5 flex h-[54px] w-full items-center gap-2.5 rounded-2xl bg-white px-4 text-left" @click="searching = true">
                <Search :size="20" class="shrink-0 text-primary" />
                <span class="truncate text-[15px] text-on-surface-variant">{{ t('Salon, AC repair, wedding hall…') }}</span>
            </button>
            <div class="mt-2.5 flex flex-wrap gap-2">
                <button v-for="q in quick" :key="q.label" type="button" class="min-h-[34px] rounded-full bg-white/15 px-3 text-[13px] font-semibold" @click="open(q.section)">{{ t(q.label) }}</button>
            </div>
        </header>

        <!-- Swiping banner -->
        <section class="mt-[18px]" :aria-label="t('Highlights')">
            <div ref="track" class="flex snap-x snap-mandatory overflow-x-auto scrollbar-hide" @scroll.passive="onTrack">
                <div v-for="(s, i) in slides" :key="i" class="w-full shrink-0 snap-center px-5">
                    <button type="button" class="relative flex h-[232px] w-full flex-col overflow-hidden rounded-3xl p-[18px] text-left text-white" :style="{ background: s.bg }" @click="open(s.section)">
                        <component :is="s.icon" :size="170" :stroke-width="1.2" class="pointer-events-none absolute -right-5 -top-2 text-white/15" />
                        <span class="self-start rounded-md bg-white px-2 py-1 text-[11px] font-extrabold tracking-[0.8px] text-primary-dark">{{ t(s.badge) }}</span>
                        <span class="mt-auto line-clamp-2 text-[24px] font-extrabold leading-[1.1] tracking-[-0.3px]">{{ t(s.title) }}</span>
                        <span class="mt-1.5 truncate text-[13.5px] text-white/90">{{ t(s.line) }}</span>
                        <span class="mt-3 inline-flex h-10 items-center self-start rounded-full bg-white px-[18px] text-[14px] font-extrabold text-primary-dark">{{ t(s.cta) }}</span>
                    </button>
                </div>
            </div>
            <div class="mt-2.5 flex justify-center gap-1.5">
                <button v-for="(s, i) in slides" :key="i" type="button" :aria-label="`${i + 1}`" class="h-1.5 rounded-full transition-all"
                    :class="i === slide ? 'w-[18px] bg-on-surface' : 'w-1.5 bg-[#D4D1DC]'" @click="goSlide(i)"></button>
            </div>
        </section>

        <UpcomingStrip v-if="auth.isLoggedIn" />

        <!-- Browse by section -->
        <h2 class="px-5 pb-2.5 pt-6 text-[19px] font-extrabold text-on-surface">{{ t('Browse by section') }}</h2>
        <div class="grid grid-cols-4 gap-2.5 px-5">
            <button v-for="s in grid" :key="s.key" type="button"
                class="flex min-h-[92px] flex-col items-center justify-center gap-1.5 rounded-2xl border border-outline-variant bg-white px-0.5 py-2.5 text-center active:scale-95"
                @click="open(s.key)">
                <span class="flex h-10 w-10 items-center justify-center rounded-xl" :style="{ background: sectionTint(s.key).bg, color: sectionTint(s.key).fg }">
                    <component :is="sectionIcon(s.key)" :size="22" :stroke-width="1.9" />
                </span>
                <span class="line-clamp-2 w-full font-semibold leading-[1.2] text-on-surface" :class="lang === 'ta' ? 'text-[9.5px] tracking-[-0.2px]' : 'text-[12px]'">{{ tab(s.key) }}</span>
            </button>
            <button v-if="sections.length > 8" type="button"
                class="flex min-h-[92px] flex-col items-center justify-center gap-1.5 rounded-2xl border border-outline-variant bg-white px-0.5 py-2.5 text-center active:scale-95"
                @click="showAll = true">
                <span class="flex h-10 w-10 items-center justify-center rounded-xl bg-[#F1EEF8] text-[#4C1D95]"><LayoutGrid :size="22" :stroke-width="1.9" /></span>
                <span class="line-clamp-2 w-full font-semibold leading-[1.2] text-on-surface" :class="lang === 'ta' ? 'text-[9.5px] tracking-[-0.2px]' : 'text-[12px]'">{{ t('All {0} sections').replace('{0}', sections.length) }}</span>
            </button>
        </div>

        <!-- Free right now -->
        <template v-if="freeCards.length">
            <div class="flex items-end px-5 pb-2.5 pt-6">
                <h2 class="flex-1 text-[19px] font-extrabold text-on-surface">{{ t('Free right now') }}</h2>
                <button v-if="freeNow.length" type="button" class="text-[13px] font-bold text-primary" @click="router.push('/sports')">{{ t('See all') }}</button>
            </div>
            <div class="flex gap-2.5 overflow-x-auto px-5 pb-1 scrollbar-hide">
                <button v-for="x in freeCards" :key="x.key" type="button"
                    class="flex h-[128px] w-[168px] shrink-0 flex-col rounded-[18px] border border-outline-variant bg-white p-3.5 text-left"
                    @click="router.push(x.to)">
                    <span class="flex items-center gap-1.5 text-[12px] font-extrabold text-[#15803D]"><span class="h-2 w-2 rounded-full bg-[#16A34A]"></span>{{ x.when }}</span>
                    <span class="mt-2 truncate text-[11px] font-extrabold uppercase tracking-[0.8px] text-on-surface-variant">{{ x.kind }}</span>
                    <span class="line-clamp-2 text-[15px] font-bold leading-[1.25] text-on-surface">{{ x.name }}</span>
                    <span class="mt-auto truncate text-[12.5px] text-on-surface-variant">{{ x.line }}</span>
                </button>
            </div>
        </template>

        <!-- What are you planning? -->
        <div class="px-5 pb-2.5 pt-6">
            <h2 class="text-[19px] font-extrabold text-on-surface">{{ t('What are you planning?') }}</h2>
            <p class="text-[13px] text-on-surface-variant">{{ t('Everything for one job, in one place') }}</p>
        </div>
        <div class="flex gap-3 overflow-x-auto px-5 pb-1 scrollbar-hide">
            <button v-for="p in PLANS" :key="p.title" type="button" class="relative h-[200px] w-[150px] shrink-0 overflow-hidden rounded-[20px] text-left text-white"
                :style="{ background: p.bg }" @click="open(p.section)">
                <component :is="p.icon" :size="64" :stroke-width="1.6" class="absolute left-1/2 top-[22px] -translate-x-1/2 text-white/90" />
                <span class="absolute inset-x-0 bottom-0 h-[110px] bg-gradient-to-t from-black/35 to-transparent"></span>
                <span class="absolute inset-x-3 bottom-3">
                    <span class="block text-[16px] font-extrabold leading-[1.15]">{{ t(p.title) }}</span>
                    <span class="mt-1 block text-[12px] leading-[1.25] text-white/90">{{ t(p.line) }}</span>
                </span>
            </button>
        </div>

        <!-- Popular near you: every section -->
        <template v-if="popularCards.length">
            <div class="flex items-end px-5 pb-1 pt-6">
                <h2 class="flex-1 text-[19px] font-extrabold text-on-surface">{{ place ? t('Popular in {0}').replace('{0}', place) : t('Popular near you') }}</h2>
            </div>
            <button v-for="c in popularCards" :key="c.key" type="button" class="flex w-full items-center gap-3.5 px-5 py-[7px] text-left" @click="router.push(c.to)">
                <span class="relative flex h-[72px] w-[72px] shrink-0 items-center justify-center overflow-hidden rounded-2xl" :style="{ background: sectionTint(c.section).fg }">
                    <component :is="sectionIcon(c.section)" :size="30" class="text-white" />
                    <img v-if="c.photo" :src="c.photo" alt="" class="absolute inset-0 h-full w-full object-cover" @error="$event.target.remove()" />
                </span>
                <span class="min-w-0 flex-1">
                    <span class="block truncate text-[11px] font-extrabold uppercase tracking-[0.8px]" :style="{ color: sectionTint(c.section).fg }">{{ c.kind }}</span>
                    <span class="block truncate text-[16px] font-bold text-on-surface">{{ c.name }}</span>
                    <span class="mt-0.5 block truncate text-[13px] text-on-surface-variant">{{ c.line }}</span>
                </span>
            </button>
        </template>

        <!-- Search sheet -->
        <div v-if="searching" class="fixed inset-0 z-50 flex items-end justify-center bg-black/40" @click.self="searching = false">
            <div class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-8" role="dialog" :aria-label="t('Search for a service or a place')">
                <div class="flex items-center gap-2">
                    <div class="relative flex-1">
                        <Search :size="18" class="absolute left-3.5 top-1/2 -translate-y-1/2 text-primary" />
                        <input v-model="query" autofocus type="search" class="input-field !pl-10" :placeholder="t('Salon, AC repair, wedding hall…')" />
                    </div>
                    <button type="button" class="flex h-11 w-11 items-center justify-center rounded-full bg-surface-container" :aria-label="t('Close')" @click="searching = false"><X :size="20" /></button>
                </div>
                <div class="mt-2 max-h-[50vh] overflow-y-auto">
                    <button v-for="h in hits" :key="h.section + h.label" type="button" class="flex w-full items-center gap-3 py-3 text-left" @click="openHit(h)">
                        <component :is="sectionIcon(h.section)" :size="22" :style="{ color: sectionTint(h.section).fg }" />
                        <span class="flex-1">
                            <span class="block text-[15px] font-semibold text-on-surface">{{ h.label }}</span>
                            <span v-if="h.label !== tab(h.section)" class="block text-[13px] text-on-surface-variant">{{ tab(h.section) }}</span>
                        </span>
                    </button>
                    <p v-if="!hits.length" class="py-4 text-on-surface-variant">{{ t('Nothing matches. Try another word.') }}</p>
                </div>
            </div>
        </div>

        <!-- All sections sheet -->
        <div v-if="showAll" class="fixed inset-0 z-50 flex items-end justify-center bg-black/40" @click.self="showAll = false">
            <div class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-8" role="dialog" :aria-label="t('All sections')">
                <h2 class="text-[19px] font-extrabold text-on-surface">{{ t('All sections') }}</h2>
                <button v-for="s in sections" :key="s.key" type="button" class="flex w-full items-center gap-3 py-2.5 text-left" @click="showAll = false; open(s.key)">
                    <span class="flex h-10 w-10 items-center justify-center rounded-xl" :style="{ background: sectionTint(s.key).bg, color: sectionTint(s.key).fg }">
                        <component :is="sectionIcon(s.key)" :size="22" />
                    </span>
                    <span class="flex-1 text-[15px] font-semibold text-on-surface">{{ tab(s.key) }}</span>
                </button>
            </div>
        </div>
    </div>
</template>
