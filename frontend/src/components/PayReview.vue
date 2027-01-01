<script setup>
// Review before paying, the same as the app's sheet: the place, the booking's date and time,
// the price in full, the terms, then one amber Pay button.
import { computed, ref } from 'vue'
import { X, Store, ShieldCheck, CheckCircle2, Tag, Sparkles } from 'lucide-vue-next'
import OfferSheet from './offers/OfferSheet.vue'
import CancelSteps from './trust/CancelSteps.vue'
import { freeTill } from '../utils/trust'
import { review, closeReview, payNote } from '../utils/checkout'
import { rupees, friendlyDay } from '../utils/format'
import { t, label } from '../i18n'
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
const offer = computed(() => review.quote?.snapshot?.offer || null)
const offerPaise = computed(() => paise(offer.value?.paise))
const pointsPaise = computed(() => paise(review.quote?.snapshot?.points?.paise))
// Rows: [label, paise, minus]. An offer comes off the booking; points come off KoCourt's fee.
const rows = computed(() => {
    const p = price.value
    const out = []
    if (day.value) {
        out.push([t('Booking price'), day.value.full?.total], [fill('Advance now ({0}%)', [day.value.advance_percent]), day.value.advance])
        out.push([`${t('Balance')}${dueBy(day.value.balance_due_at)}`, day.value.balance])
    } else out.push([review.type === 'subscription' ? t('Membership') : review.type === 'balance' ? t('Balance') : t('Booking'), paise(p.venue?.base) + offerPaise.value])
    if (addons.value) out.push([`   ${t('incl. kit rental')}`, addons.value])
    if (offerPaise.value) out.push([label(offer.value, 'title'), offerPaise.value, true])
    if (paise(p.venue?.tax)) out.push([t('GST'), p.venue.tax])
    // Points pay toward the fee and its GST together, so the fee shows as one line then.
    if (pointsPaise.value) out.push([t('KoCourt fee with GST'), paise(p.fee?.total) + pointsPaise.value], [t('KoCourt points'), pointsPaise.value, true])
    else {
        if (paise(p.fee?.base)) out.push([t('KoCourt fee'), p.fee.base])
        if (paise(p.fee?.tax)) out.push([t('GST on fee'), p.fee.tax])
    }
    return out.filter(([, v]) => paise(v) > 0)
})

// The green strip with what was saved, or a row that opens the offers.
const sheet = ref(false)
const offerList = computed(() => review.quote?.offers?.list || [])
const usable = computed(() => paise(review.quote?.points?.usable))
const saved = computed(() => offerPaise.value + pointsPaise.value)
const strip = computed(() => {
    if (!offerList.value.length && !usable.value) return null
    const others = offerList.value.filter((o) => o.eligible && !o.applied).length
    const sub = [
        others > 0 ? (others === 1 ? t('1 more offer') : fill('{0} more offers', [others])) : '',
        usable.value > 0 && !pointsPaise.value ? fill('{0} points to use', [usable.value]) : '',
    ].filter(Boolean).join(' · ')
    const title = !saved.value ? t('Offers and points')
        : offer.value ? fill(pointsPaise.value ? '{0} saved with {1} and points' : '{0} saved with {1}', [money(saved.value), label(offer.value, 'title')])
        : fill('{0} saved with points', [money(saved.value)])
    return { title, sub }
})
// "If your plans change": the quote's cancel steps (step 6), in place of the policy lines.
const cancel = computed(() => (review.quote?.cancel && Array.isArray(review.quote.cancel.steps) ? review.quote.cancel : null))
const free = computed(() => (cancel.value ? freeTill(cancel.value) : ''))
// "You earn 33 points and stamp 5 of 5 here."
const earn = computed(() => paise(review.quote?.points?.earn))
const stampText = computed(() => {
    const card = [...offerList.value].reverse().find((o) => o.kind === 'nth_free' && o.stamps)
    return card && !card.applied ? ` ${fill('and stamp {0} of {1} here', [paise(card.stamps.have) + 1, paise(card.stamps.need)])}` : ''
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

                <button v-if="strip" type="button" class="mb-2.5 flex w-full items-center gap-3 rounded-[18px] border p-3 text-left"
                    :class="saved ? 'border-secondary bg-[#E7F4EE]' : 'border-outline-variant/70 bg-white'" @click="sheet = true">
                    <span class="grid h-9 w-9 shrink-0 place-items-center rounded-[10px]" :class="saved ? 'bg-secondary text-white' : 'bg-amber-brand text-primary'"><Tag :size="19" /></span>
                    <span class="min-w-0 flex-1">
                        <span class="block text-[14.5px] font-extrabold" :class="saved ? 'text-secondary' : 'text-primary'">{{ strip.title }}</span>
                        <span v-if="strip.sub" class="block text-[12.5px] text-on-surface-variant">{{ strip.sub }}</span>
                    </span>
                    <span class="text-[14px] font-extrabold text-primary">{{ saved ? t('Change') : t('See') }}</span>
                </button>

                <dl class="space-y-2 rounded-[18px] border border-outline-variant/70 bg-white px-4 py-3">
                    <div v-for="[k, v, minus] in rows" :key="k" class="flex justify-between gap-3 text-[14px]">
                        <dt class="whitespace-pre text-on-surface-variant">{{ k }}</dt>
                        <dd class="font-score text-[15px] font-bold" :class="minus ? 'text-secondary' : 'text-primary'">{{ minus ? '−' : '' }}{{ money(v) }}</dd>
                    </div>
                    <p v-if="day && paise(day.balance) > 0" class="text-[12px] text-on-surface-variant">
                        {{ day.balance_online ? t('Pay the balance in the app or at the place.') : t('Pay the balance at the place.') }}
                    </p>
                    <div class="flex items-baseline justify-between border-t border-outline-variant/70 pt-2.5">
                        <dt class="text-[15px] font-extrabold text-primary">{{ day ? t('Pay now') : t('To pay') }}</dt>
                        <dd class="font-score text-[18px] font-bold text-primary">{{ money(total) }}</dd>
                    </div>
                </dl>

                <p v-if="earn > 0" class="mt-3 flex gap-2 px-1 text-[13px] leading-snug text-on-surface-variant">
                    <Sparkles :size="17" class="shrink-0 text-[#E08A00]" />
                    <span><b class="font-extrabold text-[#B86E00]">{{ fill('You earn {0} points', [earn]) }}</b>{{ stampText }}</span>
                </p>
                <CancelSteps v-if="cancel" :cancel="cancel" class="mt-3" />
                <ul v-else-if="review.terms.length" class="mt-3 space-y-1.5 px-1">
                    <li v-for="(line, i) in review.terms" :key="line" class="flex gap-2 text-[13px] leading-snug" :class="i === 0 ? 'font-bold text-secondary' : 'text-on-surface-variant'">
                        <ShieldCheck v-if="i === 0" :size="17" class="shrink-0 text-secondary" /><CheckCircle2 v-else :size="17" class="shrink-0 text-secondary" />{{ line }}
                    </li>
                </ul>

                <div class="mt-4 flex items-center gap-3">
                    <div class="min-w-0 flex-1">
                        <p class="text-[12px] text-on-surface-variant">{{ day ? t('Pay now') : t('To pay') }}</p>
                        <p class="font-score text-[22px] font-bold text-primary">{{ money(total) }}</p>
                        <p v-if="free" class="text-[12.5px] font-bold text-secondary">{{ free }}</p>
                    </div>
                    <button type="button" class="h-[52px] rounded-full bg-amber-brand px-7 text-[16px] font-extrabold text-primary" @click="closeReview(true)">{{ fill('Pay {0}', [money(total)]) }}</button>
                </div>
                <button type="button" class="mt-1 w-full py-2 text-[14px] font-semibold text-on-surface-variant" @click="closeReview(false)">{{ t('Not now') }}</button>
            </section>
            <OfferSheet v-if="sheet" @close="sheet = false" />
        </div>
        <!-- While the order is made and the payment page opens: a tap on Pay never looks like nothing happened -->
        <div v-if="payNote.text" class="fixed inset-0 z-[410] flex items-center justify-center bg-black/35" role="status" aria-live="polite">
            <div class="mx-10 flex items-center gap-3.5 rounded-[18px] bg-white px-5 py-4 shadow-lg">
                <span class="h-[22px] w-[22px] shrink-0 animate-spin rounded-full border-[2.6px] border-primary border-t-transparent" />
                <span class="text-[15px] font-bold text-on-surface">{{ t(payNote.text) }}</span>
            </div>
        </div>
    </Teleport>
</template>
