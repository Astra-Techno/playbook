<script setup>
// Demand (docs/admin/DASHBOARD.md, PR 11): places people asked KoCourt to add, the most asked
// first. Call the place, invite them, then mark it contacted.
import { ref, computed, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { count, when } from './format'
import StatusBadge from './StatusBadge.vue'
import { MapPinned, Phone, Loader2 } from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()

const TABS = [['all', 'All'], ['unregistered', 'Not contacted'], ['contacted', 'Contacted']]
const status = computed(() => TABS.some(([k]) => k === route.query.status) ? route.query.status : 'all')
const result = ref(null)
const loading = ref(false)
const load = async () => {
    loading.value = true
    try { result.value = (await axios.get('/admin/demand', { params: { status: status.value } })).data }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load demand') }
    finally { loading.value = false }
}
watch(status, load, { immediate: true })
const rows = computed(() => result.value?.places || [])

const noting = ref(null)
const note = ref('')
const busy = ref(0)
const contacted = async (p) => {
    busy.value = p.id
    try {
        await axios.post(`/admin/demand/${p.id}/contacted`, { note: note.value.trim() })
        toast.success('Marked as contacted.')
        noting.value = null
        note.value = ''
        load()
    } catch (e) { toast.error(e.response?.data?.error || 'That did not work') }
    finally { busy.value = 0 }
}
const kind = (t) => String(t || '').replace(/_/g, ' ')
</script>

<template>
    <div class="space-y-5">
        <div class="flex gap-2" role="tablist" aria-label="Status">
            <button v-for="[k, label] in TABS" :key="k" role="tab" :aria-selected="status === k" class="chip" :class="status === k ? 'chip-on' : ''"
                @click="router.replace({ query: k === 'all' ? {} : { status: k } })">
                {{ label }}<span v-if="result && k !== 'all'" class="chip-n">{{ count(result.counts[k]) }}</span>
            </button>
        </div>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <ul class="divide-y divide-slate-100 text-sm" :class="loading ? 'opacity-60' : ''">
                <li v-for="p in rows" :key="p.id" class="space-y-2 p-4">
                    <div class="flex flex-wrap items-start justify-between gap-2">
                        <div class="min-w-0">
                            <p class="font-semibold text-slate-900">{{ p.name }}</p>
                            <p class="text-xs capitalize text-slate-500">{{ kind(p.type) }}<span v-if="p.address" class="normal-case"> · {{ p.address }}</span></p>
                        </div>
                        <div class="flex shrink-0 items-center gap-2">
                            <span class="rounded-full bg-slate-100 px-2 py-0.5 text-xs font-semibold tabular-nums text-slate-700">{{ p.request_count }} {{ p.request_count === 1 ? 'ask' : 'asks' }}</span>
                            <StatusBadge :status="p.status === 'contacted' ? 'live' : 'licence'" :label="p.status === 'contacted' ? 'Contacted' : 'Not contacted'" />
                        </div>
                    </div>
                    <p v-if="p.asked_by.length" class="text-xs text-slate-600">Asked by {{ p.asked_by.join(', ') }}</p>
                    <div class="flex flex-wrap items-center gap-2">
                        <a v-if="p.phone" :href="`tel:${p.phone}`" class="btn-line"><Phone :size="14" /> {{ p.phone }}</a>
                        <template v-if="p.status === 'unregistered'">
                            <button v-if="noting !== p.id" class="btn-line" @click="noting = p.id; note = ''">Mark contacted</button>
                            <form v-else class="flex w-full flex-wrap gap-2 sm:w-auto sm:flex-1" @submit.prevent="contacted(p)">
                                <label :for="`n-${p.id}`" class="sr-only">What did they say?</label>
                                <input :id="`n-${p.id}`" v-model="note" maxlength="300" placeholder="What did they say? (optional)" class="field min-w-0 flex-1" />
                                <button type="submit" class="btn-solid" :disabled="busy === p.id"><Loader2 v-if="busy === p.id" :size="14" class="animate-spin" /> Save</button>
                                <button type="button" class="btn-line" @click="noting = null">Cancel</button>
                            </form>
                        </template>
                        <span v-else class="text-xs text-slate-500">Contacted {{ when(p.updated_at) }}</span>
                    </div>
                </li>
            </ul>
            <div v-if="result && !rows.length && !loading" class="flex flex-col items-center gap-2 px-6 py-14 text-center">
                <MapPinned :size="28" class="text-slate-300" />
                <p class="font-medium text-slate-700">Nothing here</p>
                <p class="text-sm text-slate-500">When customers ask for a place that is not on KoCourt, it shows up here.</p>
            </div>
            <div v-if="!result" class="space-y-3 p-4"><div v-for="i in 4" :key="i" class="h-16 animate-pulse rounded-lg bg-slate-50" /></div>
        </section>
    </div>
</template>

<style scoped>
.chip { @apply inline-flex h-8 items-center gap-1.5 whitespace-nowrap rounded-full border border-slate-200 bg-white px-3 text-sm font-medium text-slate-600 transition hover:border-slate-300 hover:text-slate-900; }
.chip-on { @apply border-slate-900 bg-slate-900 text-white hover:border-slate-900 hover:text-white; }
.chip-n { @apply rounded-full bg-black/5 px-1.5 text-xs tabular-nums; }
.chip-on .chip-n { @apply bg-white/20; }
.field { @apply h-9 rounded-lg border border-slate-200 bg-white px-2.5 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20; }
.btn-line { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-60; }
.btn-solid { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg bg-primary px-3 text-sm font-semibold text-white hover:bg-primary/90 disabled:opacity-60; }
</style>
