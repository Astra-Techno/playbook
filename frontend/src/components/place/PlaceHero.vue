<script setup>
// The top of every business page, as in the app: a big photo with the kind, name and area on
// it, a white strip of numbers, and Call, Chat, Directions and Share.
import { computed, ref, useSlots } from 'vue'
import SaveHeart from '../saved/SaveHeart.vue'
import { MapPin, Phone, MessageCircle, Navigation, Share2, Star, BadgeCheck, ShieldCheck, ChevronRight } from 'lucide-vue-next'
import TrustSheet from '../trust/TrustSheet.vue'
import { t } from '../../i18n'
import { callLink, whatsAppLink, directionsLink } from '../../utils/placePage'

const props = defineProps({
    photos: { type: Array, default: () => [] },
    kind: { type: String, default: '' },
    name: { type: String, required: true },
    where: { type: String, default: '' },
    verified: { type: Boolean, default: false },
    stats: { type: Array, default: () => [] },
    /** contact_phone, lat, lng, location */
    place: { type: Object, default: () => ({}) },
    showDirections: { type: Boolean, default: true },
    /** The place's id: shows the heart that keeps it in Saved. */
    saveId: { type: [Number, String], default: null },
    /** The place's id for "Why trust this place"; shown when the place is verified. */
    placeId: { type: [Number, String], default: null },
})
const emit = defineEmits(['share', 'open'])

const broken = ref([])
const shown = computed(() => props.photos.filter(src => src && !broken.value.includes(src)))
const at = ref(0)
const onScroll = (e) => { at.value = Math.round(e.target.scrollLeft / Math.max(1, e.target.clientWidth)) }

const call = computed(() => callLink(props.place.contact_phone))
const chat = computed(() => whatsAppLink(props.place.contact_phone, props.name, t))
const slots = useSlots()
const trustOpen = ref(false)
// The trust line under the name takes one more row of the photo, as in the app.
const heroHeight = computed(() => {
    const pill = props.verified && props.placeId
    return slots.top ? (pill ? 'h-[312px]' : 'h-[280px]') : (pill ? 'h-[272px]' : 'h-[240px]')
})
const route = computed(() => (props.showDirections ? directionsLink(props.place.lat, props.place.lng, props.place.location) : null))
</script>

<template>
    <div>
        <div class="relative overflow-hidden bg-gradient-to-br from-[#22396B] to-primary" :class="heroHeight">
            <div v-if="shown.length" class="flex h-full snap-x snap-mandatory overflow-x-auto scrollbar-hide" @scroll.passive="onScroll">
                <img v-photo v-for="(src, i) in shown" :key="src" :src="src" :alt="i === 0 ? name : ''" :loading="i ? 'lazy' : 'eager'"
                    class="h-full w-full shrink-0 snap-center cursor-pointer object-cover" @error="broken.push(src)" @click="emit('open', i)" />
            </div>
            <div class="pointer-events-none absolute inset-0 bg-[linear-gradient(180deg,rgba(14,26,51,.35)_0%,rgba(14,26,51,0)_30%,rgba(14,26,51,0)_45%,rgba(14,26,51,.92)_100%)]" />
            <!-- Back, share and save, where the page has its own -->
            <div v-if="$slots.top" class="absolute inset-x-0 top-0 z-10"><slot name="top" /></div>
            <SaveHeart v-if="saveId && !$slots.top" :place-id="saveId" class="absolute right-4 top-4 z-10" />
            <span v-if="shown.length > 1" class="absolute right-4 rounded-full bg-black/55 px-2.5 py-1 text-[12px] font-bold text-white tabular-nums"
                :class="$slots.top ? 'top-[calc(max(3rem,env(safe-area-inset-top,0px)+0.75rem)+3.5rem)]' : saveId ? 'top-[4.25rem]' : 'top-4'">
                {{ at + 1 }} / {{ shown.length }}
            </span>
            <div class="pointer-events-none absolute inset-x-5 text-white" :class="stats.length ? 'bottom-14' : 'bottom-7'">
                <span v-if="kind" class="rounded-md bg-amber-brand px-2 py-0.5 text-[11px] font-extrabold uppercase tracking-[.08em] text-primary">{{ kind }}</span>
                <h1 class="mt-2 line-clamp-2 text-[28px] font-extrabold leading-[1.15]">
                    {{ name }}<BadgeCheck v-if="verified" :size="22" class="ml-1.5 inline -translate-y-0.5 text-amber-brand" :aria-label="t('Verified')" />
                </h1>
                <p v-if="where" class="mt-1 flex items-center gap-1.5 truncate text-[14px] text-white/90"><MapPin :size="15" class="shrink-0 text-amber-brand" />{{ where }}</p>
                <button v-if="verified && placeId" type="button" class="pointer-events-auto mt-2 inline-flex max-w-full items-center gap-1.5 rounded-full border border-white/25 bg-white/15 px-2.5 py-1 text-[12.5px] font-bold text-white backdrop-blur-sm"
                    @click="trustOpen = true">
                    <ShieldCheck :size="14" class="shrink-0 text-amber-brand" /><span class="truncate">{{ t('Verified by KoCourt · Why trust this place') }}</span><ChevronRight :size="14" class="shrink-0" />
                </button>
            </div>
        </div>

        <!-- Over the bottom edge of the photo, as in the design: the numbers, then Call, Chat, Directions and Share -->
        <div class="relative z-10 mx-4 rounded-[18px] border border-outline-variant bg-white px-1 shadow-[0_8px_22px_rgba(22,40,76,.10)]" :class="stats.length ? '-mt-9 pt-3' : 'mt-3'">
            <div v-if="stats.length" class="flex">
                <div v-for="(s, i) in stats" :key="i" class="flex-1 text-center" :class="i ? 'border-l border-outline-variant' : ''">
                    <p class="flex items-center justify-center gap-1 text-[18px] font-extrabold tabular-nums" :class="s.green ? 'text-secondary' : 'text-on-surface'">
                        <Star v-if="s.star" :size="16" class="fill-amber-brand text-amber-brand" />{{ s.value }}
                    </p>
                    <p class="px-1 text-[12px] leading-tight text-on-surface-variant">{{ s.label }}</p>
                </div>
            </div>
            <div class="flex" :class="stats.length ? 'mx-2 mt-2.5 border-t border-outline-variant' : ''">
                <a v-if="call" :href="call" class="place-action"><Phone :size="20" class="text-primary" />{{ t('Call') }}</a>
                <a v-if="chat" :href="chat" target="_blank" rel="noopener" class="place-action"><MessageCircle :size="20" class="text-primary" />{{ t('Chat') }}</a>
                <a v-if="route" :href="route" target="_blank" rel="noopener" class="place-action"><Navigation :size="20" class="text-primary" />{{ t('Directions') }}</a>
                <button type="button" class="place-action" @click="emit('share')"><Share2 :size="20" class="text-primary" />{{ t('Share') }}</button>
            </div>
        </div>
        <TrustSheet v-if="trustOpen" :place-id="placeId" @close="trustOpen = false" />
    </div>
</template>

<style scoped>
.place-action { @apply flex min-w-[60px] flex-1 flex-col items-center gap-1 rounded-xl py-2.5 text-[12px] font-bold text-on-surface; }
</style>
