<script setup>
import { t, label } from '../../i18n'
// Business setup (/my-venues/:id/setup): what kind of business this is, its details, terms and
// GST; hours for appointments and visits; how far a service or visit travels; and, for a place
// booked by the session, its sessions and special-date prices. Same as the Partner app's
// place setup screen (one PUT /places/:id/setup for every kind).
import { computed, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { AlertCircle, CheckCircle2, Pencil, Trash2, Plus, X, Lock, Hourglass } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import IconSelect from '../../components/ui/IconSelect.vue'
import { sectionIcon, sectionTint } from '../../utils/sections'
import { kindIcon } from '../../utils/near'
import {
    kindGroups, categoryOf, detailFields, missingSteps, setupBody, sessionBody, rateBody, sessionHours, rateWords, startsDayBefore, hour12, weddingHallKinds, weddingPackage,
    cleanClock, optionWord, WEEKDAYS, untilWords,
} from '../../utils/business'
import { rupees } from '../../utils/format'
import { tokenKinds, tokenSetupFields } from '../../utils/businessDay'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const id = computed(() => route.params.id)
const setup = ref(null)
const failed = ref('')
const busy = ref(false)

const f = reactive({
    category: '', capacity: '', details: {}, advancePercent: '25', balanceDueDays: '7', balanceOnline: true, instantBooking: false,
    gstRegistered: false, gstin: '',
    service: { eventsAtOnce: '1', priceFrom: '', areaKm: '20' },
    hours: { atOnce: '1', perWindow: '1', openTime: '09:00', closeTime: '19:00', closedDays: [], areaKm: '10' },
})

const category = computed(() => categoryOf(setup.value, f.category))
const model = computed(() => category.value?.model || 'slot')
const fields = computed(() => detailFields(category.value))
const groups = computed(() => kindGroups(setup.value))
// Category, then sub category, in the colours customers see. Once the business is sent for review
// or listed, the type is fixed: only the Reservd team changes it.
const sector = ref('')
const locked = computed(() => !!setup.value?.type_locked && !!category.value)
const look = (section, icon) => ({ icon: icon || sectionIcon(section), ...sectionTint(section) })
const sectorRows = computed(() => groups.value.map(g => ({ value: g.key, label: label(g), ...look(g.key) })))
const kindRows = computed(() => (groups.value.find(g => g.key === sector.value)?.kinds || [])
    .map(k => ({ value: k.key, label: label(k), ...look(k.sector, kindIcon(k.icon, k.sector)) })))
function pickSector(v) { if (v !== (category.value?.sector || '')) { f.category = ''; f.details = {} } }
const missing = computed(() => missingSteps(setup.value))
const gstWaiting = computed(() => ['gst_registered', 'gstin'].some(k => k in (setup.value?.pending_changes?.changes || {})))
const savedModel = computed(() => categoryOf(setup.value, setup.value?.category)?.model || 'slot')
const hasSessions = computed(() => savedModel.value === 'session')

function fill(d) {
    setup.value = d
    // Just added: the sub category chosen on the add page.
    f.category = (d.category && d.category !== 'sports' ? d.category : route.query.category) || d.category || ''
    sector.value = categoryOf(d, f.category)?.sector || ''
    const p = d.profile || {}
    f.capacity = p.capacity ?? ''
    f.details = { ...(p.details || {}) }
    if (p.advance_percent != null) f.advancePercent = String(p.advance_percent)
    if (p.balance_due_days != null) f.balanceDueDays = String(p.balance_due_days)
    if (p.balance_online != null) f.balanceOnline = !!p.balance_online
    f.instantBooking = !!p.instant_booking
    f.gstRegistered = !!d.gst?.registered
    f.gstin = d.gst?.gstin || ''
    // A GST change waiting for the Reservd team shows as asked.
    const asked = d.pending_changes?.changes || {}
    if ('gst_registered' in asked) f.gstRegistered = !!asked.gst_registered
    if ('gstin' in asked) f.gstin = asked.gstin || ''
    if (d.service) Object.assign(f.service, { eventsAtOnce: String(d.service.events_at_once ?? 1), priceFrom: d.service.price_from ?? '', areaKm: String(d.service.area_km ?? '') })
    const h = d.appointment || d.visit
    if (h) {
        Object.assign(f.hours, { openTime: h.open_time || '09:00', closeTime: h.close_time || '19:00', closedDays: [...(h.closed_days || [])] })
        if (d.appointment) f.hours.atOnce = String(d.appointment.at_once ?? 1)
        team.people = (d.appointment?.people || []).map(p => ({ id: p.id, name: p.name }))
        team.gap = Number(d.appointment?.gap_minutes) || 0
        const tk = d.appointment?.tokens
        tokens.on = !!tk
        tokens.minutes = String(tk?.minutes ?? 10)
        tokens.sessions = tk?.sessions?.length ? tk.sessions.map(x => ({ ...x, limit: String(x.limit) })) : defaultSessions()
        if (d.visit) {
            Object.assign(f.hours, { perWindow: String(d.visit.per_window ?? 1), areaKm: String(d.visit.area_km ?? '') })
            Object.assign(care, { urgentOn: !!d.visit.urgent, minutes: d.visit.urgent?.minutes ?? 90, fee: d.visit.urgent ? String(d.visit.urgent.fee ?? 0) : '', repeat: [...(d.visit.repeat_months || [])] })
        }
    }
}

async function load() {
    failed.value = ''
    try { fill((await axios.get(`/places/${id.value}/setup`)).data) }
    catch (e) { failed.value = e.response?.status === 403 ? 'Only the owner can change the setup.' : 'Could not load the setup.' }
}
onMounted(load)

const fail = (e, fallback) => toast.error(e.response?.data?.message || e.response?.data?.error || fallback)

// A clinic can give tokens by session instead of exact times.
const defaultSessions = () => [{ name: 'Morning', start: '09:00', end: '13:00', limit: '30' }, { name: 'Evening', start: '17:00', end: '21:00', limit: '30' }]
const tokens = reactive({ on: false, minutes: '10', sessions: defaultSessions() })
const canTokens = computed(() => model.value === 'appointment' && tokenKinds.includes(f.category))
// Salons and the like: the people customers can pick, and minutes kept free after each customer.
const team = reactive({ people: [], gap: 0 })
const canPeople = computed(() => model.value === 'appointment' && !(canTokens.value && tokens.on))
const GAPS = [0, 5, 10, 15]
// A home service: urgent jobs today (how soon, an extra charge), and repeat visits it offers.
const care = reactive({ urgentOn: false, minutes: 90, fee: '', repeat: [] })
function toggleRepeat(m) { care.repeat = care.repeat.includes(m) ? care.repeat.filter(x => x !== m) : [...care.repeat, m].sort() }
function peopleBody() {
    const out = [], seen = new Set()
    for (const p of team.people) {
        const name = String(p.name || '').trim().replace(/\s+/g, ' ')
        if (!name) continue
        if (name.length < 2 || name.length > 40) return { error: 'Give each person a name (2 to 40 letters)' }
        if (seen.has(name.toLowerCase())) return { error: `${name} is listed twice` }
        seen.add(name.toLowerCase())
        out.push(p.id != null ? { id: p.id, name } : { name })
    }
    return { body: out }
}

async function save() {
    if (!f.category) { toast.error('Choose what kind of business this is'); return }
    if (model.value === 'appointment' || model.value === 'visit') {
        const o = cleanClock(f.hours.openTime), c = cleanClock(f.hours.closeTime)
        if (!o || !c || c <= o) { toast.error('Enter the opening and closing times, like 9 and 19:30'); return }
        f.hours.openTime = o; f.hours.closeTime = c
    }
    if (savedModel.value !== 'slot' && model.value === 'slot' && !window.confirm('Make this an hourly sports venue again? Its sessions, menu or batches stop showing to customers.')) return
    busy.value = true
    try {
        const body = model.value === 'slot' ? { category: f.category } : setupBody({ ...f, model: model.value, fields: fields.value })
        if (canTokens.value) {
            const tk = tokenSetupFields({ on: tokens.on, minutes: tokens.minutes, sessions: tokens.sessions.map(x => ({ ...x, start: cleanClock(x.start) || x.start, end: cleanClock(x.end) || x.end })) })
            if (tk.error) { toast.error(t(tk.error)); return }
            body.tokens = tk.body
        }
        if (model.value === 'visit') {
            const fee = care.fee === '' ? 0 : Number(care.fee)
            if (care.urgentOn && (!Number.isFinite(fee) || fee < 0 || fee > 2000)) { toast.error(t('The urgent charge is ₹0 to ₹2000')); return }
            body.urgent = care.urgentOn ? { minutes: care.minutes, fee } : null
            body.repeat_months = care.repeat
        }
        if (canPeople.value) {
            const pb = peopleBody()
            if (pb.error) { toast.error(t(pb.error)); return }
            body.people = pb.body
            body.gap_minutes = team.gap
        }
        const res = await axios.put(`/places/${id.value}/setup`, body)
        toast.success(res.data?.message || 'Saved.')
        await load()
    } catch (e) { fail(e, 'Could not save the setup.') } finally { busy.value = false }
}

function toggleDay(d) {
    const days = f.hours.closedDays
    f.hours.closedDays = days.includes(d) ? days.filter(x => x !== d) : [...days, d]
}

// ── Sessions ────────────────────────────────────────────────────────────────
const sessionForm = ref(null) // { id?, name, start, end, price, spaceId, dayBefore }
const openSession = (s = null) => {
    sessionForm.value = s
        ? { id: s.id, name: s.name, start: s.start_time, end: s.end_time, price: String(s.price ?? ''), spaceId: s.sub_court_id || '', dayBefore: startsDayBefore(s) }
        : { name: '', start: '', end: '', price: '', spaceId: '', dayBefore: false }
}
// Weddings run from the reception the evening before to the muhurtham: one ready-made session.
const offersWedding = computed(() => weddingHallKinds.includes(f.value.category) && !(setup.value?.sessions || []).some(x => x.active !== false && startsDayBefore(x)))
const openWedding = () => {
    const w = weddingPackage(t('Wedding (reception + muhurtham)'))
    sessionForm.value = { name: w.name, start: w.start_time, end: w.end_time, price: '', spaceId: '', dayBefore: true }
}
async function saveSession() {
    const r = sessionBody({ ...sessionForm.value, spaceId: sessionForm.value.spaceId || null })
    if (r.error) { toast.error(r.error); return }
    busy.value = true
    try {
        if (sessionForm.value.id) await axios.put(`/places/${id.value}/sessions/${sessionForm.value.id}`, r.body)
        else await axios.post(`/places/${id.value}/sessions`, r.body)
        toast.success('Session saved.')
        sessionForm.value = null
        await load()
    } catch (e) { fail(e, 'Could not save the session.') } finally { busy.value = false }
}
async function removeSession(s) {
    if (!window.confirm(`Stop offering "${s.name}"? Bookings already made stay.`)) return
    busy.value = true
    try { await axios.delete(`/places/${id.value}/sessions/${s.id}`); toast.success('Session removed.'); await load() }
    catch (e) { fail(e, 'Could not remove the session.') } finally { busy.value = false }
}

// ── Special-date rates ──────────────────────────────────────────────────────
const rateForm = ref(null)
const openRate = () => { rateForm.value = { from: '', to: '', sessionId: '', mode: 'price', value: '', label: '' } }
async function saveRate() {
    const r = rateBody({ ...rateForm.value, sessionId: rateForm.value.sessionId ? Number(rateForm.value.sessionId) : null })
    if (r.error) { toast.error(r.error); return }
    busy.value = true
    try { await axios.post(`/places/${id.value}/rates`, r.body); toast.success('Rate added.'); rateForm.value = null; await load() }
    catch (e) { fail(e, 'Could not add the rate.') } finally { busy.value = false }
}
async function removeRate(r) {
    busy.value = true
    try { await axios.delete(`/places/${id.value}/rates/${r.id}`); toast.success('Rate removed.'); await load() }
    catch (e) { fail(e, 'Could not remove the rate.') } finally { busy.value = false }
}
const sessionName = (sid) => setup.value?.sessions?.find(s => s.id === sid)?.name
const rateDates = (r) => (r.date_from === r.date_to ? untilWords(r.date_from) : `${untilWords(r.date_from)} – ${untilWords(r.date_to)}`)
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="setup">{{ setup.place?.name }}</span></Teleport>

        <div v-if="failed" class="rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ failed }}</p>
            <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="!setup" class="space-y-3"><div v-for="i in 4" :key="i" class="h-24 animate-pulse rounded-2xl bg-surface-container" /></div>

        <template v-else>
            <h1 class="text-[22px] font-bold text-on-surface">{{ t('Business setup') }}</h1>
            <div v-if="missing.length" class="mt-3 rounded-2xl border border-amber-200 bg-amber-50 p-4" role="status">
                <p class="flex items-center gap-1.5 text-[14px] font-bold text-amber-900"><AlertCircle :size="16" />{{ t('Before customers can book') }}</p>
                <ul class="mt-1.5 list-disc space-y-0.5 pl-5 text-[13.5px] text-amber-900">
                    <li v-for="m in missing" :key="m">{{ m }}</li>
                </ul>
            </div>
            <p v-else-if="savedModel !== 'slot'" class="mt-3 flex items-center gap-1.5 rounded-2xl bg-secondary/10 p-3 text-[13.5px] font-semibold text-secondary"><CheckCircle2 :size="16" />{{ t('Ready: customers can find and book you.') }}</p>

            <form class="mt-5 space-y-6" @submit.prevent="save">
                <section>
                    <h2 class="bs-h">{{ t('What kind of business') }}</h2>
                    <div v-if="locked" class="space-y-3">
                        <IconSelect :model-value="'c'" :options="[{ value: 'c', label: label(category, 'sector_label'), ...look(category.sector) }]" :label="t('Category')" disabled />
                        <IconSelect :model-value="'k'" :options="[{ value: 'k', label: label(category), ...look(category.sector, kindIcon(category.icon, category.sector)) }]" :label="t('Sub category')" disabled />
                        <p class="flex items-center gap-1.5 text-[12.5px] text-on-surface-variant"><Lock :size="13" />{{ t('Your business type is set. To change it, contact the Reservd team.') }}</p>
                    </div>
                    <div v-else class="space-y-3">
                        <IconSelect v-model="sector" @change="pickSector" :options="sectorRows" :label="t('Category')" :placeholder="t('Choose a category')" />
                        <IconSelect v-if="kindRows.length" :key="'sub-' + sector" v-model="f.category" :options="kindRows" :label="t('Sub category')" :placeholder="t('Choose a sub category')" />
                        <p class="text-[12.5px] text-on-surface-variant">{{ t('Choose carefully: once your business is sent for review, the type cannot be changed.') }}</p>
                    </div>
                    <p v-if="category && category.licence" class="mt-1.5 text-[12.5px] text-on-surface-variant">{{ t('This kind needs a licence checked by Reservd before customers can find you.') }}</p>
                </section>

                <template v-if="model !== 'slot'">
                    <section v-if="category?.capacity_label || fields.length">
                        <h2 class="bs-h">{{ t('Details') }}</h2>
                        <div class="grid grid-cols-2 gap-3">
                            <label v-if="category?.capacity_label" class="bs-l">{{ t(category.capacity_label) }}
                                <input v-model="f.capacity" class="input-field mt-1" inputmode="numeric" />
                            </label>
                            <template v-for="d in fields" :key="d.key">
                                <label v-if="d.type === 'number'" class="bs-l">{{ t(d.label) }}
                                    <input v-model="f.details[d.key]" class="input-field mt-1" inputmode="numeric" />
                                </label>
                                <label v-else-if="d.type === 'enum'" class="bs-l">{{ t(d.label) }}
                                    <select v-model="f.details[d.key]" class="input-field mt-1">
                                        <option :value="undefined">{{ t('Not said') }}</option>
                                        <option v-for="o in d.options" :key="o" :value="o">{{ t(optionWord(o)) }}</option>
                                    </select>
                                </label>
                                <label v-else-if="d.type === 'bool'" class="col-span-2 flex items-center gap-2 text-[14px] text-on-surface">
                                    <input v-model="f.details[d.key]" type="checkbox" class="h-5 w-5 accent-primary" />{{ t(d.label) }}
                                </label>
                                <label v-else class="bs-l col-span-2">{{ t(d.label) }}
                                    <input v-model="f.details[d.key]" class="input-field mt-1" maxlength="80" />
                                </label>
                            </template>
                        </div>
                    </section>

                    <section v-if="model === 'quote'">
                        <h2 class="bs-h">{{ t('Your work') }}</h2>
                        <div class="grid grid-cols-3 gap-3">
                            <label class="bs-l">{{ t('Events at once') }}<input v-model="f.service.eventsAtOnce" class="input-field mt-1" inputmode="numeric" /></label>
                            <label class="bs-l">{{ t('Price from ₹') }}<input v-model="f.service.priceFrom" class="input-field mt-1" inputmode="numeric" /></label>
                            <label class="bs-l">{{ t('Travel up to km') }}<input v-model="f.service.areaKm" class="input-field mt-1" inputmode="numeric" /></label>
                        </div>
                    </section>

                    <section v-if="model === 'appointment' || model === 'visit'">
                        <h2 class="bs-h">{{ t('Hours') }}</h2>
                        <div class="grid grid-cols-3 gap-3">
                            <label class="bs-l">{{ t('Opens') }}<input v-model="f.hours.openTime" class="input-field mt-1" placeholder="9:00" /></label>
                            <label class="bs-l">{{ t('Closes') }}<input v-model="f.hours.closeTime" class="input-field mt-1" placeholder="19:00" /></label>
                            <label v-if="model === 'appointment'" class="bs-l">{{ t('Customers at once') }}<input v-model="f.hours.atOnce" class="input-field mt-1" inputmode="numeric" /></label>
                            <label v-else class="bs-l">{{ t('Visits per window') }}<input v-model="f.hours.perWindow" class="input-field mt-1" inputmode="numeric" /></label>
                        </div>
                        <p class="bs-l mt-3">{{ t('Closed on') }}</p>
                        <div class="mt-1 flex flex-wrap gap-1.5">
                            <button v-for="(w, i) in WEEKDAYS" :key="w" type="button" :aria-pressed="f.hours.closedDays.includes(i)"
                                class="h-9 rounded-full border px-3 text-[13px] font-semibold" :class="f.hours.closedDays.includes(i) ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70 text-on-surface'" @click="toggleDay(i)">{{ w }}</button>
                        </div>
                        <label v-if="model === 'visit'" class="bs-l mt-3 block w-1/3">{{ t('Travel up to km') }}<input v-model="f.hours.areaKm" class="input-field mt-1" inputmode="numeric" /></label>
                        <template v-if="model === 'visit'">
                            <label class="mt-4 flex items-start gap-3 text-[14px] text-on-surface">
                                <input v-model="care.urgentOn" type="checkbox" class="mt-1 h-4 w-4 accent-primary" />
                                <span><span class="font-semibold">{{ t('Take urgent jobs today') }}</span><br /><span class="text-[12.5px] text-on-surface-variant">{{ t('Customers can ask for a visit as soon as possible, while you are open.') }}</span></span>
                            </label>
                            <template v-if="care.urgentOn">
                                <p class="bs-l mt-2">{{ t('You arrive within') }}</p>
                                <div class="mt-1 flex flex-wrap gap-1.5">
                                    <button v-for="m in [60, 90, 120]" :key="m" type="button" :aria-pressed="care.minutes === m"
                                        class="h-9 rounded-full border px-3 text-[13px] font-semibold" :class="care.minutes === m ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70 text-on-surface'"
                                        @click="care.minutes = m">{{ t(durationWord(m)) }}</button>
                                </div>
                                <label class="bs-l mt-2 block w-1/2">{{ t('Urgent charge (₹)') }}<input v-model="care.fee" class="input-field mt-1" inputmode="numeric" placeholder="0" /></label>
                                <p class="mt-1 text-[12px] text-on-surface-variant">{{ t('Added to the bill. 0 for none, up to ₹2000.') }}</p>
                            </template>
                            <p class="bs-l mt-4">{{ t('Repeat visits') }}</p>
                            <div class="mt-1 flex flex-wrap gap-1.5">
                                <button v-for="m in [3, 6]" :key="m" type="button" :aria-pressed="care.repeat.includes(m)"
                                    class="h-9 rounded-full border px-3 text-[13px] font-semibold" :class="care.repeat.includes(m) ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70 text-on-surface'"
                                    @click="toggleRepeat(m)">{{ t('Every {0} months').replace('{0}', m) }}</button>
                            </div>
                            <p class="mt-1 text-[12px] text-on-surface-variant">{{ t('For RO or pest control: customers are reminded a week before the next visit is due.') }}</p>
                        </template>
                        <template v-if="canPeople">
                            <p class="mt-4 text-[14px] font-semibold text-on-surface">{{ t('Who takes bookings?') }}</p>
                            <p class="text-[12.5px] text-on-surface-variant">{{ team.people.length ? t('Each person serves one customer at a time, so this sets how many can book at once.') : t('Optional. Add the people who serve customers, and customers can pick one or anyone free.') }}</p>
                            <div v-for="(p, i) in team.people" :key="i" class="mt-2 flex items-center gap-2">
                                <input v-model="p.name" class="input-field flex-1" maxlength="40" :placeholder="t('Name')" />
                                <button type="button" class="rounded-full p-2 hover:bg-surface-container" :aria-label="t('Remove')" @click="team.people.splice(i, 1)"><Trash2 :size="16" /></button>
                            </div>
                            <button v-if="team.people.length < 10" type="button" class="mt-2 inline-flex items-center gap-1 text-[13.5px] font-bold text-primary" @click="team.people.push({ id: null, name: '' })"><Plus :size="15" />{{ t('Add a person') }}</button>
                            <p class="bs-l mt-4">{{ t('Gap between customers') }}</p>
                            <div class="mt-1 flex flex-wrap gap-1.5">
                                <button v-for="g in GAPS" :key="g" type="button" :aria-pressed="team.gap === g"
                                    class="h-9 rounded-full border px-3 text-[13px] font-semibold" :class="team.gap === g ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70 text-on-surface'"
                                    @click="team.gap = g">{{ g ? t('{0} min').replace('{0}', g) : t('None') }}</button>
                            </div>
                            <p class="mt-1 text-[12px] text-on-surface-variant">{{ t('Kept free after each customer, for cleaning or setting up.') }}</p>
                        </template>
                        <template v-if="canTokens">
                            <label class="mt-4 flex items-start gap-3 text-[14px] text-on-surface">
                                <input v-model="tokens.on" type="checkbox" class="mt-1 h-4 w-4 accent-primary" />
                                <span><span class="font-semibold">{{ t('Give tokens instead of times') }}</span><br /><span class="text-[12.5px] text-on-surface-variant">{{ t('Patients take a token number for a session and see an estimated time. You call them in order.') }}</span></span>
                            </label>
                            <template v-if="tokens.on">
                                <label class="bs-l mt-3 block w-1/2">{{ t('Minutes per patient') }}<input v-model="tokens.minutes" class="input-field mt-1" inputmode="numeric" /></label>
                                <div v-for="(x, i) in tokens.sessions" :key="i" class="mt-2 grid grid-cols-[1.3fr_1fr_1fr_0.75fr_auto] items-end gap-1.5">
                                    <label class="bs-l">{{ t('Session') }}<input v-model="x.name" class="input-field mt-1 !px-2" /></label>
                                    <label class="bs-l">{{ t('Starts') }}<input v-model="x.start" class="input-field mt-1 !px-1 text-center" placeholder="9:00" /></label>
                                    <label class="bs-l">{{ t('Ends') }}<input v-model="x.end" class="input-field mt-1 !px-1 text-center" placeholder="13:00" /></label>
                                    <label class="bs-l">{{ t('Tokens') }}<input v-model="x.limit" class="input-field mt-1 !px-1 text-center" inputmode="numeric" /></label>
                                    <button type="button" class="mb-1 rounded-full p-2 hover:bg-surface-container disabled:opacity-30" :disabled="tokens.sessions.length < 2" :aria-label="t('Remove')" @click="tokens.sessions.splice(i, 1)"><Trash2 :size="16" /></button>
                                </div>
                                <button v-if="tokens.sessions.length < 3" type="button" class="mt-2 inline-flex items-center gap-1 text-[13.5px] font-bold text-primary" @click="tokens.sessions.push({ name: '', start: '14:00', end: '16:00', limit: '20' })"><Plus :size="15" />{{ t('Add a session') }}</button>
                            </template>
                        </template>
                    </section>

                    <section v-if="model === 'session' || model === 'quote'">
                        <h2 class="bs-h">{{ t('Terms') }}</h2>
                        <div class="grid grid-cols-2 gap-3">
                            <label class="bs-l">{{ t('Advance to book (%)') }}<input v-model="f.advancePercent" class="input-field mt-1" inputmode="numeric" /></label>
                            <label class="bs-l">{{ t('Balance due, days before') }}<input v-model="f.balanceDueDays" class="input-field mt-1" inputmode="numeric" /></label>
                        </div>
                        <label class="mt-3 flex items-center gap-2 text-[14px] text-on-surface"><input v-model="f.balanceOnline" type="checkbox" class="h-5 w-5 accent-primary" />{{ t('Customers can pay the balance online') }}</label>
                        <label v-if="model === 'session'" class="mt-2 flex items-center gap-2 text-[14px] text-on-surface"><input v-model="f.instantBooking" type="checkbox" class="h-5 w-5 accent-primary" />{{ t('Take bookings straight away (no enquiry first)') }}</label>
                    </section>

                    <section>
                        <h2 class="bs-h">GST</h2>
                        <label class="flex items-center gap-2 text-[14px] text-on-surface"><input v-model="f.gstRegistered" type="checkbox" class="h-5 w-5 accent-primary" />{{ t('Registered for GST') }}</label>
                        <label v-if="f.gstRegistered" class="bs-l mt-2 block">GSTIN<input v-model="f.gstin" class="input-field mt-1 uppercase" maxlength="15" /></label>
                        <p v-if="gstWaiting" class="mt-2 flex items-center gap-1.5 rounded-xl bg-amber-100/70 px-3 py-2 text-[12.5px] font-semibold text-amber-900"><Hourglass :size="14" />{{ t('GST change waiting for Reservd approval') }}</p>
                        <p v-else-if="setup?.type_locked" class="mt-1.5 text-[12px] text-on-surface-variant">{{ t('Once listed, GST changes are checked by the Reservd team.') }}</p>
                    </section>
                </template>

                <button type="submit" class="btn-primary w-full" :disabled="busy">{{ busy ? t('Saving…') : t('Save setup') }}</button>
            </form>

            <!-- Sessions and special dates: places booked by the session -->
            <template v-if="hasSessions">
                <section class="mt-8">
                    <div class="flex items-center justify-between">
                        <h2 class="bs-h mb-0">{{ t('Sessions') }}</h2>
                        <button type="button" class="bs-add" @click="openSession()"><Plus :size="15" />{{ t('Add') }}</button>
                    </div>
                    <p class="mt-0.5 text-[12.5px] text-on-surface-variant">{{ t('Each is booked on its own: Morning, Evening, Full day…') }}</p>
                    <ul class="mt-2 divide-y divide-surface-variant/40 rounded-2xl border border-surface-variant/50">
                        <li v-for="s in setup.sessions.filter(x => x.active !== false)" :key="s.id" class="flex items-center gap-3 p-3.5">
                            <div class="min-w-0 flex-1">
                                <p class="text-[15px] font-semibold text-on-surface">{{ s.name }}</p>
                                <p class="text-[12.5px] text-on-surface-variant">{{ sessionHours(s) }}<template v-if="s.sub_court_id"> · {{ setup.spaces.find(x => x.id === s.sub_court_id)?.name }}</template></p>
                            </div>
                            <p class="text-[15px] font-bold text-on-surface">{{ rupees(s.price) }}</p>
                            <button type="button" class="bs-icon" :aria-label="`Change ${s.name}`" @click="openSession(s)"><Pencil :size="15" /></button>
                            <button type="button" class="bs-icon text-error" :aria-label="`Remove ${s.name}`" :disabled="busy" @click="removeSession(s)"><Trash2 :size="15" /></button>
                        </li>
                        <li v-if="!setup.sessions.some(x => x.active !== false)" class="p-4 text-[13.5px] text-on-surface-variant">{{ t('No sessions yet.') }}</li>
                    </ul>
                    <button v-if="offersWedding" type="button" class="btn-secondary mt-3 w-full" @click="openWedding">{{ t('Add a wedding package') }}</button>
                </section>

                <section class="mt-8">
                    <div class="flex items-center justify-between">
                        <h2 class="bs-h mb-0">{{ t('Special dates') }}</h2>
                        <button type="button" class="bs-add" :disabled="!setup.sessions.length" @click="openRate"><Plus :size="15" />{{ t('Add') }}</button>
                    </div>
                    <p class="mt-0.5 text-[12.5px] text-on-surface-variant">{{ t('Muhurtham days, festivals, off season: a price or a percent up or down.') }}</p>
                    <ul class="mt-2 divide-y divide-surface-variant/40 rounded-2xl border border-surface-variant/50">
                        <li v-for="r in setup.rates" :key="r.id" class="flex items-center gap-3 p-3.5">
                            <div class="min-w-0 flex-1">
                                <p class="text-[14.5px] font-semibold text-on-surface">{{ rateDates(r) }}<template v-if="r.label"> · {{ r.label }}</template></p>
                                <p class="text-[12.5px] text-on-surface-variant">{{ r.session_id ? sessionName(r.session_id) : t('Every session') }}</p>
                            </div>
                            <p class="text-[14.5px] font-bold text-on-surface">{{ t(rateWords(r)) }}</p>
                            <button type="button" class="bs-icon text-error" :aria-label="t('Remove this rate')" :disabled="busy" @click="removeRate(r)"><Trash2 :size="15" /></button>
                        </li>
                        <li v-if="!setup.rates.length" class="p-4 text-[13.5px] text-on-surface-variant">{{ t('No special dates.') }}</li>
                    </ul>
                </section>
            </template>

            <div v-if="savedModel === 'appointment' || savedModel === 'visit' || savedModel === 'class'" class="mt-8 rounded-2xl bg-surface-container-low p-4 text-[13.5px] text-on-surface-variant">
                {{ savedModel === 'class' ? t('Batches, students and fees are on the Classes page.') : t('The services customers choose are on the Menu page.') }}
                <router-link :to="`/my-venues/${id}/${savedModel === 'class' ? 'classes' : 'menu'}`" class="font-bold text-primary underline">{{ savedModel === 'class' ? t('Open Classes') : t('Open the menu') }}</router-link>
            </div>
            <div class="mt-6 flex flex-wrap gap-2">
                <button type="button" class="bs-add" @click="router.push(`/my-venues/${id}/edit`)">{{ t('Name, photos and location') }}</button>
                <button v-if="savedModel === 'session' || savedModel === 'quote'" type="button" class="bs-add" @click="router.push(`/my-venues/${id}/month`)">{{ t('Calendar and diary') }}</button>
                <button v-if="setup.licence?.needed" type="button" class="bs-add" @click="router.push(`/my-venues/${id}/licence`)">{{ t('Licence') }}</button>
            </div>
        </template>

        <!-- Session sheet -->
        <Teleport to="body">
            <div v-if="sessionForm" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="sessionForm = null">
                <form role="dialog" aria-modal="true" aria-labelledby="bss-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="saveSession">
                    <div class="flex items-start justify-between">
                        <h2 id="bss-h" class="text-[20px] font-bold text-on-surface">{{ sessionForm.id ? t('Change session') : t('Add a session') }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="sessionForm = null"><X :size="20" /></button>
                    </div>
                    <label class="bs-l mt-3 block">{{ t('Name') }}<input v-model="sessionForm.name" class="input-field mt-1" maxlength="40" :placeholder="t('Morning')" /></label>
                    <div class="mt-3 grid grid-cols-3 gap-3">
                        <label class="bs-l">{{ t('Starts') }}<input v-model="sessionForm.start" class="input-field mt-1" placeholder="6" /></label>
                        <label class="bs-l">{{ t('Ends') }}<input v-model="sessionForm.end" class="input-field mt-1" placeholder="15" /></label>
                        <label class="bs-l">{{ t('Price ₹') }}<input v-model="sessionForm.price" class="input-field mt-1" inputmode="numeric" /></label>
                    </div>
                    <label class="mt-3 flex items-start gap-3 text-[14px] text-on-surface">
                        <input v-model="sessionForm.dayBefore" type="checkbox" class="mt-1 h-4 w-4 accent-primary" />
                        <span><span class="font-semibold">{{ t('Starts the day before') }}</span><br /><span class="text-[12.5px] text-on-surface-variant">{{ t('For a wedding: the reception the evening before, the muhurtham on the date booked.') }}</span></span>
                    </label>
                    <p v-if="sessionForm.dayBefore && cleanClock(sessionForm.start) && cleanClock(sessionForm.end)" class="mt-1.5 text-[12.5px] text-on-surface-variant">{{ t('Starts at {0} the day before and ends at {1} on the date booked. Prices for that date apply.').replace('{0}', hour12(cleanClock(sessionForm.start))).replace('{1}', hour12(cleanClock(sessionForm.end))) }}</p>
                    <p v-else-if="cleanClock(sessionForm.start) && cleanClock(sessionForm.end)" class="mt-1.5 text-[12.5px] text-on-surface-variant">{{ sessionHours({ start_time: cleanClock(sessionForm.start), end_time: cleanClock(sessionForm.end), ends_next_day: cleanClock(sessionForm.end) <= cleanClock(sessionForm.start) }) }}</p>
                    <label v-if="setup.spaces.length" class="bs-l mt-3 block">{{ t('Hall or space') }}
                        <select v-model="sessionForm.spaceId" class="input-field mt-1"><option value="">{{ t('The whole place') }}</option><option v-for="sp in setup.spaces" :key="sp.id" :value="sp.id">{{ sp.name }}</option></select>
                    </label>
                    <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ t('Save session') }}</button>
                </form>
            </div>
            <div v-if="rateForm" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="rateForm = null">
                <form role="dialog" aria-modal="true" aria-labelledby="bsr-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="saveRate">
                    <div class="flex items-start justify-between">
                        <h2 id="bsr-h" class="text-[20px] font-bold text-on-surface">{{ t('Add a special date') }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="rateForm = null"><X :size="20" /></button>
                    </div>
                    <div class="mt-3 grid grid-cols-2 gap-3">
                        <label class="bs-l">{{ t('From') }}<input v-model="rateForm.from" type="date" class="input-field mt-1" /></label>
                        <label class="bs-l">{{ t('To (optional)') }}<input v-model="rateForm.to" type="date" class="input-field mt-1" /></label>
                    </div>
                    <label class="bs-l mt-3 block">{{ t('Session') }}
                        <select v-model="rateForm.sessionId" class="input-field mt-1"><option value="">{{ t('Every session') }}</option><option v-for="s in setup.sessions" :key="s.id" :value="s.id">{{ s.name }}</option></select>
                    </label>
                    <div class="mt-3 flex gap-2" role="radiogroup" :aria-label="t('Kind of rate')">
                        <button v-for="m in [['price', 'A price'], ['percent', 'A percent']]" :key="m[0]" type="button" role="radio" :aria-checked="rateForm.mode === m[0]"
                            class="h-9 rounded-full border px-4 text-[13px] font-semibold" :class="rateForm.mode === m[0] ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70'" @click="rateForm.mode = m[0]">{{ m[1] }}</button>
                    </div>
                    <div class="mt-3 grid grid-cols-2 gap-3">
                        <label class="bs-l">{{ rateForm.mode === 'price' ? t('Price ₹') : t('Percent (−20 for 20% off)') }}<input v-model="rateForm.value" class="input-field mt-1" inputmode="numeric" /></label>
                        <label class="bs-l">{{ t('Label (optional)') }}<input v-model="rateForm.label" class="input-field mt-1" maxlength="40" :placeholder="t('Muhurtham')" /></label>
                    </div>
                    <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ t('Add') }}</button>
                </form>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.bs-h { @apply mb-2 text-[16px] font-bold text-on-surface; }
.bs-l { @apply text-[12.5px] font-semibold text-on-surface-variant; }
.bs-add { @apply inline-flex h-9 items-center gap-1 rounded-full border border-surface-variant/70 px-3.5 text-[13px] font-bold text-on-surface disabled:opacity-40; }
.bs-icon { @apply flex h-9 w-9 items-center justify-center rounded-full hover:bg-surface-container disabled:opacity-40; }
</style>
