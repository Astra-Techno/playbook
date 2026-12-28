<script setup>
// The bar at the bottom of a business page: the price, a short note and the next step.
// The booking parts' own bars (sessions or dates chosen) sit above it once something is picked.
import { t } from '../../i18n'

defineProps({
    price: { type: String, default: '' },
    unit: { type: String, default: '' },
    note: { type: String, default: '' },
    label: { type: String, required: true },
})
const emit = defineEmits(['go'])
</script>

<template>
    <div class="fixed inset-x-0 bottom-0 z-20 mx-auto flex max-w-[430px] items-center gap-3 border-t border-outline-variant bg-white px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 shadow-[0_-8px_24px_rgba(22,40,76,.08)]">
        <div class="min-w-0 flex-1">
            <template v-if="price">
                <p class="text-[12px] text-on-surface-variant">{{ t('from') }}</p>
                <p class="truncate leading-tight"><span class="text-[19px] font-extrabold text-on-surface tabular-nums">{{ price }}</span><span v-if="unit" class="ml-1 text-[13px] font-semibold text-on-surface-variant">{{ unit }}</span></p>
            </template>
            <p v-if="note" class="truncate text-[12px] font-bold text-secondary">{{ note }}</p>
        </div>
        <button type="button" class="h-[52px] shrink-0 rounded-full bg-amber-brand px-6 text-[16px] font-extrabold text-primary" @click="emit('go')">{{ label }}</button>
    </div>
</template>
