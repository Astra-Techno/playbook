<script setup>
// Reports people sent from chat (docs/admin/DASHBOARD.md, PR 10). Each one is closed with a
// note: no action, or block the reported account (signed out everywhere, no new sign-in).
import { ref, computed, watch, inject } from 'vue'
import { useRoute, useRouter, RouterLink } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { count, when } from './format'
import StatusBadge from './StatusBadge.vue'
import { noteError, reportReason, reportState } from './people'
import { Flag, Loader2 } from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const me = inject('adminMe', ref({ permissions: [] }))
const canAct = computed(() => (me.value.permissions || []).includes('users'))

const status = computed(() => ['open', 'closed', 'all'].includes(route.query.status) ? route.query.status : 'open')
const result = ref(null)
const loading = ref(false)
const load = async () => {
    loading.value = true
    try { result.value = (await axios.get('/admin/reports', { params: { status: status.value } })).data }
    catch (e) { toast.error(e.response?.data?.error || 'Could not load reports') }
    finally { loading.value = false }
}
watch(status, load, { immediate: true })
const rows = computed(() => result.value?.reports || [])

const form = ref(null) // { id, outcome, note }
const error = ref('')
const busy = ref(false)
const start = (r, outcome) => { form.value = { id: r.id, outcome, note: '' }; error.value = '' }
const send = async () => {
    const err = noteError(form.value.note, form.value.outcome === 'block' ? 'blocking it' : 'closing it')
    if (err) { error.value = err; return }
    busy.value = true
    error.value = ''
    try {
        await axios.post(`/admin/reports/${form.value.id}/close`, { outcome: form.value.outcome, note: form.value.note.trim() })
        toast.success(form.value.outcome === 'block' ? 'Closed, and the account is blocked.' : 'Closed with no action.')
        form.value = null
        load()
    } catch (e) {
        error.value = e.response?.data?.error || 'That did not work'
    } finally { busy.value = false }
}
</script>

<template>
    <div class="space-y-5">
        <div class="flex gap-2" role="tablist" aria-label="Status">
            <button v-for="[k, label] in [['open', 'Open'], ['closed', 'Closed'], ['all', 'All']]" :key="k" role="tab" :aria-selected="status === k" class="chip" :class="status === k ? 'chip-on' : ''"
                @click="router.replace({ query: k === 'open' ? {} : { status: k } })">
                {{ label }}<span v-if="result && k !== 'all'" class="chip-n">{{ count(result.counts[k]) }}</span>
            </button>
        </div>

        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <ul class="divide-y divide-slate-100" :class="loading ? 'opacity-60' : ''">
                <li v-for="r in rows" :key="r.id" class="space-y-2 p-4 text-sm">
                    <div class="flex flex-wrap items-start justify-between gap-2">
                        <div class="min-w-0">
                            <p class="font-semibold text-slate-900">{{ reportReason(r.reason) }}</p>
                            <p class="text-slate-700">
                                <RouterLink :to="{ path: '/admin/users', query: { open: String(r.reporter_id) } }" class="text-primary hover:underline">{{ r.reporter_name }}</RouterLink>
                                reported
                                <RouterLink :to="{ path: '/admin/users', query: { open: String(r.reported_id) } }" class="font-medium text-primary hover:underline">{{ r.reported_name }}</RouterLink>
                                <span v-if="r.reported_blocked" class="ml-1 text-xs font-medium text-rose-700">(blocked)</span>
                            </p>
                            <p class="text-xs text-slate-500">{{ when(r.created_at) }} · report #{{ r.id }}<span v-if="r.group_id"> · chat #{{ r.group_id }}</span></p>
                        </div>
                        <StatusBadge :status="reportState(r.status)[0]" :label="reportState(r.status)[1]" class="shrink-0" />
                    </div>
                    <p v-if="r.details" class="whitespace-pre-line rounded-md bg-slate-50 p-2.5 text-slate-700">“{{ r.details }}”</p>
                    <p v-if="r.status !== 'open' && r.handled_note" class="text-xs text-slate-600">Closed by {{ r.handled_by_name || 'an admin' }} {{ when(r.handled_at) }}: “{{ r.handled_note }}”</p>

                    <template v-if="r.status === 'open' && canAct">
                        <div v-if="form?.id !== r.id" class="flex flex-wrap gap-2">
                            <button class="btn-line" @click="start(r, 'dismiss')">Close, no action</button>
                            <button v-if="!r.reported_blocked" class="btn-line text-rose-700 hover:bg-rose-50" @click="start(r, 'block')">Block {{ r.reported_name }}</button>
                        </div>
                        <form v-else class="space-y-2 rounded-lg border border-slate-200 p-3" @submit.prevent="send">
                            <label :for="`note-${r.id}`" class="block font-medium text-slate-800">{{ form.outcome === 'block' ? `Why block ${r.reported_name}? This goes in the admin log.` : 'What did you find?' }}</label>
                            <textarea :id="`note-${r.id}`" v-model="form.note" rows="2" maxlength="300" class="w-full rounded-lg border border-slate-200 p-2 outline-none focus:border-primary focus:ring-2 focus:ring-primary/20" />
                            <p v-if="error" class="text-rose-700" role="alert">{{ error }}</p>
                            <div class="flex justify-end gap-2">
                                <button type="button" class="btn-line" @click="form = null">Cancel</button>
                                <button type="submit" class="btn-solid" :class="form.outcome === 'block' ? '!bg-rose-600 hover:!bg-rose-700' : ''" :disabled="busy">
                                    <Loader2 v-if="busy" :size="14" class="animate-spin" /> {{ form.outcome === 'block' ? 'Block and close' : 'Close report' }}
                                </button>
                            </div>
                        </form>
                    </template>
                </li>
            </ul>
            <div v-if="result && !rows.length && !loading" class="flex flex-col items-center gap-2 px-6 py-14 text-center">
                <Flag :size="28" class="text-slate-300" />
                <p class="font-medium text-slate-700">{{ status === 'open' ? 'No open reports' : 'No reports here' }}</p>
                <p class="text-sm text-slate-500">People report others from chat. They show up here.</p>
            </div>
            <div v-if="!result" class="space-y-3 p-4"><div v-for="i in 4" :key="i" class="h-16 animate-pulse rounded-lg bg-slate-50" /></div>
        </section>
        <p v-if="!canAct" class="text-xs text-slate-500">You can look but not close reports. A full admin can give you the users permission.</p>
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
