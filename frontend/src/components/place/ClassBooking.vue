<script setup>
// A class's batches on the business page, each with Join: the student's name (the customer's
// own to start) and age, and when the fee is due. Fees are paid at the class.
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { CalendarDays, X } from 'lucide-vue-next'
import { useAuthStore } from '../../stores/auth'
import { useToastStore } from '../../stores/toast'
import { friendlyDay } from '../../utils/format'
import { joinFeeLine, joinBody, nextClassLine, plansOf, trialWords, trialBody } from '../../utils/classes'
// A course's price, in the reader's words: "₹4,500 for 15 classes".
const courseFee = (b) => (Number(b.fee) > 0 ? t('{0} for {1} classes').replace('{0}', rupees(b.fee)) : t('{1} classes, free')).replace('{1}', b.course.sessions)
import { t } from '../../i18n'
import { rupees } from '../../utils/format'

const props = defineProps({ place: { type: Object, required: true }, batches: { type: Array, required: true } })
const auth = useAuthStore()
const toast = useToastStore()
const feeWord = (fee) => (Number(fee) > 0 ? `${rupees(fee)} ${t('a month')}` : t('Free'))
const seatWord = (b) => (b.left <= 0 ? t('Full') : `${b.left} ${b.left === 1 ? t('seat left') : t('seats left')}`)
const route = useRoute()
const router = useRouter()

const shown = computed(() => props.batches.filter(b => b && b.status !== 'closed'))
const joining = ref(null)
const student = ref('')
const age = ref('')
const busy = ref(false)

const plan = ref(1)
function join(b) {
    if (!auth.isLoggedIn) { router.push({ path: '/login', query: { back: route.fullPath } }); return }
    joining.value = b
    student.value = auth.user?.name || ''
    age.value = ''
    plan.value = 1
}
const chosenPlan = computed(() => plansOf(joining.value).find(p => p.months === plan.value) || null)

// A trial day: which class day, and who is coming. The customer's own trials here show with Cancel.
const trialFor = ref(null)
const trialDay = ref('')
const trialName = ref('')
const myTrials = ref([])
async function loadTrials() {
    if (!auth.isLoggedIn) return
    try { myTrials.value = ((await axios.get('/classes/mine')).data?.trials || []).filter(x => x.place_id === props.place.id) } catch { /* the batches still show */ }
}
onMounted(loadTrials)
function openTrial(b) {
    if (!auth.isLoggedIn) { router.push({ path: '/login', query: { back: route.fullPath } }); return }
    trialFor.value = b
    trialDay.value = b.trial_days?.[0] || ''
    trialName.value = auth.user?.name || ''
}
async function bookTrial() {
    const r = trialBody({ date: trialDay.value, name: trialName.value })
    if (r.error) { toast.error(t(r.error)); return }
    busy.value = true
    try {
        const res = await axios.post(`/batches/${trialFor.value.id}/trial`, r.body)
        toast.success(res.data?.message || t('Trial booked.'))
        trialFor.value = null
        await loadTrials()
    } catch (e) {
        toast.error(e.response?.data?.message || t('Could not book the trial.'))
    } finally { busy.value = false }
}
async function cancelTrial(x) {
    if (!window.confirm(t('Cancel this trial?'))) return
    busy.value = true
    try { await axios.post(`/trials/${x.id}/cancel`, {}); toast.success(t('Trial cancelled.')); await loadTrials() }
    catch (e) { toast.error(e.response?.data?.message || t('Could not cancel it.')) } finally { busy.value = false }
}

async function save() {
    const r = joinBody({ student: student.value, age: age.value, plan: plan.value })
    if (r.error) { toast.error(t(r.error)); return }
    busy.value = true
    try {
        const res = await axios.post(`/batches/${joining.value.id}/join`, r.body)
        toast.success(res.data?.message || t('Joined.'))
        const id = res.data?.student?.id
        joining.value = null
        router.push(id ? `/classes/${id}` : '/bookings')
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || t('Could not join the batch.'))
    } finally { busy.value = false }
}
</script>

<template>
    <section class="mt-6 px-5" aria-labelledby="cb-h">
        <h2 id="cb-h" class="mb-2.5 text-[17px] font-bold text-on-surface">{{ t('Batches') }}</h2>
        <div v-for="x in myTrials" :key="x.id" class="mb-3 flex items-center gap-3 rounded-2xl bg-amber-brand/15 p-3.5 text-[13.5px] text-on-surface">
            <div class="min-w-0 flex-1">
                <p class="font-bold">{{ t('Your trial') }}: {{ x.batch }}</p>
                <p>{{ nextClassLine({ next: { start: x.start, end: x.end } }) }} · {{ x.name }}</p>
            </div>
            <button v-if="x.can_cancel" type="button" class="h-9 shrink-0 rounded-full border border-surface-variant/60 bg-white px-3.5 text-[13px] font-bold" :disabled="busy" @click="cancelTrial(x)">{{ t('Cancel') }}</button>
        </div>
        <ul class="space-y-3">
            <li v-for="b in shown" :key="b.id" class="rounded-2xl border border-surface-variant/50 p-3.5">
                <div class="flex items-start justify-between gap-3">
                    <div class="min-w-0">
                        <p class="text-[15px] font-bold text-on-surface">{{ b.name }}</p>
                        <p v-if="b.for_whom" class="text-[13px] text-on-surface-variant">{{ b.for_whom }}</p>
                    </div>
                    <p class="shrink-0 text-right text-[15px] font-bold text-on-surface">{{ b.course ? courseFee(b) : feeWord(b.fee) }}</p>
                </div>
                <p v-if="b.course?.note" class="text-[13px] font-semibold text-on-surface">{{ b.course.note }}</p>
                <p v-for="p in plansOf(b)" :key="p.months" class="text-[13px] font-semibold text-on-surface">{{ t('{0} months').replace('{0}', p.months) }} {{ rupees(p.fee) }} <span class="font-normal text-on-surface-variant">({{ rupees(p.per_month) }} {{ t('a month') }})</span></p>
                <p class="mt-2 flex flex-wrap gap-x-3 gap-y-1 text-[13px] text-on-surface-variant">
                    <span class="inline-flex items-center gap-1"><CalendarDays :size="13" />{{ b.when }}</span>
                    <span>{{ b.mode === 'online' ? t('Online') : t('At the class') }}</span>
                    <span v-if="b.starts_on">{{ t('Starts') }} {{ friendlyDay(b.starts_on) }}</span>
                </p>
                <div class="mt-3 flex items-center justify-between gap-3">
                    <span class="text-[13px] font-semibold" :class="b.left > 0 ? 'text-secondary' : 'text-error'">{{ seatWord(b) }}</span>
                    <div class="flex shrink-0 items-center gap-2">
                        <button v-if="trialWords(b) && b.trial_days?.length" type="button" class="h-10 rounded-full border border-surface-variant/70 px-4 text-[13.5px] font-bold text-on-surface" @click="openTrial(b)">{{ t(trialWords(b).startsWith('Trial') ? 'Trial {0}' : 'Free trial').replace('{0}', rupees(b.trial?.fee)) }}</button>
                        <button type="button" class="h-10 rounded-full bg-primary px-5 text-[14px] font-bold text-white disabled:bg-surface-container disabled:text-on-surface-variant"
                            :disabled="b.left <= 0 || b.status !== 'open'" @click="join(b)">{{ b.left > 0 && b.status === 'open' ? t('Join') : t('Full') }}</button>
                    </div>
                </div>
            </li>
        </ul>
    </section>

    <Teleport to="body">
        <div v-if="joining" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="joining = null">
            <form role="dialog" aria-modal="true" aria-labelledby="cbs-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="save">
                <div class="flex items-start justify-between">
                    <h2 id="cbs-h" class="text-[20px] font-bold text-on-surface">{{ t('Join the batch') }}</h2>
                    <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" aria-label="Close" @click="joining = null"><X :size="20" /></button>
                </div>
                <p class="mt-1 text-[14px] font-semibold text-on-surface">{{ place.name }} · {{ joining.name }}</p>
                <p class="text-[13.5px] text-on-surface-variant">{{ joining.when }}<template v-if="nextClassLine(joining)"> · {{ t('First class') }} {{ nextClassLine(joining) }}</template></p>
                <label class="mt-4 block text-[13px] font-semibold text-on-surface-variant">{{ t("Student's name") }}
                    <input v-model="student" class="input-field mt-1" maxlength="60" autocomplete="name" required />
                </label>
                <label class="mt-3 block text-[13px] font-semibold text-on-surface-variant">{{ t('Age (optional)') }}
                    <input v-model="age" class="input-field mt-1" inputmode="numeric" maxlength="2" />
                </label>
                <template v-if="plansOf(joining).length">
                    <p class="mt-4 text-[13px] font-semibold text-on-surface-variant">{{ t('Plan') }}</p>
                    <div class="mt-1 flex flex-wrap gap-2">
                        <button type="button" :aria-pressed="plan === 1" class="h-9 rounded-full border px-3.5 text-[13px] font-semibold" :class="plan === 1 ? 'border-primary bg-primary text-white' : 'border-surface-variant/60 text-on-surface'" @click="plan = 1">{{ feeWord(joining.fee) }}</button>
                        <button v-for="p in plansOf(joining)" :key="p.months" type="button" :aria-pressed="plan === p.months" class="h-9 rounded-full border px-3.5 text-[13px] font-semibold"
                            :class="plan === p.months ? 'border-primary bg-primary text-white' : 'border-surface-variant/60 text-on-surface'" @click="plan = p.months">{{ t('{0} months').replace('{0}', p.months) }} · {{ rupees(p.fee) }}</button>
                    </div>
                </template>
                <p class="mt-4 rounded-2xl bg-surface-container-low p-3.5 text-[13.5px] text-on-surface">{{ chosenPlan ? t('Pay {0} at the class, for {1} months.').replace('{0}', rupees(chosenPlan.fee)).replace('{1}', chosenPlan.months) : joining.course && Number(joining.fee) > 0 ? t('Pay {0} at the class, once, for {1} classes.').replace('{0}', rupees(joining.fee)).replace('{1}', joining.course.sessions) : t(joinFeeLine(joining)) }}</p>
                <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ busy ? t('Please wait…') : t('Join') }}</button>
            </form>
        </div>
        <div v-if="trialFor" class="fixed inset-0 z-[300] flex items-end justify-center bg-black/50 sm:items-center" @click.self="trialFor = null">
            <form role="dialog" aria-modal="true" aria-labelledby="cbt-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:rounded-3xl" @submit.prevent="bookTrial">
                <div class="flex items-start justify-between">
                    <h2 id="cbt-h" class="text-[20px] font-bold text-on-surface">{{ t('Try {0}').replace('{0}', trialFor.name) }}</h2>
                    <button type="button" class="-mr-1 rounded-full p-1.5 hover:bg-surface-container" aria-label="Close" @click="trialFor = null"><X :size="20" /></button>
                </div>
                <p class="mt-1 text-[14px] font-semibold text-on-surface">{{ place.name }} · {{ t(trialWords(trialFor).startsWith('Trial') ? 'Trial {0}' : 'Free trial').replace('{0}', rupees(trialFor.trial?.fee)) }}</p>
                <p class="text-[13.5px] text-on-surface-variant">{{ trialFor.when }}</p>
                <p class="mt-4 text-[13px] font-semibold text-on-surface-variant">{{ t('Which day?') }}</p>
                <div class="mt-1 flex flex-wrap gap-2">
                    <button v-for="d in trialFor.trial_days.slice(0, 8)" :key="d" type="button" :aria-pressed="trialDay === d" class="h-9 rounded-full border px-3.5 text-[13px] font-semibold"
                        :class="trialDay === d ? 'border-primary bg-primary text-white' : 'border-surface-variant/60 text-on-surface'" @click="trialDay = d">{{ friendlyDay(d) }}</button>
                </div>
                <label class="mt-4 block text-[13px] font-semibold text-on-surface-variant">{{ t('Who is coming') }}
                    <input v-model="trialName" class="input-field mt-1" maxlength="60" autocomplete="name" required />
                </label>
                <p class="mt-3 text-[12.5px] text-on-surface-variant">{{ t('One trial per person at each place. Pay at the class, if there is a charge.') }}</p>
                <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ busy ? t('Please wait…') : t('Book the trial') }}</button>
            </form>
        </div>
    </Teleport>
</template>
