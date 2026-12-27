<script setup>
// Home's main menu: one tile per section with businesses near the customer. Sports stays on
// Home; the others open their section page.
import { computed, onMounted, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { sections, loadSections, sectionIcon, SECTION_TABS } from '../../utils/sections'
import { findSpot } from '../../utils/where'
import { t } from '../../i18n'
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
    <nav aria-label="Sections" class="flex gap-2 overflow-x-auto px-5 pb-1 pt-2 scrollbar-hide">
        <button v-for="s in rows" :key="s.key" type="button" :aria-current="current() === s.key ? 'page' : undefined"
            class="flex w-[76px] shrink-0 flex-col items-center gap-1.5 rounded-2xl py-2 transition-colors active:scale-95"
            :class="current() === s.key ? 'bg-primary/10' : 'hover:bg-surface-container'" @click="open(s.key)">
            <span class="flex h-11 w-11 items-center justify-center rounded-xl"
                :class="current() === s.key ? 'bg-primary text-white shadow-lg shadow-primary/25' : 'bg-surface-container-lowest text-on-surface border border-surface-variant/50'">
                <component :is="s.key === 'foryou' ? Sparkle : sectionIcon(s.key)" :size="22" :stroke-width="1.8" />
            </span>
            <span class="line-clamp-2 min-h-[2.5em] w-full px-0.5 text-center text-[11.5px] font-bold leading-[1.25]"
                :class="current() === s.key ? 'text-primary' : 'text-on-surface-variant'">{{ t(s.key === 'foryou' ? 'For you' : SECTION_TABS[s.key] || s.label) }}</span>
        </button>
    </nav>
</template>
