<script setup>
// Overview: this month against the same days last month, the last 30 days, what is waiting for
// KoCourt, and every section (docs/admin/DASHBOARD.md).
import { ref, computed, onMounted } from 'vue'
import { RouterLink } from 'vue-router'
import axios from 'axios'
import TrendChart from './TrendChart.vue'
import { count, compact, rupees, rupeesCompact, change, day } from './format'
import { ArrowUpRight, ArrowDownRight, Minus, RefreshCw, AlertCircle, CheckCircle2, ChevronRight } from 'lucide-vue-next'

const data = ref(null)
const error = ref('')
const loading = ref(false)
const measure = ref('money')

const load = async () => {
    loading.value = true
    error.value = ''
    try { data.value = (await axios.get('/admin/overview')).data } catch (e) { error.value = e.response?.data?.error || 'Could not load the overview.' } finally { loading.value = false }
}
onMounted(load)

const period = computed(() => data.value ? `${day(data.value.month_start)} – ${day(data.value.today)}` : '')
const compareWords = computed(() => data.value ? `vs ${day(data.value.compare.from)} – ${day(data.value.compare.to)}` : '')
const tiles = computed(() => {
    if (!data.value) return []
    const k = data.value.kpis
    return [
        { key: 'money', label: 'Money in', value: rupees(k.money.month), today: rupees(k.money.today), delta: change(k.money.month, k.money.last_month) },
        { key: 'bookings', label: 'Bookings', value: count(k.bookings.month), today: count(k.bookings.today), delta: change(k.bookings.month, k.bookings.last_month) },
        { key: 'users', label: 'New users', value: count(k.new_users.month), today: count(k.new_users.today), delta: change(k.new_users.month, k.new_users.last_month),
            foot: `${count(k.users_total)} in all` },
        { key: 'businesses', label: 'New businesses', value: count(k.new_businesses.month), today: count(k.new_businesses.today),
            delta: change(k.new_businesses.month, k.new_businesses.last_month), foot: `${count(k.businesses_live)} of ${count(k.businesses_total)} live` },
    ]
})
const series = computed(() => (data.value?.daily || []).map(d => ({ date: d.date, value: measure.value === 'money' ? d.money : d.bookings })))
const chartTotal = computed(() => series.value.reduce((s, p) => s + p.value, 0))
const attention = computed(() => data.value?.attention || [])
const waiting = computed(() => attention.value.filter(a => a.count > 0))
const sections = computed(() => [...(data.value?.sections || [])].sort((a, b) => b.value - a.value || b.bookings - a.bookings || b.businesses - a.businesses))
const maxValue = computed(() => Math.max(1, ...sections.value.map(s => s.value)))
const pageFor = (a) => `/admin/${a.page}`
</script>

<template>
    <div class="space-y-6">
        <div class="flex flex-wrap items-end justify-between gap-3">
            <div>
                <h2 class="text-xl font-bold tracking-tight text-slate-900">This month</h2>
                <p class="text-sm text-slate-500">{{ period }}<span v-if="period">, {{ compareWords }}</span></p>
            </div>
            <button class="inline-flex h-9 items-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 shadow-sm hover:bg-slate-50 disabled:opacity-60"
                :disabled="loading" @click="load">
                <RefreshCw :size="15" :class="loading ? 'animate-spin' : ''" /> Refresh
            </button>
        </div>

        <div v-if="error" class="flex items-center gap-2 rounded-lg border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-800">
            <AlertCircle :size="16" /> {{ error }}
        </div>

        <!-- Stat tiles -->
        <section class="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4" aria-label="This month">
            <template v-if="!data">
                <div v-for="i in 4" :key="i" class="h-[132px] animate-pulse rounded-xl border border-slate-200 bg-white" />
            </template>
            <article v-for="t in tiles" :key="t.key" class="rounded-xl border border-slate-200 bg-white p-5 shadow-sm">
                <p class="text-sm font-medium text-slate-500">{{ t.label }}</p>
                <div class="mt-2 flex items-baseline gap-3">
                    <p class="text-3xl font-semibold tracking-tight text-slate-900">{{ t.value }}</p>
                    <span class="inline-flex items-center gap-0.5 whitespace-nowrap rounded-md px-1.5 py-0.5 text-xs font-semibold"
                        :class="t.delta.flat ? 'bg-slate-100 text-slate-600' : t.delta.up ? 'bg-emerald-50 text-emerald-700' : 'bg-rose-50 text-rose-700'">
                        <Minus v-if="t.delta.flat" :size="12" />
                        <ArrowUpRight v-else-if="t.delta.up" :size="12" />
                        <ArrowDownRight v-else :size="12" />
                        {{ t.delta.text }}
                    </span>
                </div>
                <p class="mt-1 text-xs text-slate-500">{{ compareWords }}</p>
                <div class="mt-3 flex items-center justify-between border-t border-slate-100 pt-3 text-xs text-slate-500">
                    <span>Today <span class="font-semibold text-slate-800">{{ t.today }}</span></span>
                    <span v-if="t.foot">{{ t.foot }}</span>
                </div>
            </article>
        </section>

        <div class="grid grid-cols-1 gap-6 lg:grid-cols-3">
            <!-- Last 30 days -->
            <section class="rounded-xl border border-slate-200 bg-white p-5 shadow-sm lg:col-span-2" aria-labelledby="trend-title">
                <div class="flex flex-wrap items-start justify-between gap-3">
                    <div>
                        <h3 id="trend-title" class="text-base font-semibold text-slate-900">Last 30 days</h3>
                        <p class="text-sm text-slate-500">
                            {{ measure === 'money' ? 'Money paid per day' : 'Bookings made per day' }} ·
                            <span class="font-medium text-slate-700">{{ measure === 'money' ? rupees(chartTotal) : count(chartTotal) }}</span> in all
                        </p>
                    </div>
                    <div class="inline-flex rounded-lg border border-slate-200 bg-slate-50 p-0.5 text-sm" role="tablist" aria-label="Measure">
                        <button v-for="m in [{ k: 'money', t: 'Money in' }, { k: 'bookings', t: 'Bookings' }]" :key="m.k" role="tab" :aria-selected="measure === m.k"
                            class="rounded-md px-3 py-1 font-medium transition"
                            :class="measure === m.k ? 'bg-white text-slate-900 shadow-sm' : 'text-slate-500 hover:text-slate-800'"
                            @click="measure = m.k">{{ m.t }}</button>
                    </div>
                </div>
                <div class="mt-4">
                    <div v-if="!data" class="h-[260px] animate-pulse rounded-lg bg-slate-50" />
                    <TrendChart v-else :points="series" :label="measure === 'money' ? 'Money in' : 'Bookings'"
                        :format="measure === 'money' ? rupees : count" :axis-format="measure === 'money' ? rupeesCompact : compact" />
                </div>
            </section>

            <!-- Waiting for KoCourt -->
            <section class="rounded-xl border border-slate-200 bg-white shadow-sm" aria-labelledby="attention-title">
                <div class="border-b border-slate-100 px-5 py-4">
                    <h3 id="attention-title" class="text-base font-semibold text-slate-900">Waiting for KoCourt</h3>
                    <p class="text-sm text-slate-500">{{ waiting.length ? `${waiting.length} ${waiting.length === 1 ? 'queue needs' : 'queues need'} a person` : 'Nothing waiting' }}</p>
                </div>
                <ul class="divide-y divide-slate-100">
                    <li v-for="a in attention" :key="a.key">
                        <RouterLink :to="pageFor(a)" class="flex items-center gap-3 px-5 py-3 text-sm hover:bg-slate-50">
                            <AlertCircle v-if="a.count" :size="16" class="shrink-0 text-amber-600" />
                            <CheckCircle2 v-else :size="16" class="shrink-0 text-slate-300" />
                            <span class="flex-1" :class="a.count ? 'text-slate-800' : 'text-slate-500'">{{ a.label }}</span>
                            <span class="min-w-[2rem] rounded-full px-2 py-0.5 text-center text-xs font-semibold tabular-nums"
                                :class="a.count ? 'bg-amber-100 text-amber-800' : 'bg-slate-100 text-slate-500'">{{ count(a.count) }}</span>
                            <ChevronRight :size="15" class="text-slate-400" />
                        </RouterLink>
                    </li>
                </ul>
            </section>
        </div>

        <!-- Sections -->
        <section class="overflow-hidden rounded-xl border border-slate-200 bg-white shadow-sm" aria-labelledby="sections-title">
            <div class="flex flex-wrap items-end justify-between gap-2 border-b border-slate-100 px-5 py-4">
                <div>
                    <h3 id="sections-title" class="text-base font-semibold text-slate-900">Sections</h3>
                    <p class="text-sm text-slate-500">Bookings made this month and their value, by section</p>
                </div>
            </div>
            <div class="overflow-x-auto">
                <table class="w-full text-sm">
                    <thead class="bg-slate-50 text-left text-xs font-semibold uppercase tracking-wide text-slate-500">
                        <tr>
                            <th scope="col" class="px-5 py-3">Section</th>
                            <th scope="col" class="hidden px-3 py-3 text-right sm:table-cell">Businesses</th>
                            <th scope="col" class="hidden px-3 py-3 text-right sm:table-cell">Live</th>
                            <th scope="col" class="px-3 py-3 text-right">Bookings</th>
                            <th scope="col" class="w-[40%] px-5 py-3">Booking value</th>
                        </tr>
                    </thead>
                    <tbody class="divide-y divide-slate-100">
                        <tr v-for="s in sections" :key="s.key" class="hover:bg-slate-50">
                            <th scope="row" class="px-5 py-3 text-left font-medium text-slate-800">
                                <RouterLink :to="{ path: '/admin/businesses', query: { section: s.key } }" class="hover:text-primary">{{ s.label }}</RouterLink>
                            </th>
                            <td class="hidden px-3 py-3 text-right tabular-nums text-slate-600 sm:table-cell">{{ count(s.businesses) }}</td>
                            <td class="hidden px-3 py-3 text-right tabular-nums text-slate-600 sm:table-cell">{{ count(s.live) }}</td>
                            <td class="px-3 py-3 text-right tabular-nums text-slate-800">{{ count(s.bookings) }}</td>
                            <td class="px-5 py-3">
                                <div class="flex items-center gap-3" :title="`${s.label}: ${rupees(s.value)} from ${count(s.bookings)} bookings`">
                                    <div class="h-2.5 flex-1 rounded-r bg-transparent">
                                        <div v-if="s.value > 0" class="h-2.5 rounded-r-[4px] bg-primary" :style="{ width: `${Math.max(1.5, (s.value / maxValue) * 100)}%` }" />
                                    </div>
                                    <span class="w-20 shrink-0 text-right tabular-nums text-slate-800">{{ rupeesCompact(s.value) }}</span>
                                </div>
                            </td>
                        </tr>
                    </tbody>
                </table>
            </div>
        </section>
    </div>
</template>
