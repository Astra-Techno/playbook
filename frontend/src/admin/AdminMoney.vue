<script setup>
// Money in the admin dashboard (docs/admin/DASHBOARD.md, PR 9): the last 30 days in and out,
// the refund queue with what needs an admin first, and every payment. A payment opens a panel
// with its refunds and a refund through Cashfree.
import { ref, computed, watch, inject } from 'vue'
import { useRoute, useRouter, RouterLink } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { count, when, day } from './format'
import StatusBadge from './StatusBadge.vue'
import PaymentPanel from './PaymentPanel.vue'
import { money, paymentState, refundTone, refundReason } from './money'
import { Search, X, ChevronLeft, ChevronRight, ChevronRight as Open, Wallet, AlertTriangle, ArrowDownLeft, ArrowUpRight, Hourglass } from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const me = inject('adminMe', ref({ permissions: [] }))
const canRefund = computed(() => (me.value.permissions || []).includes('refunds'))

const tab = computed(() => route.query.tab === 'payments' ? 'payments' : 'refunds')
const REFUND_TABS = [['review', 'Needs an admin'], ['moving', 'On the way'], ['done', 'Refunded'], ['failed', 'Failed'], ['all', 'All']]
const PAYMENT_TABS = [['all', 'All'], ['paid', 'Received'], ['refund_pending', 'Refund on the way'], ['failed', 'Failed']]
const filters = computed(() => ({ q: route.query.q || '', status: route.query.status || (tab.value === 'refunds' ? 'review' : 'all'), page: Number(route.query.page) || 1 }))
const text = ref(route.query.q || '')
watch(() => route.query.q, (q) => { text.value = q || '' })
const go = (change) => {
    const next = { tab: tab.value, ...filters.value, ...change }
    if (!('page' in change)) next.page = 1
    if ('tab' in change && change.tab !== tab.value) { next.status = ''; next.q = '' }
    const query = {}
    for (const [k, v] of Object.entries(next)) if (v && !(k === 'tab' && v === 'refunds') && !(k === 'page' && v === 1)) query[k] = String(v)
    router.replace({ query })
}

const summary = ref(null)
const result = ref(null)
const loading = ref(false)
const loadSummary = async () => { try { summary.value = (await axios.get('/admin/money')).data } catch { summary.value = null } }
const load = async () => {
    loading.value = true
    try { result.value = (await axios.get(`/admin/${tab.value}`, { params: { ...filters.value, per_page: 25 } })).data }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load') }
    finally { loading.value = false }
}
loadSummary()
watch([tab, filters], load, { immediate: true, deep: true })
const rows = computed(() => result.value?.[tab.value] || [])
const range = computed(() => {
    const r = result.value
    if (!r || !r.total) return ''
    const from = (r.page - 1) * r.per_page + 1
    return `${count(from)}–${count(Math.min(r.total, from + r.per_page - 1))} of ${count(r.total)}`
})

const open = ref(null) // { id, title }
const payment = ref(null)
const show = async (paymentId, title) => {
    open.value = { id: paymentId, title }
    payment.value = null
    try { payment.value = (await axios.get(`/admin/payments/${paymentId}`)).data.payment }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load the payment') }
}
const changed = async () => {
    if (open.value) await show(open.value.id, open.value.title)
    load()
    loadSummary()
}
</script>

<template>
    <div class="space-y-5">
        <!-- The last 30 days -->
        <div class="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <div class="tile">
                <p class="tile-k"><ArrowDownLeft :size="15" class="text-emerald-600" /> Paid in</p>
                <p class="tile-v">{{ summary ? money(summary.paid) : '—' }}</p>
                <p class="tile-s">{{ summary ? `${count(summary.payments)} payments since ${day(summary.since)}` : '' }}</p>
            </div>
            <div class="tile">
                <p class="tile-k"><ArrowUpRight :size="15" class="text-slate-500" /> Refunded</p>
                <p class="tile-v">{{ summary ? money(summary.refunded) : '—' }}</p>
                <p class="tile-s">In the last 30 days</p>
            </div>
            <button class="tile text-left hover:border-amber-300" :class="summary?.review ? 'border-amber-300 bg-amber-50/60' : ''" @click="go({ tab: 'refunds', status: 'review' })">
                <p class="tile-k"><AlertTriangle :size="15" class="text-amber-600" /> Needs an admin</p>
                <p class="tile-v">{{ summary ? count(summary.review + summary.legacy_review) : '—' }}</p>
                <p class="tile-s">{{ summary?.review ? `${money(summary.review_amount)} waiting` : summary?.legacy_review ? 'Older records only' : 'Nothing waiting' }}</p>
            </button>
            <button class="tile text-left" @click="go({ tab: 'refunds', status: 'moving' })">
                <p class="tile-k"><Hourglass :size="15" class="text-sky-600" /> On the way</p>
                <p class="tile-v">{{ summary ? count(summary.moving) : '—' }}</p>
                <p class="tile-s">Refunds with Cashfree or the bank</p>
            </button>
        </div>

        <p v-if="summary?.legacy_review" class="flex flex-wrap items-center gap-x-2 rounded-lg border border-amber-200 bg-amber-50 px-3 py-2 text-sm text-amber-900">
            <AlertTriangle :size="15" class="shrink-0" />
            {{ summary.legacy_review === 1 ? '1 older refund record has' : `${summary.legacy_review} older refund records have` }} no Cashfree refund to send.
            <RouterLink to="/admin/settings" class="font-semibold underline">Check in Commercial settings</RouterLink>
        </p>

        <div class="flex gap-1 rounded-lg bg-slate-100 p-1 sm:w-max" role="tablist" aria-label="Money">
            <button role="tab" :aria-selected="tab === 'refunds'" class="seg" :class="tab === 'refunds' ? 'seg-on' : ''" @click="go({ tab: 'refunds' })">Refunds</button>
            <button role="tab" :aria-selected="tab === 'payments'" class="seg" :class="tab === 'payments' ? 'seg-on' : ''" @click="go({ tab: 'payments' })">Payments</button>
        </div>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <div class="space-y-3 border-b border-slate-100 p-3 sm:p-4">
                <div class="-mx-3 overflow-x-auto px-3 sm:mx-0 sm:px-0">
                    <div class="flex w-max gap-2" role="tablist" aria-label="Status">
                        <button v-for="[k, label] in (tab === 'refunds' ? REFUND_TABS : PAYMENT_TABS)" :key="k" role="tab" :aria-selected="filters.status === k" class="chip"
                            :class="filters.status === k ? 'chip-on' : ''" @click="go({ status: k })">
                            {{ label }}<span v-if="tab === 'refunds' && result?.counts?.[k]" class="chip-n">{{ count(result.counts[k]) }}</span>
                        </button>
                    </div>
                </div>
                <form class="relative" role="search" @submit.prevent="go({ q: text.trim() })">
                    <Search :size="16" class="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
                    <input v-model="text" type="search" :aria-label="`Search ${tab}`" :placeholder="tab === 'refunds' ? 'Refund ID, reference, customer or phone' : 'Payment ID, order ID, customer or phone'"
                        class="h-9 w-full rounded-lg border border-slate-200 bg-white pl-9 pr-8 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20" />
                    <button v-if="filters.q" type="button" class="absolute right-2 top-1/2 -translate-y-1/2 rounded p-1 text-slate-400 hover:text-slate-700" aria-label="Clear search" @click="text = ''; go({ q: '' })"><X :size="14" /></button>
                </form>
            </div>

            <ul class="divide-y divide-slate-100" :class="loading ? 'opacity-60' : ''">
                <template v-if="tab === 'refunds'">
                    <li v-for="r in rows" :key="`r${r.id}`">
                        <button class="flex w-full items-start gap-3 p-4 text-left hover:bg-slate-50" @click="show(r.payment_id, r.customer?.name || `Payment #${r.payment_id}`)">
                            <div class="min-w-0 flex-1">
                                <div class="flex flex-wrap items-center gap-x-2 gap-y-1">
                                    <p class="font-semibold tabular-nums text-slate-900">{{ money(r.amount) }}</p>
                                    <StatusBadge :status="refundTone(r.status)" :label="r.status_words" />
                                </div>
                                <p class="mt-0.5 text-sm text-slate-700">{{ r.customer?.name || 'No name' }}<span v-if="r.court_name" class="text-slate-500"> · {{ r.court_name }}</span></p>
                                <p class="text-xs text-slate-500">{{ refundReason(r.reason) }} · {{ when(r.created_at) }} · refund #{{ r.id }}</p>
                                <p v-if="r.error_words && !['success', 'simulated'].includes(r.status)" class="mt-1 text-xs text-amber-800">{{ r.error_words }}</p>
                            </div>
                            <Open :size="16" class="mt-1 shrink-0 text-slate-400" />
                        </button>
                    </li>
                </template>
                <template v-else>
                    <li v-for="p in rows" :key="`p${p.id}`">
                        <button class="flex w-full items-start gap-3 p-4 text-left hover:bg-slate-50" @click="show(p.id, p.customer_name || `Payment #${p.id}`)">
                            <div class="min-w-0 flex-1">
                                <div class="flex flex-wrap items-center gap-x-2 gap-y-1">
                                    <p class="font-semibold tabular-nums text-slate-900">{{ money(p.amount) }}</p>
                                    <StatusBadge :status="paymentState(p.status)[0]" :label="paymentState(p.status)[1]" />
                                    <span v-if="p.refunded" class="text-xs text-slate-500">{{ money(p.refunded) }} refunded</span>
                                </div>
                                <p class="mt-0.5 text-sm text-slate-700">{{ p.customer_name || 'No name' }}<span v-if="p.court_name" class="text-slate-500"> · {{ p.court_name }}</span></p>
                                <p class="text-xs text-slate-500">{{ when(p.created_at) }} · payment #{{ p.id }} · {{ p.type }}</p>
                            </div>
                            <Open :size="16" class="mt-1 shrink-0 text-slate-400" />
                        </button>
                    </li>
                </template>
            </ul>

            <div v-if="result && !rows.length && !loading" class="flex flex-col items-center gap-2 px-6 py-14 text-center">
                <Wallet :size="28" class="text-slate-300" />
                <p class="font-medium text-slate-700">{{ tab === 'refunds' && filters.status === 'review' ? 'No refund needs an admin' : 'Nothing here' }}</p>
                <p class="text-sm text-slate-500">{{ tab === 'refunds' && filters.status === 'review' ? 'Refunds above the automatic limit, or ones Cashfree stopped, show up here.' : 'Try another search or status.' }}</p>
            </div>
            <div v-if="!result" class="space-y-3 p-4"><div v-for="i in 5" :key="i" class="h-14 animate-pulse rounded-lg bg-slate-50" /></div>

            <div v-if="result && result.total" class="flex items-center justify-between gap-3 border-t border-slate-100 px-4 py-3 text-sm text-slate-600">
                <span class="tabular-nums">{{ range }}</span>
                <div class="flex items-center gap-1">
                    <button class="pager" :disabled="result.page <= 1" aria-label="Previous page" @click="go({ page: result.page - 1 })"><ChevronLeft :size="16" /></button>
                    <span class="px-2 tabular-nums">Page {{ result.page }} of {{ result.pages }}</span>
                    <button class="pager" :disabled="result.page >= result.pages" aria-label="Next page" @click="go({ page: result.page + 1 })"><ChevronRight :size="16" /></button>
                </div>
            </div>
        </section>

        <Teleport to="body">
            <div v-if="open" class="fixed inset-0 z-[60] flex justify-end" @keydown.esc="open = null">
                <div class="absolute inset-0 bg-slate-900/30" @click="open = null" />
                <aside class="relative flex h-full w-full max-w-md flex-col bg-white shadow-2xl" role="dialog" aria-modal="true" :aria-label="`Payment ${open.id}`">
                    <header class="flex items-start justify-between gap-3 border-b border-slate-100 p-4">
                        <div class="min-w-0">
                            <p class="text-xs text-slate-500">Payment #{{ open.id }}</p>
                            <h2 class="text-lg font-semibold text-slate-900">{{ open.title }}</h2>
                        </div>
                        <button class="rounded-md p-1.5 text-slate-500 hover:bg-slate-100" aria-label="Close" @click="open = null"><X :size="18" /></button>
                    </header>
                    <div class="flex-1 space-y-4 overflow-y-auto p-4 text-sm">
                        <div v-if="!payment" class="space-y-3"><div v-for="i in 3" :key="i" class="h-10 animate-pulse rounded-lg bg-slate-50" /></div>
                        <template v-else>
                            <p v-if="payment.customer?.phone" class="text-slate-600">Customer phone <a :href="`tel:${payment.customer.phone}`" class="tabular-nums text-primary hover:underline">{{ payment.customer.phone }}</a></p>
                            <PaymentPanel :payment="payment" :can-refund="canRefund" @changed="changed" />
                            <p v-if="!canRefund" class="text-xs text-slate-500">You can look but not refund. A full admin can give you the refunds permission.</p>
                            <p class="text-xs text-slate-500">A refund here does not cancel the booking. To cancel, open the booking in Bookings.</p>
                        </template>
                    </div>
                </aside>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.tile { @apply rounded-xl border border-slate-200 bg-white p-4 shadow-sm; }
.tile-k { @apply flex items-center gap-1.5 text-xs font-medium text-slate-500; }
.tile-v { @apply mt-1 text-xl font-semibold tabular-nums text-slate-900 sm:text-2xl; }
.tile-s { @apply mt-0.5 text-xs text-slate-500; }
.seg { @apply flex-1 rounded-md px-4 py-1.5 text-sm font-medium text-slate-600 sm:flex-none; }
.seg-on { @apply bg-white text-slate-900 shadow-sm; }
.chip { @apply inline-flex h-8 items-center gap-1.5 whitespace-nowrap rounded-full border border-slate-200 bg-white px-3 text-sm font-medium text-slate-600 transition hover:border-slate-300 hover:text-slate-900; }
.chip-on { @apply border-slate-900 bg-slate-900 text-white hover:border-slate-900 hover:text-white; }
.chip-n { @apply rounded-full bg-black/5 px-1.5 text-xs tabular-nums; }
.chip-on .chip-n { @apply bg-white/20; }
.pager { @apply rounded-md border border-slate-200 p-1.5 text-slate-600 hover:bg-slate-50 disabled:opacity-40; }
</style>
