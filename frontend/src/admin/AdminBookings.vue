<script setup>
// Every booking of every business (docs/admin/DASHBOARD.md, PR 9): upcoming, past or cancelled,
// a table on wide screens and cards on phones, and a panel with the customer, the business, the
// payments and refunds, and a cancel that refunds the customer in full.
import { ref, computed, watch, inject } from 'vue'
import { useRoute, useRouter, RouterLink } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { count, when } from './format'
import StatusBadge from './StatusBadge.vue'
import PaymentPanel from './PaymentPanel.vue'
import { bookingKind, bookingState, paidWord, money, cancelWords } from './money'
import { Search, X, ChevronLeft, ChevronRight, CalendarCheck, Loader2, Settings2, XCircle, Phone } from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const me = inject('adminMe', ref({ permissions: [] }))

const WHEN = [['upcoming', 'Upcoming'], ['past', 'Past'], ['cancelled', 'Cancelled'], ['all', 'All']]
const filters = computed(() => ({
    q: route.query.q || '', when: route.query.when || 'upcoming', kind: route.query.kind || '',
    court_id: route.query.court_id || '', page: Number(route.query.page) || 1,
}))
const text = ref(route.query.q || '')
watch(() => route.query.q, (q) => { text.value = q || '' })
const setFilter = (change) => {
    const next = { ...filters.value, ...change }
    if (!('page' in change)) next.page = 1
    const query = {}
    for (const [k, v] of Object.entries(next)) if (v && !(k === 'when' && v === 'upcoming') && !(k === 'page' && v === 1)) query[k] = String(v)
    router.replace({ query })
}

const result = ref(null)
const loading = ref(false)
const load = async () => {
    loading.value = true
    try { result.value = (await axios.get('/admin/bookings', { params: { ...filters.value, per_page: 25 } })).data }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load bookings') }
    finally { loading.value = false }
}
watch(filters, load, { immediate: true, deep: true })
const rows = computed(() => result.value?.bookings || [])
const range = computed(() => {
    const r = result.value
    if (!r || !r.total) return ''
    const from = (r.page - 1) * r.per_page + 1
    return `${count(from)}–${count(Math.min(r.total, from + r.per_page - 1))} of ${count(r.total)}`
})

const canRefund = computed(() => (me.value.permissions || []).includes('refunds'))
// The server checks the same permissions: 'bookings' to cancel, 'businesses' for the owner pages.
const canCancel = computed(() => (me.value.permissions || []).includes('bookings'))
const canManage = computed(() => (me.value.permissions || []).includes('businesses'))

const open = ref(null)
const detail = ref(null)
const busy = ref(false)
const show = async (b) => {
    open.value = b
    detail.value = null
    try { detail.value = (await axios.get(`/admin/bookings/${b.id}`)).data.booking }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load the booking') }
}
const refresh = async () => {
    if (!open.value) return
    await show(open.value)
    load()
}
const cancel = async () => {
    const d = detail.value
    if (!d || busy.value) return
    if (!window.confirm(`${cancelWords(d)}\n\nCancel booking #${d.id} at ${d.court.name}?`)) return
    busy.value = true
    try {
        const r = (await axios.delete(`/bookings/${d.id}`)).data
        toast.success(r.message || 'Booking cancelled.')
        await refresh()
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || 'The booking was not cancelled')
    } finally { busy.value = false }
}
const span = (b) => {
    const s = String(b.start_time || ''), e = String(b.end_time || '')
    const sameDay = s.slice(0, 10) === e.slice(0, 10)
    return `${when(s)}${e ? ` – ${sameDay ? when(e).split(', ').pop() : when(e)}` : ''}`
}
</script>

<template>
    <div class="space-y-5">
        <div class="-mx-4 overflow-x-auto px-4 sm:mx-0 sm:px-0">
            <div class="flex w-max gap-2" role="tablist" aria-label="When">
                <button v-for="[k, label] in WHEN" :key="k" role="tab" :aria-selected="filters.when === k" class="chip" :class="filters.when === k ? 'chip-on' : ''" @click="setFilter({ when: k })">
                    {{ label }}<span v-if="filters.when === k && result" class="chip-n">{{ count(result.total) }}</span>
                </button>
            </div>
        </div>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <div class="flex flex-wrap items-center gap-2 border-b border-slate-100 p-3 sm:p-4">
                <form class="relative min-w-[12rem] flex-1" role="search" @submit.prevent="setFilter({ q: text.trim() })">
                    <Search :size="16" class="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
                    <input v-model="text" type="search" aria-label="Search bookings" placeholder="Booking ID, customer, phone or business"
                        class="h-9 w-full rounded-lg border border-slate-200 bg-white pl-9 pr-8 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20" />
                    <button v-if="filters.q" type="button" class="absolute right-2 top-1/2 -translate-y-1/2 rounded p-1 text-slate-400 hover:text-slate-700"
                        aria-label="Clear search" @click="text = ''; setFilter({ q: '' })"><X :size="14" /></button>
                </form>
                <span v-if="filters.court_id" class="inline-flex h-9 items-center gap-1.5 rounded-lg bg-slate-100 px-3 text-sm text-slate-700">
                    Business #{{ filters.court_id }}
                    <button class="rounded p-0.5 text-slate-500 hover:text-slate-900" aria-label="Show every business" @click="setFilter({ court_id: '' })"><X :size="13" /></button>
                </span>
            </div>

            <div class="hidden overflow-x-auto md:block">
                <table class="w-full text-sm">
                    <thead class="bg-slate-50 text-left text-xs font-semibold uppercase tracking-wide text-slate-500">
                        <tr>
                            <th scope="col" class="px-4 py-3">When</th>
                            <th scope="col" class="px-3 py-3">Customer</th>
                            <th scope="col" class="px-3 py-3">Business</th>
                            <th scope="col" class="px-3 py-3 text-right">Amount</th>
                            <th scope="col" class="px-3 py-3">Status</th>
                            <th scope="col" class="px-4 py-3"><span class="sr-only">Open</span></th>
                        </tr>
                    </thead>
                    <tbody class="divide-y divide-slate-100" :class="loading ? 'opacity-60' : ''">
                        <tr v-for="b in rows" :key="b.id" class="cursor-pointer hover:bg-slate-50" :class="open?.id === b.id ? 'bg-primary/5' : ''" @click="show(b)">
                            <td class="px-4 py-3"><p class="text-slate-900">{{ when(b.start_time) }}</p><p class="text-xs text-slate-500">#{{ b.id }} · {{ bookingKind(b.type) }}</p></td>
                            <td class="px-3 py-3"><p class="text-slate-800">{{ b.customer_name || '—' }}</p><p class="text-xs tabular-nums text-slate-500">{{ b.customer_phone }}</p></td>
                            <td class="px-3 py-3"><p class="max-w-[14rem] truncate text-slate-800">{{ b.court_name }}</p></td>
                            <td class="px-3 py-3 text-right"><p class="tabular-nums text-slate-900">{{ money(b.total_price) }}</p><p class="text-xs text-slate-500">{{ paidWord(b) }}</p></td>
                            <td class="px-3 py-3"><StatusBadge :status="bookingState(b)[0]" :label="bookingState(b)[1]" /></td>
                            <td class="px-4 py-3 text-right"><ChevronRight :size="16" class="inline text-slate-400" /></td>
                        </tr>
                    </tbody>
                </table>
            </div>

            <ul class="divide-y divide-slate-100 md:hidden" :class="loading ? 'opacity-60' : ''">
                <li v-for="b in rows" :key="b.id">
                    <button class="w-full p-4 text-left active:bg-slate-50" @click="show(b)">
                        <div class="flex items-start justify-between gap-2">
                            <p class="font-medium text-slate-900">{{ b.customer_name || 'No name' }}</p>
                            <StatusBadge :status="bookingState(b)[0]" :label="bookingState(b)[1]" class="shrink-0" />
                        </div>
                        <p class="mt-0.5 text-xs text-slate-500">{{ when(b.start_time) }} · #{{ b.id }} · {{ bookingKind(b.type) }}</p>
                        <p class="mt-1 text-xs text-slate-600">{{ b.court_name }} · {{ money(b.total_price) }} · {{ paidWord(b) }}</p>
                    </button>
                </li>
            </ul>

            <div v-if="result && !rows.length && !loading" class="flex flex-col items-center gap-2 px-6 py-14 text-center">
                <CalendarCheck :size="28" class="text-slate-300" />
                <p class="font-medium text-slate-700">No bookings match</p>
                <p class="text-sm text-slate-500">Try another search, or look at past or cancelled bookings.</p>
            </div>
            <div v-if="!result" class="space-y-3 p-4">
                <div v-for="i in 6" :key="i" class="h-12 animate-pulse rounded-lg bg-slate-50" />
            </div>

            <div v-if="result && result.total" class="flex items-center justify-between gap-3 border-t border-slate-100 px-4 py-3 text-sm text-slate-600">
                <span class="tabular-nums">{{ range }}</span>
                <div class="flex items-center gap-1">
                    <button class="pager" :disabled="result.page <= 1" aria-label="Previous page" @click="setFilter({ page: result.page - 1 })"><ChevronLeft :size="16" /></button>
                    <span class="px-2 tabular-nums">Page {{ result.page }} of {{ result.pages }}</span>
                    <button class="pager" :disabled="result.page >= result.pages" aria-label="Next page" @click="setFilter({ page: result.page + 1 })"><ChevronRight :size="16" /></button>
                </div>
            </div>
        </section>

        <Teleport to="body">
            <div v-if="open" class="fixed inset-0 z-[60] flex justify-end" @keydown.esc="open = null">
                <div class="absolute inset-0 bg-slate-900/30" @click="open = null" />
                <aside class="relative flex h-full w-full max-w-md flex-col bg-white shadow-2xl" role="dialog" aria-modal="true" :aria-label="`Booking ${open.id}`">
                    <header class="flex items-start justify-between gap-3 border-b border-slate-100 p-4">
                        <div class="min-w-0">
                            <p class="text-xs text-slate-500">Booking #{{ open.id }} · {{ bookingKind(open.type) }}</p>
                            <h2 class="text-lg font-semibold text-slate-900">{{ open.customer_name || 'No name' }}</h2>
                        </div>
                        <button class="rounded-md p-1.5 text-slate-500 hover:bg-slate-100" aria-label="Close" @click="open = null"><X :size="18" /></button>
                    </header>
                    <div class="flex-1 space-y-5 overflow-y-auto p-4 text-sm">
                        <div v-if="!detail" class="space-y-3"><div v-for="i in 4" :key="i" class="h-10 animate-pulse rounded-lg bg-slate-50" /></div>
                        <template v-else>
                            <div class="flex items-center gap-2"><StatusBadge :status="bookingState(detail)[0]" :label="bookingState(detail)[1]" /><span class="text-slate-600">{{ span(detail) }}</span></div>
                            <dl class="grid grid-cols-[6.5rem_1fr] gap-x-3 gap-y-2">
                                <dt class="text-slate-500">Customer</dt>
                                <dd class="text-slate-900">{{ detail.customer.name || '—' }}
                                    <a v-if="detail.customer.phone" :href="`tel:${detail.customer.phone}`" class="ml-1 inline-flex items-center gap-1 tabular-nums text-primary hover:underline"><Phone :size="12" />{{ detail.customer.phone }}</a>
                                    <span v-if="detail.customer.entered_by_business" class="block text-xs text-slate-500">Entered by the business</span></dd>
                                <dt class="text-slate-500">Business</dt>
                                <dd class="text-slate-900">{{ detail.court.name }}
                                    <span class="block text-xs text-slate-500">{{ detail.court.owner_name || 'No owner name' }}<a v-if="detail.court.owner_phone" :href="`tel:${detail.court.owner_phone}`" class="ml-1 tabular-nums text-primary hover:underline">{{ detail.court.owner_phone }}</a></span></dd>
                                <dt class="text-slate-500">Amount</dt>
                                <dd class="text-slate-900">{{ money(detail.total_price) }}<span class="text-slate-500"> · {{ paidWord({ ...detail, paid_online: detail.payments.some(p => ['paid', 'refund_pending'].includes(p.status)) }) }}</span></dd>
                                <template v-if="detail.event_type"><dt class="text-slate-500">Event</dt><dd class="text-slate-900">{{ detail.event_type }}</dd></template>
                                <template v-if="detail.notes"><dt class="text-slate-500">Note</dt><dd class="whitespace-pre-line text-slate-900">{{ detail.notes }}</dd></template>
                                <dt class="text-slate-500">Booked</dt>
                                <dd class="text-slate-900">{{ when(detail.created_at) }}</dd>
                            </dl>

                            <div v-if="detail.sessions.length > 1">
                                <h3 class="mb-2 font-semibold text-slate-900">{{ detail.sessions.length }} sessions in this order</h3>
                                <ul class="divide-y divide-slate-100 rounded-lg border border-slate-200">
                                    <li v-for="s in detail.sessions" :key="s.id" class="flex items-center justify-between gap-2 px-3 py-2" :class="s.id === detail.id ? 'bg-primary/5' : ''">
                                        <span class="text-slate-800">{{ span(s) }}</span>
                                        <span class="text-xs" :class="s.status === 'cancelled' ? 'text-rose-700' : 'text-slate-500'">{{ s.status === 'cancelled' ? 'Cancelled' : money(s.total_price) }}</span>
                                    </li>
                                </ul>
                            </div>

                            <div>
                                <h3 class="mb-2 font-semibold text-slate-900">Money</h3>
                                <p v-if="!detail.payments.length" class="text-slate-500">Nothing was paid online for this booking.</p>
                                <div class="space-y-3">
                                    <PaymentPanel v-for="p in detail.payments" :key="p.id" :payment="p" :can-refund="canRefund" @changed="refresh" />
                                </div>
                                <ul v-if="detail.legacy_refunds.length" class="mt-3 space-y-1 text-xs text-slate-600">
                                    <li v-for="r in detail.legacy_refunds" :key="r.id">Older refund record: {{ money(r.amount) }} · {{ String(r.status).replace(/_/g, ' ') }} · {{ when(r.created_at) }}</li>
                                </ul>
                            </div>

                            <div class="space-y-2 border-t border-slate-100 pt-4">
                                <RouterLink v-if="canManage" :to="`/my-venues/${detail.court.id}`" class="btn-line w-full"><Settings2 :size="15" /> Manage {{ detail.court.name }}</RouterLink>
                                <RouterLink :to="{ path: '/admin/bookings', query: { court_id: String(detail.court.id), when: 'all' } }" class="btn-line w-full" @click="open = null">All bookings of this business</RouterLink>
                                <button v-if="canCancel && detail.can_cancel" class="btn-line w-full text-rose-700 hover:bg-rose-50" :disabled="busy" @click="cancel">
                                    <Loader2 v-if="busy" :size="15" class="animate-spin" /><XCircle v-else :size="15" /> Cancel this booking
                                </button>
                                <p v-if="canCancel && detail.can_cancel" class="text-xs text-slate-500">{{ cancelWords(detail) }}</p>
                            </div>
                        </template>
                    </div>
                </aside>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.chip { @apply inline-flex h-8 items-center gap-1.5 whitespace-nowrap rounded-full border border-slate-200 bg-white px-3 text-sm font-medium text-slate-600 transition hover:border-slate-300 hover:text-slate-900; }
.chip-on { @apply border-slate-900 bg-slate-900 text-white hover:border-slate-900 hover:text-white; }
.chip-n { @apply rounded-full bg-white/20 px-1.5 text-xs tabular-nums; }
.pager { @apply rounded-md border border-slate-200 p-1.5 text-slate-600 hover:bg-slate-50 disabled:opacity-40; }
.btn-line { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-60; }
</style>
