<script setup>
// A section's places on Google Maps that are not on KoCourt yet (GET /nearby-places?section=),
// nearest first, with a filter by kind. Call them, get directions, or ask them to join.
import { computed, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import axios from 'axios'
import { Phone, Navigation, Star, BellPlus, Check } from 'lucide-vue-next'
import { useAuthStore } from '../../stores/auth'
import { kmBetween } from '../../utils/where'
import { t } from '../../i18n'

// list: places already found (Search's Google matches), shown instead of loading a section's.
const props = defineProps({
    section: { type: String, default: '' }, spot: { type: Object, default: null },
    list: { type: Array, default: null }, title: { type: String, default: '' }, line: { type: String, default: '' },
})
const auth = useAuthStore()
const router = useRouter()
const places = ref(null)
const kind = ref(null)
const asking = ref(null)

async function load() {
    places.value = null
    if (props.list) { places.value = props.list.map(p => ({ ...p, km: p.distance_km ?? null })); return }
    kind.value = null
    if (!props.spot) { places.value = []; return }
    try {
        const res = await axios.get('/nearby-places', { params: {
            lat: props.spot.lat, lng: props.spot.lng, section: props.section, ...(auth.user?.id ? { user_id: auth.user.id } : {}),
        } })
        places.value = (res.data?.places || []).map(p => ({ ...p, km: kmBetween(props.spot, { lat: p.lat, lng: p.lng }) }))
            .sort((a, b) => (a.km ?? 1e9) - (b.km ?? 1e9))
    } catch { places.value = [] }
}
watch(() => [props.section, props.spot?.lat, props.spot?.lng, props.list], load, { immediate: true })

const kinds = computed(() => {
    const seen = new Map()
    for (const p of places.value || []) if (p.type && !seen.has(p.type)) seen.set(p.type, p.kind_label || p.type)
    return [...seen]
})
const shown = computed(() => (places.value || []).filter(p => !kind.value || p.type === kind.value))

const tel = (p) => `tel:${String(p.phone).replace(/[^\d+]/g, '')}`
const maps = (p) => `https://www.google.com/maps/search/?api=1&query=${p.lat},${p.lng}${p.google_place_id ? `&query_place_id=${encodeURIComponent(p.google_place_id)}` : ''}`

async function ask(p) {
    if (!auth.isLoggedIn) { router.push('/login'); return }
    if (asking.value || p.user_requested) return
    asking.value = p.id
    try {
        const res = await axios.post('/service-requests', { place_id: p.id })
        p.user_requested = true
        p.request_count = res.data?.request_count ?? p.request_count
    } catch { /* stays as it was */ } finally { asking.value = null }
}
</script>

<template>
    <section class="mt-6 px-5" aria-labelledby="ghost-h">
        <h2 id="ghost-h" class="text-[17px] font-bold text-on-surface">{{ title || t('Not on KoCourt yet') }}</h2>
        <p class="mt-0.5 text-[13px] text-on-surface-variant">{{ line || t('Found on Google Maps. Call them, or ask them to join KoCourt.') }}</p>

        <div v-if="kinds.length > 1" class="mt-3 flex gap-2 overflow-x-auto pb-1 scrollbar-hide">
            <button type="button" class="ghost-chip" :class="{ on: !kind }" @click="kind = null">{{ t('All') }}</button>
            <button v-for="[k, name] in kinds" :key="k" type="button" class="ghost-chip" :class="{ on: kind === k }" @click="kind = k">{{ name }}</button>
        </div>

        <div v-if="places === null" class="mt-3 space-y-3">
            <div v-for="i in 3" :key="i" class="h-24 animate-pulse rounded-2xl bg-surface-container" />
        </div>
        <p v-else-if="!shown.length" class="mt-3 rounded-2xl bg-surface-container-low p-4 text-[14px] text-on-surface-variant">{{ t('Nothing found nearby.') }}</p>
        <ul v-else class="mt-3 space-y-3">
            <li v-for="p in shown" :key="p.id" class="flex gap-3 rounded-2xl border border-surface-variant/50 bg-surface-container-lowest p-3">
                <img v-photo v-if="p.image_url" :src="p.image_url" alt="" loading="lazy" class="h-20 w-20 shrink-0 rounded-xl object-cover grayscale-[40%]" @error="p.image_url = null" />
                <div v-else class="flex h-20 w-20 shrink-0 items-center justify-center rounded-xl bg-surface-container text-[24px] font-bold text-on-surface-variant" aria-hidden="true">{{ (p.name || '?')[0] }}</div>
                <div class="min-w-0 flex-1">
                    <p class="truncate text-[15px] font-bold text-on-surface">{{ p.name }}</p>
                    <p class="mt-0.5 flex flex-wrap items-center gap-x-2 text-[12.5px] text-on-surface-variant">
                        <span>{{ p.kind_label || p.type }}</span>
                        <span v-if="p.km != null">{{ p.km < 10 ? p.km.toFixed(1) : Math.round(p.km) }} {{ t('km away') }}</span>
                        <span v-if="p.rating" class="inline-flex items-center gap-0.5"><Star :size="12" class="fill-amber-400 text-amber-400" />{{ Number(p.rating).toFixed(1) }}</span>
                    </p>
                    <p v-if="p.address" class="mt-0.5 truncate text-[12.5px] text-on-surface-variant/80">{{ p.address }}</p>
                    <div class="mt-2 flex flex-wrap gap-2">
                        <a v-if="p.phone" :href="tel(p)" class="ghost-act"><Phone :size="14" />{{ t('Call') }}</a>
                        <a :href="maps(p)" target="_blank" rel="noopener" class="ghost-act"><Navigation :size="14" />{{ t('Directions') }}</a>
                        <button type="button" class="ghost-act" :disabled="asking === p.id || p.user_requested" @click="ask(p)">
                            <component :is="p.user_requested ? Check : BellPlus" :size="14" />{{ p.user_requested ? t('Asked') : t('Ask to join') }}
                            <span v-if="p.request_count > 0" class="text-on-surface-variant">· {{ p.request_count }}</span>
                        </button>
                    </div>
                </div>
            </li>
        </ul>
    </section>
</template>

<style scoped>
.ghost-chip { @apply h-9 shrink-0 rounded-full border border-surface-variant/60 bg-surface-container-lowest px-3.5 text-[13px] font-semibold text-on-surface-variant; }
.ghost-chip.on { @apply border-on-surface bg-on-surface text-white; }
.ghost-act { @apply inline-flex h-8 items-center gap-1.5 rounded-full border border-surface-variant/60 px-3 text-[12.5px] font-bold text-on-surface disabled:opacity-60; }
</style>
