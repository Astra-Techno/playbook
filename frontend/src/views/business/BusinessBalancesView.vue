<script setup>
import { t } from '../../i18n'
// Balances (/my-venues/:id/balances): what hall and service customers still owe after their
// advance, soonest due first, and what was collected. The business marks a balance paid at the
// venue, by cash or UPI. Same as the Partner app's balances screen
// (GET /places/:id/balances?status=due|paid, POST /places/installments/:id/collect).
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import axios from 'axios'
import { Phone, CheckCircle2, X } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import { dueLine, daysUntil, paidByWord, untilWords } from '../../utils/business'
import { rupees } from '../../utils/format'

const route = useRoute()
const toast = useToastStore()
const id = computed(() => route.params.id)
const due = ref(true)
const reply = ref(null)
const failed = ref('')
const busy = ref(false)
const placeName = ref('')

async function load() {
    failed.value = ''
    reply.value = null
    try { reply.value = (await axios.get(`/places/${id.value}/balances`, { params: { status: due.value ? 'due' : 'paid' } })).data }
    catch (e) { failed.value = e.response?.status === 404 || e.response?.status === 403 ? 'Only the owner and staff who handle bookings can see balances.' : 'Could not load balances.' }
}
onMounted(() => {
    load()
    axios.get(`/courts/${id.value}`).then(r => { placeName.value = (r.data.court ?? r.data)?.name || '' }).catch(() => {})
})
watch(due, load)

const rows = computed(() => (Array.isArray(reply.value?.balances) ? reply.value.balances : []))
const summary = computed(() => reply.value?.summary || { amount: 0, overdue: 0 })
const late = (b) => b.due_at && daysUntil(b.due_at) < 0
const day = (t) => untilWords(t)

const collecting = ref(null)
async function collect(method) {
    busy.value = true
    try {
        await axios.post(`/places/installments/${collecting.value.installment_id}/collect`, { method })
        toast.success('Balance recorded as paid at the venue.')
        collecting.value = null
        await load()
    } catch (e) { toast.error(e.response?.data?.message || e.response?.data?.error || 'Could not record the balance.') } finally { busy.value = false }
}
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="placeName">{{ placeName }}</span></Teleport>
        <h1 class="text-[22px] font-bold text-on-surface">{{ t('Balances') }}</h1>
        <div class="mt-3 flex gap-2" role="tablist" :aria-label="t('Which balances')">
            <button v-for="tb in [[true, 'To collect'], [false, 'Collected']]" :key="String(tb[0])" type="button" role="tab" :aria-selected="due === tb[0]"
                class="h-9 rounded-full border px-4 text-[13px] font-semibold" :class="due === tb[0] ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70 text-on-surface'" @click="due = tb[0]">{{ t(tb[1]) }}</button>
        </div>

        <div v-if="failed" class="mt-4 rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ failed }}</p>
            <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="!reply" class="mt-4 space-y-3"><div v-for="i in 3" :key="i" class="h-24 animate-pulse rounded-2xl bg-surface-container" /></div>
        <p v-else-if="!rows.length" class="mt-4 rounded-2xl bg-surface-container-low p-6 text-center text-[14px] text-on-surface-variant">{{ due ? t('No balances to collect.') : t('No balances collected yet.') }}</p>

        <template v-else>
            <div class="mt-4 flex items-end justify-between rounded-2xl bg-surface-container-low p-4">
                <div>
                    <p class="text-[12.5px] text-on-surface-variant">{{ due ? t('Still to collect') : t('Collected') }}</p>
                    <p class="text-[24px] font-extrabold text-on-surface">{{ rupees(summary.amount) }}</p>
                </div>
                <p v-if="due && summary.overdue" class="text-[13.5px] font-bold text-error">{{ summary.overdue === 1 ? '1 late' : `${summary.overdue} late` }}</p>
            </div>
            <ul class="mt-3 space-y-3">
                <li v-for="b in rows" :key="b.installment_id" class="rounded-2xl border border-surface-variant/50 p-4 text-[13.5px]">
                    <div class="flex items-start justify-between gap-3">
                        <p class="text-[15px] font-bold text-on-surface">{{ b.customer || t('Customer') }}<template v-if="b.event_type"> · {{ b.event_type }}</template></p>
                        <p class="text-[16px] font-extrabold text-on-surface">{{ rupees(b.amount) }}</p>
                    </div>
                    <p v-if="b.first_start" class="mt-0.5 text-on-surface-variant">{{ day(b.first_start) }}<template v-if="b.sessions > 1"> · {{ b.sessions }} {{ t('sessions') }}</template> · {{ t('Total') }} {{ rupees(b.total) }}</p>
                    <p v-if="due" class="mt-1 font-bold" :class="late(b) ? 'text-error' : 'text-on-surface'">{{ t(dueLine(b.due_at)) }}</p>
                    <p v-else class="mt-1 font-semibold text-on-surface">{{ t('Paid by') }} {{ t(paidByWord(b.method)) }}<template v-if="b.paid_at"> · {{ day(b.paid_at) }}</template></p>
                    <p class="text-[12.5px] text-on-surface-variant">{{ b.source === 'diary' ? t('From your diary') : t('Booked in the app') }}</p>
                    <div class="mt-2.5 flex flex-wrap gap-2">
                        <a v-if="b.phone" :href="`tel:${b.phone}`" class="bb-btn"><Phone :size="14" />{{ t('Call') }}</a>
                        <button v-if="due" type="button" class="bb-btn" :disabled="busy" @click="collecting = b"><CheckCircle2 :size="14" />{{ t('Mark as paid') }}</button>
                    </div>
                </li>
            </ul>
        </template>

        <Teleport to="body">
            <div v-if="collecting" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="collecting = null">
                <div role="dialog" aria-modal="true" aria-labelledby="bbc-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl">
                    <div class="flex items-start justify-between">
                        <h2 id="bbc-h" class="text-[20px] font-bold text-on-surface">{{ t('Received at the venue:') }} {{ rupees(collecting.amount) }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="collecting = null"><X :size="20" /></button>
                    </div>
                    <p class="mt-1 text-[13.5px] text-on-surface-variant">{{ collecting.customer || t('the customer') }} · {{ t('How was it paid?') }}</p>
                    <div class="mt-4 grid grid-cols-2 gap-2">
                        <button type="button" class="btn-primary" :disabled="busy" @click="collect('cash')">{{ t('Cash') }}</button>
                        <button type="button" class="btn-primary" :disabled="busy" @click="collect('external_upi')">UPI</button>
                    </div>
                    <button type="button" class="btn-secondary mt-2 w-full" @click="collecting = null">{{ t('Cancel') }}</button>
                </div>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.bb-btn { @apply inline-flex h-9 items-center gap-1 rounded-full border border-surface-variant/70 px-3.5 text-[13px] font-bold text-on-surface disabled:opacity-40; }
</style>
