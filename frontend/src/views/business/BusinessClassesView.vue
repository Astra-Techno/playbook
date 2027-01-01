<script setup>
import { t } from '../../i18n'
// Classes (/my-venues/:id/classes): a tuition centre's or teacher's batches (days, time, seats,
// monthly fee, open or closed), each batch's students, and the fees due. The team adds batches
// and students taken by phone, marks a month's fee paid and removes a student. Same as the
// Partner app's class screens (/places/:id/batches, /places/:id/fees, /batches/:id/students).
import { computed, onMounted, reactive, ref } from 'vue'
import { useRoute } from 'vue-router'
import axios from 'axios'
import { Plus, Pencil, X, Phone, ChevronDown } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import { batchBody, studentBody, feeWord, seatsLine, BATCH_DAYS } from '../../utils/businessDay'
import { cleanClock, untilWords } from '../../utils/business'
import { rupees } from '../../utils/format'

const route = useRoute()
const toast = useToastStore()
const id = computed(() => route.params.id)
const tab = ref('batches')
const batches = ref(null)
const fees = ref(null)
const failed = ref('')
const busy = ref(false)
const placeName = ref('')
const openBatch = ref(null)
const students = ref({})

async function loadBatches() {
    try { batches.value = (await axios.get(`/places/${id.value}/batches`)).data?.batches || [] }
    catch (e) { failed.value = e.response?.status === 404 ? 'This page is for classes and tuition.' : 'Could not load the batches.' }
}
async function loadFees() {
    try { fees.value = (await axios.get(`/places/${id.value}/fees`)).data?.students || [] }
    catch { fees.value = [] }
}
async function loadStudents(bid) {
    try { students.value = { ...students.value, [bid]: (await axios.get(`/batches/${bid}/students`)).data?.students || [] } }
    catch (e) { toast.error(e.response?.data?.message || 'Could not load the students.') }
}
onMounted(() => {
    loadBatches(); loadFees()
    axios.get(`/courts/${id.value}`).then(r => { placeName.value = (r.data.court ?? r.data)?.name || '' }).catch(() => {})
})
const fail = (e, fallback) => toast.error(e.response?.data?.message || e.response?.data?.error || fallback)
function toggleBatch(b) {
    openBatch.value = openBatch.value === b.id ? null : b.id
    if (openBatch.value && !students.value[b.id]) loadStudents(b.id)
}
const refresh = async (bid) => { await Promise.all([loadBatches(), loadFees(), bid ? loadStudents(bid) : null]) }

// ── Batch sheet ─────────────────────────────────────────────────────────────
const batchForm = ref(null)
const bf = reactive({ name: '', forWhom: '', weekdays: [], start: '', end: '', seats: '20', fee: '', mode: 'place', startsOn: '', open: true })
// Gyms: 3, 6 and 12 months for one price, freezing, and a trial day.
const PLAN_MONTHS = [3, 6, 12]
const pf = reactive({ prices: { 3: '', 6: '', 12: '' }, freezeDays: '0', trialOn: false, trialFee: '' })
// Driving schools, music and dance: a course of a set number of classes for one price.
const cf = reactive({ on: false, sessions: '', note: '' })
function courseBody() {
    if (!cf.on) return { body: { course: null } }
    const n = Number(String(cf.sessions).trim())
    if (!Number.isInteger(n) || n < 1 || n > 100) return { error: t('A course has 1 to 100 classes') }
    const note = String(cf.note || '').trim().replace(/\s+/g, ' ')
    if (note.length > 120) return { error: t('Keep "what it includes" under 120 characters') }
    return { body: { course: { sessions: n, note }, plans: [], freeze_days: 0 } }
}
function planBody() {
    const plans = []
    for (const m of PLAN_MONTHS) {
        const v = String(pf.prices[m] || '').replace(/,/g, '').trim()
        if (!v) continue
        const f = Number(v)
        if (!Number.isInteger(f) || f < 1 || f > 100000 * m) return { error: t('Give the price for {0} months in rupees').replace('{0}', m) }
        plans.push({ months: m, fee: f })
    }
    const d = String(pf.freezeDays).trim() === '' ? 0 : Number(pf.freezeDays)
    if (!Number.isInteger(d) || d < 0 || d > 90) return { error: t('Freeze: 0 to 90 days') }
    const fee = String(pf.trialFee).trim() === '' ? 0 : Number(pf.trialFee)
    if (pf.trialOn && (!Number.isInteger(fee) || fee < 0 || fee > 2000)) return { error: t('The trial costs ₹0 to ₹2000') }
    return { body: { plans, freeze_days: d, trial: pf.trialOn ? { fee } : null } }
}
function openBatchForm(b = null) {
    batchForm.value = b || {}
    const prices = { 3: '', 6: '', 12: '' }
    for (const p of b?.plans || []) prices[p.months] = String(p.fee)
    Object.assign(cf, { on: !!b?.course, sessions: b?.course ? String(b.course.sessions) : '', note: b?.course?.note || '' })
    Object.assign(pf, { prices, freezeDays: String(b?.freeze_days ?? 0), trialOn: !!b?.trial, trialFee: b?.trial ? String(b.trial.fee ?? 0) : '' })
    Object.assign(bf, b
        ? { name: b.name, forWhom: b.for_whom || '', weekdays: [...b.weekdays], start: b.start_time, end: b.end_time, seats: String(b.seats), fee: String(b.fee), mode: b.mode, startsOn: b.starts_on || '', open: b.status === 'open' }
        : { name: '', forWhom: '', weekdays: [], start: '', end: '', seats: '20', fee: '', mode: 'place', startsOn: '', open: true })
}
const toggleDay = (d) => { bf.weekdays = bf.weekdays.includes(d) ? bf.weekdays.filter(x => x !== d) : [...bf.weekdays, d] }
async function saveBatch() {
    const r = batchBody({ ...bf, start: cleanClock(bf.start), end: cleanClock(bf.end) })
    if (r.error) { toast.error(r.error); return }
    const p = planBody()
    if (p.error) { toast.error(p.error); return }
    const c = courseBody()
    if (c.error) { toast.error(c.error); return }
    const body = { ...r.body, ...p.body, ...c.body }
    busy.value = true
    try {
        const res = batchForm.value.id ? await axios.post(`/batches/${batchForm.value.id}`, body) : await axios.post(`/places/${id.value}/batches`, body)
        toast.success(res.data?.message || 'Batch saved.')
        batchForm.value = null
        await refresh(openBatch.value)
    } catch (e) { fail(e, 'Could not save the batch.') } finally { busy.value = false }
}

// ── Student sheet, fees, removing ───────────────────────────────────────────
const studentFor = ref(null)
const sf = reactive({ student: '', age: '', parent: '', phone: '', firstMonthPaid: false, plan: 1 })
function openStudent(b) { studentFor.value = b; Object.assign(sf, { student: '', age: '', parent: '', phone: '', firstMonthPaid: false, plan: 1 }) }
const sfFee = computed(() => (studentFor.value?.plans || []).find(p => p.months === sf.plan)?.fee ?? studentFor.value?.fee)
async function saveStudent() {
    const r = studentBody(sf)
    if (r.error) { toast.error(r.error); return }
    busy.value = true
    try {
        await axios.post(`/batches/${studentFor.value.id}/students`, { ...r.body, plan_months: sf.plan })
        toast.success('Student added.')
        const bid = studentFor.value.id
        studentFor.value = null
        openBatch.value = bid
        await refresh(bid)
    } catch (e) { fail(e, 'Could not add the student.') } finally { busy.value = false }
}
async function markPaid(s) {
    if (!window.confirm(`${rupees(s.plan_fee ?? s.fee)} received for ${s.student}?`)) return
    busy.value = true
    try { await axios.post(`/students/${s.id}/paid`, {}); toast.success('Marked paid.'); await refresh(s.batch_id) }
    catch (e) { fail(e, 'Could not mark it paid.') } finally { busy.value = false }
}
// A member asks at the desk to pause: from today, for some days.
async function freezeStudent(s) {
    const left = Number(s.freeze?.left) || 0
    const typed = window.prompt(t('Freeze {0} from today for how many days? Up to {1}.').replace('{0}', s.student).replace('{1}', left), String(Math.min(7, left)))
    if (typed === null) return
    const d = Number(typed)
    if (!Number.isInteger(d) || d < 1 || d > left) { toast.error(t('Freeze for 1 to {0} days').replace('{0}', left)); return }
    const now = new Date()
    const from = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`
    busy.value = true
    try { await axios.post(`/students/${s.id}/freeze`, { from, days: d }); toast.success(t('Frozen.')); await refresh(s.batch_id) }
    catch (e) { fail(e, 'Could not save.') } finally { busy.value = false }
}
// The coming trials, shown under their batch.
const trials = ref([])
async function loadTrials() { try { trials.value = (await axios.get(`/places/${id.value}/trials`)).data?.trials || [] } catch { trials.value = [] } }
onMounted(loadTrials)
const trialsOf = (bid) => trials.value.filter(x => x.batch_id === bid)
async function cancelTrial(x) {
    if (!window.confirm(t('Cancel this trial?'))) return
    busy.value = true
    try { await axios.post(`/trials/${x.id}/cancel`, {}); toast.success(t('Trial cancelled.')); await loadTrials() }
    catch (e) { fail(e, 'Could not save.') } finally { busy.value = false }
}
// A course class done (undo: take the last one back).
async function classDone(s, undo) {
    busy.value = true
    try { await axios.post(`/students/${s.id}/class-done`, { undo }); toast.success(undo ? t('Taken back.') : t('Class marked done.')); await refresh(s.batch_id) }
    catch (e) { fail(e, 'Could not save.') } finally { busy.value = false }
}
const courseFee = (fee, n) => t('{0} for {1} classes').replace('{0}', rupees(fee)).replace('{1}', n)
const progress = (s) => t('{0} of {1} classes done').replace('{0}', s.course.done).replace('{1}', s.course.sessions)
const extraLine = (b) => [
    ...(b.course ? [t('{0} classes').replace('{0}', b.course.sessions), ...(b.course.note ? [b.course.note] : [])] : []),
    ...(b.plans || []).map(p => `${t('{0} months').replace('{0}', p.months)} ${rupees(p.fee)}`),
    ...(b.trial ? [Number(b.trial.fee) > 0 ? t('Trial {0}').replace('{0}', rupees(b.trial.fee)) : t('Free trial')] : []),
].join(' · ')

async function removeStudent(s) {
    const reason = window.prompt(`Remove ${s.student} from the batch? Their seat is freed. Reason (optional):`, '')
    if (reason === null) return
    busy.value = true
    try { await axios.post(`/students/${s.id}/leave`, { reason: reason.trim() }); toast.success('Student removed.'); await refresh(s.batch_id) }
    catch (e) { fail(e, 'Could not remove the student.') } finally { busy.value = false }
}
const feeTone = (st) => ({ paid: 'text-secondary', overdue: 'text-error', due: 'text-amber-800' }[st] || 'text-on-surface-variant')
const active = (list) => (list || []).filter(s => s.state === 'active')
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="placeName">{{ placeName }}</span></Teleport>
        <div class="flex items-center justify-between">
            <h1 class="text-[22px] font-bold text-on-surface">{{ t('Classes') }}</h1>
            <button v-if="batches && tab === 'batches'" type="button" class="bc-btn" @click="openBatchForm()"><Plus :size="15" />{{ t('Add a batch') }}</button>
        </div>
        <div class="mt-3 flex gap-2" role="tablist" :aria-label="t('Batches or fees')">
            <button v-for="tb in [['batches', t('Batches')], ['fees', t('Fees due') + (fees && fees.length ? ` (${fees.length})` : '')]]" :key="tb[0]" type="button" role="tab" :aria-selected="tab === tb[0]"
                class="h-9 rounded-full border px-4 text-[13px] font-semibold" :class="tab === tb[0] ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70 text-on-surface'" @click="tab = tb[0]">{{ tb[1] }}</button>
        </div>

        <div v-if="failed" class="mt-4 rounded-2xl bg-surface-container-low p-6 text-center"><p class="text-[15px] font-semibold text-on-surface">{{ failed }}</p></div>
        <div v-else-if="!batches" class="mt-4 space-y-2"><div v-for="i in 3" :key="i" class="h-24 animate-pulse rounded-2xl bg-surface-container" /></div>

        <template v-else-if="tab === 'batches'">
            <p v-if="!batches.length" class="mt-4 rounded-2xl bg-surface-container-low p-6 text-center text-[14px] text-on-surface-variant">{{ t('No batches yet. Add one with its days, time, seats and fee, so students can join.') }}</p>
            <ul class="mt-4 space-y-3">
                <li v-for="b in batches" :key="b.id" class="rounded-2xl border border-surface-variant/50 text-[13.5px]" :class="b.status !== 'open' && 'opacity-70'">
                    <button type="button" class="flex w-full items-start gap-3 p-4 text-left" :aria-expanded="openBatch === b.id" @click="toggleBatch(b)">
                        <div class="min-w-0 flex-1">
                            <p class="text-[15px] font-bold text-on-surface">{{ b.name }}<template v-if="b.status !== 'open'"> {{ t('· Closed') }}</template></p>
                            <p v-if="b.for_whom" class="text-on-surface-variant">{{ b.for_whom }}</p>
                            <p class="text-on-surface-variant">{{ b.when }} · {{ b.mode === 'online' ? t('Online') : t('At the class') }}</p>
                            <p class="mt-0.5 font-semibold text-on-surface">{{ b.course ? courseFee(b.fee, b.course.sessions) : b.fee ? `${rupees(b.fee)} a month` : t('Free') }} · {{ t(seatsLine(b)) }}</p>
                            <p v-if="extraLine(b)" class="font-semibold text-on-surface">{{ extraLine(b) }}</p>
                            <p v-if="b.starts_on" class="text-[12.5px] text-on-surface-variant">{{ t('Starts') }} {{ untilWords(b.starts_on) }}</p>
                        </div>
                        <ChevronDown :size="18" class="mt-1 shrink-0 text-on-surface-variant transition-transform" :class="openBatch === b.id && 'rotate-180'" />
                    </button>
                    <div v-if="openBatch === b.id" class="border-t border-surface-variant/40 px-4 pb-4 pt-3">
                        <div class="flex flex-wrap gap-2">
                            <button type="button" class="bc-btn" @click="openBatchForm(b)"><Pencil :size="14" />{{ t('Change') }}</button>
                            <button v-if="b.status === 'open'" type="button" class="bc-btn" @click="openStudent(b)"><Plus :size="14" />{{ t('Add a student') }}</button>
                        </div>
                        <template v-if="trialsOf(b.id).length">
                            <p class="mt-3 font-bold text-on-surface">{{ t('Trials coming') }}</p>
                            <ul class="divide-y divide-surface-variant/40">
                                <li v-for="x in trialsOf(b.id)" :key="x.id" class="flex items-center justify-between gap-2 py-2">
                                    <span><span class="font-semibold text-on-surface">{{ x.name }}</span> · {{ untilWords(x.date) }} · {{ Number(x.fee) > 0 ? t('Trial {0}').replace('{0}', rupees(x.fee)) : t('Free trial') }}</span>
                                    <span class="flex shrink-0 gap-2">
                                        <a v-if="x.customer?.phone" :href="`tel:${x.customer.phone}`" class="bc-btn h-8"><Phone :size="13" />{{ t('Call') }}</a>
                                        <button v-if="x.can_cancel" type="button" class="bc-btn h-8" :disabled="busy" @click="cancelTrial(x)">{{ t('Cancel') }}</button>
                                    </span>
                                </li>
                            </ul>
                        </template>
                        <p v-if="!students[b.id]" class="mt-3 text-on-surface-variant">{{ t('Loading students…') }}</p>
                        <p v-else-if="!active(students[b.id]).length" class="mt-3 text-on-surface-variant">{{ t('No students yet.') }}</p>
                        <ul v-else class="mt-3 divide-y divide-surface-variant/40">
                            <li v-for="s in active(students[b.id])" :key="s.id" class="py-2.5">
                                <div class="flex items-start justify-between gap-2">
                                    <p class="font-semibold text-on-surface">{{ s.student }}<template v-if="s.age">, {{ s.age }}</template></p>
                                    <span class="shrink-0 text-[12px] font-bold" :class="feeTone(s.fee_state)">{{ t(feeWord(s.fee_state)) }}</span>
                                </div>
                                <p class="text-[12.5px] text-on-surface-variant">{{ s.parent?.name && s.parent.name !== s.student ? `${s.parent.name} · ` : '' }}{{ t('Joined') }} {{ untilWords(s.joined_on) }}<template v-if="s.due_on && s.fee_state !== 'paid'"> · {{ t('due') }} {{ untilWords(s.due_on) }}</template><template v-if="s.paid_until && s.fee_state === 'paid' && !s.course"> · {{ t('paid to') }} {{ untilWords(s.paid_until) }}</template><template v-if="s.plan_months > 1"> · {{ t('{0}-month plan {1}').replace('{0}', s.plan_months).replace('{1}', rupees(s.plan_fee)) }}</template></p>
                                <p v-if="s.course" class="text-[12.5px] font-bold text-on-surface">{{ progress(s) }}</p>
                                <p v-if="s.freeze?.until" class="text-[12.5px] font-bold text-on-surface">{{ t('Frozen {0} to {1}').replace('{0}', untilWords(s.freeze.from)).replace('{1}', untilWords(s.freeze.until)) }}</p>
                                <div class="mt-1.5 flex flex-wrap gap-2">
                                    <a v-if="s.parent?.phone" :href="`tel:${s.parent.phone}`" class="bc-btn h-8"><Phone :size="13" />{{ t('Call') }}</a>
                                    <button v-if="s.course" type="button" class="bc-btn h-8" :disabled="busy" @click="classDone(s, false)">{{ t('Class done') }}</button>
                                    <button v-if="s.course && s.course.done > 0" type="button" class="bc-btn h-8" :disabled="busy" @click="classDone(s, true)">{{ t('Undo last class') }}</button>
                                    <button v-if="s.fee && s.fee_state !== 'paid' && s.fee_state !== 'first'" type="button" class="bc-btn h-8" :disabled="busy" @click="markPaid(s)">{{ t('Mark as paid') }}: {{ rupees(s.plan_fee ?? s.fee) }}</button>
                                    <button v-if="s.can_freeze" type="button" class="bc-btn h-8" :disabled="busy" @click="freezeStudent(s)">{{ t('Freeze') }}</button>
                                    <button type="button" class="bc-btn h-8 text-error" :disabled="busy" @click="removeStudent(s)">{{ t('Remove') }}</button>
                                </div>
                            </li>
                        </ul>
                    </div>
                </li>
            </ul>
        </template>

        <template v-else>
            <p v-if="!fees || !fees.length" class="mt-4 rounded-2xl bg-surface-container-low p-6 text-center text-[14px] text-on-surface-variant">{{ t('No fees due. Everyone has paid.') }}</p>
            <ul v-else class="mt-4 space-y-2.5">
                <li v-for="s in fees" :key="s.id" class="rounded-2xl border border-surface-variant/50 p-3.5 text-[13.5px]">
                    <div class="flex items-start justify-between gap-2">
                        <p class="text-[15px] font-bold text-on-surface">{{ s.student }}</p>
                        <p class="text-[15px] font-extrabold text-on-surface">{{ rupees(s.fee) }}</p>
                    </div>
                    <p class="text-on-surface-variant">{{ s.batch }} · {{ s.when }}</p>
                    <p class="font-bold" :class="feeTone(s.fee_state)">{{ t(feeWord(s.fee_state)) }}<template v-if="s.due_on"> · {{ untilWords(s.due_on) }}</template></p>
                    <div class="mt-1.5 flex flex-wrap gap-2">
                        <a v-if="s.parent?.phone" :href="`tel:${s.parent.phone}`" class="bc-btn h-8"><Phone :size="13" />{{ t('Call') }} {{ s.parent.name }}</a>
                        <button type="button" class="bc-btn h-8" :disabled="busy" @click="markPaid(s)">{{ t('Mark paid') }}</button>
                    </div>
                </li>
            </ul>
        </template>

        <Teleport to="body">
            <div v-if="batchForm" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="batchForm = null">
                <form role="dialog" aria-modal="true" aria-labelledby="bcb-h" class="max-h-[92vh] w-full max-w-[430px] overflow-y-auto rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="saveBatch">
                    <div class="flex items-start justify-between">
                        <h2 id="bcb-h" class="text-[20px] font-bold text-on-surface">{{ batchForm.id ? t('Change batch') : t('Add a batch') }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="batchForm = null"><X :size="20" /></button>
                    </div>
                    <label class="bc-l mt-3 block">{{ t('Name') }}<input v-model="bf.name" class="input-field mt-1" maxlength="60" :placeholder="t('Class 10 Maths')" /></label>
                    <label class="bc-l mt-3 block">{{ t('Who it is for (optional)') }}<input v-model="bf.forWhom" class="input-field mt-1" maxlength="60" :placeholder="t('Class 10, state board')" /></label>
                    <p class="bc-l mt-3">{{ t('Days') }}</p>
                    <div class="mt-1 flex flex-wrap gap-1.5">
                        <button v-for="[d, w] in BATCH_DAYS" :key="d" type="button" :aria-pressed="bf.weekdays.includes(d)" class="bc-chip" :class="bf.weekdays.includes(d) && 'bc-chip-on'" @click="toggleDay(d)">{{ w }}</button>
                    </div>
                    <div class="mt-3 grid grid-cols-2 gap-3">
                        <label class="bc-l">{{ t('Starts') }}<input v-model="bf.start" class="input-field mt-1" placeholder="17:00" /></label>
                        <label class="bc-l">{{ t('Ends') }}<input v-model="bf.end" class="input-field mt-1" placeholder="18:00" /></label>
                        <label class="bc-l">{{ t('Seats') }}<input v-model="bf.seats" class="input-field mt-1" inputmode="numeric" /></label>
                        <label class="bc-l">{{ cf.on ? t('Course fee (₹)') : t('Fee a month ₹') }}<input v-model="bf.fee" class="input-field mt-1" inputmode="numeric" :placeholder="t('0 for free')" /></label>
                    </div>
                    <div class="mt-3 flex gap-2" role="radiogroup" :aria-label="t('Where')">
                        <button v-for="m in [['place', 'At the class'], ['online', 'Online']]" :key="m[0]" type="button" role="radio" :aria-checked="bf.mode === m[0]" class="bc-chip" :class="bf.mode === m[0] && 'bc-chip-on'" @click="bf.mode = m[0]">{{ m[1] }}</button>
                    </div>
                    <label class="bc-l mt-3 block">{{ t('Starts on (optional)') }}<input v-model="bf.startsOn" type="date" class="input-field mt-1" /></label>
                    <label class="mt-4 flex items-center gap-2 text-[14px] text-on-surface"><input v-model="cf.on" type="checkbox" class="h-5 w-5 accent-primary" />{{ t('A course of set classes') }}</label>
                    <p class="text-[12px] text-on-surface-variant">{{ t('Like 15 driving classes for one price, paid once. You mark each class done.') }}</p>
                    <div v-if="cf.on" class="mt-2 grid grid-cols-3 gap-2">
                        <label class="bc-l">{{ t('Number of classes') }}<input v-model="cf.sessions" class="input-field mt-1" inputmode="numeric" /></label>
                        <label class="bc-l col-span-2">{{ t('What it includes (optional)') }}<input v-model="cf.note" class="input-field mt-1" maxlength="120" :placeholder="t('LLR included, study material…')" /></label>
                    </div>
                    <template v-if="!cf.on">
                    <p class="bc-l mt-4">{{ t('Longer plans (optional)') }}</p>
                    <p class="text-[12px] text-on-surface-variant">{{ t('For gyms: members pay for 3, 6 or 12 months at once, usually for less.') }}</p>
                    <div class="mt-1 grid grid-cols-3 gap-2">
                        <label v-for="m in PLAN_MONTHS" :key="m" class="bc-l">{{ t('{0} months (₹)').replace('{0}', m) }}<input v-model="pf.prices[m]" class="input-field mt-1" inputmode="numeric" /></label>
                    </div>
                    <label class="bc-l mt-3 block">{{ t('Freeze days allowed') }}<input v-model="pf.freezeDays" class="input-field mt-1" inputmode="numeric" /></label>
                    <p class="text-[12px] text-on-surface-variant">{{ t('A paid member can pause for this many days each time they pay. 0 for none.') }}</p>
                    </template>
                    <label class="mt-3 flex items-center gap-2 text-[14px] text-on-surface"><input v-model="pf.trialOn" type="checkbox" class="h-5 w-5 accent-primary" />{{ t('Offer a trial day') }}</label>
                    <p class="text-[12px] text-on-surface-variant">{{ t('One trial per person, on a class day in the next two weeks.') }}</p>
                    <label v-if="pf.trialOn" class="bc-l mt-2 block w-1/2">{{ t('Trial price (₹)') }}<input v-model="pf.trialFee" class="input-field mt-1" inputmode="numeric" placeholder="0" /></label>
                    <label class="mt-3 flex items-center gap-2 text-[14px] text-on-surface"><input v-model="bf.open" type="checkbox" class="h-5 w-5 accent-primary" />{{ t('Open for students to join') }}</label>
                    <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ t('Save batch') }}</button>
                </form>
            </div>
            <div v-if="studentFor" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="studentFor = null">
                <form role="dialog" aria-modal="true" aria-labelledby="bcs-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="saveStudent">
                    <div class="flex items-start justify-between">
                        <h2 id="bcs-h" class="text-[20px] font-bold text-on-surface">{{ t('Add a student') }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="studentFor = null"><X :size="20" /></button>
                    </div>
                    <p class="text-[13px] text-on-surface-variant">{{ studentFor.name }} · {{ t('Taken by phone or at the door.') }}</p>
                    <div class="mt-3 grid grid-cols-3 gap-3">
                        <label class="bc-l col-span-2">{{ t('Student\'s name') }}<input v-model="sf.student" class="input-field mt-1" maxlength="60" /></label>
                        <label class="bc-l">{{ t('Age') }}<input v-model="sf.age" class="input-field mt-1" inputmode="numeric" /></label>
                    </div>
                    <div class="mt-3 grid grid-cols-2 gap-3">
                        <label class="bc-l">{{ t('Parent\'s name') }}<input v-model="sf.parent" class="input-field mt-1" maxlength="60" :placeholder="t('If not the student')" /></label>
                        <label class="bc-l">{{ t('Mobile') }}<input v-model="sf.phone" class="input-field mt-1" inputmode="tel" maxlength="14" /></label>
                    </div>
                    <div v-if="studentFor.plans?.length" class="mt-3 flex flex-wrap gap-1.5">
                        <button type="button" :aria-pressed="sf.plan === 1" class="bc-chip" :class="sf.plan === 1 && 'bc-chip-on'" @click="sf.plan = 1">{{ rupees(studentFor.fee) }} {{ t('a month') }}</button>
                        <button v-for="p in studentFor.plans" :key="p.months" type="button" :aria-pressed="sf.plan === p.months" class="bc-chip" :class="sf.plan === p.months && 'bc-chip-on'" @click="sf.plan = p.months">{{ t('{0} months').replace('{0}', p.months) }} {{ rupees(p.fee) }}</button>
                    </div>
                    <label v-if="studentFor.fee" class="mt-3 flex items-center gap-2 text-[14px] text-on-surface"><input v-model="sf.firstMonthPaid" type="checkbox" class="h-5 w-5 accent-primary" />{{ studentFor.course ? t('Course fee paid ({0})').replace('{0}', rupees(studentFor.fee)) : sf.plan > 1 ? t('Plan paid ({0})').replace('{0}', rupees(sfFee)) : `${t('The first month is paid')} (${rupees(studentFor.fee)})` }}</label>
                    <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ t('Add student') }}</button>
                </form>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.bc-btn { @apply inline-flex h-9 items-center gap-1 rounded-full border border-surface-variant/70 px-3.5 text-[13px] font-bold disabled:opacity-40; }
.bc-l { @apply text-[12.5px] font-semibold text-on-surface-variant; }
.bc-chip { @apply h-9 rounded-full border border-surface-variant/70 px-3.5 text-[13px] font-semibold text-on-surface; }
.bc-chip-on { @apply border-on-surface bg-on-surface text-white; }
</style>
