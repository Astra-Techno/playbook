<script setup>
// Reminders: how long before a booking, and whether to hear about watched slots and offers at saved places
// (GET/POST /me/reminders). The same as the app's RemindersScreen.
import { onMounted, ref } from 'vue'
import axios from 'axios'
import { t } from '../i18n'
import { useToastStore } from '../stores/toast'
import { REMINDER_LEADS, leadLabel } from '../utils/saved'

const toast = useToastStore()
const lead = ref(120)
const watch = ref(true)
const offers = ref(true)
const loaded = ref(false)
const failed = ref(false)

const load = async () => {
    failed.value = false
    try {
        const res = await axios.get('/me/reminders')
        lead.value = Number(res.data?.reminder_minutes ?? 120)
        watch.value = res.data?.notify_watch !== false
        offers.value = res.data?.notify_offers !== false
        loaded.value = true
    } catch { failed.value = true }
}
const save = async (change) => {
    try { await axios.post('/me/reminders', change); toast.success(t('Changes saved')) } catch { load() }
}
const pick = (m) => { if (lead.value === m) return; lead.value = m; save({ reminder_minutes: m }) }
const flip = (which) => {
    if (which === 'watch') { watch.value = !watch.value; save({ notify_watch: watch.value }) }
    else { offers.value = !offers.value; save({ notify_offers: offers.value }) }
}
onMounted(load)
</script>

<template>
    <div class="min-h-full bg-cream px-5 pb-28 pt-2">
        <div v-if="failed" class="py-12 text-center"><button type="button" class="btn-secondary" @click="load">{{ t('Try again') }}</button></div>
        <div v-else-if="!loaded" class="h-[260px] animate-pulse rounded-[18px] bg-white/70"></div>
        <template v-else>
            <div class="overflow-hidden rounded-[18px] border border-outline-variant bg-white">
                <div class="px-4 py-3.5">
                    <p class="text-[16px] font-bold text-on-surface">{{ t('Before a booking') }}</p>
                    <p class="mt-0.5 text-[13.5px] text-on-surface-variant">{{ t('A message with your ticket before you play') }}</p>
                    <div class="mt-2.5 flex flex-wrap gap-2">
                        <button v-for="m in REMINDER_LEADS" :key="m" type="button" class="min-h-9 rounded-full border px-3.5 text-[13.5px] font-bold"
                            :class="lead === m ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface'" :aria-pressed="lead === m" @click="pick(m)">
                            {{ leadLabel(m) }}
                        </button>
                    </div>
                </div>
                <button type="button" role="switch" :aria-checked="watch" class="flex w-full items-center gap-3 border-t border-outline-variant px-4 py-3.5 text-left" @click="flip('watch')">
                    <span class="min-w-0 flex-1">
                        <span class="block text-[16px] font-bold text-on-surface">{{ t("Slots I'm watching") }}</span>
                        <span class="block text-[13.5px] text-on-surface-variant">{{ t('When a full hour frees up') }}</span>
                    </span>
                    <span class="relative h-8 w-[52px] shrink-0 rounded-full transition-colors" :class="watch ? 'bg-primary' : 'bg-[#D1D5DB]'"><span class="absolute top-1 h-6 w-6 rounded-full bg-white transition-all" :class="watch ? 'left-[24px]' : 'left-1'"></span></span>
                </button>
                <button type="button" role="switch" :aria-checked="offers" class="flex w-full items-center gap-3 border-t border-outline-variant px-4 py-3.5 text-left" @click="flip('offers')">
                    <span class="min-w-0 flex-1">
                        <span class="block text-[16px] font-bold text-on-surface">{{ t('Offers at saved places') }}</span>
                        <span class="block text-[13.5px] text-on-surface-variant">{{ t('When a place you saved starts an offer') }}</span>
                    </span>
                    <span class="relative h-8 w-[52px] shrink-0 rounded-full transition-colors" :class="offers ? 'bg-primary' : 'bg-[#D1D5DB]'"><span class="absolute top-1 h-6 w-6 rounded-full bg-white transition-all" :class="offers ? 'left-[24px]' : 'left-1'"></span></span>
                </button>
            </div>
            <p class="mt-3 text-[13px] leading-[1.4] text-on-surface-variant">{{ t('Reminders come on your phone and in Notifications. They are for sports bookings for now.') }}</p>
        </template>
    </div>
</template>
