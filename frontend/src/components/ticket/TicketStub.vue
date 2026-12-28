<script setup>
// A coming booking as a stub: the date torn off on the left, then kind, name, line and a chip.
import { computed } from 'vue'
import { ticketDate, ticketWeekday } from '../../utils/ticket'

const props = defineProps({ entry: { type: Object, required: true } })
const chipClass = computed(() => ({ good: 'bg-[#E3F3EC] text-secondary', warn: 'bg-[#FFF4E0] text-[#B45309]' }[props.entry.tone] || 'bg-cream-deep text-primary'))
</script>

<template>
    <RouterLink :to="entry.route" class="mb-2.5 flex overflow-hidden rounded-[18px] border border-outline-variant/70 bg-white">
        <div class="flex w-16 shrink-0 flex-col items-center justify-center bg-[#F3EDE1] py-3">
            <template v-if="entry.start">
                <span class="text-[10px] font-extrabold uppercase text-[#B45309]">{{ ticketDate(entry.start).split(' ').pop() }}</span>
                <span class="font-score text-[22px] font-bold leading-none text-primary">{{ entry.start.getDate() }}</span>
                <span class="text-[10px] font-bold text-on-surface-variant">{{ ticketWeekday(entry.start) }}</span>
            </template>
        </div>
        <div class="w-0.5 shrink-0 border-l-2 border-dashed border-outline-variant" aria-hidden="true" />
        <div class="min-w-0 flex-1 px-3 py-2.5">
            <p v-if="entry.kind" class="truncate text-[10px] font-extrabold uppercase tracking-[0.08em] text-on-surface-variant">{{ entry.kind }}</p>
            <p class="truncate text-[15px] font-extrabold text-primary">{{ entry.name }}</p>
            <p v-if="entry.line" class="line-clamp-2 text-[12.5px] text-on-surface-variant">{{ entry.line }}</p>
            <span v-if="entry.chip" class="mt-1.5 inline-block rounded-full px-2 py-0.5 text-[11px] font-extrabold" :class="chipClass">{{ entry.chip }}</span>
        </div>
        <img @error="(e) => (e.target.style.display = 'none')" v-if="entry.photo" :src="entry.photo" alt="" class="w-[62px] shrink-0 object-cover" loading="lazy" />
    </RouterLink>
</template>
