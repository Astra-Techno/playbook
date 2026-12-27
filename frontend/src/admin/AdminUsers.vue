<script setup>
// Every account (docs/admin/DASHBOARD.md, PR 10): search, business owners, the admin team and
// blocked accounts, and a panel per user with their businesses, bookings, reports and admin
// history. Blocking signs the account out everywhere and stops it signing in.
import { ref, computed, watch, inject } from 'vue'
import { useRoute, useRouter, RouterLink } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { count, when } from './format'
import StatusBadge from './StatusBadge.vue'
import { money, bookingKind } from './money'
import { noteError, accountState, reportReason, reportState, logLine } from './people'
import { Search, X, ChevronLeft, ChevronRight, Users, Loader2, Ban, CheckCircle2, Phone, ShieldCheck } from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const me = inject('adminMe', ref({ permissions: [] }))
const may = (p) => (me.value.permissions || []).includes(p)

const FILTERS = [['all', 'All'], ['owners', 'Business owners'], ['team', 'Admin team'], ['blocked', 'Blocked']]
const filters = computed(() => ({ q: route.query.q || '', filter: route.query.filter || 'all', page: Number(route.query.page) || 1 }))
const text = ref(route.query.q || '')
watch(() => route.query.q, (q) => { text.value = q || '' })
const go = (change) => {
    const next = { ...filters.value, ...change }
    if (!('page' in change)) next.page = 1
    const query = {}
    for (const [k, v] of Object.entries(next)) if (v && !(k === 'filter' && v === 'all') && !(k === 'page' && v === 1)) query[k] = String(v)
    if (route.query.open) query.open = route.query.open
    router.replace({ query })
}

const result = ref(null)
const loading = ref(false)
const load = async () => {
    loading.value = true
    try { result.value = (await axios.get('/admin/people', { params: { ...filters.value, per_page: 25 } })).data }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load users') }
    finally { loading.value = false }
}
watch(filters, load, { immediate: true, deep: true })
const rows = computed(() => result.value?.users || [])
const range = computed(() => {
    const r = result.value
    if (!r || !r.total) return ''
    const from = (r.page - 1) * r.per_page + 1
    return `${count(from)}–${count(Math.min(r.total, from + r.per_page - 1))} of ${count(r.total)}`
})

const open = ref(null)
const user = ref(null)
const form = ref(null) // { kind: 'block' | 'unblock', reason }
const busy = ref(false)
const error = ref('')
const show = async (id) => {
    open.value = id
    user.value = null
    form.value = null
    try { user.value = (await axios.get(`/admin/people/${id}`)).data.user }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load the user'); open.value = null }
}
watch(() => route.query.open, (id) => { if (id && String(open.value) !== String(id)) show(id) }, { immediate: true })
const close = () => {
    open.value = null
    if (route.query.open) { const q = { ...route.query }; delete q.open; router.replace({ query: q }) }
}

const send = async () => {
    const err = noteError(form.value.reason, form.value.kind === 'block' ? 'blocking it' : 'unblocking it')
    if (err) { error.value = err; return }
    busy.value = true
    error.value = ''
    try {
        user.value = (await axios.post(`/admin/people/${user.value.id}/${form.value.kind}`, { reason: form.value.reason.trim() })).data.user
        toast.success(form.value.kind === 'block' ? 'Blocked. They are signed out and cannot sign in.' : 'Unblocked. They can sign in again.')
        form.value = null
        load()
    } catch (e) {
        error.value = e.response?.data?.error || 'That did not work'
    } finally { busy.value = false }
}
const initials = (name) => (name || '?').split(/\s+/).map(w => w[0]).slice(0, 2).join('').toUpperCase()
</script>

<template>
    <div class="space-y-5">
        <div class="-mx-4 overflow-x-auto px-4 sm:mx-0 sm:px-0">
            <div class="flex w-max gap-2" role="tablist" aria-label="Show">
                <button v-for="[k, label] in FILTERS" :key="k" role="tab" :aria-selected="filters.filter === k" class="chip" :class="filters.filter === k ? 'chip-on' : ''" @click="go({ filter: k })">
                    {{ label }}<span v-if="filters.filter === k && result" class="chip-n">{{ count(result.total) }}</span>
                </button>
            </div>
        </div>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <div class="border-b border-slate-100 p-3 sm:p-4">
                <form class="relative" role="search" @submit.prevent="go({ q: text.trim() })">
                    <Search :size="16" class="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
                    <input v-model="text" type="search" aria-label="Search users" placeholder="User ID, name or phone"
                        class="h-9 w-full rounded-lg border border-slate-200 bg-white pl-9 pr-8 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20" />
                    <button v-if="filters.q" type="button" class="absolute right-2 top-1/2 -translate-y-1/2 rounded p-1 text-slate-400 hover:text-slate-700" aria-label="Clear search" @click="text = ''; go({ q: '' })"><X :size="14" /></button>
                </form>
            </div>

            <div class="hidden overflow-x-auto md:block">
                <table class="w-full text-sm">
                    <thead class="bg-slate-50 text-left text-xs font-semibold uppercase tracking-wide text-slate-500">
                        <tr>
                            <th scope="col" class="px-4 py-3">User</th>
                            <th scope="col" class="px-3 py-3">Phone</th>
                            <th scope="col" class="px-3 py-3 text-right">Bookings</th>
                            <th scope="col" class="px-3 py-3 text-right">Businesses</th>
                            <th scope="col" class="px-3 py-3">Status</th>
                            <th scope="col" class="hidden px-3 py-3 lg:table-cell">Joined</th>
                            <th scope="col" class="px-4 py-3"><span class="sr-only">Open</span></th>
                        </tr>
                    </thead>
                    <tbody class="divide-y divide-slate-100" :class="loading ? 'opacity-60' : ''">
                        <tr v-for="u in rows" :key="u.id" class="cursor-pointer hover:bg-slate-50" :class="open === u.id ? 'bg-primary/5' : ''" @click="show(u.id)">
                            <td class="px-4 py-3">
                                <div class="flex items-center gap-3">
                                    <img v-if="u.avatar_url" :src="u.avatar_url" alt="" class="h-8 w-8 shrink-0 rounded-full object-cover" loading="lazy" />
                                    <div v-else class="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-slate-100 text-xs font-bold text-slate-500">{{ initials(u.name) }}</div>
                                    <div class="min-w-0"><p class="truncate font-medium text-slate-900">{{ u.name || 'No name' }}</p><p class="text-xs text-slate-500">#{{ u.id }}</p></div>
                                </div>
                            </td>
                            <td class="px-3 py-3 tabular-nums text-slate-700">{{ u.phone }}</td>
                            <td class="px-3 py-3 text-right tabular-nums text-slate-800">{{ count(u.bookings) }}</td>
                            <td class="px-3 py-3 text-right tabular-nums text-slate-800">{{ count(u.businesses) }}</td>
                            <td class="px-3 py-3"><StatusBadge :status="accountState(u)[0]" :label="accountState(u)[1]" />
                                <span v-if="u.open_reports" class="ml-1 text-xs font-medium text-amber-700">{{ u.open_reports }} open {{ u.open_reports === 1 ? 'report' : 'reports' }}</span></td>
                            <td class="hidden px-3 py-3 text-slate-600 lg:table-cell">{{ when(u.created_at).split(',')[0] }}</td>
                            <td class="px-4 py-3 text-right"><ChevronRight :size="16" class="inline text-slate-400" /></td>
                        </tr>
                    </tbody>
                </table>
            </div>
            <ul class="divide-y divide-slate-100 md:hidden" :class="loading ? 'opacity-60' : ''">
                <li v-for="u in rows" :key="u.id">
                    <button class="flex w-full items-start gap-3 p-4 text-left active:bg-slate-50" @click="show(u.id)">
                        <div class="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-slate-100 text-xs font-bold text-slate-500">{{ initials(u.name) }}</div>
                        <div class="min-w-0 flex-1">
                            <div class="flex items-start justify-between gap-2"><p class="font-medium text-slate-900">{{ u.name || 'No name' }}</p><StatusBadge :status="accountState(u)[0]" :label="accountState(u)[1]" class="shrink-0" /></div>
                            <p class="mt-0.5 text-xs tabular-nums text-slate-500">{{ u.phone }} · #{{ u.id }}</p>
                            <p class="mt-1 text-xs text-slate-600">{{ count(u.bookings) }} {{ u.bookings === 1 ? 'booking' : 'bookings' }} · {{ count(u.businesses) }} {{ u.businesses === 1 ? 'business' : 'businesses' }}<span v-if="u.open_reports" class="text-amber-700"> · {{ u.open_reports }} open {{ u.open_reports === 1 ? 'report' : 'reports' }}</span></p>
                        </div>
                    </button>
                </li>
            </ul>

            <div v-if="result && !rows.length && !loading" class="flex flex-col items-center gap-2 px-6 py-14 text-center">
                <Users :size="28" class="text-slate-300" />
                <p class="font-medium text-slate-700">No users match</p>
            </div>
            <div v-if="!result" class="space-y-3 p-4"><div v-for="i in 6" :key="i" class="h-12 animate-pulse rounded-lg bg-slate-50" /></div>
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
            <div v-if="open" class="fixed inset-0 z-[60] flex justify-end" @keydown.esc="close">
                <div class="absolute inset-0 bg-slate-900/30" @click="close" />
                <aside class="relative flex h-full w-full max-w-md flex-col bg-white shadow-2xl" role="dialog" aria-modal="true" aria-label="User">
                    <header class="flex items-start justify-between gap-3 border-b border-slate-100 p-4">
                        <div class="min-w-0">
                            <p class="text-xs text-slate-500">User #{{ open }}</p>
                            <h2 class="text-lg font-semibold text-slate-900">{{ user?.name || '…' }}</h2>
                            <StatusBadge v-if="user" :status="accountState(user)[0]" :label="accountState(user)[1]" class="mt-1" />
                        </div>
                        <button class="rounded-md p-1.5 text-slate-500 hover:bg-slate-100" aria-label="Close" @click="close"><X :size="18" /></button>
                    </header>
                    <div class="flex-1 space-y-5 overflow-y-auto p-4 text-sm">
                        <div v-if="!user" class="space-y-3"><div v-for="i in 4" :key="i" class="h-10 animate-pulse rounded-lg bg-slate-50" /></div>
                        <template v-else>
                            <div v-if="user.blocked" class="rounded-lg border border-rose-200 bg-rose-50 p-3 text-rose-900">
                                <p class="font-semibold">Blocked {{ when(user.suspended_at) }}</p>
                                <p v-if="user.suspended_reason" class="mt-0.5">“{{ user.suspended_reason }}”</p>
                            </div>
                            <dl class="grid grid-cols-[6.5rem_1fr] gap-x-3 gap-y-2">
                                <dt class="text-slate-500">Phone</dt>
                                <dd><a :href="`tel:${user.phone}`" class="inline-flex items-center gap-1 tabular-nums text-primary hover:underline"><Phone :size="12" />{{ user.phone }}</a></dd>
                                <template v-if="user.email"><dt class="text-slate-500">Email</dt><dd class="break-all text-slate-900">{{ user.email }}</dd></template>
                                <dt class="text-slate-500">Joined</dt><dd class="text-slate-900">{{ when(user.created_at) }}</dd>
                                <dt class="text-slate-500">Access</dt>
                                <dd class="text-slate-900">{{ user.role_words }}<span v-if="user.role === 'admin_staff'" class="block text-xs text-slate-500">{{ user.permissions.join(', ') }}</span></dd>
                            </dl>

                            <div v-if="may('users') || may('staff')" class="space-y-2">
                                <template v-if="may('users') && !form">
                                    <button v-if="!user.blocked && user.role === 'user'" class="btn-line w-full text-rose-700 hover:bg-rose-50" @click="form = { kind: 'block', reason: '' }; error = ''"><Ban :size="15" /> Block this account</button>
                                    <button v-if="user.blocked" class="btn-line w-full" @click="form = { kind: 'unblock', reason: '' }; error = ''"><CheckCircle2 :size="15" /> Unblock</button>
                                </template>
                                <RouterLink v-if="may('staff') && !user.blocked" :to="{ path: '/admin/team', query: { add: String(user.id) } }" class="btn-line w-full"><ShieldCheck :size="15" /> {{ user.role === 'user' ? 'Give admin access' : 'Change admin access' }}</RouterLink>
                                <p v-if="may('users') && !user.blocked && user.role !== 'user'" class="text-xs text-slate-500">To block a member of the admin team, take away their admin access first.</p>
                            </div>
                            <form v-if="form" class="space-y-2 rounded-lg border border-slate-200 p-3" @submit.prevent="send">
                                <label for="why" class="block font-medium text-slate-800">{{ form.kind === 'block' ? 'Why block it? This goes in the admin log.' : 'Why unblock it?' }}</label>
                                <p v-if="form.kind === 'block'" class="text-xs text-slate-500">They are signed out on every device and cannot sign in. Their bookings stay as they are.</p>
                                <textarea id="why" v-model="form.reason" rows="3" maxlength="300" class="w-full rounded-lg border border-slate-200 p-2 outline-none focus:border-primary focus:ring-2 focus:ring-primary/20" />
                                <p v-if="error" class="text-rose-700" role="alert">{{ error }}</p>
                                <div class="flex justify-end gap-2">
                                    <button type="button" class="btn-line" @click="form = null">Cancel</button>
                                    <button type="submit" class="btn-solid" :class="form.kind === 'block' ? '!bg-rose-600 hover:!bg-rose-700' : ''" :disabled="busy"><Loader2 v-if="busy" :size="14" class="animate-spin" /> {{ form.kind === 'block' ? 'Block' : 'Unblock' }}</button>
                                </div>
                            </form>

                            <div v-if="user.businesses.length">
                                <h3 class="mb-2 font-semibold text-slate-900">Businesses ({{ user.businesses.length }})</h3>
                                <ul class="divide-y divide-slate-100 rounded-lg border border-slate-200">
                                    <li v-for="b in user.businesses" :key="b.id"><RouterLink :to="{ path: '/admin/businesses', query: { q: b.name, open: String(b.id) } }" class="block px-3 py-2 hover:bg-slate-50">
                                        <span class="text-slate-900">{{ b.name }}</span><span class="text-xs text-slate-500"> · #{{ b.id }}<span v-if="b.location"> · {{ b.location }}</span></span></RouterLink></li>
                                </ul>
                            </div>

                            <div>
                                <h3 class="mb-2 font-semibold text-slate-900">Bookings ({{ count(user.booking_count) }})</h3>
                                <p v-if="!user.bookings.length" class="text-slate-500">No bookings.</p>
                                <ul v-else class="divide-y divide-slate-100 rounded-lg border border-slate-200">
                                    <li v-for="b in user.bookings" :key="b.id"><RouterLink :to="{ path: '/admin/bookings', query: { q: String(b.id), when: 'all' } }" class="flex items-center justify-between gap-2 px-3 py-2 hover:bg-slate-50">
                                        <span class="min-w-0"><span class="block truncate text-slate-900">{{ b.court_name }}</span><span class="text-xs text-slate-500">{{ when(b.start_time) }} · {{ bookingKind(b.type) }}</span></span>
                                        <span class="shrink-0 text-xs" :class="b.status === 'cancelled' ? 'text-rose-700' : 'text-slate-600'">{{ b.status === 'cancelled' ? 'Cancelled' : money(b.total_price) }}</span></RouterLink></li>
                                </ul>
                            </div>

                            <div v-if="user.reports_about.length || user.reports_by.length">
                                <h3 class="mb-2 font-semibold text-slate-900">Reports</h3>
                                <ul class="space-y-2">
                                    <li v-for="r in user.reports_about" :key="`a${r.id}`" class="rounded-md bg-slate-50 p-2.5">
                                        <div class="flex items-start justify-between gap-2"><p class="text-slate-900">Reported by {{ r.reporter_name }}: {{ reportReason(r.reason) }}</p><StatusBadge :status="reportState(r.status)[0]" :label="reportState(r.status)[1]" class="shrink-0" /></div>
                                        <p v-if="r.details" class="mt-0.5 text-xs text-slate-600">“{{ r.details }}”</p>
                                        <p class="text-xs text-slate-500">{{ when(r.created_at) }}</p>
                                    </li>
                                    <li v-for="r in user.reports_by" :key="`b${r.id}`" class="rounded-md bg-slate-50 p-2.5 text-xs text-slate-600">Reported {{ r.reported_name }}: {{ reportReason(r.reason) }} · {{ when(r.created_at) }}</li>
                                </ul>
                                <RouterLink v-if="user.reports_about.some(r => r.status === 'open')" to="/admin/reports" class="mt-2 inline-block text-sm font-semibold text-primary hover:underline">Handle in Reports</RouterLink>
                            </div>

                            <div>
                                <h3 class="mb-2 font-semibold text-slate-900">Admin changes</h3>
                                <p v-if="!user.log.length" class="text-slate-500">No admin has changed this account.</p>
                                <ol v-else class="space-y-3 border-l border-slate-200 pl-4">
                                    <li v-for="l in user.log" :key="l.id" class="relative">
                                        <span class="absolute -left-[21px] top-1.5 h-2.5 w-2.5 rounded-full border-2 border-white bg-slate-400" />
                                        <p class="text-slate-900">{{ l.words }}</p>
                                        <p class="text-xs text-slate-500">{{ l.admin_name || `Admin #${l.admin_id}` }} · {{ when(l.created_at) }}</p>
                                        <p v-if="logLine(l)" class="mt-0.5 text-xs text-slate-600">{{ logLine(l) }}</p>
                                    </li>
                                </ol>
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
.btn-solid { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg bg-primary px-3 text-sm font-semibold text-white hover:bg-primary/90 disabled:opacity-60; }
</style>
