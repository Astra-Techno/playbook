<script setup>
// Every change the admin team made (docs/admin/DASHBOARD.md, PR 10), newest first, by kind
// of change, by admin, or for one business or user. More loads as you scroll down.
import { ref, computed, watch } from 'vue'
import { useRoute, useRouter, RouterLink } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { when } from './format'
import { logLine } from './people'
import { History, Loader2, X } from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()

const filters = computed(() => ({ action: route.query.action || '', admin_id: route.query.admin_id || '', court_id: route.query.court_id || '', user_id: route.query.user_id || '' }))
const set = (change) => {
    const query = {}
    for (const [k, v] of Object.entries({ ...filters.value, ...change })) if (v) query[k] = String(v)
    router.replace({ query })
}
const rows = ref([])
const actions = ref([])
const team = ref([])
const next = ref(null)
const loading = ref(false)
const load = async (more = false) => {
    loading.value = true
    try {
        const d = (await axios.get('/admin/log', { params: { ...filters.value, limit: 50, before_id: more ? next.value : undefined } })).data
        rows.value = more ? [...rows.value, ...d.log] : d.log
        actions.value = d.actions || []
        next.value = d.next_before
    } catch (e) { toast.error(e.response?.data?.error || 'Could not load the log') }
    finally { loading.value = false }
}
watch(filters, () => load(false), { immediate: true, deep: true })
axios.get('/admin/team').then(r => { team.value = r.data.team || [] }).catch(() => {})

// Group by day for reading.
const days = computed(() => {
    const out = []
    for (const l of rows.value) {
        const d = String(l.created_at).slice(0, 10)
        if (!out.length || out[out.length - 1].day !== d) out.push({ day: d, items: [] })
        out[out.length - 1].items.push(l)
    }
    return out
})
const dayWords = (d) => when(`${d} 12:00:00`).split(',')[0]
const target = computed(() => filters.value.court_id ? `Business #${filters.value.court_id}` : filters.value.user_id ? `User #${filters.value.user_id}` : '')
</script>

<template>
    <div class="space-y-5">
        <div class="flex flex-wrap items-center gap-2">
            <select :value="filters.action" aria-label="Kind of change" class="select" @change="set({ action: $event.target.value })">
                <option value="">Every kind of change</option>
                <option v-for="a in actions" :key="a.key" :value="a.key">{{ a.words }}</option>
            </select>
            <select :value="filters.admin_id" aria-label="Admin" class="select" @change="set({ admin_id: $event.target.value })">
                <option value="">Every admin</option>
                <option v-for="u in team" :key="u.id" :value="String(u.id)">{{ u.name }}</option>
            </select>
            <span v-if="target" class="inline-flex h-9 items-center gap-1.5 rounded-lg bg-slate-100 px-3 text-sm text-slate-700">{{ target }}
                <button class="rounded p-0.5 text-slate-500 hover:text-slate-900" aria-label="Show everything" @click="set({ court_id: '', user_id: '' })"><X :size="13" /></button></span>
        </div>

        <section class="rounded-xl border border-slate-200 bg-white p-4 shadow-sm sm:p-5">
            <div v-for="d in days" :key="d.day" class="mb-6 last:mb-0">
                <h2 class="mb-3 text-xs font-semibold uppercase tracking-wide text-slate-500">{{ dayWords(d.day) }}</h2>
                <ol class="space-y-4 border-l border-slate-200 pl-4 text-sm">
                    <li v-for="l in d.items" :key="l.id" class="relative">
                        <span class="absolute -left-[21px] top-1.5 h-2.5 w-2.5 rounded-full border-2 border-white bg-slate-400" />
                        <p class="text-slate-900"><span class="font-medium">{{ l.admin_name || `Admin #${l.admin_id}` }}</span> · {{ l.words }}</p>
                        <p class="text-xs text-slate-500">
                            {{ when(l.created_at).split(', ').pop() }}
                            <template v-if="l.court_id"> · <RouterLink :to="{ path: '/admin/businesses', query: { q: l.court_name || '', open: String(l.court_id) } }" class="text-primary hover:underline">{{ l.court_name || `Business #${l.court_id}` }}</RouterLink>
                                <button class="ml-1 text-slate-400 hover:text-slate-700" :aria-label="`Only ${l.court_name}`" title="Only this business" @click="set({ court_id: l.court_id, user_id: '' })">⋯</button></template>
                            <template v-if="l.user_id"> · <RouterLink :to="{ path: '/admin/users', query: { open: String(l.user_id) } }" class="text-primary hover:underline">{{ l.user_name || `User #${l.user_id}` }}</RouterLink></template>
                        </p>
                        <p v-if="logLine(l)" class="mt-0.5 text-xs text-slate-600">{{ logLine(l) }}</p>
                    </li>
                </ol>
            </div>
            <div v-if="!rows.length && !loading" class="flex flex-col items-center gap-2 py-12 text-center">
                <History :size="28" class="text-slate-300" />
                <p class="font-medium text-slate-700">Nothing logged{{ filters.action || filters.admin_id || target ? ' for this choice' : ' yet' }}</p>
            </div>
            <div v-if="loading && !rows.length" class="space-y-3"><div v-for="i in 5" :key="i" class="h-10 animate-pulse rounded-lg bg-slate-50" /></div>
            <button v-if="next" class="mt-4 inline-flex h-9 w-full items-center justify-center gap-2 rounded-lg border border-slate-200 text-sm font-medium text-slate-700 hover:bg-slate-50" :disabled="loading" @click="load(true)">
                <Loader2 v-if="loading" :size="14" class="animate-spin" /> Show older changes
            </button>
        </section>
    </div>
</template>

<style scoped>
.select { @apply h-9 min-w-0 flex-1 rounded-lg border border-slate-200 bg-white px-2.5 text-sm text-slate-700 outline-none focus:border-primary focus:ring-2 focus:ring-primary/20 sm:flex-none; }
</style>
