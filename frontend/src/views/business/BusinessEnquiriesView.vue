<script setup>
import { t } from '../../i18n'
// Enquiries (/my-venues/:id/enquiries): halls and services get asked for a price. The business
// sends a quote (the dates are held for the customer while it is open) or declines. Same as
// the Partner app's enquiries screen (GET /places/:id/enquiries, POST /enquiries/:id/quote|decline).
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import axios from 'axios'
import { CalendarCheck, Home, Phone, Send, X } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import { enquiryRows, enquiryDates, enquiryStatusWord, quoteBody, untilWords, QUOTE_HOURS } from '../../utils/business'
import { rupees } from '../../utils/format'

const route = useRoute()
const toast = useToastStore()
const id = computed(() => route.params.id)
const open = ref(true)
const rows = ref(null)
const failed = ref('')
const busy = ref(false)
const placeName = ref('')

async function load() {
    failed.value = ''
    rows.value = null
    try {
        const res = await axios.get(`/places/${id.value}/enquiries`, { params: { status: open.value ? 'open' : 'all' } })
        rows.value = enquiryRows(res.data, open.value)
    } catch (e) {
        failed.value = e.response?.status === 404 ? 'Only the owner and staff who handle bookings can see enquiries.' : 'Could not load enquiries.'
    }
}
onMounted(() => {
    load()
    axios.get(`/courts/${id.value}`).then(r => { placeName.value = (r.data.court ?? r.data)?.name || '' }).catch(() => {})
})
watch(open, load)

const fail = (e, fallback) => toast.error(e.response?.data?.message || e.response?.data?.error || fallback)
const longDay = (d) => new Date(`${d}T00:00:00`).toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' })
const clock = (t) => new Date(String(t).replace(' ', 'T')).toLocaleString('en-IN', { weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' })
const tone = (s) => ({ new: 'bg-primary/10 text-primary', quoted: 'bg-amber-100 text-amber-900', booked: 'bg-secondary/10 text-secondary' }[s] || 'bg-slate-100 text-slate-600')

// ── Quote and decline sheets ──────────────────────────────────────────────
const quoting = ref(null)
const q = reactive({ price: '', note: '', hours: 48, token: '' })
function openQuote(e) {
    quoting.value = e
    Object.assign(q, { price: e.quote?.price ? String(e.quote.price) : '', note: e.quote?.note || '', hours: 48, token: e.quote?.token ? String(e.quote.token) : '' })
}
async function sendQuote() {
    const r = quoteBody(q)
    if (r.error) { toast.error(r.error); return }
    busy.value = true
    try {
        const res = await axios.post(`/enquiries/${quoting.value.id}/quote`, r.body)
        toast.success(res.data?.message || 'Quote sent.')
        quoting.value = null
        await load()
    } catch (e) { fail(e, 'Could not send the quote.') } finally { busy.value = false }
}
// ── Site visit (home work): when the business comes to see the site ────────
const visiting = ref(null)
const vf = reactive({ date: '', time: '09:00' })
const visitTimes = Array.from({ length: 29 }, (_, i) => `${String(7 + Math.floor(i / 2)).padStart(2, '0')}:${i % 2 ? '30' : '00'}`)
const timeWord = (hm) => new Date(`2000-01-01T${hm}:00`).toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit' })
function visitDaysFor(e) {
    const first = (e.sessions || []).map(s => s.date).sort()[0] || '9999-12-31'
    const now = new Date()
    const out = []
    for (let i = 0; i <= 14; i++) {
        const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + i)
        const key = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
        if (key <= first) out.push(key)
    }
    return out
}
const chipDay = (d) => new Date(`${d}T00:00:00`).toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short' })
const visitDays = computed(() => (visiting.value ? visitDaysFor(visiting.value) : []))
function openVisit(e) {
    visiting.value = e
    const v = e.site_visit || {}
    const days = visitDaysFor(e)
    const want = (v.at || '').slice(0, 10) || v.wanted_on || ''
    Object.assign(vf, {
        date: days.includes(want) ? want : days[0] || '',
        time: v.at ? v.at.slice(11, 16) : ({ afternoon: '12:00', evening: '16:00' }[v.window] || '09:00'),
    })
}
async function sendVisit() {
    if (!vf.date) return
    busy.value = true
    try {
        const res = await axios.post(`/enquiries/${visiting.value.id}/visit`, { at: `${vf.date} ${vf.time}` })
        toast.success(res.data?.message || 'Visit time sent.')
        visiting.value = null
        await load()
    } catch (e) { fail(e, 'Could not set the visit.') } finally { busy.value = false }
}
const declining = ref(null)
const reason = ref('')
async function decline() {
    busy.value = true
    try {
        await axios.post(`/enquiries/${declining.value.id}/decline`, { reason: reason.value.trim() })
        toast.success('Enquiry declined.')
        declining.value = null
        reason.value = ''
        await load()
    } catch (e) { fail(e, 'Could not decline the enquiry.') } finally { busy.value = false }
}
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="placeName">{{ placeName }}</span></Teleport>
        <h1 class="text-[22px] font-bold text-on-surface">{{ t('Enquiries') }}</h1>
        <div class="mt-3 flex gap-2" role="tablist" :aria-label="t('Which enquiries')">
            <button v-for="tb in [[true, 'Waiting for you'], [false, 'Closed']]" :key="String(tb[0])" type="button" role="tab" :aria-selected="open === tb[0]"
                class="h-9 rounded-full border px-4 text-[13px] font-semibold" :class="open === tb[0] ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70 text-on-surface'" @click="open = tb[0]">{{ t(tb[1]) }}</button>
        </div>

        <div v-if="failed" class="mt-4 rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ failed }}</p>
            <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="!rows" class="mt-4 space-y-3"><div v-for="i in 3" :key="i" class="h-28 animate-pulse rounded-2xl bg-surface-container" /></div>
        <p v-else-if="!rows.length" class="mt-4 rounded-2xl bg-surface-container-low p-6 text-center text-[14px] text-on-surface-variant">
            {{ open ? t('No enquiries waiting. Customers’ enquiries appear here.') : t('No closed enquiries yet.') }}
        </p>

        <ul v-else class="mt-4 space-y-3">
            <li v-for="e in rows" :key="e.id" class="rounded-2xl border border-surface-variant/50 p-4 text-[13.5px]">
                <div class="flex items-start justify-between gap-3">
                    <p class="text-[15px] font-bold text-on-surface">{{ e.customer?.name || t('Customer') }}<template v-if="e.event_type"> · {{ e.event_type }}</template></p>
                    <span class="shrink-0 rounded-full px-2 py-0.5 text-[11.5px] font-bold" :class="tone(e.status)">{{ t(enquiryStatusWord(e.status)) }}</span>
                </div>
                <p v-for="[date, names] in enquiryDates(e)" :key="date" class="mt-1 font-semibold text-on-surface">{{ longDay(date) }}<template v-if="names.length"> · {{ names.join(', ') }}</template></p>
                <p v-if="e.guests" class="text-on-surface-variant">{{ e.guests }} {{ t('guests') }}</p>
                <p v-if="e.venue" class="text-on-surface-variant">{{ t('At') }} {{ e.venue }}</p>
                <p v-if="e.site_visit" class="mt-1.5 flex items-center gap-1.5 font-bold" :class="e.site_visit.at ? 'text-secondary' : 'text-amber-800'">
                    <Home :size="15" />
                    <template v-if="e.site_visit.at">{{ t('Site visit: {0}, {1}').replace('{0}', clock(e.site_visit.at)).replace(', {1}', '') }}</template>
                    <template v-else>{{ t('Asks for a site visit first: {0}, {1}').replace('{0}', longDay(e.site_visit.wanted_on)).replace('{1}', t(e.site_visit.window || '')) }}</template>
                </p>
                <p v-if="e.message" class="mt-1.5 italic text-on-surface-variant">“{{ e.message }}”</p>
                <template v-if="e.quote">
                    <p class="mt-2 font-bold text-on-surface">{{ t('Your quote:') }} {{ rupees(e.quote.price) }}<template v-if="e.quote.token"> · {{ t('token') }} {{ rupees(e.quote.token) }}</template></p>
                    <p v-if="e.status === 'quoted' && e.quote.expires_at" class="text-[12.5px] text-on-surface-variant">{{ t('Dates held for them until') }} {{ clock(e.quote.expires_at) }}</p>
                </template>
                <div class="mt-2.5 flex flex-wrap gap-2">
                    <a v-if="e.customer?.phone" :href="`tel:${e.customer.phone}`" class="be-btn"><Phone :size="14" />{{ t('Call') }}</a>
                    <template v-if="e.status === 'new' || e.status === 'quoted'">
                        <button v-if="e.can_set_visit" type="button" class="be-btn" :disabled="busy" @click="openVisit(e)"><CalendarCheck :size="14" />{{ e.site_visit?.at ? t('Change visit') : t('Set visit time') }}</button>
                        <button type="button" class="be-btn border-on-surface bg-on-surface text-white" :disabled="busy" @click="openQuote(e)"><Send :size="14" />{{ e.status === 'quoted' ? t('New quote') : t('Send quote') }}</button>
                        <button type="button" class="be-btn text-error" :disabled="busy" @click="declining = e; reason = ''">{{ t('Decline') }}</button>
                    </template>
                    <router-link v-if="e.status === 'booked'" :to="`/my-venues/${id}/month`" class="be-btn">{{ t('See it in the calendar') }}</router-link>
                </div>
                <p class="mt-2 text-[11.5px] text-on-surface-variant">{{ t('Asked') }} {{ untilWords(e.created_at) }}</p>
            </li>
        </ul>

        <Teleport to="body">
            <div v-if="quoting" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="quoting = null">
                <form role="dialog" aria-modal="true" aria-labelledby="beq-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="sendQuote">
                    <div class="flex items-start justify-between">
                        <h2 id="beq-h" class="text-[20px] font-bold text-on-surface">{{ t('Send a quote') }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="quoting = null"><X :size="20" /></button>
                    </div>
                    <p class="mt-1 text-[13px] text-on-surface-variant">{{ t('The price for everything they asked. The dates are held for them while the quote is open.') }}</p>
                    <label class="be-l mt-3 block">{{ t('Total price (₹)') }}<input v-model="q.price" class="input-field mt-1" inputmode="numeric" /></label>
                    <label class="be-l mt-3 block">{{ t('Note (optional)') }}<textarea v-model="q.note" class="input-field mt-1 min-h-[64px]" maxlength="300" :placeholder="t('What the price includes')" /></label>
                    <p class="be-l mt-3">{{ t('Valid for') }}</p>
                    <div class="mt-1 flex flex-wrap gap-2" role="radiogroup" :aria-label="t('Valid for')">
                        <button v-for="h in QUOTE_HOURS" :key="h" type="button" role="radio" :aria-checked="q.hours === h"
                            class="h-9 whitespace-nowrap rounded-full border px-3.5 text-[13px] font-semibold" :class="q.hours === h ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70'" @click="q.hours = h">{{ h >= 168 ? t('{0} days').replace('{0}', h / 24) : `${h} ${t('hours')}` }}</button>
                    </div>
                    <p class="mt-1 text-[12px] text-on-surface-variant">{{ t('7 or 14 days: for peak dates booked months ahead, while the family decides.') }}</p>
                    <label class="be-l mt-3 block">{{ t('Token to book the date (optional, ₹)') }}<input v-model="q.token" class="input-field mt-1" inputmode="numeric" /></label>
                    <p class="mt-1 text-[12px] text-on-surface-variant">{{ t('For peak muhurtham dates: the family pays this instead of the usual advance, and the rest is the balance. At least ₹500.') }}</p>
                    <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ busy ? t('Sending…') : t('Send') }}</button>
                </form>
            </div>
            <div v-if="visiting" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="visiting = null">
                <form role="dialog" aria-modal="true" aria-labelledby="bev-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="sendVisit">
                    <div class="flex items-start justify-between">
                        <h2 id="bev-h" class="text-[20px] font-bold text-on-surface">{{ t('Site visit') }}</h2>
                        <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" :aria-label="t('Close')" @click="visiting = null"><X :size="20" /></button>
                    </div>
                    <p class="mt-1 text-[13px] text-on-surface-variant">{{ visiting.site_visit?.wanted_on
                        ? t('They asked for {0}, {1}. Pick when you will come; send the price after the visit.').replace('{0}', longDay(visiting.site_visit.wanted_on)).replace('{1}', t(visiting.site_visit.window || ''))
                        : t('Pick when you will come to see the site; send the price after the visit.') }}</p>
                    <p v-if="!visitDays.length" class="mt-2 text-[13px] font-semibold text-error">{{ t('The work starts too soon for a visit.') }}</p>
                    <p class="be-l mt-3">{{ t('Day') }}</p>
                    <div class="mt-1 flex flex-wrap gap-2" role="radiogroup" :aria-label="t('Day')">
                        <button v-for="d in visitDays" :key="d" type="button" role="radio" :aria-checked="vf.date === d"
                            class="h-9 whitespace-nowrap rounded-full border px-3.5 text-[13px] font-semibold" :class="vf.date === d ? 'border-on-surface bg-on-surface text-white' : 'border-surface-variant/70'" @click="vf.date = d">{{ chipDay(d) }}</button>
                    </div>
                    <label class="be-l mt-3 block">{{ t('Time') }}
                        <select v-model="vf.time" class="input-field mt-1"><option v-for="h in visitTimes" :key="h" :value="h">{{ timeWord(h) }}</option></select>
                    </label>
                    <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy || !vf.date">{{ busy ? t('Sending…') : t('Send visit time') }}</button>
                </form>
            </div>
            <div v-if="declining" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="declining = null">
                <form role="dialog" aria-modal="true" aria-labelledby="bed-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="decline">
                    <h2 id="bed-h" class="text-[20px] font-bold text-on-surface">{{ t('Decline this enquiry?') }}</h2>
                    <p class="mt-1 text-[13px] text-on-surface-variant">{{ t('The customer is told, and any dates held for them are free again.') }}</p>
                    <label class="be-l mt-3 block">{{ t('Reason (optional)') }}<input v-model="reason" class="input-field mt-1" maxlength="200" :placeholder="t('Those dates are booked')" /></label>
                    <div class="mt-5 grid grid-cols-2 gap-2">
                        <button type="button" class="btn-secondary" @click="declining = null">{{ t('Keep') }}</button>
                        <button type="submit" class="btn-primary !bg-error" :disabled="busy">{{ t('Decline') }}</button>
                    </div>
                </form>
            </div>
        </Teleport>
    </div>
</template>

<style scoped>
.be-btn { @apply inline-flex h-9 items-center gap-1 rounded-full border border-surface-variant/70 px-3.5 text-[13px] font-bold disabled:opacity-40; }
.be-l { @apply text-[12.5px] font-semibold text-on-surface-variant; }
</style>
