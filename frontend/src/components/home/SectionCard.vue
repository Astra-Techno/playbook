<script setup>
// One section in the top row, the same as the app: the drawing and the name together on the
// section's own soft colour, so each reads as one card and the row stays tight. The open one is ringed in navy.
import { computed } from 'vue'
import { sectionIcon, sectionArt, sectionTint } from '../../utils/sections'
import { lang } from '../../i18n'
import { Sparkle, LayoutGrid } from 'lucide-vue-next'

const props = defineProps({ sectionKey: { type: String, required: true }, label: { type: String, required: true }, selected: Boolean })
const tint = computed(() => props.sectionKey === 'foryou' ? { bg: '#FFF3DC', fg: '#16284C' }
    : props.sectionKey === 'all' ? { bg: '#ECEEF1', fg: '#16284C' } : sectionTint(props.sectionKey))
const art = computed(() => ['foryou', 'all'].includes(props.sectionKey) ? null : sectionArt(props.sectionKey))
const icon = computed(() => props.sectionKey === 'foryou' ? Sparkle : props.sectionKey === 'all' ? LayoutGrid : sectionIcon(props.sectionKey))
</script>

<template>
    <button type="button" :data-test="`section-${sectionKey}`" :aria-current="selected ? 'page' : undefined"
        class="flex h-[86px] shrink-0 flex-col items-center rounded-2xl border-2 px-[5px] pb-1.5 pt-2 text-center transition-transform active:scale-95"
        :class="[lang === 'ta' ? 'w-[96px]' : 'w-[74px]', selected ? 'border-primary' : 'border-transparent']"
        :style="{ background: tint.bg }">
        <span class="flex h-10 w-10 shrink-0 items-center justify-center">
            <img v-if="art" :src="art" alt="" class="h-full w-full object-contain" />
            <component :is="icon" v-else :size="26" :stroke-width="1.9" :style="{ color: tint.fg }" />
        </span>
        <span class="mt-1 flex min-h-0 w-full flex-1 items-center justify-center">
            <span class="line-clamp-2 w-full leading-[1.12] text-on-surface" :class="[lang === 'ta' ? 'text-[10px]' : 'text-[11px]', selected ? 'font-extrabold' : 'font-bold']">{{ label }}</span>
        </span>
    </button>
</template>
