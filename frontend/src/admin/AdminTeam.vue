<script setup>
// Reservd's admin team (docs/admin/DASHBOARD.md, PR 10): full admins and admin staff, and what
// each staff member may do. Full admins add someone by their phone number, change what they
// may do, or take their access away. Nobody changes their own access.
import { ref, computed, watch, inject } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { useAuthStore } from '../stores/auth'
import { when } from './format'
import StatusBadge from './StatusBadge.vue'
import { accountState, accessBody } from './people'
import { UserPlus, Loader2, Search, ShieldCheck } from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const auth = useAuthStore()
const me = inject('adminMe', ref({ permissions: [] }))
const canEdit = computed(() => (me.value.permissions || []).includes('staff'))

const data = ref(null)
const load = async () => {
    try { data.value = (await axios.get('/admin/team')).data } catch (e) { toast.error(e.response?.data?.error || 'Could not load the team') }
}
load()
// The ticks: what staff can be given. 'view' comes with any of them; adding staff is for full admins.
const choices = computed(() => (data.value?.permissions || []).filter(p => p.key !== 'view'))

const editing = ref(null) // { user, role, ticked[] }
const error = ref('')
const busy = ref(false)
const edit = (u) => {
    error.value = ''
    editing.value = { user: u, role: u.role === 'user' ? 'admin_staff' : u.role, ticked: (u.permissions || []).filter(p => p !== 'view' && p !== 'staff') }
}
const phone = ref('')
const finding = ref(false)
const find = async () => {
    error.value = ''
    finding.value = true
    try {
        const u = (await axios.get('/admin/team/find', { params: { phone: phone.value } })).data.user
        if (!u) error.value = 'No Reservd account has that number. They need to sign in once first.'
        else edit(u)
    } catch (e) { error.value = e.response?.data?.error || 'Could not look it up' }
    finally { finding.value = false }
}
watch(() => route.query.add, async (id) => {
    if (!id) return
    try { edit((await axios.get(`/admin/people/${id}`)).data.user) } catch { /* not found: nothing to edit */ }
}, { immediate: true })

const save = async (role) => {
    const check = accessBody(role ?? editing.value.role, editing.value.ticked)
    if (!check.ok) { error.value = check.error; return }
    const u = editing.value.user
    const words = check.body.role === 'user' ? `Take away all admin access from ${u.name}?` : check.body.role === 'admin' ? `Make ${u.name} a full admin? Full admins can do everything, adding and removing admins included.` : `Save what ${u.name} may do?`
    if (!window.confirm(words)) return
    busy.value = true
    error.value = ''
    try {
        await axios.post(`/admin/people/${u.id}/access`, check.body)
        toast.success(check.body.role === 'user' ? 'Admin access taken away.' : 'Saved. It applies from their next page.')
        editing.value = null
        phone.value = ''
        if (route.query.add) router.replace({ query: {} })
        load()
    } catch (e) {
        error.value = e.response?.data?.error || 'That did not work'
    } finally { busy.value = false }
}
const label = (key) => data.value?.permissions.find(p => p.key === key)?.words || key
</script>

<template>
    <div class="grid gap-5 lg:grid-cols-[1fr_24rem]">
        <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
            <header class="flex items-center gap-2 border-b border-slate-100 p-4"><ShieldCheck :size="18" class="text-slate-500" /><h2 class="font-semibold text-slate-900">Who can use this dashboard</h2></header>
            <ul class="divide-y divide-slate-100 text-sm">
                <li v-for="u in data?.team || []" :key="u.id" class="flex flex-wrap items-start gap-3 p-4">
                    <div class="min-w-0 flex-1">
                        <p class="font-medium text-slate-900">{{ u.name }} <span v-if="String(u.id) === String(auth.user?.id)" class="text-xs font-normal text-slate-500">(you)</span></p>
                        <p class="text-xs tabular-nums text-slate-500">{{ u.phone }}</p>
                        <p v-if="u.role === 'admin_staff'" class="mt-1 text-xs text-slate-600">{{ u.permissions.filter(p => p !== 'view').map(label).join(' · ') || 'Can look, nothing more' }}</p>
                        <p v-else class="mt-1 text-xs text-slate-600">Everything, adding and removing admins included</p>
                    </div>
                    <StatusBadge :status="accountState(u)[0]" :label="accountState(u)[1]" class="shrink-0" />
                    <button v-if="canEdit && String(u.id) !== String(auth.user?.id)" class="btn-line !h-8 shrink-0" @click="edit(u)">Change</button>
                </li>
            </ul>
            <div v-if="!data" class="space-y-3 p-4"><div v-for="i in 3" :key="i" class="h-12 animate-pulse rounded-lg bg-slate-50" /></div>
        </section>

        <section v-if="canEdit" class="h-max space-y-4 rounded-xl border border-slate-200 bg-white p-4 text-sm shadow-sm">
            <template v-if="!editing">
                <h2 class="flex items-center gap-2 font-semibold text-slate-900"><UserPlus :size="17" /> Add someone</h2>
                <p class="text-slate-600">They need a Reservd account: ask them to sign in once with their phone.</p>
                <form class="flex gap-2" @submit.prevent="find">
                    <label for="team-phone" class="sr-only">Phone number</label>
                    <input id="team-phone" v-model="phone" inputmode="tel" placeholder="10-digit phone" class="field" />
                    <button type="submit" class="btn-solid shrink-0" :disabled="finding"><Loader2 v-if="finding" :size="14" class="animate-spin" /><Search v-else :size="14" /> Find</button>
                </form>
                <p v-if="error" class="text-rose-700" role="alert">{{ error }}</p>
            </template>
            <form v-else class="space-y-3" @submit.prevent="save()">
                <div>
                    <p class="text-xs text-slate-500">{{ editing.user.role === 'user' ? 'Give admin access to' : 'Change access for' }}</p>
                    <p class="font-semibold text-slate-900">{{ editing.user.name }} <span class="font-normal tabular-nums text-slate-500">· {{ editing.user.phone }}</span></p>
                </div>
                <fieldset class="space-y-2">
                    <legend class="mb-1 font-medium text-slate-800">Access</legend>
                    <label class="flex items-start gap-2"><input v-model="editing.role" type="radio" value="admin_staff" class="mt-0.5" /> <span><span class="font-medium">Admin staff</span><span class="block text-xs text-slate-500">Can look at everything, and do what you tick below</span></span></label>
                    <label class="flex items-start gap-2"><input v-model="editing.role" type="radio" value="admin" class="mt-0.5" /> <span><span class="font-medium">Full admin</span><span class="block text-xs text-slate-500">Everything, adding and removing admins included</span></span></label>
                </fieldset>
                <fieldset v-if="editing.role === 'admin_staff'" class="space-y-2 rounded-lg bg-slate-50 p-3">
                    <legend class="sr-only">What they may do</legend>
                    <label v-for="p in choices" :key="p.key" class="flex items-start gap-2"><input v-model="editing.ticked" type="checkbox" :value="p.key" class="mt-0.5" /> <span>{{ p.words }}</span></label>
                </fieldset>
                <p v-if="error" class="text-rose-700" role="alert">{{ error }}</p>
                <div class="flex flex-wrap justify-end gap-2">
                    <button v-if="editing.user.role !== 'user'" type="button" class="btn-line mr-auto text-rose-700 hover:bg-rose-50" :disabled="busy" @click="save('user')">Take away access</button>
                    <button type="button" class="btn-line" @click="editing = null; error = ''">Cancel</button>
                    <button type="submit" class="btn-solid" :disabled="busy"><Loader2 v-if="busy" :size="14" class="animate-spin" /> Save</button>
                </div>
                <p class="text-xs text-slate-500">Every change here goes in the admin log. On Reservd since {{ when(editing.user.created_at).split(',')[0] }}.</p>
            </form>
        </section>
        <p v-else class="text-xs text-slate-500">Only full admins can change who has access.</p>
    </div>
</template>

<style scoped>
.field { @apply h-9 w-full min-w-0 rounded-lg border border-slate-200 bg-white px-2.5 text-sm outline-none focus:border-primary focus:ring-2 focus:ring-primary/20; }
.btn-line { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-60; }
.btn-solid { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg bg-primary px-3 text-sm font-semibold text-white hover:bg-primary/90 disabled:opacity-60; }
</style>
