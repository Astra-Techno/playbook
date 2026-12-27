<script setup>
// One payment in the admin dashboard: what was paid, every refund and where it stands, and a
// refund through Cashfree for part or all of what is left (docs/admin/DASHBOARD.md, PR 9).
import { ref, computed } from 'vue'
import axios from 'axios'
import { Loader2, RotateCcw, Send, RefreshCw } from 'lucide-vue-next'
import { useToastStore } from '../stores/toast'
import StatusBadge from './StatusBadge.vue'
import { when } from './format'
import { money, paymentState, refundTone, refundReason, refundForm } from './money'

const props = defineProps({
    payment: { type: Object, required: true },
    canRefund: { type: Boolean, default: false },
})
const emit = defineEmits(['changed'])
const toast = useToastStore()

const state = computed(() => paymentState(props.payment.status))
const left = computed(() => props.payment.refundable || { total: 0 })
const form = ref(null) // { amount, reason }
const busy = ref(false)
const error = ref('')

const openForm = (all) => {
    error.value = ''
    form.value = { amount: all ? String(left.value.total) : '', reason: '' }
}
const message = (e, fallback) => e.response?.data?.error || e.response?.data?.message || fallback

const send = async () => {
    const check = refundForm(form.value.amount, form.value.reason, left.value.total)
    if (!check.ok) { error.value = check.error; return }
    if (!window.confirm(`Refund ${money(check.body.amount)} to ${props.payment.customer?.name || 'the customer'} through Cashfree? This cannot be undone.`)) return
    busy.value = true
    error.value = ''
    try {
        const r = (await axios.post(`/admin/payments/${props.payment.id}/refund`, check.body)).data.refund
        toast.success(r.status === 'manual_review' ? `Saved, but it needs attention: ${r.error_words}` : `${money(r.amount)}: ${r.status_words}`)
        form.value = null
        emit('changed')
    } catch (e) {
        error.value = message(e, 'The refund was not sent')
    } finally { busy.value = false }
}

const act = async (r, action) => {
    if (action === 'send' && !window.confirm(`Send this ${money(r.amount)} refund to Cashfree now?`)) return
    busy.value = true
    try {
        const out = (await axios.post(`/admin/refunds/${r.id}/${action}`)).data.refund
        toast.success(`${money(out.amount)}: ${out.status_words}${out.error_words ? ` — ${out.error_words}` : ''}`)
        emit('changed')
    } catch (e) {
        toast.error(message(e, 'Cashfree could not be reached'))
    } finally { busy.value = false }
}
</script>

<template>
    <div class="space-y-3 rounded-lg border border-slate-200 p-3">
        <div class="flex items-start justify-between gap-2">
            <div class="min-w-0">
                <p class="font-semibold text-slate-900">{{ money(payment.amount) }} <span class="font-normal text-slate-500">· payment #{{ payment.id }}</span></p>
                <p class="text-xs text-slate-500">{{ when(payment.created_at) }}<span v-if="payment.order_id"> · {{ payment.order_id }}</span></p>
                <p v-if="payment.mode === 'demo'" class="mt-0.5 text-xs font-medium text-amber-700">Test payment: refunds are pretend, no money moves.</p>
            </div>
            <StatusBadge :status="state[0]" :label="state[1]" class="shrink-0" />
        </div>

        <ul v-if="payment.refunds?.length" class="space-y-2">
            <li v-for="r in payment.refunds" :key="r.id" class="rounded-md bg-slate-50 p-2.5 text-xs">
                <div class="flex items-start justify-between gap-2">
                    <p class="text-sm text-slate-900"><span class="font-semibold">{{ money(r.amount) }}</span> · {{ refundReason(r.reason) }}</p>
                    <StatusBadge :status="refundTone(r.status)" :label="r.status_words" class="shrink-0" />
                </div>
                <p class="mt-0.5 text-slate-500">{{ when(r.created_at) }} · {{ r.reference }}<span v-if="r.bank_reference"> · bank ref {{ r.bank_reference }}</span></p>
                <p v-if="r.error_words && !['success', 'simulated'].includes(r.status)" class="mt-1 text-amber-800">{{ r.error_words }}</p>
                <div v-if="canRefund && (r.can_send || r.can_check)" class="mt-2 flex gap-2">
                    <button v-if="r.can_send" class="btn-solid !h-8" :disabled="busy" @click="act(r, 'send')"><Send :size="13" /> Send to Cashfree</button>
                    <button v-if="r.can_check" class="btn-line !h-8" :disabled="busy" @click="act(r, 'check')"><RefreshCw :size="13" /> Check with Cashfree</button>
                </div>
            </li>
        </ul>

        <template v-if="canRefund">
            <div v-if="!form && left.total > 0" class="flex flex-wrap items-center gap-2">
                <button class="btn-line" @click="openForm(false)"><RotateCcw :size="14" /> Refund part</button>
                <button class="btn-line" @click="openForm(true)">Refund all {{ money(left.total) }}</button>
            </div>
            <p v-else-if="!form && left.why === 'all_refunded'" class="text-xs text-slate-500">Refunded in full.</p>
            <p v-else-if="!form && left.why === 'no_breakdown'" class="text-xs text-slate-500">This payment has no price breakdown: refund it in the Cashfree dashboard.</p>

            <form v-if="form" class="space-y-2" @submit.prevent="send">
                <div class="flex items-center gap-2">
                    <label :for="`amt-${payment.id}`" class="w-20 shrink-0 text-sm text-slate-700">Amount ₹</label>
                    <input :id="`amt-${payment.id}`" v-model="form.amount" inputmode="decimal" class="field" :placeholder="`Up to ${left.total}`" />
                </div>
                <label :for="`why-${payment.id}`" class="block text-sm text-slate-700">Why? It goes in the admin log.</label>
                <textarea :id="`why-${payment.id}`" v-model="form.reason" rows="2" maxlength="200" class="field !h-auto py-2" />
                <p v-if="error" class="text-sm text-rose-700" role="alert">{{ error }}</p>
                <div class="flex justify-end gap-2">
                    <button type="button" class="btn-line" @click="form = null">Cancel</button>
                    <button type="submit" class="btn-solid" :disabled="busy"><Loader2 v-if="busy" :size="14" class="animate-spin" /> Refund through Cashfree</button>
                </div>
            </form>
        </template>
    </div>
</template>

<style scoped>
.field { @apply h-9 w-full rounded-lg border border-slate-200 bg-white px-2.5 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20; }
.btn-line { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-60; }
.btn-solid { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg bg-primary px-3 text-sm font-semibold text-white hover:bg-primary/90 disabled:opacity-60; }
</style>
