<script setup>
// "Review and pay" before any money moves; same content as the app's sheet
// (kocourt_shared/lib/services/payment_service.dart).
import { watch, ref, nextTick } from 'vue'
import { CircleCheck, Store } from 'lucide-vue-next'
import { rupees } from '@/utils/format'
import { t } from '@/utils/i18n'

const props = defineProps({
  open: { type: Boolean, default: false },
  title: { type: String, default: '' }, // what is being paid for
  details: { type: Array, default: () => [] }, // court, day and time
  rows: { type: Array, default: () => [] }, // [{ label, paise }], zero rows already left out
  total: { type: Number, default: 0 }, // paise
  terms: { type: Array, default: () => [] },
  payOnline: { type: Boolean, default: true },
  payAtVenue: { type: Boolean, default: false },
})
const emit = defineEmits(['choose']) // 'online', 'venue' or null when closed

const box = ref(null)
watch(() => props.open, async (open) => { if (open) { await nextTick(); box.value?.focus() } })
const money = (paise) => rupees(paise / 100)
</script>

<template>
  <Teleport to="#app-root">
    <Transition name="pay-sheet">
      <div v-if="open" class="absolute inset-0 z-[210] flex items-end bg-black/50" @click.self="emit('choose', null)" @keydown.esc="emit('choose', null)">
        <div ref="box" tabindex="-1" role="dialog" aria-modal="true" aria-labelledby="pay-title"
          class="flex max-h-[92%] w-full flex-col rounded-t-3xl bg-white px-5 pb-[max(1.25rem,env(safe-area-inset-bottom,0px))] pt-5 outline-none">
          <h3 id="pay-title" class="text-xl font-extrabold text-on-surface">{{ payOnline ? t('Review and pay') : t('Review your booking') }}</h3>
          <p class="mt-2 text-[15px] font-bold text-on-surface">{{ title }}</p>
          <p v-for="line in details" :key="line" class="text-sm text-on-surface-variant">{{ line }}</p>

          <div class="mt-4 min-h-0 flex-1 overflow-y-auto">
            <dl class="space-y-2 text-sm">
              <div v-for="row in rows" :key="row.label" class="flex items-baseline justify-between gap-3">
                <dt class="text-on-surface-variant">{{ row.label }}</dt>
                <dd class="font-semibold tabular-nums text-on-surface">{{ money(row.paise) }}</dd>
              </div>
              <div class="flex items-baseline justify-between gap-3 border-t border-gray-200 pt-3">
                <dt class="text-base font-bold text-on-surface">{{ t('Total') }}</dt>
                <dd class="text-[28px] font-extrabold leading-none tabular-nums text-on-surface">{{ money(total) }}</dd>
              </div>
            </dl>
            <ul class="mt-4 space-y-1.5 pb-1">
              <li v-for="line in terms" :key="line" class="flex gap-2 text-[13px] leading-snug text-on-surface-variant">
                <CircleCheck :size="16" class="mt-px shrink-0 text-primary" /><span>{{ line }}</span>
              </li>
            </ul>
          </div>

          <button v-if="payOnline" type="button" class="mt-4 w-full rounded-[14px] bg-primary py-4 text-base font-bold text-on-primary active:scale-[0.99]"
            @click="emit('choose', 'online')">{{ t('Pay {0}', money(total)) }}</button>
          <button v-if="payAtVenue" type="button" class="mt-2 flex w-full items-center justify-center gap-3 rounded-[14px] border-2 px-4 py-2.5 active:scale-[0.99]"
            :class="payOnline ? 'border-outline-variant bg-white text-on-surface' : 'mt-4 border-primary bg-primary text-on-primary'"
            @click="emit('choose', 'venue')">
            <Store :size="20" class="shrink-0" />
            <span class="text-left"><span class="block text-base font-bold">{{ t('Pay at the venue') }}</span>
              <span class="block text-[13px] opacity-80">{{ t('Book now, pay cash or UPI at the desk') }}</span></span>
          </button>
          <button type="button" class="mt-1 w-full py-3 text-sm font-bold text-on-surface-variant" @click="emit('choose', null)">{{ t('Not now') }}</button>
        </div>
      </div>
    </Transition>
  </Teleport>
</template>

<style scoped>
.pay-sheet-enter-active, .pay-sheet-leave-active { transition: opacity 0.2s ease; }
.pay-sheet-enter-active > div, .pay-sheet-leave-active > div { transition: transform 0.25s cubic-bezier(0.22, 1, 0.36, 1); }
.pay-sheet-enter-from, .pay-sheet-leave-to { opacity: 0; }
.pay-sheet-enter-from > div, .pay-sheet-leave-to > div { transform: translateY(100%); }
@media (prefers-reduced-motion: reduce) {
  .pay-sheet-enter-active, .pay-sheet-leave-active, .pay-sheet-enter-active > div, .pay-sheet-leave-active > div { transition: none; }
}
</style>
