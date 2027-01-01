<script setup>
// Home's main menu: one tile per section with businesses near the customer. Sports stays on
// Home; the others open their section page.
import { computed, onMounted, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { sections, loadSections, SECTION_TABS } from '../../utils/sections'
import SectionCard from './SectionCard.vue'
import { findSpot } from '../../utils/where'
import { t } from '../../i18n'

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
    <!-- The app's row: each section as a small card on its own colour, the open one ringed in navy -->
    <nav aria-label="Sections" class="flex gap-2 overflow-x-auto px-4 pb-1 pt-1 scrollbar-hide">
        <SectionCard v-for="s in rows" :key="s.key" :section-key="s.key" :selected="current() === s.key"
            :label="t(s.key === 'foryou' ? 'For you' : SECTION_TABS[s.key] || s.label)" @click="open(s.key)" />
    </nav>
</template>
