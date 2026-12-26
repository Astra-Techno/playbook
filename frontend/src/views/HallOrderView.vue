<script setup>
// A hall or service booking's ticket (GET /places/orders/:paymentId): its sessions, what is
// paid and what is due, paying the balance online when the place allows it, the cancellation
// terms as dates, and cancelling.
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { MapPin, Phone, CalendarCheck, Check } from 'lucide-vue-next'
import { useToastStore } from '../stores/toast'
import { rupees } from '../utils/format'
import { installment, paidSoFar, balanceLine, canPayBalance, refundPercentNow, orderSessionLines, orderFirstStart, dayTermLines } from '../utils/hall'
import { pay } from '../utils/checkout'
import { t } from '../i18n'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const order = ref(null)
const failed = ref(false)
const busy = ref(false)

async function load() {
    failed.value = false
    try { order.value = (await axios.get(`/places/orders/${route.params.paymentId}`)).data } catch { failed.value = true }
}
onMounted(load)

const o = computed(() => order.value || {})
const first = computed(() => orderFirstStart(o.value))
const cancelled = computed(() => o.value.status !== 'confirmed')
const past = computed(() => !!first.value && first.value < new Date())
const advance = computed(() => installment(o.value, 'advance'))
const balance = computed(() => installment(o.value, 'balance'))
const due = computed(() => balanceLine(o.value))
const terms = computed(() => o.value.cancellation || null)
const termLines = computed(() => (terms.value && first.value ? dayTermLines(terms.value, first.value, new Date()) : []))
const stamp = computed(() => (cancelled.value ? t('Cancelled') : past.value ? t('Done') : t('Booked')))
const tel = computed(() => (o.value.contact_phone ? `tel:${String(o.value.contact_phone).replace(/[^\d+]/g, '')}` : null))

async function payBalance() {
    busy.value = true
    const r = await pay({ type: 'balance', payload: { installment_id: balance.value.id }, summary: [o.value.venue, ...orderSessionLines(o.value)], eventStart: first.value })
    busy.value = false
    if (r.ok) { toast.success('Balance paid. You are all set.'); load() } else if (!r.cancelled) toast.error(r.error || 'Payment did not go through. Your balance is still due.')
}

async function cancel() {
    const pct = refundPercentNow(terms.value, first.value) ?? 0
    const back = Math.round((Number(advance.value?.amount) || 0) * pct / 100)
    const words = [
        'Every session of it is cancelled and the dates go back on sale.',
        pct > 0 ? `By the terms, you get back ${pct}% of the advance: about ${rupees(back)}.` : 'By the terms, the advance is not refunded now.',
        ...(balance.value?.status === 'paid' && !balance.value?.paid_online ? ['A balance paid at the place is returned by the place.'] : []),
    ]
    if (!window.confirm(`Cancel this booking?\n\n${words.join('\n\n')}`)) return
    const firstId = (o.value.sessions || []).find(s => s.status === 'confirmed')?.booking_id
    if (!firstId) return
    busy.value = true
    try {
        const res = await axios.delete(`/bookings/${firstId}`)
        toast.success(res.data?.message || 'Booking cancelled')
        load()
    } catch (e) {
        toast.error(e.response?.data?.message || 'The booking could not be cancelled.')
    } finally { busy.value = false }
}
</script>

<template>
    <div class="min-h-full bg-white px-5 pb-10 pt-3">
        <div v-if="failed" class="py-16 text-center">
            <p class="text-[15px] text-on-surface-variant">{{ t('This booking could not be loaded.') }}</p>
            <button type="button" class="btn-secondary mt-4" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="!order" class="space-y-3"><div class="h-40 animate-pulse rounded-3xl bg-surface-container" /><div class="h-24 animate-pulse rounded-2xl bg-surface-container" /></div>

        <template v-else>
            <Teleport to="#header-subject">{{ o.venue }}</Teleport>
            <article class="rounded-3xl border border-surface-variant/50 p-5">
                <div class="flex items-start justify-between gap-3">
                    <button type="button" class="min-w-0 text-left" @click="router.push(`/places/${o.court_id}`)">
                        <p class="text-[20px] font-bold leading-tight text-on-surface">{{ o.venue }}</p>
                        <p v-if="o.location" class="mt-0.5 flex items-center gap-1 text-[13px] text-on-surface-variant"><MapPin :size="13" />{{ o.location }}</p>
                    </button>
                    <span class="shrink-0 rounded-full px-2.5 py-1 text-[11.5px] font-bold uppercase tracking-wide"
                        :class="cancelled ? 'bg-error-container text-error' : 'bg-secondary/10 text-secondary'">{{ stamp }}</span>
                </div>
                <p class="mt-3 text-[14px] font-semibold text-on-surface">{{ o.event_type }}<template v-if="o.guests"> · {{ o.guests }} {{ t('guests') }}</template></p>
                <p v-if="o.event_venue" class="text-[13px] text-on-surface-variant">{{ t('At') }} {{ o.event_venue }}</p>
                <ul class="mt-3 space-y-1.5">
                    <li v-for="l in orderSessionLines(o, new Date(), cancelled)" :key="l" class="flex items-center gap-2 text-[14px] text-on-surface"><CalendarCheck :size="15" class="text-secondary" />{{ l }}</li>
                </ul>
                <a v-if="tel" :href="tel" class="mt-4 inline-flex h-10 items-center gap-1.5 rounded-full border border-surface-variant/60 px-4 text-[14px] font-bold text-on-surface"><Phone :size="15" />{{ t('Call') }}</a>
            </article>

            <section class="mt-5" aria-labelledby="pay-h">
                <h2 id="pay-h" class="mb-2 text-[17px] font-bold text-on-surface">{{ t('Payments') }}</h2>
                <dl class="space-y-2 rounded-2xl bg-surface-container-low p-4 text-[14px]">
                    <div class="flex justify-between"><dt class="text-on-surface-variant">{{ t('Booking price') }}</dt><dd class="font-semibold">{{ rupees(o.total) }}</dd></div>
                    <div v-if="advance" class="flex justify-between"><dt class="text-on-surface-variant">{{ t('Advance') }}<template v-if="advance.status === 'paid'"> · {{ t('paid') }}</template></dt><dd class="font-semibold">{{ rupees(advance.amount) }}</dd></div>
                    <div v-if="balance" class="flex justify-between">
                        <dt class="text-on-surface-variant">{{ balance.status === 'paid' ? t('Balance paid') : balance.status === 'cancelled' ? t('Balance (not due)') : t('Balance due') }}</dt>
                        <dd class="font-semibold">{{ rupees(balance.amount) }}</dd>
                    </div>
                    <div class="flex justify-between border-t border-surface-variant/50 pt-2"><dt class="font-bold">{{ t('Paid so far') }}</dt><dd class="font-bold">{{ rupees(paidSoFar(o)) }}</dd></div>
                </dl>
                <div v-if="due && !cancelled" class="mt-3 rounded-2xl p-3.5" :class="due.late ? 'bg-error-container' : 'bg-amber-50'">
                    <p class="text-[14px] font-bold" :class="due.late ? 'text-error' : 'text-amber-800'">{{ due.text }}</p>
                    <p class="mt-0.5 text-[12.5px] text-on-surface-variant">{{ canPayBalance(o) ? t('Pay online now, or at the place.') : t('Pay the balance at the place.') }}</p>
                    <button v-if="canPayBalance(o)" type="button" class="btn-primary mt-3 w-full" :disabled="busy" @click="payBalance">{{ t('Pay balance') }} {{ rupees(balance.amount) }}</button>
                </div>
            </section>

            <section v-if="termLines.length && !cancelled && !past" class="mt-5" aria-labelledby="terms-h">
                <h2 id="terms-h" class="mb-2 text-[17px] font-bold text-on-surface">{{ t('If plans change') }}</h2>
                <ul class="space-y-1.5">
                    <li v-for="l in termLines" :key="l" class="flex gap-2 text-[13.5px] text-on-surface-variant"><Check :size="15" class="mt-0.5 shrink-0 text-secondary" />{{ l }}</li>
                </ul>
                <button v-if="refundPercentNow(terms, first) !== null" type="button" class="mt-4 w-full rounded-xl border border-error/40 py-3 text-[14px] font-bold text-error disabled:opacity-50" :disabled="busy" @click="cancel">{{ t('Cancel booking') }}</button>
            </section>
        </template>
    </div>
</template>
