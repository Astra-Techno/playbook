<script setup>
// Every business of every kind (docs/admin/DASHBOARD.md): search, filters with counts, a table on
// wide screens and cards on phones, and a panel per business with its actions and admin log.
// Filters live in the address, so a filtered list can be shared or reloaded.
import { ref, computed, watch, inject } from 'vue'
import { useRoute, useRouter, RouterLink } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { count, day, when } from './format'
import StatusBadge from './StatusBadge.vue'
import {
    Search, X, ChevronLeft, ChevronRight, ExternalLink, EyeOff, Eye, CheckCircle2, MessageSquareWarning,
    Phone, MapPin, User, History, Loader2, Store, SlidersHorizontal, BadgeCheck, Settings2,
} from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const me = inject('adminMe', ref({ permissions: [] }))
const emit = defineEmits(['counts'])

const result = ref(null)
const loading = ref(false)
const kinds = ref([])
const text = ref(route.query.q || '')
const showFilters = ref(false)

const filters = computed(() => ({
    q: route.query.q || '',
    section: route.query.section || '',
    kind: route.query.kind || '',
    status: route.query.status || '',
    sort: route.query.sort || 'newest',
    page: Number(route.query.page) || 1,
}))
const setFilter = (change) => {
    const next = { ...filters.value, ...change }
    if (!('page' in change)) next.page = 1
    if (change.section !== undefined && change.section !== filters.value.section) next.kind = ''
    const query = {}
    for (const [k, v] of Object.entries(next)) if (v && !(k === 'sort' && v === 'newest') && !(k === 'page' && v === 1)) query[k] = String(v)
    router.replace({ query })
}

const load = async () => {
    loading.value = true
    try {
        result.value = (await axios.get('/admin/businesses', { params: { ...filters.value, per_page: 25 } })).data
        // Back from managing a business: open its panel again.
        const back = route.query.open && rows.value.find(r => String(r.id) === String(route.query.open))
        if (back && !open.value) show(back)
    } catch (e) {
        toast.error(e.response?.data?.error || 'Could not load businesses')
    } finally { loading.value = false }
}
watch(filters, load, { immediate: true, deep: true })
watch(() => route.query.q, (q) => { text.value = q || '' })
axios.get('/places/categories').then(r => { kinds.value = r.data.categories || [] }).catch(() => {})

const kindOptions = computed(() => kinds.value.filter(k => !filters.value.section || k.sector === filters.value.section))
const rows = computed(() => result.value?.businesses || [])
const statusChips = computed(() => result.value?.statuses || [])
const allCount = computed(() => statusChips.value.reduce((s, c) => s + c.count, 0))
const sections = computed(() => result.value?.sections || [])
const canEdit = computed(() => (me.value.permissions || []).includes('businesses'))
// Full admins, and admin staff allowed 'businesses', manage a business through its own pages.
const canManage = computed(() => (me.value.permissions || []).includes('businesses'))
const range = computed(() => {
    const r = result.value
    if (!r || !r.total) return ''
    const from = (r.page - 1) * r.per_page + 1
    return `${count(from)}–${count(Math.min(r.total, from + r.per_page - 1))} of ${count(r.total)}`
})
const activeFilters = computed(() => [filters.value.section, filters.value.kind, filters.value.q].filter(Boolean).length)

// The panel for one business.
const open = ref(null)
const log = ref([])
const logLoading = ref(false)
const action = ref(null) // { kind: 'suspend' | 'request_changes', note }
const busy = ref(false)
const show = async (b) => {
    open.value = b
    action.value = null
    log.value = []
    logLoading.value = true
    try { log.value = (await axios.get(`/admin/businesses/${b.id}/log`)).data.log || [] } catch { log.value = [] } finally { logLoading.value = false }
}
const review = async (kind, note = '') => {
    if (busy.value || !open.value) return
    busy.value = true
    try {
        await axios.post(`/courts/${open.value.id}/review`, { action: kind, note })
        toast.success({ suspend: 'Hidden. Customers can no longer find it.', restore: 'Shown again.', approve: 'Approved. The owner can now start taking bookings.', request_changes: 'Sent to the owner.' }[kind])
        const id = open.value.id
        await load()
        emit('counts')
        const fresh = rows.value.find(r => r.id === id)
        if (fresh) await show(fresh)
        else open.value = null
    } catch (e) {
        toast.error(e.response?.data?.error?.message || e.response?.data?.message || e.response?.data?.error || 'That did not work')
    } finally { busy.value = false }
}
const confirmAction = () => {
    const note = (action.value?.note || '').trim()
    if (!note) { toast.error(action.value.kind === 'suspend' ? 'Say why it is hidden. The owner sees this.' : 'Say what the owner needs to change.'); return }
    review(action.value.kind, note)
}
// The verified tick (shown to customers) and the featured list (home page).
const marking = ref('')
const mark = async (what) => {
    if (!open.value || marking.value) return
    const on = !open.value[what]
    marking.value = what
    try {
        await axios.post(`/admin/businesses/${open.value.id}/${what}`, { on })
        open.value[what] = on
        const row = rows.value.find(r => r.id === open.value.id)
        if (row) row[what] = on
        toast.success(what === 'verified' ? (on ? 'Marked as verified.' : 'Verified tick taken away.') : (on ? 'Featured on the home page.' : 'Taken off the featured list.'))
        log.value = (await axios.get(`/admin/businesses/${open.value.id}/log`)).data.log || log.value
    } catch (e) {
        toast.error(e.response?.data?.error || 'That did not work')
    } finally { marking.value = '' }
}
const initials = (name) => (name || '?').split(/\s+/).map(w => w[0]).slice(0, 2).join('').toUpperCase()
</script>

<template>
    <div class="space-y-5">
        <!-- Status chips -->
        <div class="-mx-4 overflow-x-auto px-4 sm:mx-0 sm:px-0">
            <div class="flex w-max gap-2 sm:w-auto sm:flex-wrap" role="tablist" aria-label="Status">
                <button role="tab" :aria-selected="!filters.status" class="chip" :class="!filters.status ? 'chip-on' : ''" @click="setFilter({ status: '' })">
                    All <span class="chip-n">{{ count(allCount) }}</span>
                </button>
                <button v-for="s in statusChips.filter(c => c.count || filters.status === c.key)" :key="s.key" role="tab" :aria-selected="filters.status === s.key" class="chip"
                    :class="filters.status === s.key ? 'chip-on' : ''" @click="setFilter({ status: s.key })">
                    {{ s.label }} <span class="chip-n">{{ count(s.count) }}</span>
                </button>
            </div>
        </div>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <!-- Filter bar -->
            <div class="flex flex-wrap items-center gap-2 border-b border-slate-100 p-3 sm:p-4">
                <form class="relative min-w-[12rem] flex-1" role="search" @submit.prevent="setFilter({ q: text.trim() })">
                    <Search :size="16" class="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
                    <input v-model="text" type="search" aria-label="Search businesses" placeholder="Name, place, owner, phone or ID"
                        class="h-9 w-full rounded-lg border border-slate-200 bg-white pl-9 pr-8 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20" />
                    <button v-if="filters.q" type="button" class="absolute right-2 top-1/2 -translate-y-1/2 rounded p-1 text-slate-400 hover:text-slate-700"
                        aria-label="Clear search" @click="text = ''; setFilter({ q: '' })"><X :size="14" /></button>
                </form>
                <button class="inline-flex h-9 items-center gap-2 rounded-lg border border-slate-200 px-3 text-sm font-medium text-slate-700 md:hidden"
                    :aria-expanded="showFilters" @click="showFilters = !showFilters">
                    <SlidersHorizontal :size="15" /> Filters<span v-if="activeFilters" class="rounded-full bg-primary px-1.5 text-[11px] text-white">{{ activeFilters }}</span>
                </button>
                <div class="w-full flex-wrap gap-2 md:flex md:w-auto" :class="showFilters ? 'flex' : 'hidden'">
                    <select :value="filters.section" aria-label="Section" class="select" @change="setFilter({ section: $event.target.value })">
                        <option value="">All sections</option>
                        <option v-for="s in sections" :key="s.key" :value="s.key">{{ s.label }} ({{ s.count }})</option>
                    </select>
                    <select :value="filters.kind" aria-label="Kind of business" class="select" @change="setFilter({ kind: $event.target.value })">
                        <option value="">All kinds</option>
                        <option v-for="k in kindOptions" :key="k.key" :value="k.key">{{ k.label }}</option>
                    </select>
                    <select :value="filters.sort" aria-label="Sort" class="select" @change="setFilter({ sort: $event.target.value })">
                        <option value="newest">Newest first</option>
                        <option value="bookings">Most bookings</option>
                        <option value="name">Name A–Z</option>
                    </select>
                </div>
            </div>

            <!-- Wide screens: table -->
            <div class="hidden overflow-x-auto md:block">
                <table class="w-full text-sm">
                    <thead class="bg-slate-50 text-left text-xs font-semibold uppercase tracking-wide text-slate-500">
                        <tr>
                            <th scope="col" class="px-4 py-3">Business</th>
                            <th scope="col" class="px-3 py-3">Kind</th>
                            <th scope="col" class="hidden px-3 py-3 lg:table-cell">Owner</th>
                            <th scope="col" class="px-3 py-3">Status</th>
                            <th scope="col" class="px-3 py-3 text-right">Bookings<span class="block font-normal normal-case tracking-normal text-slate-400">30 days</span></th>
                            <th scope="col" class="hidden px-3 py-3 xl:table-cell">Added</th>
                            <th scope="col" class="px-4 py-3"><span class="sr-only">Open</span></th>
                        </tr>
                    </thead>
                    <tbody class="divide-y divide-slate-100" :class="loading ? 'opacity-60' : ''">
                        <tr v-for="b in rows" :key="b.id" class="cursor-pointer hover:bg-slate-50" :class="open?.id === b.id ? 'bg-primary/5' : ''" @click="show(b)">
                            <td class="px-4 py-3">
                                <div class="flex items-center gap-3">
                                    <img v-if="b.image_url" :src="b.image_url" alt="" class="h-9 w-9 shrink-0 rounded-lg object-cover" loading="lazy" />
                                    <div v-else class="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-slate-100 text-xs font-bold text-slate-500">{{ initials(b.name) }}</div>
                                    <div class="min-w-0">
                                        <p class="truncate font-medium text-slate-900">{{ b.name }}</p>
                                        <p class="truncate text-xs text-slate-500">#{{ b.id }}<span v-if="b.location"> · {{ b.location }}</span></p>
                                    </div>
                                </div>
                            </td>
                            <td class="px-3 py-3"><p class="text-slate-800">{{ b.kind_label }}</p><p class="text-xs text-slate-500">{{ b.section_label }}</p></td>
                            <td class="hidden px-3 py-3 lg:table-cell"><p class="text-slate-800">{{ b.owner_name || '—' }}</p><p class="text-xs tabular-nums text-slate-500">{{ b.owner_phone }}</p></td>
                            <td class="px-3 py-3"><StatusBadge :status="b.status" :label="b.status_label" /></td>
                            <td class="px-3 py-3 text-right tabular-nums text-slate-800">{{ count(b.bookings_30d) }}</td>
                            <td class="hidden px-3 py-3 text-slate-600 xl:table-cell">{{ day(b.created_at) }} {{ String(b.created_at || '').slice(0, 4) }}</td>
                            <td class="px-4 py-3 text-right"><ChevronRight :size="16" class="inline text-slate-400" /></td>
                        </tr>
                    </tbody>
                </table>
            </div>

            <!-- Phones: cards -->
            <ul class="divide-y divide-slate-100 md:hidden" :class="loading ? 'opacity-60' : ''">
                <li v-for="b in rows" :key="b.id">
                    <button class="flex w-full items-start gap-3 p-4 text-left active:bg-slate-50" @click="show(b)">
                        <img v-if="b.image_url" :src="b.image_url" alt="" class="h-11 w-11 shrink-0 rounded-lg object-cover" loading="lazy" />
                        <div v-else class="flex h-11 w-11 shrink-0 items-center justify-center rounded-lg bg-slate-100 text-xs font-bold text-slate-500">{{ initials(b.name) }}</div>
                        <div class="min-w-0 flex-1">
                            <div class="flex items-start justify-between gap-2">
                                <p class="font-medium text-slate-900">{{ b.name }}</p>
                                <StatusBadge :status="b.status" :label="b.status_label" class="shrink-0" />
                            </div>
                            <p class="mt-0.5 text-xs text-slate-500">{{ b.kind_label }} · #{{ b.id }}<span v-if="b.location"> · {{ b.location }}</span></p>
                            <p class="mt-1 text-xs text-slate-600">{{ b.owner_name || 'No owner name' }} · {{ count(b.bookings_30d) }} {{ b.bookings_30d === 1 ? 'booking' : 'bookings' }} in 30 days</p>
                        </div>
                    </button>
                </li>
            </ul>

            <div v-if="result && !rows.length && !loading" class="flex flex-col items-center gap-2 px-6 py-14 text-center">
                <Store :size="28" class="text-slate-300" />
                <p class="font-medium text-slate-700">No businesses match</p>
                <p class="text-sm text-slate-500">Try another search or clear the filters.</p>
                <button class="mt-2 text-sm font-semibold text-primary hover:underline" @click="text = ''; router.replace({ query: {} })">Clear all filters</button>
            </div>
            <div v-if="!result" class="space-y-3 p-4">
                <div v-for="i in 6" :key="i" class="h-12 animate-pulse rounded-lg bg-slate-50" />
            </div>

            <!-- Pages -->
            <div v-if="result && result.total" class="flex items-center justify-between gap-3 border-t border-slate-100 px-4 py-3 text-sm text-slate-600">
                <span class="tabular-nums">{{ range }}</span>
                <div class="flex items-center gap-1">
                    <button class="pager" :disabled="result.page <= 1" aria-label="Previous page" @click="setFilter({ page: result.page - 1 })"><ChevronLeft :size="16" /></button>
                    <span class="px-2 tabular-nums">Page {{ result.page }} of {{ result.pages }}</span>
                    <button class="pager" :disabled="result.page >= result.pages" aria-label="Next page" @click="setFilter({ page: result.page + 1 })"><ChevronRight :size="16" /></button>
                </div>
            </div>
        </section>

        <!-- One business -->
        <Teleport to="body">
            <div v-if="open" class="fixed inset-0 z-[150] flex justify-end">
                <div class="absolute inset-0 bg-slate-900/30" @click="open = null" />
                <aside class="relative flex h-full w-full max-w-md flex-col bg-white shadow-2xl" role="dialog" aria-modal="true" :aria-label="open.name">
                    <header class="flex items-start gap-3 border-b border-slate-200 p-5">
                        <div class="min-w-0 flex-1">
                            <p class="text-xs text-slate-500">#{{ open.id }} · {{ open.kind_label }} · {{ open.section_label }}</p>
                            <h2 class="mt-0.5 text-lg font-bold leading-snug text-slate-900">{{ open.name }}</h2>
                            <StatusBadge :status="open.status" :label="open.status_label" class="mt-2" />
                        </div>
                        <button class="rounded-md p-1.5 text-slate-500 hover:bg-slate-100" aria-label="Close" @click="open = null"><X :size="18" /></button>
                    </header>
                    <div class="flex-1 space-y-6 overflow-y-auto p-5 text-sm">
                        <p v-if="open.review_note && (open.status === 'suspended' || open.status === 'changes_requested')"
                            class="rounded-lg border border-amber-200 bg-amber-50 px-3 py-2 text-amber-900">
                            <span class="font-semibold">{{ open.status === 'suspended' ? 'Why it is hidden' : 'Asked of the owner' }}:</span> {{ open.review_note }}
                        </p>
                        <dl class="grid grid-cols-[auto,1fr] gap-x-4 gap-y-2.5">
                            <dt class="flex items-center gap-1.5 text-slate-500"><User :size="14" /> Owner</dt>
                            <dd class="text-slate-900">{{ open.owner_name || '—' }} <a v-if="open.owner_phone" :href="`tel:${open.owner_phone}`" class="ml-1 tabular-nums text-primary hover:underline">{{ open.owner_phone }}</a></dd>
                            <dt class="flex items-center gap-1.5 text-slate-500"><Phone :size="14" /> Business phone</dt>
                            <dd class="tabular-nums text-slate-900">{{ open.contact_phone || '—' }}</dd>
                            <dt class="flex items-center gap-1.5 text-slate-500"><MapPin :size="14" /> Place</dt>
                            <dd class="text-slate-900">{{ open.location || '—' }}
                                <a v-if="open.lat && open.lng" :href="`https://www.google.com/maps?q=${open.lat},${open.lng}`" target="_blank" rel="noopener" class="ml-1 text-primary hover:underline">Map</a></dd>
                            <dt class="text-slate-500">Bookings, 30 days</dt>
                            <dd class="tabular-nums text-slate-900">{{ count(open.bookings_30d) }}<span v-if="open.last_booking_at" class="text-slate-500"> · last {{ when(open.last_booking_at) }}</span></dd>
                            <template v-if="open.licence_needed">
                                <dt class="flex items-center gap-1.5 text-slate-500"><BadgeCheck :size="14" /> Licence</dt>
                                <dd class="text-slate-900">{{ open.licence_until ? (open.licence_until.startsWith('9999') ? 'Approved, no end date' : `Approved until ${day(open.licence_until)} ${open.licence_until.slice(0, 4)}`) : 'Not approved yet' }}
                                    <RouterLink to="/admin/licences" class="ml-1 text-primary hover:underline">Licence checks</RouterLink></dd>
                            </template>
                            <dt class="text-slate-500">Added</dt>
                            <dd class="text-slate-900">{{ when(open.created_at) }}</dd>
                        </dl>

                        <div v-if="canManage" class="divide-y divide-slate-100 rounded-lg border border-slate-200">
                            <label v-for="[what, title, hint] in [['verified', 'Verified', 'A tick customers see next to the name'], ['featured', 'Featured', 'Shown first on the home page']]" :key="what"
                                class="flex cursor-pointer items-center justify-between gap-3 px-3 py-2.5">
                                <span><span class="block font-medium text-slate-900">{{ title }}</span><span class="text-xs text-slate-500">{{ hint }}</span></span>
                                <input type="checkbox" role="switch" class="peer sr-only" :checked="open[what]" :disabled="marking === what" @change="mark(what)" />
                                <span class="relative h-6 w-10 shrink-0 rounded-full bg-slate-200 transition peer-checked:bg-primary peer-focus-visible:ring-2 peer-focus-visible:ring-primary/40 after:absolute after:left-0.5 after:top-0.5 after:h-5 after:w-5 after:rounded-full after:bg-white after:shadow after:transition peer-checked:after:translate-x-4" aria-hidden="true" />
                            </label>
                        </div>

                        <div class="space-y-2">
                            <RouterLink v-if="canManage" :to="`/my-venues/${open.id}`" class="btn-solid w-full"><Settings2 :size="15" /> Manage this business</RouterLink>
                            <p v-if="canManage" class="text-xs text-slate-500">Opens the owner's own pages: setup, calendar, enquiries, bookings and more. Each change you make there is logged below.</p>
                            <RouterLink :to="{ path: '/admin/bookings', query: { court_id: String(open.id), when: 'all' } }" class="btn-line w-full">Bookings of this business</RouterLink>
                            <a :href="`/courts/${open.id}`" target="_blank" rel="noopener" class="btn-line w-full"><ExternalLink :size="15" /> Open the customer page</a>
                            <template v-if="canEdit">
                                <button v-if="open.status === 'pending_review'" class="btn-solid w-full" :disabled="busy" @click="review('approve')">
                                    <CheckCircle2 :size="15" /> Approve
                                </button>
                                <button v-if="['pending_review', 'approved'].includes(open.status)" class="btn-line w-full" :disabled="busy" @click="action = { kind: 'request_changes', note: '' }">
                                    <MessageSquareWarning :size="15" /> Ask for changes
                                </button>
                                <button v-if="!open.suspended" class="btn-line w-full text-rose-700 hover:bg-rose-50" :disabled="busy" @click="action = { kind: 'suspend', note: '' }">
                                    <EyeOff :size="15" /> Hide from customers
                                </button>
                                <button v-else class="btn-solid w-full" :disabled="busy" @click="review('restore')">
                                    <Eye :size="15" /> Show to customers again
                                </button>
                            </template>
                            <p v-else class="text-xs text-slate-500">You can look but not change businesses.</p>
                        </div>

                        <form v-if="action" class="space-y-2 rounded-lg border border-slate-200 p-3" @submit.prevent="confirmAction">
                            <label class="block text-sm font-medium text-slate-800" for="review-note">
                                {{ action.kind === 'suspend' ? 'Why are you hiding it? The owner sees this.' : 'What does the owner need to change?' }}
                            </label>
                            <textarea id="review-note" v-model="action.note" rows="3" maxlength="500"
                                class="w-full rounded-lg border border-slate-200 p-2 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20" />
                            <div class="flex justify-end gap-2">
                                <button type="button" class="btn-line" @click="action = null">Cancel</button>
                                <button type="submit" class="btn-solid" :class="action.kind === 'suspend' ? '!bg-rose-600 hover:!bg-rose-700' : ''" :disabled="busy">
                                    <Loader2 v-if="busy" :size="15" class="animate-spin" />
                                    {{ action.kind === 'suspend' ? 'Hide it' : 'Send to owner' }}
                                </button>
                            </div>
                        </form>

                        <div>
                            <h3 class="mb-2 flex items-center gap-1.5 font-semibold text-slate-900"><History :size="15" /> Admin changes</h3>
                            <p v-if="logLoading" class="text-slate-500">Loading…</p>
                            <p v-else-if="!log.length" class="text-slate-500">No admin has changed this business.</p>
                            <ol v-else class="space-y-3 border-l border-slate-200 pl-4">
                                <li v-for="l in log" :key="l.id" class="relative">
                                    <span class="absolute -left-[21px] top-1.5 h-2.5 w-2.5 rounded-full border-2 border-white bg-slate-400" />
                                    <p class="text-slate-900">{{ l.words }}</p>
                                    <p class="text-xs text-slate-500">{{ l.admin_name || `Admin #${l.admin_id}` }} · {{ when(l.created_at) }}</p>
                                    <p v-if="l.detail?.note || l.detail?.reason" class="mt-0.5 text-xs text-slate-600">“{{ l.detail.note || l.detail.reason }}”</p>
                                </li>
                            </ol>
                        </div>
                    </div>
                </aside>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.chip { @apply inline-flex h-8 items-center gap-1.5 whitespace-nowrap rounded-full border border-slate-200 bg-white px-3 text-sm font-medium text-slate-600 transition hover:border-slate-300 hover:text-slate-900; }
.chip-on { @apply border-slate-900 bg-slate-900 text-white hover:border-slate-900 hover:text-white; }
.chip-n { @apply rounded-full bg-black/5 px-1.5 text-xs tabular-nums; }
.chip-on .chip-n { @apply bg-white/20; }
.select { @apply h-9 min-w-0 flex-1 rounded-lg border border-slate-200 bg-white px-2.5 text-sm text-slate-700 outline-none focus:border-primary focus:ring-2 focus:ring-primary/20 md:flex-none; }
.pager { @apply rounded-md border border-slate-200 p-1.5 text-slate-600 hover:bg-slate-50 disabled:opacity-40; }
.btn-line { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-60; }
.btn-solid { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg bg-primary px-3 text-sm font-semibold text-white hover:bg-primary/90 disabled:opacity-60; }
</style>
