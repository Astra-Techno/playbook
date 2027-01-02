<script setup>
// Booking a time at a salon or clinic (appointment), or an arrival window for a home visit:
// pick services from the menu, a day, then a time; a note, and for a visit the address and
// the spot on the map. Nothing is paid online: the customer pays at the shop or after the work.
import { computed, nextTick, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { Check, X, LocateFixed, Info, Clock, Zap } from 'lucide-vue-next'
import { useAuthStore } from '../../stores/auth'
import { useToastStore } from '../../stores/toast'
import { rupees, clock, clockRange } from '../../utils/format'
import { savedSpot } from '../../utils/where'
import {
    maxServices, linkFill, menuOf, closedDaysOf, bookingDays, firstOpenDay, picked, freeTimes, timeGroups, slotHours, openHour, noTimesReason,
    bookBody, windowsOf, noWindowsReason, reach, reachLine, addressError, visitBookBody, durationWord, ymd,
    isDropOff, offersPickup, readyAbout, isTokenClinic, tokenDaysAhead, tokenSessions, tokenSessionLine, tokenBody, peopleOf, withWhom, prepNotes, bookByLine, urgentOf, repeatsOffered, urgentLine, repeatWord,
    startPicks, againIds,
} from '../../utils/timeslots'
import { weekday } from '../../utils/when'
import { t } from '../../i18n'
import SpotPicker from './SpotPicker.vue'
import AskBox from './AskBox.vue'

const props = defineProps({ place: { type: Object, required: true }, hours: { type: Object, required: true }, visit: Boolean })
const auth = useAuthStore()
const toast = useToastStore()
const route = useRoute()
const router = useRouter()

const menu = computed(() => menuOf(props.hours))
const closed = computed(() => closedDaysOf(props.hours))
// A clinic that gives tokens: a session instead of a time; services are optional.
const tokens = computed(() => !props.visit && isTokenClinic(props.hours))
const session = ref(null)
// A salon that lists its people: one of them, or anyone free (null).
const people = computed(() => (props.visit || tokens.value ? [] : peopleOf(props.hours)))
const person = ref(null)
const whom = computed(() => (people.value.length ? withWhom(people.value, person.value, t) : ''))
const sessions = computed(() => tokenSessions(reply.value))
const chosenSession = computed(() => sessions.value.find(x => x.no === session.value) || null)
const sessionAbout = computed(() => (chosenSession.value ? t('about {0}').replace('{0}', clock(String(chosenSession.value.next_time).slice(11, 16))) : ''))
const days = computed(() => bookingDays(closed.value, new Date(), tokens.value ? tokenDaysAhead + 1 : 14))
const ids = ref([])
const day = ref(firstOpenDay(closed.value))
const reply = ref(null)
const loading = ref(false)
const time = ref(null)
const sheet = ref(false)
const busy = ref(false)
const note = ref('')
const address = ref('')
const spot = ref(null)
const source = ref('')
const locating = ref(false)
// A garage: the vehicle is dropped off, maybe picked up from an address and brought back.
const dropOff = computed(() => !props.visit && isDropOff(props.hours))
const pickupOn = computed(() => !props.visit && offersPickup(props.hours))
const pickMeUp = ref(false)
const pickupAddress = ref('')
const dropBack = ref(true)
const readyWord = computed(() => (time.value ? t('ready by about {0}').replace('{0}', readyAbout(time.value, choice.value.minutes)) : ''))
let request = 0

const choice = computed(() => picked(menu.value, ids.value))
// How to get ready for the services picked, and how late they can start.
const prep = computed(() => prepNotes(choice.value.items))
const bookBy = computed(() => (props.visit || tokens.value ? '' : bookByLine(reply.value, t)))
const times = computed(() => (props.visit ? windowsOf(reply.value).filter(w => w.free).map(w => w.from) : freeTimes(reply.value)))
const hours = computed(() => (props.visit ? [] : slotHours(reply.value)))
const hourPick = ref(null) // index of the hour shown; null opens one with free times
const shownHour = computed(() => Math.min(Math.max(hourPick.value ?? openHour(hours.value, time.value), 0), Math.max(hours.value.length - 1, 0)))
const quarters = computed(() => hours.value[shownHour.value]?.times || [])
// Salons, garages and clinics by time: a day, then that day's free times; a tap books.
const quickMode = computed(() => !props.visit && !tokens.value)
const groups = computed(() => (quickMode.value ? timeGroups(freeTimes(reply.value)) : []))
const freeWord = (n) => (n ? `${n} ${t('free')}` : t('Full'))
const windows = computed(() => windowsOf(reply.value))
const reason = computed(() => (props.visit ? noWindowsReason(reply.value) : noTimesReason(reply.value)))
const chosenWindow = computed(() => windows.value.find(w => w.from === time.value))
// Today, as soon as possible; and how often, for an RO or pest-control visit.
const urgent = computed(() => (props.visit ? urgentOf(reply.value) : null))
const urgentOn = computed(() => props.visit && time.value === 'urgent' && !!urgent.value)
const urgentFee = computed(() => (urgentOn.value ? Number(urgent.value.fee) || 0 : 0))
const repeats = computed(() => (props.visit ? repeatsOffered(reply.value) : []))
const repeat = ref(null)
const far = computed(() => reach({ fromLat: props.place.lat, fromLng: props.place.lng, lat: spot.value?.lat, lng: spot.value?.lng, areaKm: props.hours.area_km }))
const dayWord = (d) => (ymd(d) === ymd(new Date()) ? t('Today') : weekday(d.getDay()))

function toggle(m) {
    const id = Number(m.id)
    if (ids.value.includes(id)) ids.value = ids.value.filter(x => x !== id)
    else if (ids.value.length >= maxServices) toast.error(`Choose up to ${maxServices}`)
    else ids.value = [...ids.value, id]
}

async function loadTimes() {
    const mine = ++request
    if (!ids.value.length && !tokens.value) { reply.value = null; return }
    loading.value = true
    try {
        const res = tokens.value
            ? await axios.get(`/places/${props.place.id}/tokens`, { params: { date: ymd(day.value) } })
            : await axios.get(`/places/${props.place.id}/${props.visit ? 'windows' : 'slots'}`, { params: { date: ymd(day.value), services: ids.value.join(','), ...(person.value != null ? { person: person.value } : {}) } })
        if (mine !== request) return
        reply.value = res.data
        if (tokens.value && !sessions.value.some(x => x.no === session.value && x.state === 'open')) session.value = null
        hourPick.value = null
        if (!times.value.includes(time.value)) time.value = null
    } catch { if (mine === request) reply.value = null } finally { if (mine === request) loading.value = false }
}
watch([ids, day, person], loadTimes)
watch(day, () => { session.value = null })
if (tokens.value) loadTimes()
// Book again's services, or the only thing on the menu: already chosen, so the free times show at once.
else {
    const start = startPicks(menu.value, againIds(route.query.again))
    if (start.length) ids.value = start
}
// Opened from an AI assistant's confirm link: fill in its choices (the customer still taps Book).
const fromLink = linkFill(route.query)
if (fromLink?.expired) toast.info(t('This link has expired. Pick below.'))
else if (fromLink) applyAsk(fromLink)

// The booking assistant's reply: choose what it understood, load that day's free times, and open the usual
// confirm step when it found a free time. Whatever it could not tell is left to pick below.
async function applyAsk(reply) {
    const fill = reply?.prefill || {}
    const picks = (Array.isArray(fill.services) ? fill.services : []).map(Number).filter(n => n > 0).slice(0, maxServices)
    const at = fill.time || fill.window || null
    if (picks.length) ids.value = picks
    if (fill.date) { const [y, m, d] = String(fill.date).split('-').map(Number); if (y && m && d) day.value = new Date(y, m - 1, d) }
    time.value = null
    // The change above reloads the free times (the watch): wait for that load, or load them if nothing changed.
    await nextTick()
    if (!loading.value && !reply.value) await loadTimes()
    while (loading.value) await new Promise(r => setTimeout(r, 50))
    const missing = new Set(Array.isArray(reply?.missing) ? reply.missing : [])
    if (at && ids.value.length && (at === 'urgent' ? !!urgent.value : times.value.includes(at))) { time.value = at; next(); return }
    toast.info(missing.has('services') ? (props.visit ? t('Pick the jobs you need below.') : t('Pick the services you want below.'))
        : missing.has('session') ? t('Pick a session below.') : t('No free time then. Pick one below.'))
}

function next() {
    if (!auth.isLoggedIn) { router.push({ path: '/login', query: { back: route.fullPath } }); return }
    if (props.visit && !spot.value) {
        const s = savedSpot()
        if (s) { spot.value = s; source.value = 'home' }
    }
    sheet.value = true
}

function locate() {
    if (!navigator.geolocation) { toast.error('This browser cannot find where you are. Set the spot on the map.'); return }
    locating.value = true
    navigator.geolocation.getCurrentPosition(
        ({ coords }) => { spot.value = { lat: coords.latitude, lng: coords.longitude }; source.value = 'gps'; locating.value = false },
        () => { toast.error('Could not find where you are. Set the spot on the map.'); locating.value = false },
        { timeout: 10000, enableHighAccuracy: true },
    )
}

async function book() {
    let body
    if (props.visit) {
        const err = addressError(address.value)
        if (err) { toast.error(err); return }
        if (!spot.value) { toast.error('Set your spot on the map so they can find you.'); return }
        if (!far.value.inArea) { toast.error(reachLine(far.value, props.hours.area_km)); return }
        body = visitBookBody({ day: day.value, window: time.value, serviceIds: ids.value, address: address.value, lat: spot.value.lat, lng: spot.value.lng, note: note.value,
            urgent: urgentOn.value, repeatMonths: repeat.value })
    } else if (tokens.value) {
        if (!chosenSession.value) return
        body = tokenBody({ day: day.value, session: chosenSession.value.no, serviceIds: ids.value, note: note.value })
    } else {
        if (pickMeUp.value && pickupAddress.value.trim().length < 10) { toast.error(t('Enter the full pickup address')); return }
        body = bookBody({ day: day.value, time: time.value, serviceIds: ids.value, note: note.value, pickupAddress: pickMeUp.value ? pickupAddress.value : '', dropBack: dropBack.value, personId: person.value })
    }
    busy.value = true
    try {
        const res = await axios.post(`/places/${props.place.id}/${props.visit ? 'visits' : tokens.value ? 'tokens' : 'appointments'}`, body)
        toast.success(res.data?.message || (props.visit ? 'Booked. Pay after the work.' : 'Booked. Pay at the shop.'))
        const id = (props.visit ? res.data?.visit : res.data?.appointment)?.id
        sheet.value = false
        router.push(id ? `/${props.visit ? 'visits' : 'appointments'}/${id}` : '/bookings')
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || (props.visit ? 'Could not book. Try another window.' : 'Could not book. Try another time.'))
        loadTimes()
    } finally { busy.value = false }
}
const spotWord = computed(() => ({ map: t('The spot you set on the map'), gps: t('Your current location'), home: t('The area you chose on Home') }[source.value] || t('Where are you? Use your current location, or set it on the map.')))
</script>

<template>
    <section class="mt-6 px-5" aria-labelledby="tb-h">
        <template v-if="menu.length">
        <AskBox :place-id="place.id" :hint="visit ? t('e.g. fan repair tomorrow morning') : tokens ? t('e.g. tomorrow morning') : t('e.g. haircut tomorrow evening')" @reply="applyAsk" />
        <h2 id="tb-h" class="mb-1 text-[17px] font-bold text-on-surface">{{ visit ? t('What needs doing?') : tokens ? t('Services (optional)') : t('Choose services') }}</h2>
        <p class="mb-2.5 text-[12.5px] text-on-surface-variant">{{ t('Pick up to 5.') }}</p>
        <ul class="divide-y divide-surface-variant/40 rounded-2xl border border-surface-variant/50">
            <li v-for="m in menu" :key="m.id">
                <button type="button" class="flex w-full items-center gap-3 p-3.5 text-left" :aria-pressed="ids.includes(Number(m.id))" @click="toggle(m)">
                    <span class="flex h-6 w-6 shrink-0 items-center justify-center rounded-md border-2"
                        :class="ids.includes(Number(m.id)) ? 'border-primary bg-primary text-white' : 'border-surface-variant'"><Check v-if="ids.includes(Number(m.id))" :size="15" :stroke-width="3" /></span>
                    <span class="min-w-0 flex-1">
                        <span class="block text-[15px] font-semibold text-on-surface">{{ m.name }}</span>
                        <span v-if="m.minutes" class="block text-[12.5px] text-on-surface-variant">{{ durationWord(m.minutes) }}</span>
                        <span v-if="m.prep" class="mt-0.5 flex items-start gap-1 text-[12.5px] text-on-surface"><Info :size="13" class="mt-0.5 shrink-0 text-on-surface-variant" />{{ m.prep }}</span>
                    </span>
                    <span class="text-[15px] font-bold text-on-surface">{{ rupees(m.price) }}</span>
                </button>
            </li>
        </ul>
        </template>

        <template v-if="ids.length && quickMode">
            <h2 class="mb-2 mt-5 text-[17px] font-bold text-on-surface">{{ t('Choose a day') }}</h2>
            <div class="-mx-5 flex gap-2 overflow-x-auto px-5 pb-1 scrollbar-hide" role="listbox" :aria-label="t('Choose a day')">
                <button v-for="d in days" :key="ymd(d.day)" type="button" role="option" :aria-selected="ymd(day) === ymd(d.day)" :disabled="d.closed"
                    class="flex w-14 shrink-0 flex-col items-center rounded-2xl border py-2 disabled:opacity-35"
                    :class="ymd(day) === ymd(d.day) ? 'border-primary bg-primary text-white' : 'border-surface-variant/60'" @click="day = d.day">
                    <span class="text-[11px] font-semibold opacity-80">{{ dayWord(d.day) }}</span>
                    <span class="text-[18px] font-bold leading-tight">{{ d.day.getDate() }}</span>
                    <span v-if="d.closed" class="text-[10px]">{{ t('Shut') }}</span>
                </button>
            </div>
            <h2 class="mb-2 mt-5 text-[17px] font-bold text-on-surface">{{ dropOff ? t('When will you drop it off?') : t('Choose a time') }}</h2>
            <p v-if="bookBy" class="-mt-1 mb-2 flex items-center gap-1 text-[13px] text-on-surface"><Clock :size="13" class="text-on-surface-variant" />{{ bookBy }}</p>
            <div v-if="loading && !reply" class="h-1 overflow-hidden rounded bg-surface-container"><div class="h-full w-1/3 animate-pulse bg-primary" /></div>
            <p v-else-if="reason" class="text-[14px] text-on-surface-variant">{{ t(reason) }}</p>
            <!-- Only the free times of that day, by morning, afternoon and evening: a tap books. -->
            <template v-else>
            <div v-for="[label, list] in groups" :key="label" class="mb-2">
                <p class="mb-2 mt-1 text-[13px] font-bold text-on-surface-variant">{{ t(label) }}</p>
                <div class="grid grid-cols-4 gap-2">
                    <button v-for="x in list" :key="x" type="button" :aria-pressed="time === x"
                        class="h-10 rounded-[10px] border text-[13.5px] font-semibold tabular-nums transition-colors"
                        :class="time === x ? 'border-primary bg-primary text-white' : 'border-[#E3DCCD] bg-white text-on-surface'"
                        @click="time = x; next()">{{ clock(x) }}</button>
                </div>
            </div>
            </template>
        </template>
        <template v-if="ids.length && people.length && !quickMode">
            <h2 class="mb-2 mt-5 text-[17px] font-bold text-on-surface">{{ t('Who would you like?') }}</h2>
            <div class="flex flex-wrap gap-2" role="radiogroup" :aria-label="t('Who would you like?')">
                <button v-for="p in [null, ...people]" :key="p?.id ?? 'any'" type="button" role="radio" :aria-checked="person === (p?.id ?? null)"
                    class="h-10 rounded-full border px-4 text-[14px] font-semibold"
                    :class="person === (p?.id ?? null) ? 'border-primary bg-primary text-white' : 'border-surface-variant/60 bg-white text-on-surface'"
                    @click="person = p?.id ?? null; time = null">{{ p ? p.name : t('Anyone free') }}</button>
            </div>
        </template>
        <template v-if="(ids.length || tokens) && !quickMode">
            <h2 class="mb-2 mt-5 text-[17px] font-bold text-on-surface">{{ t('Choose a day') }}</h2>
            <div class="-mx-5 flex gap-2 overflow-x-auto px-5 pb-1 scrollbar-hide" role="listbox" :aria-label="t('Choose a day')">
                <button v-for="d in days" :key="ymd(d.day)" type="button" role="option" :aria-selected="ymd(day) === ymd(d.day)" :disabled="d.closed"
                    class="flex w-14 shrink-0 flex-col items-center rounded-2xl border py-2 disabled:opacity-35"
                    :class="ymd(day) === ymd(d.day) ? 'border-primary bg-primary text-white' : 'border-surface-variant/60'" @click="day = d.day">
                    <span class="text-[11px] font-semibold opacity-80">{{ dayWord(d.day) }}</span>
                    <span class="text-[18px] font-bold leading-tight">{{ d.day.getDate() }}</span>
                    <span v-if="d.closed" class="text-[10px]">{{ t('Shut') }}</span>
                </button>
            </div>

            <h2 class="mb-2 mt-5 text-[17px] font-bold text-on-surface">{{ visit ? t('When should they come?') : dropOff ? t('When will you drop it off?') : tokens ? t('Choose a session') : t('Choose a time') }}</h2>
            <p v-if="bookBy" class="-mt-1 mb-2 flex items-center gap-1 text-[13px] text-on-surface"><Clock :size="13" class="text-on-surface-variant" />{{ bookBy }}</p>
            <template v-if="tokens">
                <div v-if="loading && !reply" class="h-20 animate-pulse rounded-2xl bg-surface-container" />
                <p v-else-if="!sessions.length" class="rounded-2xl bg-surface-container-low p-4 text-[14px] text-on-surface-variant">{{ t('No sessions on this day.') }}</p>
                <template v-else>
                    <button v-for="x in sessions" :key="x.no" type="button" :disabled="x.state !== 'open'" :aria-pressed="session === x.no"
                        class="mb-2 flex w-full items-center gap-3 rounded-2xl border bg-white p-3.5 text-left disabled:opacity-60"
                        :class="session === x.no ? 'border-2 border-primary bg-primary/5' : 'border-surface-variant/60'" @click="session = x.no; next()">
                        <span class="min-w-0 flex-1">
                            <span class="block text-[15px] font-bold text-on-surface">{{ t(x.name) }} · {{ clockRange(x.start, x.end) }}</span>
                            <span class="block text-[13px]" :class="x.state === 'open' ? 'text-secondary' : 'text-on-surface-variant'">{{ tokenSessionLine(x, t) }}</span>
                        </span>
                        <Check v-if="session === x.no" :size="20" class="text-primary" />
                    </button>
                    <p class="text-[12px] text-on-surface-variant">{{ t('Your estimated time moves with the queue. We tell you when 3 patients are ahead of you.') }}</p>
                </template>
            </template>
            <div v-else-if="loading" class="grid grid-cols-4 gap-2"><div v-for="i in 8" :key="i" class="h-10 animate-pulse rounded-xl bg-surface-container" /></div>
            <template v-else-if="visit && urgent">
                <button type="button" class="mb-3 flex w-full items-center gap-3 rounded-2xl border p-3.5 text-left disabled:opacity-50" :disabled="!urgent.free" :aria-pressed="urgentOn"
                    :class="urgentOn ? 'border-2 border-amber-brand bg-amber-brand/15' : 'border-surface-variant/60 bg-white'" @click="time = 'urgent'; next()">
                    <Zap :size="20" class="shrink-0 text-on-surface" />
                    <span class="min-w-0 flex-1">
                        <span class="block text-[15px] font-bold text-on-surface">{{ t('Urgent') }}</span>
                        <span class="block text-[13px] text-on-surface">{{ urgent.free ? urgentLine(urgent, t) : t('Everyone is busy right now. Choose a window.') }}</span>
                        <span v-if="urgent.free && Number(urgent.fee)" class="block text-[13px] text-on-surface-variant">{{ t('+ {0} urgent charge').replace('{0}', rupees(urgent.fee)) }}</span>
                    </span>
                    <Check v-if="urgentOn" :size="18" />
                </button>
                <p v-if="!windows.length" class="rounded-2xl bg-surface-container-low p-4 text-[14px] text-on-surface-variant">{{ t('No window left today. Try tomorrow.') }}</p>
                <p v-else-if="reason" class="rounded-2xl bg-surface-container-low p-4 text-[14px] text-on-surface-variant">{{ t(reason) }}</p>
                <div v-else class="grid grid-cols-2 gap-2">
                    <button v-for="w in windows" :key="w.from" type="button" :disabled="!w.free" :aria-pressed="time === w.from"
                        class="h-12 rounded-xl border text-[14px] font-semibold disabled:line-through disabled:opacity-40"
                        :class="time === w.from ? 'border-primary bg-primary text-white' : 'border-surface-variant/60 text-on-surface'" @click="time = w.from; next()">{{ clock(w.from) }} – {{ clock(w.to) }}</button>
                </div>
            </template>
            <p v-else-if="reason" class="rounded-2xl bg-surface-container-low p-4 text-[14px] text-on-surface-variant">{{ t(reason) }}</p>
            <template v-else-if="visit">
                <div class="grid grid-cols-2 gap-2">
                    <button v-for="w in windows" :key="w.from" type="button" :disabled="!w.free" :aria-pressed="time === w.from"
                        class="h-12 rounded-xl border text-[14px] font-semibold disabled:line-through disabled:opacity-40"
                        :class="time === w.from ? 'border-primary bg-primary text-white' : 'border-surface-variant/60 text-on-surface'" @click="time = w.from; next()">{{ clock(w.from) }} – {{ clock(w.to) }}</button>
                </div>
            </template>
            <template v-else>
                <!-- Row 1: the hours, swiped sideways. Row 2: that hour's 15-minute times. -->
                <div class="scrollbar-hide -mx-5 flex gap-2 overflow-x-auto px-5 pb-1">
                    <button v-for="(h, i) in hours" :key="h.hour" type="button" :aria-pressed="i === shownHour"
                        :aria-label="`${clock(`${h.hour}:00`)}, ${freeWord(h.free)}`"
                        class="flex h-[58px] w-[74px] shrink-0 flex-col items-center justify-center rounded-xl border transition-colors"
                        :class="i === shownHour ? 'border-primary bg-primary text-white' : h.free ? 'border-[#E3DCCD] bg-white text-on-surface' : 'border-[#F1F1F4] bg-[#F1F1F4] text-on-surface-variant'"
                        @click="hourPick = i">
                        <span class="text-[14px] font-bold">{{ clock(`${h.hour}:00`) }}</span>
                        <span class="text-[11px] font-semibold" :class="i === shownHour ? 'text-white/85' : h.free ? 'text-free' : 'text-on-surface-variant'">{{ freeWord(h.free) }}</span>
                    </button>
                </div>
                <div class="mt-2.5 grid grid-cols-4 gap-2">
                    <button v-for="q in quarters" :key="q.time" type="button" :disabled="!q.free" :aria-pressed="time === q.time"
                        :aria-label="q.free ? clock(q.time) : `${clock(q.time)}, ${t('Taken')}`"
                        class="h-10 rounded-[10px] border text-[13.5px] font-semibold tabular-nums transition-colors"
                        :class="time === q.time ? 'border-primary bg-primary text-white' : q.free ? 'border-[#E3DCCD] bg-white text-on-surface' : 'cursor-not-allowed border-[#F1F1F4] bg-[#F1F1F4] text-on-surface-variant line-through'"
                        @click="time = q.time; next()">{{ clock(q.time) }}</button>
                </div>
                <div class="mt-2.5 flex items-center gap-4 text-[12px] text-on-surface-variant">
                    <span class="flex items-center gap-1.5"><i class="inline-block h-3.5 w-3.5 rounded border border-[#E3DCCD] bg-white" />{{ t('Free') }}</span>
                    <span class="flex items-center gap-1.5"><i class="inline-block h-3.5 w-3.5 rounded bg-[#F1F1F4]" />{{ t('Taken') }}</span>
                </div>
            </template>
        </template>
    </section>

    <div v-if="tokens && chosenSession" class="fixed inset-x-0 bottom-0 z-30 mx-auto flex max-w-[430px] items-center gap-3 border-t border-surface-variant/40 bg-white/95 px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 backdrop-blur">
        <div class="min-w-0 flex-1">
            <p class="text-[15px] font-bold text-on-surface">{{ t('Token {0}').replace('{0}', chosenSession.next_token) }} · {{ t(chosenSession.name) }}</p>
            <p class="text-[12px] text-on-surface-variant">{{ dayWord(day) }} {{ day.getDate() }}, {{ sessionAbout }}</p>
        </div>
        <button type="button" class="btn-primary shrink-0" @click="next">{{ t('Continue') }}</button>
    </div>
    <div v-else-if="ids.length && !tokens" class="fixed inset-x-0 bottom-0 z-30 mx-auto flex max-w-[430px] items-center gap-3 border-t border-surface-variant/40 bg-white/95 px-5 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 backdrop-blur">
        <div class="min-w-0 flex-1">
            <p class="text-[15px] font-bold text-on-surface">{{ rupees(choice.total + urgentFee) }} · {{ durationWord(choice.minutes) }}</p>
            <p class="text-[12px] text-on-surface-variant">{{ dropOff && time ? `${t('drop off {0}').replace('{0}', clock(time))} · ${readyWord}` : visit ? t('Pay after the work is done.') : t('Pay at the shop after the service.') }}</p>
        </div>
        <button type="button" class="btn-primary shrink-0" :disabled="!time" @click="next">{{ t('Continue') }}</button>
    </div>

    <Teleport to="body">
        <div v-if="sheet" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="sheet = false">
            <form role="dialog" aria-modal="true" aria-labelledby="tbs-h" class="max-h-[92vh] w-full max-w-[430px] overflow-y-auto rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="book">
                <div class="flex items-start justify-between">
                    <h2 id="tbs-h" class="text-[20px] font-bold text-on-surface">{{ tokens ? t('Take this token?') : t('Confirm booking') }}</h2>
                    <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" aria-label="Close" @click="sheet = false"><X :size="20" /></button>
                </div>
                <p class="mt-1 text-[14px] font-semibold text-on-surface">{{ place.name }}</p>
                <p class="text-[13.5px] text-on-surface-variant">
                    {{ dayWord(day) }} {{ day.getDate() }} ·
                    <template v-if="urgentOn">{{ urgentLine(urgent, t) }}</template>
                    <template v-else-if="visit && chosenWindow">{{ t('arrives') }} {{ clock(chosenWindow.from) }} – {{ clock(chosenWindow.to) }}</template>
                    <template v-else-if="tokens && chosenSession">{{ t(chosenSession.name) }} · {{ t('Token {0}').replace('{0}', chosenSession.next_token) }}, {{ sessionAbout }}</template>
                    <template v-else-if="dropOff">{{ t('drop off {0}').replace('{0}', clock(time)) }} · {{ readyWord }}</template>
                    <template v-else>{{ clock(time) }}<template v-if="whom"> · {{ whom }}</template></template>
                </p>
                <p v-if="!tokens || ids.length" class="text-[13.5px] text-on-surface-variant">{{ choice.items.map(m => m.name).join(', ') }} · {{ rupees(choice.total + urgentFee) }}<template v-if="urgentFee"> · {{ t('includes {0} urgent charge').replace('{0}', rupees(urgentFee)) }}</template></p>
                <template v-if="repeats.length">
                    <p class="mt-3 text-[14px] font-bold text-on-surface">{{ t('How often?') }}</p>
                    <div class="mt-1 flex flex-wrap gap-2">
                        <button v-for="m in [null, ...repeats]" :key="m ?? 'once'" type="button" :aria-pressed="repeat === m"
                            class="h-9 rounded-full border px-3.5 text-[13.5px] font-semibold" :class="repeat === m ? 'border-primary bg-primary text-white' : 'border-surface-variant/60 text-on-surface'"
                            @click="repeat = m">{{ repeatWord(m, t) }}</button>
                    </div>
                    <p v-if="repeat" class="mt-1 text-[12px] text-on-surface-variant">{{ t('We remind you a week before the next visit is due.') }}</p>
                </template>
                <p v-if="tokens" class="mt-1 text-[12.5px] text-on-surface-variant">{{ t('Come a little before your time. If the doctor runs late, your ticket shows the new time.') }}</p>
                <p v-if="dropOff" class="mt-1 text-[12.5px] text-on-surface-variant">{{ t('The shop tells you when it will be ready, and again when it is.') }}</p>
                <div v-if="prep.length" class="mt-3 rounded-xl bg-amber-brand/15 p-3 text-[13.5px] text-on-surface">
                    <p class="font-bold">{{ t('How to get ready') }}</p>
                    <p v-for="n in prep" :key="n">{{ n }}</p>
                </div>
                <template v-if="pickupOn">
                    <label class="mt-3 flex items-start gap-3 text-[14px] text-on-surface">
                        <input v-model="pickMeUp" type="checkbox" class="mt-1 h-4 w-4 accent-primary" />
                        <span><span class="font-semibold">{{ t('Pick it up from me') }}</span><br /><span class="text-[12.5px] text-on-surface-variant">{{ t('Any pickup charge is paid at the shop.') }}</span></span>
                    </label>
                    <template v-if="pickMeUp">
                        <label class="tb-label">{{ t('Pickup address') }}
                            <textarea v-model="pickupAddress" class="input-field mt-1 min-h-[64px]" maxlength="300" :placeholder="t('Door number, street, area')" />
                        </label>
                        <label class="mt-2 flex items-center gap-3 text-[14px] text-on-surface">
                            <input v-model="dropBack" type="checkbox" class="h-4 w-4 accent-primary" />{{ t('Bring it back when it is ready') }}
                        </label>
                    </template>
                </template>

                <template v-if="visit">
                    <label class="tb-label">{{ t('Address') }}
                        <textarea v-model="address" class="input-field mt-1 min-h-[72px]" maxlength="200" :placeholder="t('House, street, area, landmark')" required />
                    </label>
                    <p class="tb-label">{{ spotWord }}</p>
                    <button type="button" class="mt-1.5 inline-flex h-10 items-center gap-1.5 rounded-full border border-surface-variant/60 px-4 text-[13.5px] font-bold text-on-surface disabled:opacity-50" :disabled="locating" @click="locate">
                        <LocateFixed :size="16" />{{ locating ? t('Finding you…') : t('Use my current location') }}
                    </button>
                    <SpotPicker class="mt-2" :lat="spot?.lat ?? null" :lng="spot?.lng ?? null" :place-lat="place.lat ? Number(place.lat) : null" :place-lng="place.lng ? Number(place.lng) : null"
                        :area-km="hours.area_km ? Number(hours.area_km) : null" @pick="s => { spot = s; source = 'map' }" />
                    <p v-if="reachLine(far, hours.area_km)" class="mt-1.5 text-[12.5px] font-semibold" :class="far.inArea ? 'text-secondary' : 'text-error'">{{ reachLine(far, hours.area_km) }}</p>
                </template>

                <label class="tb-label">{{ tokens ? t('Note for the doctor (optional)') : t('Note (optional)') }}
                    <textarea v-model="note" class="input-field mt-1 min-h-[64px]" maxlength="300" :placeholder="visit ? t('Floor, gate, what is wrong…') : tokens ? t('What is the problem?') : t('Anything they should know…')" />
                </label>
                <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ busy ? t('Please wait…') : tokens ? t('Take token') : t('Book') }}</button>
                <p class="mt-2 text-center text-[12px] text-on-surface-variant">{{ visit ? t('Pay after the work is done.') : tokens ? t('Pay the fee at the clinic. Nothing to pay now.') : t('Pay at the shop after the service.') }}</p>
            </form>
        </div>
    </Teleport>
</template>

<style scoped>
.tb-label { @apply mt-3 block text-[13px] font-semibold text-on-surface-variant; }
</style>
