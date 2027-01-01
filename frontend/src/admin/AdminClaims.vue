<script setup>
// Ownership claims (docs/admin/DASHBOARD.md, PR 11): someone says a business on KoCourt is
// theirs and sends proof. Approving hands it to them; rejecting, with a reason the owner sees,
// frees the place for the right owner to claim.
import { ref, computed, watch, inject } from 'vue'
import { useRoute, useRouter, RouterLink } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { count, when } from './format'
import StatusBadge from './StatusBadge.vue'
import { noteError } from './people'
import { FileCheck2, Loader2, ExternalLink, Phone } from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const me = inject('adminMe', ref({ permissions: [] }))
const canDecide = computed(() => (me.value.permissions || []).includes('businesses'))

const TABS = [['pending', 'To check'], ['approved', 'Approved'], ['rejected', 'Rejected'], ['all', 'All']]
const status = computed(() => TABS.some(([k]) => k === route.query.status) ? route.query.status : 'pending')
const result = ref(null)
const loading = ref(false)
const load = async () => {
    loading.value = true
    try { result.value = (await axios.get('/admin/claims', { params: { status: status.value } })).data }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load claims') }
    finally { loading.value = false }
}
watch(status, load, { immediate: true })
const rows = computed(() => result.value?.claims || [])
const tone = (s) => s === 'pending' ? ['licence', 'To check'] : s === 'approved' ? ['live', 'Approved'] : ['suspended', 'Rejected']
const isImage = (url) => /\.(png|jpe?g|webp|gif)(\?|$)/i.test(url || '')

const rejecting = ref(null)
const reason = ref('')
const error = ref('')
const busy = ref(0)
const decide = async (c, decision) => {
    if (decision === 'reject') {
        const err = noteError(reason.value, 'rejecting it')
        if (err) { error.value = err; return }
    } else if (!window.confirm(`Give ${c.name} to ${c.owner_name}? They can then run it as its owner.`)) return
    busy.value = c.id
    error.value = ''
    try {
        const r = (await axios.post(`/admin/claims/${c.id}/${decision}`, { reason: reason.value.trim() })).data.claim
        toast.success(decision === 'approve' ? (r.live ? 'Approved. The business is live.' : 'Approved. It goes live when the owner starts taking bookings.') : 'Rejected. The owner sees your reason.')
        rejecting.value = null
        reason.value = ''
        load()
    } catch (e) {
        error.value = e.response?.data?.error || 'That did not work'
    } finally { busy.value = 0 }
}
</script>

<template>
    <div class="space-y-5">
        <div class="-mx-4 overflow-x-auto px-4 sm:mx-0 sm:px-0">
            <div class="flex w-max gap-2" role="tablist" aria-label="Status">
                <button v-for="[k, label] in TABS" :key="k" role="tab" :aria-selected="status === k" class="chip" :class="status === k ? 'chip-on' : ''"
                    @click="router.replace({ query: k === 'pending' ? {} : { status: k } })">
                    {{ label }}<span v-if="result && k !== 'all'" class="chip-n">{{ count(result.counts[k]) }}</span>
                </button>
            </div>
        </div>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <ul class="divide-y divide-slate-100" :class="loading ? 'opacity-60' : ''">
                <li v-for="c in rows" :key="c.id" class="grid gap-4 p-4 text-sm sm:grid-cols-[1fr_12rem]">
                    <div class="min-w-0 space-y-2">
                        <div class="flex flex-wrap items-start justify-between gap-2">
                            <div class="min-w-0">
                                <RouterLink :to="{ path: '/admin/businesses', query: { q: c.name, open: String(c.id) } }" class="font-semibold text-slate-900 hover:text-primary">{{ c.name }}</RouterLink>
                                <p class="text-xs text-slate-500">#{{ c.id }}<span v-if="c.location"> · {{ c.location }}</span></p>
                            </div>
                            <StatusBadge :status="tone(c.claim_status)[0]" :label="tone(c.claim_status)[1]" class="shrink-0" />
                        </div>
                        <p class="text-slate-700">Claimed by
                            <RouterLink :to="{ path: '/admin/users', query: { open: String(c.owner_id) } }" class="font-medium text-primary hover:underline">{{ c.owner_name }}</RouterLink>
                            <a :href="`tel:${c.owner_phone}`" class="ml-1 inline-flex items-center gap-1 tabular-nums text-slate-600 hover:text-primary"><Phone :size="12" />{{ c.owner_phone }}</a>
                            <span class="text-slate-500"> · {{ when(c.created_at) }}</span>
                        </p>
                        <p v-if="c.claim_status === 'rejected' && c.claim_rejection_reason" class="text-xs text-slate-600">Why: “{{ c.claim_rejection_reason }}”</p>

                        <template v-if="c.claim_status === 'pending' && canDecide">
                            <div v-if="rejecting !== c.id" class="flex flex-wrap gap-2 pt-1">
                                <button class="btn-solid" :disabled="busy === c.id" @click="decide(c, 'approve')"><Loader2 v-if="busy === c.id" :size="14" class="animate-spin" /> Approve</button>
                                <button class="btn-line text-rose-700 hover:bg-rose-50" @click="rejecting = c.id; reason = ''; error = ''">Reject</button>
                            </div>
                            <form v-else class="space-y-2 rounded-lg border border-slate-200 p-3" @submit.prevent="decide(c, 'reject')">
                                <label :for="`why-${c.id}`" class="block font-medium text-slate-800">Why reject it? The person who claimed it sees this.</label>
                                <textarea :id="`why-${c.id}`" v-model="reason" rows="2" maxlength="300" class="w-full rounded-lg border border-slate-200 p-2 outline-none focus:border-primary focus:ring-2 focus:ring-primary/20" />
                                <p v-if="error" class="text-rose-700" role="alert">{{ error }}</p>
                                <div class="flex justify-end gap-2">
                                    <button type="button" class="btn-line" @click="rejecting = null">Cancel</button>
                                    <button type="submit" class="btn-solid !bg-rose-600 hover:!bg-rose-700" :disabled="busy === c.id"><Loader2 v-if="busy === c.id" :size="14" class="animate-spin" /> Reject claim</button>
                                </div>
                            </form>
                        </template>
                    </div>
                    <div>
                        <p class="mb-1 text-xs font-medium text-slate-500">Proof</p>
                        <a v-if="c.claim_proof_url" :href="c.claim_proof_url" target="_blank" rel="noopener" class="block overflow-hidden rounded-lg border border-slate-200 hover:border-primary">
                            <img v-if="isImage(c.claim_proof_url)" :src="c.claim_proof_url" alt="Proof sent with the claim" class="h-28 w-full object-cover" loading="lazy" />
                            <span v-else class="flex h-12 items-center justify-center gap-1.5 text-primary"><ExternalLink :size="14" /> Open the file</span>
                        </a>
                        <p v-else class="text-xs text-slate-500">None sent. Call them before approving.</p>
                    </div>
                </li>
            </ul>
            <div v-if="result && !rows.length && !loading" class="flex flex-col items-center gap-2 px-6 py-14 text-center">
                <FileCheck2 :size="28" class="text-slate-300" />
                <p class="font-medium text-slate-700">{{ status === 'pending' ? 'No claims to check' : 'No claims here' }}</p>
                <p class="text-sm text-slate-500">When someone says a business on KoCourt is theirs, it shows up here.</p>
            </div>
            <div v-if="!result" class="space-y-3 p-4"><div v-for="i in 3" :key="i" class="h-20 animate-pulse rounded-lg bg-slate-50" /></div>
        </section>
        <p v-if="!canDecide" class="text-xs text-slate-500">You can look but not decide. A full admin can give you the businesses permission.</p>
    </div>
</template>

<style scoped>
.chip { @apply inline-flex h-8 items-center gap-1.5 whitespace-nowrap rounded-full border border-slate-200 bg-white px-3 text-sm font-medium text-slate-600 transition hover:border-slate-300 hover:text-slate-900; }
.chip-on { @apply border-slate-900 bg-slate-900 text-white hover:border-slate-900 hover:text-white; }
.chip-n { @apply rounded-full bg-black/5 px-1.5 text-xs tabular-nums; }
.chip-on .chip-n { @apply bg-white/20; }
.btn-line { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-60; }
.btn-solid { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg bg-primary px-3 text-sm font-semibold text-white hover:bg-primary/90 disabled:opacity-60; }
</style>
