<script setup>
// One section of Home (Halls, Wedding services, Classes…): its menu, then KoCourt businesses
// near the customer by kind, then the places not on KoCourt yet. Sports stays on Home.
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { MapPin, Zap, Users } from 'lucide-vue-next'
import SectionMenu from '../components/home/SectionMenu.vue'
import GhostList from '../components/home/GhostList.vue'
import { sections, loadSections, SECTION_TABS } from '../utils/sections'
import { findSpot } from '../utils/where'
import { rupees } from '../utils/format'
import { t, label } from '../i18n'

const route = useRoute()
const router = useRouter()
const spot = ref(null)
const kind = ref(null)
const places = ref(null)
const failed = ref(false)

const key = computed(() => String(route.params.key || ''))
const section = computed(() => sections.value.find(s => s.key === key.value) || null)
const kinds = computed(() => (section.value?.kinds || []).filter(k => k.key))

onMounted(async () => {
    spot.value = await findSpot()
    await loadSections(spot.value)
})

watch([key, kinds], () => {
    if (!kinds.value.some(k => k.key === kind.value)) kind.value = kinds.value[0]?.key || null
}, { immediate: true })

async function load() {
    if (!kind.value) { places.value = []; return }
    places.value = null
    failed.value = false
    try {
        const res = await axios.get('/places', { params: { category: kind.value, ...(spot.value || {}) } })
        places.value = res.data?.places || []
    } catch { places.value = []; failed.value = true }
}
watch([kind, spot], load)

const distance = (p) => (p.distance_km == null ? '' : `${Number(p.distance_km) < 10 ? Number(p.distance_km).toFixed(1) : Math.round(p.distance_km)} ${t('km away')}`)
</script>

<template>
    <div class="min-h-full bg-white pb-8">
        <Teleport to="#header-subject">{{ t(SECTION_TABS[key] || key) }}</Teleport>
        <SectionMenu :spot="spot" />

        <div class="px-5 pt-3">
            <h1 class="text-[22px] font-bold leading-tight text-on-surface">{{ section ? label(section) : t(SECTION_TABS[key] || key) }}</h1>
            <p v-if="section && !kinds.length" class="mt-1 text-[14px] text-on-surface-variant">{{ t('Nothing here takes bookings on KoCourt near you yet.') }}</p>
        </div>

        <template v-if="kinds.length">
            <div v-if="kinds.length > 1" class="mt-3 flex gap-2 overflow-x-auto px-5 pb-1 scrollbar-hide" role="tablist">
                <button v-for="k in kinds" :key="k.key" type="button" role="tab" :aria-selected="kind === k.key"
                    class="h-9 shrink-0 rounded-full border px-3.5 text-[13px] font-semibold"
                    :class="kind === k.key ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/60 bg-surface-container-lowest text-on-surface-variant'"
                    @click="kind = k.key">
                    {{ label(k) }}<span v-if="k.count" class="ml-1 opacity-70">{{ k.count }}</span>
                </button>
            </div>

            <h2 class="mt-4 px-5 text-[15px] font-bold text-on-surface-variant">{{ t('On KoCourt near you') }}</h2>
            <div v-if="places === null" class="mt-2 space-y-3 px-5">
                <div v-for="i in 3" :key="i" class="h-28 animate-pulse rounded-2xl bg-surface-container" />
            </div>
            <div v-else-if="failed" class="mx-5 mt-2 rounded-2xl bg-surface-container-low p-4 text-[14px]">
                {{ t('This business could not be loaded.') }}
                <button type="button" class="ml-2 font-bold text-primary" @click="load">{{ t('Try again') }}</button>
            </div>
            <p v-else-if="!places.length" class="mx-5 mt-2 rounded-2xl bg-surface-container-low p-4 text-[14px] text-on-surface-variant">{{ t('Nothing found nearby.') }}</p>
            <ul v-else class="mt-2 space-y-3 px-5">
                <li v-for="p in places" :key="p.id">
                    <button type="button" class="flex w-full gap-3 rounded-2xl border border-surface-variant/50 bg-surface-container-lowest p-3 text-left transition active:scale-[0.99]"
                        @click="router.push(`/places/${p.id}`)">
                        <img v-if="p.image_url" :src="p.image_url" alt="" loading="lazy" class="h-24 w-24 shrink-0 rounded-xl object-cover" @error="p.image_url = null" />
                        <div v-else class="flex h-24 w-24 shrink-0 items-center justify-center rounded-xl bg-primary/10 text-[28px] font-bold text-primary" aria-hidden="true">{{ (p.name || '?')[0] }}</div>
                        <div class="min-w-0 flex-1">
                            <p class="truncate text-[15.5px] font-bold text-on-surface">{{ p.name }}</p>
                            <p class="mt-0.5 flex items-center gap-1 truncate text-[12.5px] text-on-surface-variant"><MapPin :size="12" class="shrink-0" />{{ p.location }}</p>
                            <p class="mt-1 flex flex-wrap gap-x-3 text-[12.5px] text-on-surface-variant">
                                <span v-if="distance(p)">{{ distance(p) }}</span>
                                <span v-if="p.capacity" class="inline-flex items-center gap-1"><Users :size="12" />{{ p.capacity }}</span>
                                <span v-if="p.instant_booking" class="inline-flex items-center gap-1 font-semibold text-secondary"><Zap :size="12" />Instant</span>
                            </p>
                            <p v-if="p.from_price" class="mt-1.5 text-[14px] font-bold text-on-surface">{{ t('From') }} {{ rupees(p.from_price) }}</p>
                        </div>
                    </button>
                </li>
            </ul>
        </template>

        <GhostList v-if="key" :section="key" :spot="spot" />
    </div>
</template>
