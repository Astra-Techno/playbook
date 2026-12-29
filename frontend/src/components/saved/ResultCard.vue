<script setup>
// One place in search results and in Saved: photo, kind, name, distance and rating, price, when it is
// free today and its offer (the same as the app's SearchResultCard).
import { t, label } from '../../i18n'
import { sectionArt } from '../../utils/sections'
import { freeWhen, nearKind } from '../../utils/near'
import { resultPrice, resultLine, resultLink } from '../../utils/search'

defineProps({ x: { type: Object, required: true } })
</script>

<template>
    <RouterLink :to="resultLink(x)" class="flex gap-3 rounded-[18px] border border-outline-variant bg-white p-3">
        <span class="relative flex h-[84px] w-[84px] shrink-0 items-center justify-center overflow-hidden rounded-xl bg-cream-deep">
            <img v-if="sectionArt(x.section)" :src="sectionArt(x.section)" alt="" class="h-[64px] w-[64px] object-contain" />
            <img v-photo v-if="x.image_url" :src="x.image_url" alt="" class="absolute inset-0 h-full w-full object-cover" @error="$event.target.remove()" />
        </span>
        <span class="min-w-0 flex-1 pr-8">
            <span v-if="nearKind(x)" class="block truncate text-[11px] font-extrabold uppercase tracking-[0.8px] text-[#6B7280]">{{ nearKind(x) }}</span>
            <span class="line-clamp-2 text-[15.5px] font-extrabold leading-[1.25] text-on-surface">{{ x.name }}</span>
            <span v-if="resultLine(x)" class="mt-0.5 block truncate text-[12.5px] tabular-nums text-on-surface-variant">{{ resultLine(x) }}</span>
            <span class="mt-2 flex flex-wrap items-center gap-2">
                <span v-if="resultPrice(x)" class="text-[14px] font-extrabold text-on-surface">{{ resultPrice(x) }}</span>
                <span class="rounded-lg px-2 py-[3px] text-[12px] font-extrabold" :class="freeWhen(x) ? 'bg-secondary-container text-[#15803D]' : 'bg-surface-container text-on-surface-variant'">{{ freeWhen(x) || t('Full today') }}</span>
                <span v-if="x.offer" class="rounded-lg bg-amber-brand px-2 py-[3px] text-[12px] font-extrabold text-primary">{{ label(x.offer, 'badge') }}</span>
            </span>
        </span>
    </RouterLink>
</template>
