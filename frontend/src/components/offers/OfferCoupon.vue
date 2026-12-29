<script setup>
// A coupon, the same as the app's OfferCoupon: an amber strip with the badge on its side, the
// title and a line, and Apply or Applied (or a word such as AUTO in place of the button).
import { Check } from 'lucide-vue-next'
import { t } from '../../i18n'

defineProps({
    badge: { type: String, default: '' },
    title: { type: String, default: '' },
    line: { type: String, default: '' },
    applied: { type: Boolean, default: false },
    enabled: { type: Boolean, default: true },
    dim: { type: Boolean, default: false },
    action: { type: String, default: null },
})
defineEmits(['toggle'])
</script>

<template>
    <div class="mb-2.5 flex overflow-hidden rounded-2xl bg-white" :class="[applied ? 'border-2 border-secondary' : 'border border-outline-variant/70', dim ? 'opacity-55' : '']">
        <div class="grid w-10 shrink-0 place-items-center" :class="dim ? 'bg-[#FFE2B3]' : 'bg-amber-brand'">
            <span class="-rotate-90 whitespace-nowrap text-[11px] font-black tracking-[0.08em] text-primary">{{ badge }}</span>
        </div>
        <div class="min-w-0 flex-1 px-3.5 py-3">
            <p class="text-[15.5px] font-extrabold leading-snug text-primary">{{ title }}</p>
            <p v-if="line" class="mt-0.5 text-[12.5px] leading-snug text-on-surface-variant">{{ line }}</p>
        </div>
        <div class="grid shrink-0 place-items-center pr-2.5">
            <span v-if="action !== null" class="text-[12px] font-black tracking-[0.05em] text-[#B86E00]">{{ action }}</span>
            <button v-else-if="applied" type="button" class="inline-flex items-center gap-1 px-2 py-1.5 text-[14px] font-extrabold text-secondary" :disabled="!enabled" @click="$emit('toggle')">
                <Check :size="16" />{{ t('Applied') }}
            </button>
            <button v-else type="button" class="rounded-full border border-primary px-3.5 py-1.5 text-[14px] font-extrabold text-primary disabled:opacity-50" :disabled="!enabled" @click="$emit('toggle')">{{ t('Apply') }}</button>
        </div>
    </div>
</template>
