<script setup>
// Review before paying, the same as the app's sheet: the place, the booking's date and time,
// the price in full, the terms, then one amber Pay button.
import { computed } from 'vue'
import { X, Store, ShieldCheck, CheckCircle2 } from 'lucide-vue-next'
import { review, closeReview } from '../utils/checkout'
import { rupees, friendlyDay } from '../utils/format'
import { t } from '../i18n'
import { fill, ticketTimeRange } from '../utils/ticket'

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const DAYS = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT']
const paise = (v) => Math.round(Number(v) || 0)
const money = (v) => rupees(paise(v) / 100)
const price = computed(() => review.quote?.snapshot?.price || {})
const day = computed(() => review.quote?.snapshot?.day || null)
const addons = computed(() => paise(review.quote?.snapshot?.addons?.paise))
const total = computed(() => paise(price.value.total))
const start = computed(() => (review.start instanceof Date && !Number.isNaN(review.start.getTime()) ? review.start : null))
// Under the place's name: the summary less its first line, which names the place itself.
const lines = computed(() => (review.place ? review.summary.slice(1) : review.summary))
const dueBy = (at) => (at ? fill(', due by {0}', [friendlyDay(at)]) : '')
const rows = computed(() => {
    const p = price.value
    const out = []
    if (day.value) {
        out.push([t('Booking price'), day.value.full?.total], [fill('Advance now ({0}%)', [day.value.advance_percent]), day.value.advance])
        out.push([`${t('Balance')}${dueBy(day.value.balance_due_at)}`, day.value.balance])
    } else out.push([review.type === 'subscription' ? t('Membership') : review.type === 'balance' ? t('Balance') : t('Booking'), p.venue?.base])
    if (addons.value) out.push([`   ${t('incl. kit rental')}`, addons.value])
    if (paise(p.venue?.tax)) out.push([t('GST'), p.venue.tax])
    if (paise(p.fee?.base)) out.push([t('KoCourt fee'), p.fee.base])
    if (paise(p.fee?.tax)) out.push([t('GST on fee'), p.fee.tax])
    return out.filter(([, v]) => paise(v) > 0)
})
</script>

<template>
    <Teleport to="body">
        <div v-if="review.open" class="fixed inset-0 z-[400] flex items-end justify-center bg-black/50 sm:items-center" @click.self="closeReview(false)">
            <section role="dialog" aria-modal="true" aria-labelledby="pay-h"
                v-swipe-close="() => closeReview(false)" class="max-h-[92vh] w-full max-w-[430px] overflow-y-auto rounded-t-3xl bg-cream p-4 pb-[max(1rem,env(safe-area-inset-bottom))] sm:rounded-3xl">
                <div class="relative mb-3 text-center">
                    <h2 id="pay-h" class="text-[18px] font-extrabold text-primary">{{ t('Review your booking') }}</h2>
                    <button type="button" class="absolute -top-1 right-0 rounded-full p-1.5 hover:bg-cream-deep" :aria-label="t('Close')" @click="closeReview(false)"><X :size="20" /></button>
                </div>

                <div v-if="review.place" class="mb-2.5 flex items-center gap-3 rounded-[18px] border border-outline-variant/70 bg-white p-3">
                    <img @error="(e) => (e.target.style.display = 'none')" v-if="review.place.photo" :src="review.place.photo" alt="" class="h-[60px] w-[60px] shrink-0 rounded-xl object-cover" />
                    <span v-else class="grid h-[60px] w-[60px] shrink-0 place-items-center rounded-xl bg-cream-deep text-primary"><Store :size="22" /></span>
                    <div class="min-w-0">
                        <span v-if="review.place.kind" class="rounded-[5px] bg-amber-brand px-1.5 py-0.5 text-[10px] font-extrabold uppercase tracking-[0.08em] text-primary">{{ review.place.kind }}</span>
                        <p class="mt-1 line-clamp-2 text-[16px] font-extrabold leading-tight text-primary">{{ review.place.name }}</p>
                        <p v-if="review.place.area" class="truncate text-[12.5px] text-on-surface-variant">{{ review.place.area }}</p>
                    </div>
                </div>

                <div v-if="start || lines.length" class="mb-2.5 rounded-[18px] border border-outline-variant/70 bg-white p-3.5">
                    <p class="text-[12px] font-extrabold uppercase tracking-[0.08em] text-on-surface-variant">{{ t('YOUR BOOKING') }}</p>
                    <div class="mt-2.5 flex items-center gap-3">
                        <div v-if="start" class="w-14 shrink-0 rounded-xl bg-primary py-1.5 text-center">
                            <p class="text-[10px] font-extrabold uppercase text-amber-brand">{{ t(MONTHS[start.getMonth()]) }}</p>
                            <p class="font-score text-[22px] font-bold leading-none text-white">{{ start.getDate() }}</p>
                            <p class="text-[10px] font-bold text-white/80">{{ t(DAYS[start.getDay()]) }}</p>
                        </div>
                        <div class="min-w-0">
                            <p v-if="start && !day" class="text-[17px] font-extrabold text-primary">{{ ticketTimeRange(start, review.end) }}</p>
                            <p v-for="(line, i) in lines" :key="i" :class="i === 0 && (!start || day) ? 'text-[15px] font-bold text-primary' : 'text-[13px] text-on-surface-variant'">{{ line }}</p>
                        </div>
                    </div>
                </div>

                <dl class="space-y-2 rounded-[18px] border border-outline-variant/70 bg-white px-4 py-3">
                    <div v-for="[k, v] in rows" :key="k" class="flex justify-between gap-3 text-[14px]">
                        <dt class="whitespace-pre text-on-surface-variant">{{ k }}</dt><dd class="font-score text-[15px] font-bold text-primary">{{ money(v) }}</dd>
                    </div>
                    <p v-if="day && paise(day.balance) > 0" class="text-[12px] text-on-surface-variant">
                        {{ day.balance_online ? t('Pay the balance in the app or at the place.') : t('Pay the balance at the place.') }}
                    </p>
                    <div class="flex items-baseline justify-between border-t border-outline-variant/70 pt-2.5">
                        <dt class="text-[15px] font-extrabold text-primary">{{ day ? t('Pay now') : t('To pay') }}</dt>
                        <dd class="font-score text-[18px] font-bold text-primary">{{ money(total) }}</dd>
                    </div>
                </dl>

                <ul v-if="review.terms.length" class="mt-3 space-y-1.5 px-1">
                    <li v-for="(line, i) in review.terms" :key="line" class="flex gap-2 text-[13px] leading-snug" :class="i === 0 ? 'font-bold text-secondary' : 'text-on-surface-variant'">
                        <ShieldCheck v-if="i === 0" :size="17" class="shrink-0 text-secondary" /><CheckCircle2 v-else :size="17" class="shrink-0 text-secondary" />{{ line }}
                    </li>
                </ul>

                <div class="mt-4 flex items-center gap-3">
                    <div class="min-w-0 flex-1">
                        <p class="text-[12px] text-on-surface-variant">{{ day ? t('Pay now') : t('To pay') }}</p>
                        <p class="font-score text-[22px] font-bold text-primary">{{ money(total) }}</p>
                    </div>
                    <button type="button" class="h-[52px] rounded-full bg-amber-brand px-7 text-[16px] font-extrabold text-primary" @click="closeReview(true)">{{ fill('Pay {0}', [money(total)]) }}</button>
                </div>
                <button type="button" class="mt-1 w-full py-2 text-[14px] font-semibold text-on-surface-variant" @click="closeReview(false)">{{ t('Not now') }}</button>
            </section>
        </div>
    </Teleport>
</template>
