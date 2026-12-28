<script setup>
// The average with its star bars and the newest written review.
import { computed } from 'vue'
import { Star } from 'lucide-vue-next'
import { t } from '../../i18n'
import { summaryRating, reviewsWord, starBars } from '../../utils/placePage'

const props = defineProps({ summary: { type: Object, default: null } })
const rating = computed(() => summaryRating(props.summary))
const count = computed(() => Number(props.summary?.reviews) || 0)
const bars = computed(() => starBars(props.summary))
const latest = computed(() => props.summary?.latest || null)
const initials = (name) => (name || '?').split(/\s+/).filter(Boolean).map(p => p[0]).filter((_, i, a) => i === 0 || i === a.length - 1).join('').toUpperCase()
const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
const monthYear = (date) => {
    const d = new Date(`${date}T00:00:00`)
    return Number.isNaN(d.getTime()) ? '' : `${t(MONTHS[d.getMonth()])} ${d.getFullYear()}`
}
</script>

<template>
    <section v-if="rating">
        <h2 class="place-h">{{ t('Reviews') }}</h2>
        <div class="flex items-center gap-4 rounded-[18px] border border-outline-variant bg-white p-3.5">
            <div class="w-[86px] text-center">
                <p class="text-[36px] font-extrabold leading-none text-on-surface">{{ rating }}</p>
                <p class="mt-1 flex justify-center" :aria-label="t('{0} stars').replace('{0}', Math.round(Number(rating)))">
                    <Star v-for="i in 5" :key="i" :size="13" :class="i <= Math.round(Number(rating)) ? 'fill-amber-brand text-amber-brand' : 'fill-cream-deep text-cream-deep'" />
                </p>
                <p class="mt-0.5 text-[12px] text-on-surface-variant">{{ reviewsWord(count, t) }}</p>
            </div>
            <ul class="flex-1 space-y-[5px]">
                <li v-for="b in bars" :key="b.star" class="flex items-center gap-2 text-[12px] text-on-surface-variant" :aria-label="t('{0} stars: {1}').replace('{0}', b.star).replace('{1}', b.count)">
                    <span class="w-2">{{ b.star }}</span>
                    <span class="h-1.5 flex-1 rounded bg-cream-deep"><span class="block h-1.5 rounded bg-amber-brand" :style="{ width: `${b.width}%` }" /></span>
                </li>
            </ul>
        </div>
        <div v-if="latest" class="mt-2.5 rounded-[18px] border border-outline-variant bg-white p-3.5">
            <div class="flex items-center gap-2.5">
                <span class="flex h-[34px] w-[34px] items-center justify-center rounded-full bg-amber-brand text-[13px] font-extrabold text-primary">{{ initials(latest.name) }}</span>
                <div class="flex-1">
                    <p class="text-[14px] font-bold text-on-surface">{{ latest.name }}</p>
                    <p class="text-[12px] text-on-surface-variant">{{ monthYear(latest.date) }}</p>
                </div>
                <span class="flex" :aria-label="t('{0} stars').replace('{0}', latest.rating)">
                    <Star v-for="i in 5" :key="i" :size="12" :class="i <= latest.rating ? 'fill-amber-brand text-amber-brand' : 'fill-cream-deep text-cream-deep'" />
                </span>
            </div>
            <p class="mt-2 text-[13.5px] leading-relaxed text-on-surface">{{ latest.comment }}</p>
        </div>
    </section>
</template>

<style scoped>
.place-h { @apply mb-2.5 text-[19px] font-extrabold text-on-surface; }
</style>
