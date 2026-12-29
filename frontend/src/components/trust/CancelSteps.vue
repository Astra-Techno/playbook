<script setup>
// "If your plans change": All back / Half back / Nothing back with when each ends, as in the
// app's CancelSteps (kocourt_shared/lib/widgets/trust.dart).
import { computed } from 'vue'
import { t } from '../../i18n'
import { cancelSteps, freeTill, stepLook } from '../../utils/trust'

const props = defineProps({ cancel: { type: Object, required: true } })
const steps = computed(() => cancelSteps(props.cancel).map((s) => stepLook(s)))
const free = computed(() => freeTill(props.cancel))
const on = computed(() => props.cancel.enabled !== false && steps.value.length > 0)
const BAR = { all: 'bg-secondary', part: 'bg-amber-brand', none: 'bg-[#D9D3C5]' }
const INK = { all: 'text-secondary', part: 'text-[#B45309]', none: 'text-primary' }
</script>

<template>
    <div class="rounded-[18px] border border-outline-variant bg-white px-4 py-3.5">
        <div class="flex items-start gap-3">
            <p class="flex-1 text-[16px] font-extrabold text-primary">{{ t('If your plans change') }}</p>
            <p v-if="free" class="max-w-[55%] text-right text-[13px] font-extrabold text-secondary">{{ free }}</p>
        </div>
        <p v-if="!on" class="mt-3 text-[13px] text-on-surface-variant">{{ t('This place does not take cancellations in the app.') }}</p>
        <div v-else class="mt-3 flex gap-1.5">
            <div v-for="(s, i) in steps" :key="i" class="min-w-0" :class="s.wide ? 'flex-[3]' : 'flex-[2]'">
                <div class="h-2 rounded-full" :class="BAR[s.tone]" />
                <p class="mt-2 text-[13px] font-extrabold leading-tight" :class="INK[s.tone]">{{ s.name }}</p>
                <p class="text-[11.5px] leading-snug text-on-surface-variant">{{ s.till }}</p>
            </div>
        </div>
        <p class="mt-3 text-[12.5px] leading-relaxed text-on-surface-variant">
            {{ t('Refunds go back to how you paid, in 5–7 days. The KoCourt fee comes back only on a full refund. If the place cancels, everything comes back.') }}
        </p>
    </div>
</template>
