<script setup>
// Saved: the places the customer hearted, by section, with their offer and free time today, then the hours
// they asked us to watch. The same as the app's SavedScreen (step 5 Saved board).
import { computed, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import axios from 'axios'
import { Bell, BellRing, Heart, X } from 'lucide-vue-next'
import { t } from '../i18n'
import { useAuthStore } from '../stores/auth'
import { useToastStore } from '../stores/toast'
import { findSpot } from '../utils/where'
import { savedChips, savedIn, watchLine, watchTold, toggleSaved, loadSavedIds } from '../utils/saved'
import ResultCard from '../components/saved/ResultCard.vue'

const router = useRouter()
const auth = useAuthStore()
const toast = useToastStore()
const places = ref(null)
const watches = ref([])
const failed = ref(false)
const chip = ref('all')

const chips = computed(() => (places.value ? savedChips(places.value) : []))
const shown = computed(() => (places.value ? savedIn(places.value, chip.value) : []))

const load = async () => {
    failed.value = false
    const spot = await findSpot(4000)
    try {
        const res = await axios.get('/favorites', { params: { full: 1, ...(spot ? { lat: spot.lat, lng: spot.lng } : {}) } })
        places.value = res.data?.places || []
    } catch { failed.value = true }
    try {
        const res = await axios.get('/watches')
        watches.value = res.data?.watches || []
    } catch { /* places still show */ }
}

const unsave = async (p) => {
    places.value = places.value.filter(x => x !== p)
    try { await toggleSaved(p.id, auth.user?.id); toast.info(t('Removed from Saved')) } catch { load() }
}
const stop = async (w) => {
    watches.value = watches.value.filter(x => x !== w)
    try { await axios.delete(`/watches/${w.id}`) } catch { load() }
}

onMounted(() => { loadSavedIds(auth.user?.id); load() })
</script>

<template>
    <div class="min-h-full bg-cream px-5 pb-28 pt-2">
        <p class="text-[14px] text-on-surface-variant">{{ t('Tap the heart on any place to keep it here.') }}</p>

        <div v-if="failed" class="py-12 text-center">
            <p class="text-[15px] text-on-surface-variant">{{ t("Couldn't load. Check your connection.") }}</p>
            <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="places == null" class="mt-3 space-y-2.5">
            <div v-for="i in 3" :key="i" class="h-[108px] animate-pulse rounded-[18px] bg-white/70"></div>
        </div>
        <div v-else-if="!places.length" class="py-12 text-center">
            <p class="text-[15px] text-on-surface-variant">{{ t('Nothing saved yet.') }}</p>
            <button type="button" class="btn-secondary mt-3" @click="router.push('/search')">{{ t('Find places') }}</button>
        </div>
        <template v-else>
            <div v-if="chips.length > 2" class="-mx-5 mt-3 flex gap-2 overflow-x-auto px-5 scrollbar-hide">
                <button v-for="c in chips" :key="c.key" type="button" class="min-h-9 shrink-0 whitespace-nowrap rounded-full border px-3.5 text-[13.5px] font-bold"
                    :class="chip === c.key ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface'" :aria-pressed="chip === c.key" @click="chip = c.key">
                    {{ c.label }} {{ c.count }}
                </button>
            </div>
            <div class="mt-3 space-y-2.5">
                <div v-for="p in shown" :key="p.id" class="relative">
                    <ResultCard :x="p" />
                    <button type="button" class="absolute right-2 top-2 flex h-10 w-10 items-center justify-center rounded-full" :aria-label="t('Remove from Saved')" @click="unsave(p)">
                        <Heart :size="20" class="fill-[#E11D48] text-[#E11D48]" />
                    </button>
                </div>
            </div>
        </template>

        <template v-if="watches.length">
            <h2 class="mb-2 mt-7 text-[12px] font-extrabold uppercase tracking-[1px] text-[#6B7280]">{{ t('Tell me when it frees up') }}</h2>
            <div class="space-y-2.5">
                <div v-for="w in watches" :key="w.id" class="flex items-center gap-3 rounded-[18px] border border-outline-variant bg-white py-3 pl-3.5 pr-1">
                    <component :is="watchTold(w) ? BellRing : Bell" :size="22" :class="watchTold(w) ? 'text-secondary' : 'text-primary'" />
                    <RouterLink :to="`/courts/${w.court_id}`" class="min-w-0 flex-1">
                        <span class="block truncate text-[15px] font-extrabold text-on-surface">{{ w.venue }}</span>
                        <span class="block text-[13px] text-on-surface-variant">{{ watchLine(w) }}</span>
                        <span class="mt-1 inline-block rounded-lg px-2 py-0.5 text-[11.5px] font-extrabold" :class="watchTold(w) ? 'bg-secondary-container text-[#15803D]' : 'bg-cream-deep text-primary'">
                            {{ watchTold(w) ? t('It freed up: book now') : t('Watching') }}
                        </span>
                    </RouterLink>
                    <button type="button" class="flex h-11 w-11 items-center justify-center rounded-full text-on-surface-variant" :aria-label="t('Stop watching')" @click="stop(w)"><X :size="20" /></button>
                </div>
            </div>
            <p class="mt-2 text-[13px] leading-[1.4] text-on-surface-variant">{{ t('If someone cancels, we send you a message straight away. The first to book gets it.') }}</p>
        </template>
    </div>
</template>
