<script setup>
// Things to know (short facts with an icon each) and where the place is.
import { computed } from 'vue'
import { MapPin } from 'lucide-vue-next'
import { t } from '../../i18n'
import { directionsLink } from '../../utils/placePage'

const props = defineProps({
    /** [{ icon, title, sub }] */
    rows: { type: Array, default: () => [] },
    place: { type: Object, default: null },
})
const address = computed(() => (props.place?.location || '').trim())
const route = computed(() => (props.place ? directionsLink(props.place.lat, props.place.lng, address.value) : null))
</script>

<template>
    <div>
        <section v-if="rows.length">
            <h2 class="place-h">{{ t('Things to know') }}</h2>
            <ul class="rounded-[18px] border border-outline-variant bg-white px-3.5">
                <li v-for="(r, i) in rows" :key="i" class="flex gap-2.5 py-2.5" :class="i ? 'border-t border-[#F0EADF]' : ''">
                    <span class="flex h-8 w-8 shrink-0 items-center justify-center rounded-[10px] bg-cream-deep text-primary"><component :is="r.icon" :size="17" /></span>
                    <div>
                        <p class="text-[14px] font-bold text-on-surface">{{ r.title }}</p>
                        <p v-if="r.sub" class="text-[12.5px] text-on-surface-variant">{{ r.sub }}</p>
                    </div>
                </li>
            </ul>
        </section>

        <section v-if="place && (address || route)" :class="rows.length ? 'mt-6' : ''">
            <h2 class="place-h">{{ t('Where it is') }}</h2>
            <div class="flex items-center gap-3 rounded-[18px] border border-outline-variant bg-white py-3 pl-3.5 pr-2">
                <span class="flex h-11 w-11 shrink-0 items-center justify-center rounded-[14px] bg-primary text-amber-brand"><MapPin :size="22" /></span>
                <div class="min-w-0 flex-1">
                    <p class="text-[14px] font-semibold text-on-surface">{{ address }}</p>
                    <p v-if="place.landmark" class="text-[12.5px] text-on-surface-variant">{{ place.landmark }}</p>
                </div>
                <a v-if="route" :href="route" target="_blank" rel="noopener" class="px-2 py-2 text-[14px] font-extrabold text-primary">{{ t('Directions') }}</a>
            </div>
        </section>
    </div>
</template>

<style scoped>
.place-h { @apply mb-2.5 text-[19px] font-extrabold text-on-surface; }
</style>
