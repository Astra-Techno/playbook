<script setup>
// A class's batches on the business page, each with Join: the student's name (the customer's
// own to start) and age, and when the fee is due. Fees are paid at the class.
import { computed, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { CalendarDays, X } from 'lucide-vue-next'
import { useAuthStore } from '../../stores/auth'
import { useToastStore } from '../../stores/toast'
import { friendlyDay } from '../../utils/format'
import { joinFeeLine, joinBody, nextClassLine } from '../../utils/classes'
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

function join(b) {
    if (!auth.isLoggedIn) { router.push({ path: '/login', query: { back: route.fullPath } }); return }
    joining.value = b
    student.value = auth.user?.name || ''
    age.value = ''
}

async function save() {
    const r = joinBody({ student: student.value, age: age.value })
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
        <ul class="space-y-3">
            <li v-for="b in shown" :key="b.id" class="rounded-2xl border border-surface-variant/50 p-3.5">
                <div class="flex items-start justify-between gap-3">
                    <div class="min-w-0">
                        <p class="text-[15px] font-bold text-on-surface">{{ b.name }}</p>
                        <p v-if="b.for_whom" class="text-[13px] text-on-surface-variant">{{ b.for_whom }}</p>
                    </div>
                    <p class="shrink-0 text-right text-[15px] font-bold text-on-surface">{{ feeWord(b.fee) }}</p>
                </div>
                <p class="mt-2 flex flex-wrap gap-x-3 gap-y-1 text-[13px] text-on-surface-variant">
                    <span class="inline-flex items-center gap-1"><CalendarDays :size="13" />{{ b.when }}</span>
                    <span>{{ b.mode === 'online' ? t('Online') : t('At the class') }}</span>
                    <span v-if="b.starts_on">{{ t('Starts') }} {{ friendlyDay(b.starts_on) }}</span>
                </p>
                <div class="mt-3 flex items-center justify-between gap-3">
                    <span class="text-[13px] font-semibold" :class="b.left > 0 ? 'text-secondary' : 'text-error'">{{ seatWord(b) }}</span>
                    <button type="button" class="h-10 shrink-0 rounded-full bg-primary px-5 text-[14px] font-bold text-white disabled:bg-surface-container disabled:text-on-surface-variant"
                        :disabled="b.left <= 0 || b.status !== 'open'" @click="join(b)">{{ b.left > 0 && b.status === 'open' ? t('Join') : t('Full') }}</button>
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
                <p class="mt-4 rounded-2xl bg-surface-container-low p-3.5 text-[13.5px] text-on-surface">{{ joinFeeLine(joining) }}</p>
                <button type="submit" class="btn-primary mt-5 w-full" :disabled="busy">{{ busy ? t('Please wait…') : t('Join') }}</button>
            </form>
        </div>
    </Teleport>
</template>
