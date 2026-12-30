<script setup>
// Home's main menu: one tile per section with businesses near the customer. Sports stays on
// Home; the others open their section page.
import { computed, onMounted, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { sections, loadSections, sectionIcon, sectionArt, SECTION_TABS } from '../../utils/sections'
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
    <!-- The app's row: each section's drawing alone on the white page, the open one ringed in navy -->
    <nav aria-label="Sections" class="flex gap-1 overflow-x-auto px-4 pb-1 pt-1.5 scrollbar-hide">
        <button v-for="s in rows" :key="s.key" type="button" :aria-current="current() === s.key ? 'page' : undefined"
            class="flex shrink-0 flex-col items-center gap-1 px-1 transition-transform active:scale-95"
            :class="lang === 'ta' ? 'w-[88px]' : 'w-[76px]'"
            @click="open(s.key)">
            <span class="flex h-[54px] w-[54px] items-center justify-center rounded-2xl border-2 p-[3px]" :class="current() === s.key ? 'border-primary' : 'border-transparent'">
                <img v-if="s.key !== 'foryou' && sectionArt(s.key)" :src="sectionArt(s.key)" alt="" class="h-full w-full object-contain" />
                <component :is="s.key === 'foryou' ? Sparkle : sectionIcon(s.key)" v-else :size="26" :stroke-width="1.9" class="text-primary" />
            </span>
            <span class="line-clamp-2 w-full text-center leading-[1.15]" :class="[lang === 'ta' ? 'text-[10.5px]' : 'text-[11.5px]', current() === s.key ? 'font-extrabold text-primary' : 'font-semibold text-on-surface']">{{ t(s.key === 'foryou' ? 'For you' : SECTION_TABS[s.key] || s.label) }}</span>
        </button>
    </nav>
</template>
