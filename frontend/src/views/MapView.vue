<script setup>
import { t } from '../i18n'
import { ref, onMounted, onUnmounted, computed, watch } from 'vue'
import { useRouter } from 'vue-router'
import axios from 'axios'
import L from 'leaflet'
import 'leaflet/dist/leaflet.css'
import { ChevronLeft, X, MapPin, Star, IndianRupee, Navigation, Lock, Bell, Clock, Loader2 } from 'lucide-vue-next'
import { useAuthStore } from '../stores/auth'
import PlayTimeChips from '../components/PlayTimeChips.vue'
import { sportSvg, sportTint } from '../utils/sport'
import { playTime, playTarget, ensureStrips, strips, nextFreeHour } from '../utils/playTime'

delete L.Icon.Default.prototype._getIconUrl
L.Icon.Default.mergeOptions({
    iconRetinaUrl: 'https://unpkg.com/leaflet@1.9.4/dist/images/marker-icon-2x.png',
    iconUrl:       'https://unpkg.com/leaflet@1.9.4/dist/images/marker-icon.png',
    shadowUrl:     'https://unpkg.com/leaflet@1.9.4/dist/images/marker-shadow.png',
})

const router = useRouter()
const auth   = useAuthStore()
const mapEl  = ref(null)
const courts = ref([])
const places = ref([])  // ghost listings
const selected      = ref(null)   // active court
const selectedPlace = ref(null)   // ghost place
const loading   = ref(true)
const locating  = ref(false)
const requesting = ref(false)

function defaultAvailTime() {
    const d = new Date()
    d.setMinutes(Math.ceil(d.getMinutes() / 15) * 15, 0, 0)
    return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
}

/** When on, markers reflect /courts/available-at for map center + chosen window */
const showAvailability = ref(false)
const availDate     = ref(new Date().toISOString().slice(0, 10))
const availTime     = ref(defaultAvailTime())
const availDuration = ref(60)
const availableIds  = ref(new Set())
const availabilityLoading = ref(false)

let map = null
let courtLayerGroup = null
let ghostLayerGroup = null

const courtsOnMap = computed(() => courts.value.filter(c => c.lat && c.lng))

// Day strips for pins (first 24 venues) at the chosen time; replot as they arrive.
watch([courtsOnMap, playTime], () => {
    ensureStrips(playTarget(playTime.value).date, courtsOnMap.value.slice(0, 24).map((c) => c.id))
}, { immediate: true })
watch([strips, playTime], () => replotCourts())
const totalOnMap = computed(() =>
    courtsOnMap.value.length +
    places.value.filter(p => p.lat && p.lng).length
)

const availabilityLabel = computed(() => {
    if (!showAvailability.value) return ''
    const n = availableIds.value.size
    const t = courtsOnMap.value.length
    return `${n} free · ${t} venues`
})

const sportEmoji = {
    shuttle: '🏸', turf: '⚽', gym: '🏋️', tennis: '🎾',
    cricket: '🏏', swimming: '🏊', boxing: '🥊', basket: '🏀',
    dance: '💃', yoga: '🧘', martial: '🥋', golf: '⛳',
    bowling: '🎳', other: '🏟️',
}

// Matchday pin: white pill in the sport colour, our sport icon, next free hour ("7P").
const pinLabel = (court) => {
    const t = playTarget(playTime.value)
    const h = nextFreeHour(strips.value[t.date]?.[String(court.id)], t.hour)
    if (h == null) return ''
    const h12 = h % 12 === 0 ? 12 : h % 12
    return `${h12}${h < 12 ? 'A' : 'P'}`
}
const makePin = (court, available = false) => {
    const { bg, fg } = sportTint(court.type)
    const svg = sportSvg(court.type)
    const label = pinLabel(court)
    const icon = svg
        ? `<span style="width:20px;height:20px;display:inline-block;line-height:0;--tone:${fg};--tint:${bg};--surface:#fff">${svg}</span>`
        : `<span style="font-size:13px;line-height:1">${sportEmoji[court.type] || '🏟️'}</span>`
    return L.divIcon({
        className: 'ko-pin',
        html: `<div style="display:inline-flex;align-items:center;gap:4px;padding:4px ${label ? 9 : 5}px 4px 5px;border-radius:999px;background:#fff;border:2px solid ${fg};${available ? 'box-shadow:0 0 0 3px rgba(16,185,129,0.4),0 4px 12px rgba(0,0,0,0.18);' : 'box-shadow:0 4px 12px rgba(40,20,90,0.22);'}font:700 15px/1 'Barlow Condensed','Arial Narrow',sans-serif;color:${fg};white-space:nowrap">${icon}${label}</div>`,
        iconSize: null,
        iconAnchor: [15, 15],
        popupAnchor: [0, -18],
    })
}

// Filter on but no free slot — muted
const makeMutedCourtIcon = (type) => L.divIcon({
    className: '',
    html: `<div style="background:#cbd5e1;width:32px;height:32px;border-radius:50% 50% 50% 0;transform:rotate(-45deg);border:2px solid #e2e8f8;box-shadow:0 2px 6px rgba(0,0,0,0.12);display:flex;align-items:center;justify-content:center;opacity:0.55;">
        <span style="transform:rotate(45deg);font-size:12px;line-height:1;filter:grayscale(0.3);">${sportEmoji[type] || '🏟️'}</span>
    </div>`,
    iconSize: [32, 32], iconAnchor: [16, 32], popupAnchor: [0, -34],
})

// Ghost place marker — grey teardrop with lock
const makeGhostIcon = (type) => L.divIcon({
    className: '',
    html: `<div style="background:#94a3b8;width:30px;height:30px;border-radius:50% 50% 50% 0;transform:rotate(-45deg);border:2px solid white;box-shadow:0 2px 6px rgba(0,0,0,0.18);display:flex;align-items:center;justify-content:center;opacity:0.75;">
        <span style="transform:rotate(45deg);font-size:11px;line-height:1;">${sportEmoji[type] || '🏟️'}</span>
    </div>`,
    iconSize: [30, 30], iconAnchor: [15, 30], popupAnchor: [0, -32],
})

const pickCourtIcon = (court) => {
    if (!showAvailability.value) return makePin(court)
    if (availableIds.value.has(court.id)) return makePin(court, true)
    return makeMutedCourtIcon(court.type)
}

const replotCourts = () => {
    if (!map || !courtLayerGroup) return
    courtLayerGroup.clearLayers()
    courtsOnMap.value.forEach((court) => {
        const isFree = showAvailability.value && availableIds.value.has(court.id)
        const m = L.marker([court.lat, court.lng], {
            icon: pickCourtIcon(court),
            zIndexOffset: isFree ? 250 : (showAvailability.value ? 40 : 100),
        })
            .addTo(courtLayerGroup)
            .bindTooltip(
                showAvailability.value && isFree ? `${court.name} · Free` : court.name,
                { permanent: true, direction: 'bottom', offset: [0, 6], className: 'court-label' },
            )
            .on('click', () => { selected.value = court; selectedPlace.value = null })
    })
}

const fetchAvailabilityForMapCenter = async () => {
    if (!map || !showAvailability.value) return
    const c = map.getCenter()
    availabilityLoading.value = true
    try {
        const start = availTime.value.length === 5 ? availTime.value : availTime.value.slice(0, 5)
        const res = await axios.get('/courts/available-at', {
            params: {
                date: availDate.value,
                start,
                duration_minutes: availDuration.value,
                lat: c.lat,
                lng: c.lng,
                radius: 25,
            },
        })
        availableIds.value = new Set((res.data.records || []).map((r) => r.id))
    } catch {
        availableIds.value = new Set()
    } finally {
        availabilityLoading.value = false
    }
    replotCourts()
}

watch(showAvailability, async (on) => {
    if (!map || !courtLayerGroup) return
    if (on) {
        await fetchAvailabilityForMapCenter()
    } else {
        availableIds.value = new Set()
        replotCourts()
    }
})

const initMap = async () => {
    map = L.map(mapEl.value, { zoomControl: false }).setView([20.5937, 78.9629], 5)
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
        attribution: '© OpenStreetMap contributors', maxZoom: 19,
    }).addTo(map)
    L.control.zoom({ position: 'topright' }).addTo(map)

    courtLayerGroup = L.featureGroup().addTo(map)
    ghostLayerGroup = L.featureGroup().addTo(map)

    // Load courts
    try {
        const res = await axios.get('/courts')
        courts.value = res.data.records || []
    } catch { courts.value = [] }

    replotCourts()

    if (courtLayerGroup.getLayers().length) {
        const b = courtLayerGroup.getBounds()
        if (b.isValid()) map.fitBounds(b.pad(0.3))
    }

    loading.value = false

    // Get user location, then load ghost places
    locateUser(false, async (latlng) => {
        try {
            const userId = auth.user?.id ?? ''
            const res = await axios.get(`/nearby-places?lat=${latlng[0]}&lng=${latlng[1]}&user_id=${userId}`)
            places.value = res.data.places || []
            plotGhostPlaces()
            const nMarkers = courtLayerGroup.getLayers().length + ghostLayerGroup.getLayers().length
            if (nMarkers > 0) {
                const b = L.featureGroup([courtLayerGroup, ghostLayerGroup]).getBounds()
                if (b.isValid()) map.fitBounds(b.pad(0.25))
            }
        } catch { /* ghost places optional */ }
        if (showAvailability.value) await fetchAvailabilityForMapCenter()
    })
}

const plotGhostPlaces = () => {
    ghostLayerGroup.clearLayers()
    places.value.filter(p => p.lat && p.lng).forEach((place) => {
        L.marker([place.lat, place.lng], { icon: makeGhostIcon(place.type), zIndexOffset: 0 })
            .addTo(ghostLayerGroup)
            .bindTooltip(place.name, { permanent: false, direction: 'bottom', offset: [0, 4], className: 'ghost-label' })
            .on('click', () => { selectedPlace.value = place; selected.value = null })
    })
}

let locationMarker = null
const locateUser = (panTo = true, onLocated = null) => {
    if (!navigator.geolocation) return
    locating.value = true
    navigator.geolocation.getCurrentPosition(
        ({ coords }) => {
            const latlng = [coords.latitude, coords.longitude]
            if (locationMarker) locationMarker.remove()
            locationMarker = L.circleMarker(latlng, {
                radius: 8, fillColor: '#2563eb', color: 'white', weight: 3, fillOpacity: 1,
            }).addTo(map).bindTooltip('You are here', { permanent: false })
            if (panTo) map.setView(latlng, 14)
            locating.value = false
            if (onLocated) onLocated(latlng)
        },
        () => { locating.value = false },
        { timeout: 8000 }
    )
}

const requestService = async (place) => {
    if (!auth.isLoggedIn) { router.push('/login'); return }
    requesting.value = true
    try {
        await axios.post('/service-requests', { place_id: place.id, user_id: auth.user.id })
        place.user_requested = true
        place.request_count = (parseInt(place.request_count) || 0) + 1
        selectedPlace.value = { ...place }
    } catch { /* ignore */ }
    finally { requesting.value = false }
}

onMounted(initMap)
onUnmounted(() => { if (map) map.remove() })

const goToCourt = (court) => router.push(`/courts/${court.id}`)

const refreshAvailability = () => {
    if (showAvailability.value) fetchAvailabilityForMapCenter()
}
</script>

<template>
    <div class="relative w-full h-full flex flex-col">

        <!-- Top bar -->
        <div class="pointer-events-none absolute inset-x-0 top-0 z-[400] space-y-2 px-4 pb-2 pt-[max(3rem,calc(env(safe-area-inset-top,0px)+2.5rem))]">
            <div class="flex items-center gap-2 pointer-events-auto">
                <button @click="router.back()"
                    class="w-10 h-10 rounded-full bg-white shadow-md flex items-center justify-center shrink-0">
                    <ChevronLeft :size="20" :stroke-width="2.5" class="text-on-surface-variant" />
                </button>
                <div class="flex-1 bg-white rounded-2xl shadow-md px-4 py-2.5 flex items-center gap-2 min-w-0">
                    <MapPin :size="15" class="text-on-surface shrink-0" />
                    <span class="text-sm font-semibold text-on-surface-variant truncate">{{ t('Services near you') }}</span>
                    <span v-if="!loading" class="ml-auto text-xs text-outline font-medium shrink-0 text-right leading-tight">
                        <template v-if="showAvailability">{{ availabilityLabel }}</template>
                        <template v-else>{{ totalOnMap }} {{ t('on map') }}</template>
                    </span>
                    <span v-else class="ml-auto w-4 h-4 border-2 border-gray-200 border-t-primary rounded-full animate-spin shrink-0"></span>
                </div>
            </div>

            <!-- Matchday: pins show the next free hour for this time -->
            <PlayTimeChips class="pointer-events-auto" />

            <!-- Availability overlay -->
            <div class="pointer-events-auto bg-white/95 backdrop-blur-md rounded-2xl shadow-md px-3 py-2.5 ring-1 ring-slate-100">
                <label class="flex items-center gap-2 cursor-pointer select-none">
                    <input v-model="showAvailability" type="checkbox" class="w-4 h-4 rounded border-slate-300 text-on-surface focus:border border-black" />
                    <Clock :size="15" class="text-free shrink-0" />
                    <span class="text-xs font-bold text-on-surface">{{ t('Show courts free at…') }}</span>
                    <Loader2 v-if="availabilityLoading" :size="14" class="animate-spin text-on-surface ml-auto" />
                </label>
                <div v-if="showAvailability" class="mt-2 pt-2 border-t border-gray-100 grid grid-cols-3 gap-2">
                    <input v-model="availDate" type="date" class="col-span-1 text-[11px] font-semibold border border-gray-200 rounded-lg px-1 py-1.5" />
                    <input v-model="availTime" type="time" class="col-span-1 text-[11px] font-semibold border border-gray-200 rounded-lg px-1 py-1.5" />
                    <select v-model.number="availDuration" class="col-span-1 text-[11px] font-semibold border border-gray-200 rounded-lg px-1 py-1.5">
                        <option :value="30">30m</option>
                        <option :value="60">1h</option>
                        <option :value="90">1.5h</option>
                        <option :value="120">2h</option>
                    </select>
                    <button type="button" @click="refreshAvailability"
                        class="col-span-3 mt-1 py-2 rounded-xl bg-emerald-600 text-white text-[11px] font-bold active:scale-[0.98] transition-transform">
                        {{ t('Update for map center (25 km)') }}
                    </button>
                </div>
            </div>
        </div>

        <!-- Map -->
        <div ref="mapEl" class="flex-1 w-full h-full z-0"></div>

        <!-- Locate me -->
        <button @click="locateUser(true)"
            class="absolute right-4 z-[400] flex h-11 w-11 items-center justify-center rounded-full bg-white shadow-lg transition-transform active:scale-95"
            :class="(selected || selectedPlace)
                ? 'bottom-[calc(13rem+env(safe-area-inset-bottom,0px))]'
                : 'bottom-[max(1.5rem,calc(env(safe-area-inset-bottom,0px)+0.75rem))]'">
            <Navigation :size="18" :class="locating ? 'text-on-surface animate-pulse' : 'text-on-surface-variant'" />
        </button>

        <!-- Legend -->
        <div class="absolute left-4 z-[400] flex max-w-[11rem] flex-col gap-1.5 rounded-xl bg-white/90 px-3 py-2 text-[10px] font-semibold shadow-md backdrop-blur-sm"
            :class="(selected || selectedPlace)
                ? 'bottom-[calc(13rem+env(safe-area-inset-bottom,0px))]'
                : 'bottom-[max(1.5rem,calc(env(safe-area-inset-bottom,0px)+0.75rem))]'">
            <div class="flex items-center gap-1.5">
                <div class="w-3 h-3 rounded-full bg-primary shrink-0"></div>
                <span class="text-on-surface-variant">{{ t('Listed venue') }}</span>
            </div>
            <div v-if="showAvailability" class="flex items-center gap-1.5">
                <div class="w-3 h-3 rounded-full shrink-0 ring-2 ring-emerald-500 bg-violet-500"></div>
                <span class="text-emerald-800">{{ t('Free at time') }}</span>
            </div>
            <div v-if="showAvailability" class="flex items-center gap-1.5">
                <div class="w-3 h-3 rounded-full bg-slate-300 opacity-60 shrink-0"></div>
                <span class="text-on-surface-variant">{{ t('Booked / closed') }}</span>
            </div>
            <div class="flex items-center gap-1.5">
                <div class="w-3 h-3 rounded-full bg-slate-400 opacity-75 shrink-0"></div>
                <span class="text-on-surface-variant">{{ t('Coming soon') }}</span>
            </div>
        </div>

        <!-- Bottom sheet — active court -->
        <Transition
            enter-active-class="transition duration-250 ease-out"
            enter-from-class="translate-y-full opacity-0"
            enter-to-class="translate-y-0 opacity-100"
            leave-active-class="transition duration-200 ease-in"
            leave-from-class="translate-y-0 opacity-100"
            leave-to-class="translate-y-full opacity-0">
            <div v-if="selected"
                class="absolute inset-x-0 bottom-0 z-[400] rounded-t-3xl bg-white pb-[max(2rem,calc(env(safe-area-inset-bottom,0px)+1.25rem))] shadow-2xl"
                style="box-shadow:0 -8px 40px rgba(0,0,0,0.15)">
                <div class="flex justify-center pt-3 pb-1">
                    <div class="w-10 h-1 bg-slate-200 rounded-full"></div>
                </div>
                <button @click="selected = null"
                    class="absolute top-4 right-4 w-8 h-8 rounded-full bg-gray-100 flex items-center justify-center">
                    <X :size="16" class="text-on-surface-variant" />
                </button>
                <div class="px-5 pt-2">
                    <div class="w-full h-36 rounded-2xl overflow-hidden bg-gray-100 mb-4">
                        <img v-if="selected.image_url" :src="selected.image_url"
                            class="w-full h-full object-cover" :alt="selected.name" />
                        <div v-else class="w-full h-full flex items-center justify-center text-4xl">
                            {{ sportEmoji[selected.type] || '🏟️' }}
                        </div>
                    </div>
                    <div class="flex items-start justify-between gap-3 mb-3">
                        <div class="flex-1 min-w-0">
                            <h3 class="font-extrabold text-on-surface text-lg leading-tight truncate">{{ selected.name }}</h3>
                            <div class="flex items-center gap-1.5 mt-1 text-sm text-on-surface-variant">
                                <MapPin :size="13" class="text-outline shrink-0" />
                                <span class="truncate">{{ selected.location || t('Location not set') }}</span>
                            </div>
                        </div>
                        <div class="flex items-center gap-1 shrink-0 bg-amber-50 px-2 py-1 rounded-lg">
                            <Star :size="13" class="text-ending fill-amber-400" />
                            <span class="text-xs font-bold text-ending">4.8</span>
                        </div>
                    </div>
                    <div class="flex items-center justify-between">
                        <div>
                            <p class="text-xs text-outline font-medium">{{ t('Starting at') }}</p>
                            <div class="flex items-center gap-0.5">
                                <IndianRupee :size="16" class="text-on-surface" :stroke-width="2.5" />
                                <span class="text-xl font-extrabold text-on-surface">{{ selected.hourly_rate }}</span>
                                <span class="text-sm text-outline font-medium">{{ t('/hr') }}</span>
                            </div>
                        </div>
                        <button @click="goToCourt(selected)" class="btn-primary px-6 py-3 text-sm">
                            {{ t('Book Now') }}
                        </button>
                    </div>
                </div>
            </div>
        </Transition>

        <!-- Bottom sheet — ghost place -->
        <Transition
            enter-active-class="transition duration-250 ease-out"
            enter-from-class="translate-y-full opacity-0"
            enter-to-class="translate-y-0 opacity-100"
            leave-active-class="transition duration-200 ease-in"
            leave-from-class="translate-y-0 opacity-100"
            leave-to-class="translate-y-full opacity-0">
            <div v-if="selectedPlace"
                class="absolute inset-x-0 bottom-0 z-[400] rounded-t-3xl bg-white pb-[max(2rem,calc(env(safe-area-inset-bottom,0px)+1.25rem))] shadow-2xl"
                style="box-shadow:0 -8px 40px rgba(0,0,0,0.15)">
                <div class="flex justify-center pt-3 pb-1">
                    <div class="w-10 h-1 bg-slate-200 rounded-full"></div>
                </div>
                <button @click="selectedPlace = null"
                    class="absolute top-4 right-4 w-8 h-8 rounded-full bg-gray-100 flex items-center justify-center">
                    <X :size="16" class="text-on-surface-variant" />
                </button>
                <div class="px-5 pt-2">
                    <!-- Greyscale image with lock overlay -->
                    <div class="relative w-full h-32 rounded-2xl overflow-hidden bg-gray-100 mb-4">
                        <img v-if="selectedPlace.image_url" :src="selectedPlace.image_url"
                            class="w-full h-full object-cover grayscale opacity-60" :alt="selectedPlace.name" />
                        <div v-else class="w-full h-full flex items-center justify-center text-4xl opacity-40">
                            {{ sportEmoji[selectedPlace.type] || '🏟️' }}
                        </div>
                        <div class="absolute inset-0 flex items-center justify-center">
                            <div class="bg-white/80 backdrop-blur-sm rounded-full px-3 py-1.5 flex items-center gap-1.5">
                                <Lock :size="13" class="text-on-surface-variant" />
                                <span class="text-xs font-bold text-on-surface-variant">{{ t('Not yet on KoCourt') }}</span>
                            </div>
                        </div>
                    </div>

                    <h3 class="font-extrabold text-on-surface text-lg leading-tight mb-1">{{ selectedPlace.name }}</h3>
                    <div class="flex items-center gap-1.5 mb-1 text-sm text-on-surface-variant">
                        <MapPin :size="13" class="text-outline shrink-0" />
                        <span class="truncate">{{ selectedPlace.address }}</span>
                    </div>
                    <p v-if="selectedPlace.request_count > 0" class="text-xs text-outline mb-4">
                        {{ selectedPlace.request_count }} {{ selectedPlace.request_count === 1 ? t('person interested') : t('people interested') }}
                    </p>
                    <p v-else class="text-xs text-outline mb-4">{{ t('Be the first to request this venue') }}</p>

                    <button
                        @click="requestService(selectedPlace)"
                        :disabled="selectedPlace.user_requested || requesting"
                        class="w-full py-3.5 rounded-2xl font-bold text-sm flex items-center justify-center gap-2 transition-all"
                        :class="selectedPlace.user_requested
                            ? 'bg-gray-100 text-outline cursor-default'
                            : 'bg-primary text-white active:scale-95'">
                        <span v-if="requesting" class="w-4 h-4 border-2 border-white/30 border-t-white rounded-full animate-spin"></span>
                        <Bell v-else-if="!selectedPlace.user_requested" :size="15" />
                        <span>{{ selectedPlace.user_requested ? t('Interest Registered ✓') : t('Request This Venue') }}</span>
                    </button>
                </div>
            </div>
        </Transition>

    </div>
</template>

<style scoped>
:deep(.leaflet-container) { width: 100%; height: 100%; font-family: inherit; }
</style>

<style>
.court-label {
    background: white; border: none !important;
    box-shadow: 0 2px 8px rgba(0,0,0,0.15) !important;
    border-radius: 20px !important; padding: 3px 10px !important;
    font-size: 11px !important; font-weight: 700 !important;
    color: #1e293b !important; white-space: nowrap;
}
.court-label::before { display: none !important; }
.ghost-label {
    background: #f1f5f9; border: none !important;
    box-shadow: 0 2px 6px rgba(0,0,0,0.10) !important;
    border-radius: 20px !important; padding: 3px 10px !important;
    font-size: 10px !important; font-weight: 600 !important;
    color: #94a3b8 !important; white-space: nowrap;
}
.ghost-label::before { display: none !important; }
</style>
