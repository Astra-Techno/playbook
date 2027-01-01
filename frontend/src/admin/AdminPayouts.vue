<script setup>
// Owner payouts (docs/admin/DASHBOARD.md, PR 11): what KoCourt holds for each owner from
// online payments, open payout requests first. A payout made by bank or UPI is recorded here
// with its reference; it can't be more than KoCourt holds, and it answers the open request.
import { ref, computed, inject } from 'vue'
import { RouterLink } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { when } from './format'
import { money } from './money'
import { Search, Loader2, HandCoins, X } from 'lucide-vue-next'

const toast = useToastStore()
const me = inject('adminMe', ref({ permissions: [] }))
const canPay = computed(() => (me.value.permissions || []).includes('refunds'))

const q = ref('')
const data = ref(null)
const loading = ref(false)
const load = async () => {
    loading.value = true
    try { data.value = (await axios.get('/admin/payouts', { params: { q: q.value.trim() || undefined } })).data }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load payouts') }
    finally { loading.value = false }
}
load()

const paying = ref(null) // { owner, amount, note }
const error = ref('')
const busy = ref(false)
const start = (o) => {
    error.value = ''
    paying.value = { owner: o, amount: String(o.request?.amount ?? o.to_pay), note: '' }
}
const send = async () => {
    const amount = Number(paying.value.amount)
    const o = paying.value.owner
    if (!(amount > 0)) { error.value = 'Enter an amount greater than zero'; return }
    if (amount > o.to_pay + 0.001) { error.value = `That is more than KoCourt holds for ${o.name} (${money(o.to_pay)})`; return }
    if (paying.value.note.trim().length < 3) { error.value = 'Say how it was paid, for example the UPI or bank reference'; return }
    if (!window.confirm(`Record ${money(amount)} as paid to ${o.name}? Only do this once the money has been sent.`)) return
    busy.value = true
    error.value = ''
    try {
        await axios.post(`/admin/payouts/${o.id}/record`, { amount, note: paying.value.note.trim() })
        toast.success(`Recorded ${money(amount)} paid to ${o.name}.`)
        paying.value = null
        load()
    } catch (e) {
        error.value = e.response?.data?.error || 'That did not work'
    } finally { busy.value = false }
}
</script>

<template>
    <div class="space-y-5">
        <div class="grid grid-cols-3 gap-2 sm:gap-3">
            <div class="rounded-xl border border-slate-200 bg-white p-3 shadow-sm sm:p-4">
                <p class="text-[11px] font-medium leading-tight text-slate-500 sm:text-xs">KoCourt holds for owners</p>
                <p class="mt-1 text-lg font-semibold tabular-nums sm:text-2xl text-slate-900">{{ data ? money(data.to_pay) : '…' }}</p>
            </div>
            <div class="rounded-xl border border-slate-200 bg-white p-3 shadow-sm sm:p-4">
                <p class="text-[11px] font-medium leading-tight text-slate-500 sm:text-xs">Owners asking to be paid</p>
                <p class="mt-1 text-lg font-semibold tabular-nums sm:text-2xl" :class="data?.requests ? 'text-amber-700' : 'text-slate-900'">{{ data ? data.requests : '…' }}</p>
            </div>
            <div class="rounded-xl border border-slate-200 bg-white p-3 shadow-sm sm:p-4">
                <p class="text-[11px] font-medium leading-tight text-slate-500 sm:text-xs">Owners with money to come</p>
                <p class="mt-1 text-lg font-semibold tabular-nums sm:text-2xl text-slate-900">{{ data ? data.owners.filter(o => o.to_pay > 0).length : '…' }}</p>
            </div>
        </div>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <div class="border-b border-slate-100 p-3 sm:p-4">
                <form class="relative" role="search" @submit.prevent="load">
                    <Search :size="16" class="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
                    <input v-model="q" type="search" aria-label="Search owners" placeholder="Owner, phone or business"
                        class="h-9 w-full rounded-lg border border-slate-200 bg-white pl-9 pr-3 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20" />
                </form>
            </div>
            <ul class="divide-y divide-slate-100 text-sm" :class="loading ? 'opacity-60' : ''">
                <li v-for="o in data?.owners || []" :key="o.id" class="space-y-3 p-4">
                    <div class="flex flex-col gap-2 sm:flex-row sm:items-start sm:gap-3">
                        <div class="min-w-0 flex-1">
                            <RouterLink :to="{ path: '/admin/users', query: { open: String(o.id) } }" class="font-medium text-slate-900 hover:text-primary">{{ o.name }}</RouterLink>
                            <p class="text-xs tabular-nums text-slate-500">{{ o.phone }}</p>
                            <p class="mt-0.5 truncate text-xs text-slate-600">{{ o.businesses }}</p>
                        </div>
                        <dl class="grid grid-cols-3 gap-x-5 sm:text-right">
                            <div><dt class="text-xs text-slate-500">Earned online</dt><dd class="tabular-nums text-slate-800">{{ money(o.earned) }}</dd></div>
                            <div><dt class="text-xs text-slate-500">Paid out</dt><dd class="tabular-nums text-slate-800">{{ money(o.paid_out) }}</dd></div>
                            <div><dt class="text-xs text-slate-500">To pay</dt><dd class="font-semibold tabular-nums text-slate-900">{{ money(o.to_pay) }}</dd></div>
                        </dl>
                    </div>
                    <div v-if="o.request" class="rounded-lg border border-amber-200 bg-amber-50 p-2.5 text-amber-900">
                        Asked for {{ money(o.request.amount) }} {{ when(o.request.created_at) }}<span v-if="o.request.note">: “{{ o.request.note }}”</span>
                    </div>
                    <template v-if="canPay && o.to_pay > 0">
                        <button v-if="paying?.owner.id !== o.id" class="btn-line" @click="start(o)"><HandCoins :size="15" /> Record a payout</button>
                        <form v-else class="space-y-2 rounded-lg border border-slate-200 p-3" @submit.prevent="send">
                            <div class="flex items-center justify-between"><p class="font-medium text-slate-800">Money already sent to {{ o.name }}</p>
                                <button type="button" class="rounded p-1 text-slate-400 hover:text-slate-700" aria-label="Cancel" @click="paying = null"><X :size="15" /></button></div>
                            <div class="grid gap-2 sm:grid-cols-[9rem_1fr]">
                                <label class="block"><span class="text-xs text-slate-500">Amount (₹)</span>
                                    <input v-model="paying.amount" type="number" min="1" step="0.01" :max="o.to_pay" inputmode="decimal" class="field" /></label>
                                <label class="block"><span class="text-xs text-slate-500">How it was paid (UPI or bank reference)</span>
                                    <input v-model="paying.note" maxlength="200" class="field" placeholder="UPI 4031 2287 1190" /></label>
                            </div>
                            <p v-if="error" class="text-rose-700" role="alert">{{ error }}</p>
                            <div class="flex justify-end"><button type="submit" class="btn-solid" :disabled="busy"><Loader2 v-if="busy" :size="14" class="animate-spin" /> Record payout</button></div>
                        </form>
                    </template>
                </li>
            </ul>
            <div v-if="data && !data.owners.length && !loading" class="flex flex-col items-center gap-2 px-6 py-14 text-center">
                <HandCoins :size="28" class="text-slate-300" />
                <p class="font-medium text-slate-700">{{ q ? 'No owners match' : 'Nobody is waiting for money' }}</p>
            </div>
            <div v-if="!data" class="space-y-3 p-4"><div v-for="i in 4" :key="i" class="h-16 animate-pulse rounded-lg bg-slate-50" /></div>
        </section>

        <section v-if="data?.recent?.length" class="rounded-xl border border-slate-200 bg-white p-4 shadow-sm">
            <h2 class="mb-3 font-semibold text-slate-900">Latest payouts</h2>
            <ul class="divide-y divide-slate-100 text-sm">
                <li v-for="p in data.recent" :key="p.id" class="flex items-center justify-between gap-3 py-2">
                    <span class="min-w-0"><span class="block truncate text-slate-900">{{ p.owner_name }}</span>
                        <span class="text-xs text-slate-500">{{ when(p.paid_at) }}<span v-if="p.recorded_by_name"> · by {{ p.recorded_by_name }}</span><span v-if="p.note"> · {{ p.note }}</span></span></span>
                    <span class="shrink-0 tabular-nums text-slate-900">{{ money(p.amount) }}</span>
                </li>
            </ul>
        </section>
        <p v-if="!canPay" class="text-xs text-slate-500">You can look but not record payouts. A full admin can give you the refunds permission.</p>
    </div>
</template>

<style scoped>
.field { @apply mt-0.5 h-9 w-full rounded-lg border border-slate-200 bg-white px-2.5 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20; }
.btn-line { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-60; }
.btn-solid { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg bg-primary px-3 text-sm font-semibold text-white hover:bg-primary/90 disabled:opacity-60; }
</style>
