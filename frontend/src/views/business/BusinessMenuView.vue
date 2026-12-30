<script setup>
import { t } from '../../i18n'
// The menu of services (/my-venues/:id/menu): what customers of a salon, garage or home
// service choose when they book. Each has a name, how long it takes and a price; a service can
// be hidden without removing it. Same as the Partner app's menu screen (/places/:id/menu).
import { computed, onMounted, reactive, ref } from 'vue'
import { useRoute } from 'vue-router'
import axios from 'axios'
import { Plus, Pencil, Trash2, X, Eye, EyeOff } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import { menuItemBody } from '../../utils/businessDay'
import { durationWord } from '../../utils/timeslots'
import { hhmm } from '../../utils/when'
import { rupees } from '../../utils/format'

const route = useRoute()
const toast = useToastStore()
const id = computed(() => route.params.id)
const menu = ref(null)
const failed = ref('')
const busy = ref(false)
const placeName = ref('')
// A home-visit business's jobs have no preparation note or start limit.
const visit = ref(false)

async function load() {
    failed.value = ''
    try {
        const d = (await axios.get(`/places/${id.value}/menu`)).data
        menu.value = d?.menu || []
        visit.value = d?.visit === true
    }
    catch (e) {
        const s = e.response?.status
        failed.value = s === 404 || s === 403 ? 'Only the owner can change the menu.'
            : s === 422 ? 'This page is for salons, garages, home services and similar.'
            : 'Could not load the menu.'
    }
}
onMounted(() => {
    load()
    axios.get(`/courts/${id.value}`).then(r => { placeName.value = (r.data.court ?? r.data)?.name || '' }).catch(() => {})
})
const fail = (e, fallback) => toast.error(e.response?.data?.message || e.response?.data?.error || fallback)

const form = ref(null)
const f = reactive({ name: '', minutes: '30', price: '', prep: '', latestStart: '' })
function openForm(m = null) {
    form.value = m || {}
    Object.assign(f, m ? { name: m.name, minutes: String(m.minutes), price: String(m.price), prep: m.prep || '', latestStart: m.latest_start || '' }
        : { name: '', minutes: '30', price: '', prep: '', latestStart: '' })
}
async function save() {
    const r = menuItemBody({ ...f, prep: visit.value ? null : f.prep, active: form.value.active !== false })
    if (r.error) { toast.error(r.error); return }
    busy.value = true
    try {
        if (form.value.id) await axios.put(`/places/${id.value}/menu/${form.value.id}`, r.body)
        else await axios.post(`/places/${id.value}/menu`, r.body)
        toast.success('Service saved.')
        form.value = null
        await load()
    } catch (e) { fail(e, 'Could not save the service.') } finally { busy.value = false }
}
async function toggle(m) {
    busy.value = true
    try { await axios.put(`/places/${id.value}/menu/${m.id}`, { name: m.name, minutes: m.minutes, price: m.price, active: !m.active }); toast.success(m.active ? 'Hidden from customers.' : 'Shown to customers.'); await load() }
    catch (e) { fail(e, 'Could not change the service.') } finally { busy.value = false }
}
// Gone at once with Undo for five seconds; the server is told when the toast goes.
function remove(m) {
    const at = menu.value.indexOf(m)
    toast.undo(t('Service removed.'), {
        hide: () => { menu.value = menu.value.filter(x => x !== m) },
        restore: () => { menu.value.splice(Math.max(at, 0), 0, m) },
        commit: async () => { await axios.delete(`/places/${id.value}/menu/${m.id}`); await load() },
        failed: t('Could not remove the service.'),
    })
}
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="placeName">{{ placeName }}</span></Teleport>
        <div class="flex items-center justify-between">
            <h1 class="text-[22px] font-bold text-on-surface">{{ t('Menu of services') }}</h1>
            <button v-if="menu" type="button" class="bmn-btn" @click="openForm()"><Plus :size="15" />{{ t('Add') }}</button>
        </div>
        <p class="text-[13px] text-on-surface-variant">{{ t('Customers choose from these when they book. The time decides how long they\'re booked for.') }}</p>

        <div v-if="failed" class="mt-4 rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ failed }}</p>
        </div>
        <div v-else-if="!menu" class="mt-4 space-y-2"><div v-for="i in 4" :key="i" class="h-16 animate-pulse rounded-2xl bg-surface-container" /></div>
        <p v-else-if="!menu.length" class="mt-4 rounded-2xl bg-surface-container-low p-6 text-center text-[14px] text-on-surface-variant">{{ t('No services yet. Add the first one, so customers can book.') }}</p>
        <ul v-else class="mt-4 divide-y divide-surface-variant/40 rounded-2xl border border-surface-variant/50">
            <li v-for="m in menu" :key="m.id" class="flex items-center gap-2 p-3.5" :class="!m.active && 'opacity-60'">
                <div class="min-w-0 flex-1">
                    <p class="text-[15px] font-semibold text-on-surface">{{ m.name }}</p>
                    <p class="text-[12.5px] text-on-surface-variant">{{ t(durationWord(m.minutes)) }} · {{ m.price ? rupees(m.price) : t('Free') }}<template v-if="!m.active"> {{ t('· Hidden') }}</template></p>
                    <p v-if="m.prep || m.latest_start" class="text-[12.5px] text-on-surface">{{ [m.latest_start ? t('Book by {0}').replace('{0}', hhmm(m.latest_start)) : '', m.prep || ''].filter(Boolean).join(' · ') }}</p>
                </div>
                <button type="button" class="bmn-icon" :aria-label="m.active ? `Hide ${m.name}` : `Show ${m.name}`" :disabled="busy" @click="toggle(m)"><EyeOff v-if="m.active" :size="16" /><Eye v-else :size="16" /></button>
                <button type="button" class="bmn-icon" :aria-label="`Change ${m.name}`" @click="openForm(m)"><Pencil :size="15" /></button>
                <button type="button" class="bmn-icon text-error" :aria-label="`Remove ${m.name}`" :disabled="busy" @click="remove(m)"><Trash2 :size="15" /></button>
            </li>
        </ul>

        <Teleport to="body">
            <div v-if="form" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="form = null">
                <form role="dialog" aria-modal="true" aria-labelledby="bmn-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="save">
                    <div class="flex items-start justify-between">
                        <h2 id="bmn-h" class="text-[20px] font-bold text-on-surface">{{ form.id ? t('Change service') : t('Add a service') }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="form = null"><X :size="20" /></button>
                    </div>
                    <label class="bmn-l mt-3 block">{{ t('Name') }}<input v-model="f.name" class="input-field mt-1" maxlength="60" :placeholder="t('Haircut')" /></label>
                    <div class="mt-3 grid grid-cols-2 gap-3">
                        <label class="bmn-l">{{ t('Minutes') }}<input v-model="f.minutes" class="input-field mt-1" inputmode="numeric" /></label>
                        <label class="bmn-l">{{ t('Price ₹') }}<input v-model="f.price" class="input-field mt-1" inputmode="numeric" :placeholder="t('0 for free')" /></label>
                    </div>
                    <p v-if="Number(f.minutes) >= 5" class="mt-1.5 text-[12.5px] text-on-surface-variant">{{ t(durationWord(Number(f.minutes))) }}</p>
                    <template v-if="!visit">
                        <label class="bmn-l mt-3 block">{{ t('How to get ready (optional)') }}<textarea v-model="f.prep" class="input-field mt-1 min-h-[64px]" maxlength="200" rows="2" :placeholder="t('12 hours fasting. Water is fine.')" /></label>
                        <p class="mt-1 text-[12px] text-on-surface-variant">{{ t('Shown when booking, on the ticket, and the evening before.') }}</p>
                        <label class="bmn-l mt-3 block">{{ t('Latest start (optional)') }}
                            <span class="mt-1 flex items-center gap-2"><input v-model="f.latestStart" type="time" step="900" class="input-field flex-1" />
                                <button v-if="f.latestStart" type="button" class="rounded-full p-2 hover:bg-surface-container" :aria-label="t('Any time')" @click="f.latestStart = ''"><X :size="16" /></button></span>
                        </label>
                        <p class="mt-1 text-[12px] text-on-surface-variant">{{ t('For a fasting test, customers can only book early.') }}</p>
                    </template>
                    <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ t('Save service') }}</button>
                </form>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.bmn-btn { @apply inline-flex h-9 items-center gap-1 rounded-full border border-surface-variant/70 px-3.5 text-[13px] font-bold text-on-surface; }
.bmn-icon { @apply flex h-9 w-9 items-center justify-center rounded-full hover:bg-surface-container disabled:opacity-40; }
.bmn-l { @apply text-[12.5px] font-semibold text-on-surface-variant; }
</style>
