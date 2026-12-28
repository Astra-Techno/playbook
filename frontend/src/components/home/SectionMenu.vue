<script setup>
// Home's main menu: one tile per section with businesses near the customer. Sports stays on
// Home; the others open their section page.
import { computed, onMounted, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { sections, loadSections, sectionIcon, SECTION_TABS } from '../../utils/sections'
import { findSpot } from '../../utils/where'
import { t, lang } from '../../i18n'
import { Sparkle } from 'lucide-vue-next'

const props = defineProps({ spot: { type: Object, default: null } })
const route = useRoute()
const router = useRouter()
const current = () => (route.name === 'section' ? route.params.key : route.name === 'sports' ? 'sports' : 'foryou')
const open = (key) => router.push(key === 'foryou' ? '/' : key === 'sports' ? '/sports' : `/sections/${key}`)
// For you comes first, so Home is always one tap back.
const rows = computed(() => [{ key: 'foryou' }, ...sections.value])

onMounted(async () => loadSections(props.spot || (await findSpot(4000))))
watch(() => props.spot, (s) => { if (s) loadSections(s) })
</script>

<template>
    <!-- The app's tiles: white cards, the open section filled purple -->
    <nav aria-label="Sections" class="flex gap-2 overflow-x-auto px-5 pb-1 pt-1.5 scrollbar-hide">
        <button v-for="s in rows" :key="s.key" type="button" :aria-current="current() === s.key ? 'page' : undefined"
            class="flex h-[76px] shrink-0 flex-col items-center justify-center gap-1 rounded-2xl border px-1 py-2 transition-colors active:scale-95"
            :class="[current() === s.key ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface', lang === 'ta' ? 'w-[100px]' : 'w-[84px]']"
            @click="open(s.key)">
            <component :is="s.key === 'foryou' ? Sparkle : sectionIcon(s.key)" :size="24" :stroke-width="1.9" :class="current() === s.key ? 'text-white' : 'text-primary'" />
            <span class="line-clamp-2 w-full text-center font-extrabold leading-[1.15]" :class="lang === 'ta' ? 'text-[11px]' : 'text-[11.5px]'">{{ t(s.key === 'foryou' ? 'For you' : SECTION_TABS[s.key] || s.label) }}</span>
        </button>
    </nav>
</template>
