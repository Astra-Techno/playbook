<script setup>
// "Review and pay": what is paid for, the price parts, the terms as dates, then Pay or Not now.
import { computed } from 'vue'
import { X, Check } from 'lucide-vue-next'
import { review, closeReview } from '../utils/checkout'
import { rupees, friendlyDay } from '../utils/format'

const paise = (v) => Math.round(Number(v) || 0)
const money = (v) => rupees(paise(v) / 100)
const price = computed(() => review.quote?.snapshot?.price || {})
const day = computed(() => review.quote?.snapshot?.day || null)
const total = computed(() => paise(price.value.total))
const dueBy = (at) => (at ? `, due by ${friendlyDay(at)}` : '')
const rows = computed(() => {
    const p = price.value
    const out = []
    if (day.value) {
        out.push(['Booking price', day.value.full?.total], [`Advance now (${day.value.advance_percent}%)`, day.value.advance])
        out.push([`Balance${dueBy(day.value.balance_due_at)}`, day.value.balance])
    } else out.push([review.type === 'balance' ? 'Balance' : 'Booking', p.venue?.base])
    if (paise(p.venue?.tax)) out.push(['GST', p.venue.tax])
    if (paise(p.fee?.base)) out.push(['KoCourt fee', p.fee.base])
    if (paise(p.fee?.tax)) out.push(['GST on fee', p.fee.tax])
    return out
})
</script>

<template>
    <Teleport to="body">
        <div v-if="review.open" class="fixed inset-0 z-[400] flex items-end justify-center bg-black/50 sm:items-center" @click.self="closeReview(false)">
            <section role="dialog" aria-modal="true" aria-labelledby="pay-h"
                v-swipe-close="() => closeReview(false)" class="max-h-[92vh] w-full max-w-[430px] overflow-y-auto rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl">
                <div class="flex items-start justify-between gap-3">
                    <h2 id="pay-h" class="text-[20px] font-bold text-on-surface">Review and pay</h2>
                    <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" aria-label="Close" @click="closeReview(false)"><X :size="20" /></button>
                </div>
                <p v-for="(line, i) in review.summary" :key="i" class="mt-1 text-[14px]" :class="i ? 'text-on-surface-variant' : 'font-semibold text-on-surface'">{{ line }}</p>

                <dl class="mt-4 space-y-2 rounded-2xl bg-surface-container-low p-4">
                    <div v-for="[k, v] in rows" :key="k" class="flex justify-between gap-3 text-[14px]">
                        <dt class="text-on-surface-variant">{{ k }}</dt><dd class="font-semibold text-on-surface">{{ money(v) }}</dd>
                    </div>
                    <p v-if="day && paise(day.balance) > 0" class="text-[12.5px] text-on-surface-variant">
                        {{ day.balance_online ? 'Pay the balance online or at the place.' : 'Pay the balance at the place.' }}
                    </p>
                    <div class="flex items-baseline justify-between border-t border-surface-variant/50 pt-3">
                        <dt class="text-[16px] font-bold text-on-surface">{{ day ? 'Pay now' : 'Total' }}</dt>
                        <dd class="text-[26px] font-bold text-on-surface">{{ money(total) }}</dd>
                    </div>
                </dl>

                <ul v-if="review.terms.length" class="mt-4 space-y-1.5">
                    <li v-for="line in review.terms" :key="line" class="flex gap-2 text-[13px] text-on-surface-variant"><Check :size="15" class="mt-0.5 shrink-0 text-secondary" />{{ line }}</li>
                </ul>

                <button type="button" class="btn-primary mt-5 w-full" @click="closeReview(true)">Pay {{ money(total) }}</button>
                <button type="button" class="mt-2 w-full py-2 text-[14px] font-semibold text-on-surface-variant" @click="closeReview(false)">Not now</button>
            </section>
        </div>
    </Teleport>
</template>
