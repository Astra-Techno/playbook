<script setup>
// "Offers here" on a place page, the same as the app's OffersHere: one line per offer, with the
// customer's stamps on a stamp card and AUTO, NEW or STAMP on the right.
import { Tag, Check } from 'lucide-vue-next'
import { t, label } from '../../i18n'
import { fill } from '../../utils/ticket'
import { offerTag } from '../../utils/offers'

defineProps({ offers: { type: Array, default: () => [] } })
const line = (o) => {
    const title = label(o, 'title')
    if (o.kind === 'nth_free' && o.stamps) return `${title} · ${fill('you have {0}', [Math.round(Number(o.stamps.have) || 0)])}`
    const more = label(o, 'line')
    return more ? `${title} · ${more}` : title
}
</script>

<template>
    <section v-if="offers.length" class="rounded-[18px] border border-outline-variant/70 bg-white px-3.5 pb-2 pt-3" :aria-label="t('Offers here')">
        <h2 class="mb-2 text-[16px] font-extrabold text-primary">{{ t('Offers here') }}</h2>
        <div v-for="o in offers" :key="o.id" class="mb-1.5 flex items-center gap-2 rounded-xl bg-[#FFF4E0] px-2.5 py-2">
            <Check v-if="o.kind === 'nth_free'" :size="17" class="shrink-0 text-[#B86E00]" /><Tag v-else :size="17" class="shrink-0 text-[#B86E00]" />
            <p class="min-w-0 flex-1 text-[13.5px] font-bold text-primary">{{ line(o) }}</p>
            <span class="text-[11px] font-black tracking-[0.06em] text-[#B86E00]">{{ offerTag(o) }}</span>
        </div>
    </section>
</template>
