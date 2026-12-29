<script setup>
// "Offers for this booking", the same as the app's OfferSheet: a code box, the place's offers
// and KoCourt points. Each choice asks for a new price; Done goes back to the review.
import { ref, computed } from 'vue'
import { X } from 'lucide-vue-next'
import OfferCoupon from './OfferCoupon.vue'
import { review, requote } from '../../utils/checkout'
import { rupees } from '../../utils/format'
import { t, label } from '../../i18n'
import { fill } from '../../utils/ticket'

const emit = defineEmits(['close'])
const paise = (v) => Math.round(Number(v) || 0)
const money = (p) => rupees(p / 100)
const code = ref(review.payload?.offer_code || '')
const busy = ref(false)
const error = ref('')

const list = computed(() => review.quote?.offers?.list || [])
const points = computed(() => review.quote?.points || {})
const usable = computed(() => paise(points.value.usable))
const using = computed(() => paise(points.value.used) > 0)
const total = computed(() => paise(review.quote?.snapshot?.price?.total))
const saved = computed(() => paise(review.quote?.snapshot?.offer?.paise) + paise(review.quote?.snapshot?.points?.paise))
const lineOf = (o) => (o.eligible ? label(o, 'line') : label(o, 'reason') || label(o, 'line'))

async function change(c) {
    busy.value = true
    error.value = ''
    try {
        const q = await requote(c)
        if ('offer_code' in c && q.offers?.code === 'not_found') error.value = t('That code was not found here')
    } catch (e) {
        error.value = e?.response?.data?.message || t('Could not update the price. Try again.')
    } finally { busy.value = false }
}
</script>

<template>
    <div class="fixed inset-0 z-[410] flex items-end justify-center bg-black/40 sm:items-center" @click.self="emit('close')">
        <section role="dialog" aria-modal="true" aria-labelledby="offers-h" class="flex max-h-[88vh] w-full max-w-[430px] flex-col rounded-t-3xl bg-cream p-4 pb-[max(1rem,env(safe-area-inset-bottom))] sm:rounded-3xl">
            <div class="flex items-center">
                <h2 id="offers-h" class="flex-1 text-[18px] font-extrabold text-primary">{{ t('Offers for this booking') }}</h2>
                <button type="button" class="rounded-full p-1.5 hover:bg-cream-deep" :aria-label="t('Done')" @click="emit('close')"><X :size="20" /></button>
            </div>
            <form class="mt-2 flex gap-2.5" @submit.prevent="change({ offer_code: code.trim(), offer: 'auto' })">
                <input v-model="code" class="input-field flex-1 uppercase" :placeholder="t('ENTER CODE')" :aria-label="t('ENTER CODE')" />
                <button type="submit" class="rounded-[14px] bg-primary px-5 font-extrabold text-white disabled:opacity-60" :disabled="busy">{{ t('Apply') }}</button>
            </form>
            <p v-if="error" class="mt-1.5 text-[13px] text-red-600">{{ error }}</p>
            <div class="mt-1 min-h-0 flex-1 overflow-y-auto">
                <template v-if="list.length">
                    <p class="mb-2 mt-3.5 px-0.5 text-[12px] font-extrabold uppercase tracking-[0.08em] text-on-surface-variant">
                        {{ review.place?.name ? fill('FROM {0}', [review.place.name.toUpperCase()]) : t('FROM THE PLACE') }}
                    </p>
                    <OfferCoupon v-for="o in list" :key="o.id" :badge="label(o, 'badge')" :title="label(o, 'title')" :line="lineOf(o)"
                        :applied="!!o.applied" :enabled="o.eligible && !busy" :dim="!o.eligible" @toggle="change({ offer: o.applied ? 'none' : o.id })" />
                </template>
                <template v-if="usable > 0 || using">
                    <p class="mb-2 mt-3.5 px-0.5 text-[12px] font-extrabold uppercase tracking-[0.08em] text-on-surface-variant">{{ t('FROM KOCOURT') }}</p>
                    <OfferCoupon :badge="t('POINTS')" :title="fill('Use {0} points', [using ? paise(points.used) : usable])"
                        :line="fill('Pay {0} less with your KoCourt points. You have {1}.', [money((using ? paise(points.used) : usable) * 10), paise(points.balance)])"
                        :applied="using" :enabled="!busy" @toggle="change({ use_points: !using })" />
                </template>
                <p v-if="!list.length && !usable && !using" class="py-6 text-center text-on-surface-variant">{{ t('No offers for this booking yet.') }}</p>
            </div>
            <div class="mt-2.5 flex items-center gap-3">
                <div class="min-w-0 flex-1">
                    <p v-if="saved" class="text-[12.5px] font-extrabold text-secondary">{{ fill('You save {0}', [money(saved)]) }}</p>
                    <p class="flex items-baseline gap-1.5">
                        <span class="font-score text-[22px] font-bold text-primary">{{ money(total) }}</span>
                        <s v-if="saved" class="text-[13px] text-on-surface-variant">{{ money(total + saved) }}</s>
                    </p>
                </div>
                <button type="button" class="h-[50px] rounded-full bg-amber-brand px-7 text-[16px] font-extrabold text-primary disabled:opacity-60" :disabled="busy" @click="emit('close')">{{ t('Done') }}</button>
            </div>
        </section>
    </div>
</template>
