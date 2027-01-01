<script setup>
// Changes to listed businesses (name, location, photos, description, phone) wait here for the
// Reservd team. Approve puts them live; reject keeps the old details and tells the business why.
import { ref, onMounted } from 'vue'
import axios from 'axios'
import { Check, X, Loader2, ImageIcon, ExternalLink } from 'lucide-vue-next'
import { useToastStore } from '../stores/toast'

const emit = defineEmits(['counts'])
const toast = useToastStore()
const status = ref('pending')
const rows = ref([])
const loading = ref(true)
const busy = ref(0)
const rejecting = ref(0)
const note = ref('')

const NAMES = { name: 'Name', location: 'Location', lat: 'Latitude', lng: 'Longitude', landmark: 'Landmark', image_url: 'Cover photo', description: 'Description', contact_phone: 'Phone number', gst_registered: 'GST registered', gstin: 'GSTIN' }
const shown = (v) => (v === null || v === undefined || v === '') ? '(empty)' : v === true ? 'Yes' : v === false ? 'No' : String(v)
const when = (s) => s ? new Date(s.replace(' ', 'T')).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }) : ''

async function load() {
    loading.value = true
    try { rows.value = (await axios.get('/admin/change-requests', { params: { status: status.value } })).data.requests || [] }
    catch { toast.error('Could not load the changes') }
    finally { loading.value = false }
}

async function review(r, action) {
    if (action === 'reject' && !note.value.trim()) { toast.error('Say why, so the business can fix it'); return }
    busy.value = r.id
    try {
        const res = await axios.post(`/admin/change-requests/${r.id}/review`, { action, note: action === 'reject' ? note.value.trim() : '' })
        toast.success(res.data.message)
        rows.value = rows.value.filter(x => x.id !== r.id)
        rejecting.value = 0
        note.value = ''
        emit('counts')
    } catch (e) { toast.error(e.response?.data?.message || 'Could not save') }
    finally { busy.value = 0 }
}

// The official taxpayer search asks for a captcha, so a person checks: copy the GSTIN, open the page.
const GST_SEARCH = 'https://services.gst.gov.in/services/searchtp'
async function checkGst(gstin) {
    try { await navigator.clipboard.writeText(gstin); toast.success('GSTIN copied. Paste it on the GST portal.') } catch { /* the page still opens */ }
    window.open(GST_SEARCH, '_blank', 'noopener')
}

function pick(s) { status.value = s; load() }
onMounted(load)
</script>

<template>
    <div class="mx-auto max-w-3xl">
        <p class="mb-4 text-sm text-slate-500">Once a business is listed, changes to its name, location, photos, description, phone number and GST wait here. Customers see the old details until you approve. Prices and hours change straight away.</p>
        <div class="mb-4 flex gap-2">
            <button v-for="s in ['pending', 'approved', 'rejected']" :key="s" type="button" @click="pick(s)"
                class="rounded-full px-3.5 py-1.5 text-sm font-semibold capitalize"
                :class="status === s ? 'bg-primary text-white' : 'bg-white text-slate-600 ring-1 ring-slate-200'">{{ s === 'pending' ? 'Waiting' : s }}</button>
        </div>

        <div v-if="loading" class="rounded-xl border border-slate-200 bg-white p-8 text-center text-slate-400"><Loader2 class="mx-auto animate-spin" :size="20" /></div>
        <p v-else-if="!rows.length" class="rounded-xl border border-slate-200 bg-white p-8 text-center text-sm text-slate-500">{{ status === 'pending' ? 'Nothing waiting. All caught up.' : 'None yet.' }}</p>

        <div v-else class="space-y-4">
            <article v-for="r in rows" :key="r.id" class="rounded-xl border border-slate-200 bg-white p-4 shadow-sm sm:p-5">
                <header class="flex flex-wrap items-baseline justify-between gap-2">
                    <div>
                        <RouterLink :to="{ path: '/admin/businesses', query: { q: r.court_name } }" class="text-base font-bold text-slate-900 hover:underline">{{ r.court_name }}</RouterLink>
                        <p class="text-xs text-slate-500">{{ r.category }} · {{ r.court_location }}<template v-if="r.owner_name"> · {{ r.owner_name }} {{ r.owner_phone }}</template></p>
                    </div>
                    <span class="text-xs text-slate-400">{{ when(r.decided_at || r.created_at) }}</span>
                </header>

                <table v-if="Object.keys(r.changes).length" class="mt-3 w-full text-sm">
                    <thead><tr class="text-left text-xs uppercase tracking-wide text-slate-400"><th class="w-32 py-1 font-semibold">Field</th><th class="py-1 font-semibold">Now</th><th class="py-1 font-semibold">Asked for</th></tr></thead>
                    <tbody>
                        <tr v-for="(v, k) in r.changes" :key="k" class="border-t border-slate-100 align-top">
                            <td class="py-2 pr-3 font-semibold text-slate-600">{{ NAMES[k] || k }}</td>
                            <td class="py-2 pr-3 text-slate-500">
                                <img v-if="k === 'image_url' && r.before[k]" :src="r.before[k]" class="h-16 w-24 rounded-lg object-cover" alt="" />
                                <span v-else class="whitespace-pre-line line-through decoration-slate-300">{{ shown(r.before[k]) }}</span>
                            </td>
                            <td class="py-2 text-slate-900">
                                <img v-if="k === 'image_url' && v" :src="v" class="h-16 w-24 rounded-lg object-cover" alt="" />
                                <span v-else class="whitespace-pre-line font-medium">{{ shown(v) }}</span>
                                <button v-if="k === 'gstin' && v" type="button" @click="checkGst(v)"
                                    class="mt-1.5 flex items-center gap-1 rounded-lg px-2 py-1 text-xs font-semibold text-primary ring-1 ring-slate-200 hover:bg-slate-50">
                                    <ExternalLink :size="13" /> Check on GST portal
                                </button>
                                <p v-if="k === 'gstin' && v" class="mt-1 text-[11px] text-slate-400">Check the legal name matches the business and the status is Active.</p>
                            </td>
                        </tr>
                    </tbody>
                </table>

                <div v-if="r.photos.length" class="mt-3">
                    <p class="mb-1.5 flex items-center gap-1 text-xs font-semibold uppercase tracking-wide text-slate-400"><ImageIcon :size="13" /> New gallery photos</p>
                    <div class="flex flex-wrap gap-2">
                        <a v-for="p in r.photos" :key="p.id" :href="p.url" target="_blank" rel="noopener"><img :src="p.url" class="h-20 w-20 rounded-lg object-cover ring-1 ring-slate-200" alt="" /></a>
                    </div>
                </div>

                <p v-if="r.status === 'rejected' && r.note" class="mt-3 rounded-lg bg-rose-50 p-2.5 text-sm text-rose-800">Rejected: {{ r.note }}</p>

                <footer v-if="r.status === 'pending'" class="mt-4">
                    <div v-if="rejecting === r.id" class="space-y-2">
                        <input v-model="note" class="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm" maxlength="255" placeholder="Why? The business sees this, e.g. Use your shop's real name" />
                        <div class="flex gap-2">
                            <button type="button" :disabled="busy === r.id" @click="review(r, 'reject')" class="inline-flex items-center gap-1.5 rounded-lg bg-rose-600 px-3.5 py-2 text-sm font-semibold text-white disabled:opacity-50"><X :size="15" /> Reject</button>
                            <button type="button" @click="rejecting = 0; note = ''" class="rounded-lg px-3.5 py-2 text-sm font-semibold text-slate-600">Cancel</button>
                        </div>
                    </div>
                    <div v-else class="flex gap-2">
                        <button type="button" :disabled="busy === r.id" @click="review(r, 'approve')" class="inline-flex items-center gap-1.5 rounded-lg bg-emerald-700 px-3.5 py-2 text-sm font-semibold text-white disabled:opacity-50">
                            <Loader2 v-if="busy === r.id" :size="15" class="animate-spin" /><Check v-else :size="15" /> Approve
                        </button>
                        <button type="button" @click="rejecting = r.id; note = ''" class="rounded-lg px-3.5 py-2 text-sm font-semibold text-rose-700 ring-1 ring-rose-200">Reject…</button>
                    </div>
                </footer>
            </article>
        </div>
    </div>
</template>
