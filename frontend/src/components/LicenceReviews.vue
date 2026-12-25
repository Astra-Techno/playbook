<script setup>
// Licence checks (docs/services/LICENCES.md): electricians, pest control and health care stay
// hidden from customers until an admin approves their licence here.
import { ref, onMounted, onBeforeUnmount } from 'vue'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { CheckCircle2, XCircle, Clock, Loader2, FileImage, Phone, Undo2 } from 'lucide-vue-next'

const emit = defineEmits(['count'])
const toast = useToastStore()

const tabs = [
    { key: 'pending', label: 'Waiting' },
    { key: 'approved', label: 'Approved' },
    { key: 'rejected', label: 'Rejected' },
    { key: 'revoked', label: 'Taken back' },
]
const status = ref('pending')
const items = ref([])
const loading = ref(false)
const busyId = ref(null)
// Certificates are private: fetched with the admin's token, shown from a local object URL.
const files = ref({})
const reasonModal = ref({ show: false, item: null, action: 'reject', reason: '' })
const endDate = ref({})

const load = async () => {
    loading.value = true
    try {
        const res = await axios.get('/admin/licences', { params: { status: status.value } })
        items.value = res.data.licences || []
        if (status.value === 'pending') emit('count', items.value.length)
    } catch (err) {
        items.value = []
        toast.error(err.response?.data?.message || 'Could not load licences')
    } finally { loading.value = false }
}

const show = async (tab) => { status.value = tab; await load() }

const openFile = async (item) => {
    if (files.value[item.id]) return
    try {
        const res = await axios.get(`/licences/${item.id}/file`, { responseType: 'blob' })
        files.value = { ...files.value, [item.id]: { url: URL.createObjectURL(res.data), pdf: item.file_type === 'application/pdf' } }
    } catch { toast.error('Could not open the certificate') }
}

const review = async (item, action, extra = {}) => {
    busyId.value = item.id
    try {
        const res = await axios.post(`/admin/licences/${item.id}/review`, { action, ...extra })
        toast.success(res.data.message || 'Saved')
        reasonModal.value.show = false
        await load()
    } catch (err) {
        toast.error(err.response?.data?.message || 'Could not save')
    } finally { busyId.value = null }
}

const approve = (item) => {
    const d = endDate.value[item.id]
    review(item, 'approve', d ? { valid_until: d } : {})
}

const askReason = (item, action) => { reasonModal.value = { show: true, item, action, reason: '' } }
const submitReason = () => {
    const { item, action, reason } = reasonModal.value
    if (!reason.trim()) { toast.error('Say what is wrong, so the business can fix it'); return }
    review(item, action, { reason: reason.trim() })
}

const day = (s) => s ? new Date(s.replace(' ', 'T')).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }) : ''

onMounted(load)
onBeforeUnmount(() => Object.values(files.value).forEach(f => URL.revokeObjectURL(f.url)))
</script>

<template>
    <div class="px-4 pt-3 pb-10 space-y-3">
        <div class="flex gap-2 overflow-x-auto pb-1">
            <button v-for="t in tabs" :key="t.key" @click="show(t.key)"
                class="px-3 py-1.5 rounded-full text-xs font-bold whitespace-nowrap"
                :class="status === t.key ? 'bg-primary text-white' : 'bg-gray-100 text-on-surface-variant'">
                {{ t.label }}
            </button>
        </div>

        <p v-if="status === 'pending'" class="text-[11px] text-outline">
            Check that the name matches the business, the number has the right form for that body, it is in date, and the photo is clear.
            Look the number up on the council's public register where there is one.
        </p>

        <div v-if="loading" class="space-y-3">
            <div v-for="i in 2" :key="i" class="bg-white rounded-2xl p-4 animate-pulse ring-1 ring-slate-100 h-40"></div>
        </div>
        <div v-else-if="!items.length" class="text-center py-16 text-outline text-sm">
            {{ status === 'pending' ? 'Nothing waiting' : 'None yet' }}
        </div>

        <template v-else>
        <div v-for="l in items" :key="l.id" class="bg-white rounded-2xl ring-1 ring-slate-100 shadow-sm overflow-hidden">
            <div class="px-4 py-2 flex items-center gap-2 text-xs font-bold"
                :class="l.status === 'pending' ? 'bg-amber-50 text-ending' : l.status === 'approved' ? 'bg-emerald-50 text-free' : 'bg-red-50 text-due'">
                <Clock v-if="l.status === 'pending'" :size="12" />
                <CheckCircle2 v-else-if="l.status === 'approved'" :size="12" />
                <XCircle v-else :size="12" />
                {{ l.kind }} · {{ l.doc }}
                <span class="ml-auto font-normal text-[10px] opacity-70">Sent {{ day(l.sent_at) }}</span>
            </div>

            <div class="p-4 space-y-3">
                <div>
                    <p class="font-extrabold text-on-surface text-sm">{{ l.place.name }}</p>
                    <p class="text-xs text-outline mt-0.5">{{ l.place.location }}</p>
                    <p v-if="!l.current_kind" class="text-xs text-due font-semibold mt-1">The business changed its kind since sending this.</p>
                </div>

                <dl class="grid grid-cols-[auto,1fr] gap-x-3 gap-y-1 text-xs">
                    <dt class="text-outline">Number</dt><dd class="font-bold text-on-surface">{{ l.number }}</dd>
                    <dt class="text-outline">Name on it</dt><dd class="text-on-surface">{{ l.holder_name }}</dd>
                    <dt class="text-outline">Issued by</dt><dd class="text-on-surface">{{ l.issued_by }}</dd>
                    <dt class="text-outline">Valid until</dt><dd class="text-on-surface">{{ l.valid_until ? day(l.valid_until) : 'No end date' }}</dd>
                    <dt class="text-outline">Owner</dt>
                    <dd class="text-on-surface flex items-center gap-1">
                        {{ l.owner.name }}
                        <a v-if="l.owner.phone" :href="`tel:${l.owner.phone}`" class="text-primary inline-flex items-center gap-0.5"><Phone :size="11" />{{ l.owner.phone }}</a>
                    </dd>
                </dl>

                <div>
                    <button v-if="!files[l.id]" @click="openFile(l)"
                        class="w-full py-2.5 rounded-xl text-sm font-bold bg-gray-100 text-on-surface flex items-center justify-center gap-1.5">
                        <FileImage :size="14" />View certificate
                    </button>
                    <template v-else>
                        <a v-if="files[l.id].pdf" :href="files[l.id].url" target="_blank" rel="noopener" class="text-sm font-bold text-primary">Open the PDF ↗</a>
                        <a v-else :href="files[l.id].url" target="_blank" rel="noopener" class="block rounded-xl overflow-hidden ring-1 ring-slate-200">
                            <img :src="files[l.id].url" alt="Certificate" class="w-full max-h-96 object-contain bg-gray-50" />
                        </a>
                    </template>
                </div>

                <div v-if="l.reason" class="bg-red-50 rounded-xl px-3 py-2 text-xs text-due">
                    <span class="font-bold">Reason:</span> {{ l.reason }}
                </div>

                <template v-if="l.status === 'pending'">
                    <label class="block text-[11px] text-outline">
                        Correct the end date (optional)
                        <input v-model="endDate[l.id]" type="date" class="mt-1 w-full ring-1 ring-slate-200 rounded-xl px-3 py-2 text-sm" />
                    </label>
                    <div class="flex gap-2">
                        <button @click="askReason(l, 'reject')" :disabled="busyId === l.id"
                            class="flex-1 py-2.5 rounded-xl text-sm font-bold bg-red-50 text-due flex items-center justify-center gap-1.5 disabled:opacity-50">
                            <XCircle :size="13" />Reject
                        </button>
                        <button @click="approve(l)" :disabled="busyId === l.id || !l.current_kind"
                            class="flex-1 py-2.5 rounded-xl text-sm font-bold bg-emerald-500 text-white flex items-center justify-center gap-1.5 disabled:opacity-50">
                            <Loader2 v-if="busyId === l.id" :size="13" class="animate-spin" />
                            <CheckCircle2 v-else :size="13" />Approve
                        </button>
                    </div>
                </template>
                <button v-else-if="l.status === 'approved'" @click="askReason(l, 'revoke')" :disabled="busyId === l.id"
                    class="w-full py-2.5 rounded-xl text-sm font-bold bg-red-50 text-due flex items-center justify-center gap-1.5 disabled:opacity-50">
                    <Undo2 :size="13" />Take back (hides the business)
                </button>
            </div>
        </div>
        </template>

        <div v-if="reasonModal.show" class="fixed inset-0 bg-black/50 z-50 flex items-end" @click.self="reasonModal.show = false">
            <div class="bg-white w-full rounded-t-3xl px-5 pt-5 pb-10 space-y-4">
                <h3 class="text-base font-extrabold text-on-surface">{{ reasonModal.action === 'reject' ? 'Reject this licence' : 'Take back the approval' }}</h3>
                <p class="text-sm text-on-surface-variant">
                    {{ reasonModal.action === 'reject'
                        ? 'The business reads this and can send it again.'
                        : 'The business is hidden from customers at once, and reads this.' }}
                </p>
                <textarea v-model="reasonModal.reason" rows="3" maxlength="300"
                    placeholder="e.g. The photo is blurred, or the name does not match the business."
                    class="w-full ring-1 ring-slate-200 rounded-xl px-4 py-3 text-sm focus:outline-none resize-none"></textarea>
                <div class="flex gap-2">
                    <button @click="reasonModal.show = false" class="flex-1 py-3 rounded-2xl text-sm font-bold bg-gray-100 text-on-surface-variant">Cancel</button>
                    <button @click="submitReason" :disabled="busyId !== null"
                        class="flex-1 py-3 rounded-2xl text-sm font-bold bg-red-500 text-white disabled:opacity-50">
                        {{ reasonModal.action === 'reject' ? 'Reject' : 'Take back' }}
                    </button>
                </div>
            </div>
        </div>
    </div>
</template>
