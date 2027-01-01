<script setup>
import { t } from '../../i18n'
// The licence check (/my-venues/:id/licence): electricians, pest control and health care send
// their licence or registration with a photo or PDF; Reservd checks it before customers can
// find them. Same as the Partner app's licence screen (GET/POST /places/:id/licence).
import { computed, onMounted, reactive, ref } from 'vue'
import { useRoute } from 'vue-router'
import axios from 'axios'
import { ShieldCheck, ShieldAlert, Clock, Upload } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import { licenceTitle, licenceLine, licenceFormFirst, licenceBody, untilWords } from '../../utils/business'

const MAX_BYTES = 5 * 1024 * 1024
const route = useRoute()
const toast = useToastStore()
const id = computed(() => route.params.id)
const lic = ref(null)
const failed = ref('')
const busy = ref(false)
const showForm = ref(false)
const file = ref(null)
const placeName = ref('')
const f = reactive({ number: '', holderName: '', issuedBy: '', validUntil: '', noEndDate: false })

async function load() {
    failed.value = ''
    try {
        const d = (await axios.get(`/places/${id.value}/licence`)).data
        lic.value = d.licence || d
        showForm.value = licenceFormFirst(lic.value)
        if (!f.issuedBy && lic.value?.doc?.issued_by) f.issuedBy = lic.value.doc.issued_by
    } catch (e) { failed.value = e.response?.status === 403 ? 'Only the owner can send the licence.' : 'Could not load the licence.' }
}
onMounted(() => {
    load()
    axios.get(`/courts/${id.value}`).then(r => { placeName.value = (r.data.court ?? r.data)?.name || '' }).catch(() => {})
})

const icon = computed(() => ({ approved: ShieldCheck, pending: Clock }[lic.value?.state] || ShieldAlert))
const tone = computed(() => ({ approved: 'bg-secondary/10 text-secondary', pending: 'bg-amber-50 text-amber-900' }[lic.value?.state] || 'bg-error/10 text-error'))

function pick(e) {
    const chosen = e.target.files?.[0] || null
    if (chosen && chosen.size > MAX_BYTES) { toast.error('The file is over 5 MB. Take a smaller photo, or send a PDF.'); e.target.value = ''; file.value = null; return }
    file.value = chosen
}

async function send() {
    const r = licenceBody({ ...f, hasPhoto: !!file.value })
    if (r.error) { toast.error(r.error); return }
    const form = new FormData()
    for (const [k, v] of Object.entries(r.body)) form.append(k, v)
    form.append('file', file.value)
    busy.value = true
    try {
        const res = await axios.post(`/places/${id.value}/licence`, form)
        toast.success(res.data?.message || 'Sent. Reservd checks it within two working days.')
        file.value = null
        await load()
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || 'Could not send the licence.')
    } finally { busy.value = false }
}
const today = new Date().toISOString().slice(0, 10)
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="placeName">{{ placeName }}</span></Teleport>
        <div v-if="failed" class="rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ failed }}</p>
            <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="!lic" class="h-40 animate-pulse rounded-2xl bg-surface-container" />

        <p v-else-if="!lic.needed" class="rounded-2xl bg-surface-container-low p-5 text-[14px] text-on-surface">{{ t('This kind of business doesn\'t need a licence check.') }}</p>

        <template v-else>
            <h1 class="text-[22px] font-bold text-on-surface">{{ t('Licence') }}</h1>
            <div class="mt-3 rounded-2xl p-4" :class="tone" role="status">
                <p class="flex items-center gap-2 text-[15px] font-bold"><component :is="icon" :size="18" />{{ licenceTitle(lic.state) }}</p>
                <p class="mt-1 text-[13.5px]">{{ t(licenceLine(lic)) }}</p>
            </div>

            <div v-if="lic.rejected?.reason && lic.state === 'rejected'" class="mt-3 rounded-2xl border border-error/30 p-4 text-[13.5px]">
                <p class="font-bold text-error">{{ t('Why it was not approved') }}</p>
                <p class="mt-1 text-on-surface">{{ lic.rejected.reason }}</p>
            </div>

            <dl v-for="[label, l] in [['In force', lic.approved], ['Waiting for the check', lic.pending]].filter(x => x[1])" :key="label" class="mt-4 rounded-2xl bg-surface-container-low p-4 text-[13.5px]">
                <dt class="text-[12px] font-bold uppercase tracking-wide text-on-surface-variant">{{ label }}</dt>
                <dd class="mt-1 font-semibold text-on-surface">{{ l.number }} · {{ l.holder_name }}</dd>
                <dd class="text-on-surface-variant">{{ l.issued_by }} · {{ l.valid_until ? `valid until ${untilWords(l.valid_until)}` : 'no end date' }}</dd>
            </dl>

            <button v-if="!showForm" type="button" class="btn-secondary mt-5 w-full" @click="showForm = true">{{ lic.state === 'pending' ? t('Send a different one') : t('Send the renewed licence') }}</button>

            <form v-if="showForm" class="mt-6" @submit.prevent="send">
                <h2 class="text-[16px] font-bold text-on-surface">{{ lic.doc?.doc || t('Licence or registration') }}</h2>
                <label class="bl-l mt-3 block">{{ t('Number, as on the certificate') }}<input v-model="f.number" class="input-field mt-1 uppercase" maxlength="40" /></label>
                <label class="bl-l mt-3 block">{{ t('Name on the certificate') }}<input v-model="f.holderName" class="input-field mt-1" maxlength="80" /></label>
                <label class="bl-l mt-3 block">{{ t('Issued by') }}<input v-model="f.issuedBy" class="input-field mt-1" maxlength="120" /></label>
                <div class="mt-3 grid grid-cols-2 items-end gap-3">
                    <label class="bl-l">{{ t('Valid until') }}<input v-model="f.validUntil" type="date" :min="today" class="input-field mt-1" :disabled="f.noEndDate" /></label>
                    <label class="flex h-12 items-center gap-2 text-[14px] text-on-surface"><input v-model="f.noEndDate" type="checkbox" class="h-5 w-5 accent-primary" />{{ t('No end date') }}</label>
                </div>
                <label class="mt-4 flex cursor-pointer items-center gap-3 rounded-2xl border-2 border-dashed border-surface-variant p-4 text-[14px] text-on-surface">
                    <Upload :size="20" class="shrink-0 text-on-surface-variant" />
                    <span class="min-w-0 flex-1 truncate">{{ file ? file.name : t('A photo or PDF of the certificate (up to 5 MB)') }}</span>
                    <input type="file" accept="image/jpeg,image/png,image/webp,application/pdf" class="sr-only" @change="pick" />
                </label>
                <p class="mt-2 text-[12px] text-on-surface-variant">{{ t('Only Reservd\'s checkers see the certificate. Customers see that it was checked.') }}</p>
                <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ busy ? t('Sending…') : t('Send for checking') }}</button>
            </form>
        </template>
    </div>
</template>

<style scoped>
.bl-l { @apply text-[12.5px] font-semibold text-on-surface-variant; }
</style>
