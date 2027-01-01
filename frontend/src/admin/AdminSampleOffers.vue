<script setup>
// Sample offers (step 6): put KoCourt's starter set of offers on places the admin picks, so
// customers see offers working before businesses add their own. They are real discounts while
// they run, are marked as samples, end by themselves, and one button ends them all.
import { ref, computed, onMounted } from 'vue'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { Search, Tag, Loader2, Trash2, Check } from 'lucide-vue-next'

const toast = useToastStore()
const running = ref([])
const days = ref(14)
const loading = ref(false)
const load = async () => {
    loading.value = true
    try {
        const r = (await axios.get('/admin/sample-offers')).data
        running.value = r.places || []
        days.value = r.days || 14
    } catch (e) { toast.error(e.response?.data?.message || 'Could not load sample offers') }
    finally { loading.value = false }
}
onMounted(load)

const q = ref('')
const found = ref([])
const searching = ref(false)
const picked = ref([])
const find = async () => {
    searching.value = true
    try { found.value = (await axios.get('/admin/businesses', { params: { q: q.value.trim(), status: 'live', per_page: 25 } })).data.businesses || [] }
    catch { found.value = [] } finally { searching.value = false }
}
const has = (id) => picked.value.some((p) => p.id === id)
const flip = (b) => { picked.value = has(b.id) ? picked.value.filter((p) => p.id !== b.id) : picked.value.length >= 20 ? picked.value : [...picked.value, { id: b.id, name: b.name }] }
const running_ = computed(() => new Set(running.value.map((p) => p.id)))

const busy = ref(false)
const add = async () => {
    busy.value = true
    try {
        const r = (await axios.post('/admin/sample-offers', { court_ids: picked.value.map((p) => p.id) })).data
        toast.success(r.added ? `Added ${r.added} sample offers, ending ${r.ends_on}.` : 'Those places already have sample offers.')
        picked.value = []
        load()
    } catch (e) { toast.error(e.response?.data?.message || 'Could not add sample offers') }
    finally { busy.value = false }
}
const endAll = async () => {
    if (!window.confirm('End every sample offer now? Customers stop seeing them at once.')) return
    busy.value = true
    try {
        const r = (await axios.delete('/admin/sample-offers')).data
        toast.success(`Ended ${r.ended} sample offers.`)
        load()
    } catch (e) { toast.error(e.response?.data?.message || 'Could not end them') }
    finally { busy.value = false }
}
</script>

<template>
    <div class="space-y-5">
        <section class="rounded-xl border border-slate-200 bg-white p-4 text-sm text-slate-700 shadow-sm">
            <p class="font-semibold text-slate-900">What gets added to each place</p>
            <ul class="mt-2 list-disc space-y-1 pl-5">
                <li>20% off Monday to Friday, 6 to 9 AM, up to ₹100</li>
                <li>₹50 off a customer's first visit</li>
                <li>Every 6th game free (a stamp card)</li>
            </ul>
            <p class="mt-2 text-slate-500">They are real discounts while they run, are marked as samples, and end by themselves after {{ days }} days. KoCourt pays nothing extra: the business gives the discount. Ask the business first.</p>
        </section>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <div class="flex flex-wrap items-center justify-between gap-2 border-b border-slate-100 p-4">
                <p class="font-semibold text-slate-900">Running now<span class="ml-1 text-slate-500">({{ running.length }} places)</span></p>
                <button v-if="running.length" type="button" class="btn-line text-rose-700" :disabled="busy" @click="endAll"><Trash2 :size="14" /> End all sample offers</button>
            </div>
            <ul class="divide-y divide-slate-100 text-sm" :class="loading ? 'opacity-60' : ''">
                <li v-for="p in running" :key="p.id" class="flex items-center justify-between gap-2 px-4 py-2.5">
                    <span class="font-medium text-slate-900">{{ p.name }}</span>
                    <span class="text-xs text-slate-500">{{ p.offers }} offers · ends {{ p.ends_on }}</span>
                </li>
                <li v-if="!loading && !running.length" class="p-6 text-center text-slate-500">No sample offers are running.</li>
            </ul>
        </section>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <form class="flex gap-2 border-b border-slate-100 p-4" role="search" @submit.prevent="find">
                <div class="relative flex-1">
                    <Search :size="15" class="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
                    <input v-model="q" type="search" aria-label="Find places" placeholder="Find live places by name, area or ID"
                        class="h-10 w-full rounded-lg border border-slate-200 pl-9 pr-3 text-sm focus:border-slate-400 focus:outline-none" />
                </div>
                <button type="submit" class="btn-line"><Loader2 v-if="searching" :size="14" class="animate-spin" /> Find</button>
            </form>
            <ul class="max-h-[340px] divide-y divide-slate-100 overflow-y-auto text-sm">
                <li v-for="b in found" :key="b.id">
                    <button type="button" class="flex w-full items-center gap-3 px-4 py-2.5 text-left hover:bg-slate-50 disabled:opacity-50" :disabled="running_.has(b.id)" :aria-pressed="has(b.id)" @click="flip(b)">
                        <span class="grid h-5 w-5 shrink-0 place-items-center rounded border" :class="has(b.id) ? 'border-slate-900 bg-slate-900 text-white' : 'border-slate-300'"><Check v-if="has(b.id)" :size="13" /></span>
                        <span class="min-w-0 flex-1">
                            <span class="block font-medium text-slate-900">{{ b.name }}</span>
                            <span class="block truncate text-xs text-slate-500">{{ [b.kind_label || b.kind, b.area || b.location].filter(Boolean).join(' · ') }}</span>
                        </span>
                        <span v-if="running_.has(b.id)" class="text-xs text-slate-500">Has samples</span>
                    </button>
                </li>
            </ul>
            <div class="flex flex-wrap items-center justify-between gap-2 border-t border-slate-100 p-4">
                <p class="text-sm text-slate-600">{{ picked.length ? `${picked.length} picked (up to 20)` : 'Pick places above.' }}</p>
                <button type="button" class="btn-dark" :disabled="!picked.length || busy" @click="add"><Tag :size="15" /> Add sample offers</button>
            </div>
        </section>
    </div>
</template>

<style scoped>
.btn-line { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-60; }
.btn-dark { @apply inline-flex h-10 items-center justify-center gap-2 rounded-lg bg-slate-900 px-4 text-sm font-semibold text-white hover:bg-slate-800 disabled:opacity-50; }
</style>
