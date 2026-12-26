<script setup>
// One student in a class (/classes/:id): the batch, when, the next class, the fee, where, and
// leaving while the student is in the batch. Fees are paid at the class.
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { CalendarDays, MapPin, Navigation, Phone, Wallet } from 'lucide-vue-next'
import { classState, feeLine, nextClassLine } from '../utils/classes'
import { friendlyDay } from '../utils/format'
import { t } from '../i18n'
import { rupees } from '../utils/format'
import { useToastStore } from '../stores/toast'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const feeWord = (fee) => (Number(fee) > 0 ? `${rupees(fee)} ${t('a month')}` : t('Free'))
const s = ref(null)
const failed = ref(false)
const busy = ref(false)

async function load() {
    failed.value = false
    try {
        s.value = (await axios.get(`/students/${route.params.id}`)).data?.student || null
        if (!s.value) failed.value = true
    } catch { failed.value = true }
}
onMounted(load)

const state = computed(() => (s.value ? classState(s.value) : ''))
const stampClass = computed(() => ({
    Left: 'bg-surface-container text-on-surface-variant', Removed: 'bg-error/10 text-error',
    'Fee due': 'bg-amber-100 text-amber-800', 'Fee overdue': 'bg-error/10 text-error',
}[state.value] || 'bg-secondary/10 text-secondary'))
const directions = computed(() => (s.value?.lat && s.value?.lng ? `https://www.google.com/maps/dir/?api=1&destination=${s.value.lat},${s.value.lng}` : ''))

async function leave() {
    if (!window.confirm(t('Leave this batch? Your seat goes to someone else.'))) return
    busy.value = true
    try {
        const res = await axios.post(`/students/${route.params.id}/leave`, {})
        toast.success(res.data?.message || t('You have left the batch.'))
        await load()
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || t('Could not leave. Try again.'))
    } finally { busy.value = false }
}
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="s">{{ s.place }}</span></Teleport>

        <div v-if="failed" class="rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ t('Could not open this class.') }}</p>
            <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="!s" class="space-y-3"><div v-for="i in 3" :key="i" class="h-24 animate-pulse rounded-2xl bg-surface-container" /></div>

        <template v-else>
            <article class="rounded-3xl border border-surface-variant/60 p-5">
                <div class="flex items-start justify-between gap-3">
                    <div class="min-w-0">
                        <h1 class="text-[20px] font-bold leading-tight text-on-surface">{{ s.batch }}</h1>
                        <p class="mt-0.5 text-[14px] text-on-surface-variant">{{ s.place }}<template v-if="s.for_whom"> · {{ s.for_whom }}</template></p>
                    </div>
                    <span class="shrink-0 rounded-full px-2.5 py-1 text-[11.5px] font-bold uppercase tracking-wide" :class="stampClass">{{ t(state) }}</span>
                </div>
                <p class="mt-4 text-[15px] font-semibold text-on-surface">{{ s.student }}<template v-if="s.age"> · {{ s.age }} {{ t('years') }}</template></p>
                <p class="mt-2 flex items-center gap-2 text-[14px] text-on-surface"><CalendarDays :size="16" class="text-secondary" />{{ s.when }} · {{ s.mode === 'online' ? t('Online') : t('At the class') }}</p>
                <p v-if="nextClassLine(s)" class="mt-1 pl-6 text-[13.5px] text-on-surface-variant">{{ t('Next class') }}: {{ nextClassLine(s) }}</p>
            </article>

            <template v-if="s.state === 'active'">
                <h2 class="mb-2 mt-6 text-[16px] font-bold text-on-surface">{{ t('Fee') }}</h2>
                <div class="rounded-2xl p-4" :class="['due', 'overdue'].includes(s.fee_state) ? 'bg-amber-50' : 'bg-surface-container-low'">
                    <p class="flex items-center gap-2 text-[15px] font-bold text-on-surface"><Wallet :size="16" />{{ feeWord(s.fee) }}</p>
                    <p v-if="feeLine(s)" class="mt-1 text-[13.5px] text-on-surface-variant">{{ feeLine(s) }}</p>
                    <p class="mt-1 text-[12.5px] text-on-surface-variant">{{ t('Pay at the class. They mark it paid.') }}</p>
                </div>
            </template>
            <p v-else class="mt-5 text-[13.5px] text-on-surface-variant">{{ t('Joined') }} {{ friendlyDay(s.joined_on) }}<template v-if="s.reason"> · {{ s.reason }}</template></p>

            <p v-if="s.location" class="mt-5 flex items-center gap-1.5 text-[13.5px] text-on-surface-variant"><MapPin :size="15" />{{ s.location }}</p>
            <div class="mt-3 flex flex-wrap gap-2">
                <a v-if="directions && s.mode !== 'online'" :href="directions" target="_blank" rel="noopener" class="inline-flex h-10 items-center gap-1.5 rounded-full border border-surface-variant/60 px-4 text-[13.5px] font-bold text-on-surface"><Navigation :size="15" />{{ t('Directions') }}</a>
                <a v-if="s.contact_phone" :href="`tel:${s.contact_phone}`" class="inline-flex h-10 items-center gap-1.5 rounded-full border border-surface-variant/60 px-4 text-[13.5px] font-bold text-on-surface"><Phone :size="15" />{{ t('Call') }}</a>
                <button v-if="s.place_id" type="button" class="inline-flex h-10 items-center rounded-full border border-surface-variant/60 px-4 text-[13.5px] font-bold text-on-surface" @click="router.push(`/places/${s.place_id}`)">{{ t('See batches') }}</button>
            </div>

            <button v-if="s.can_leave" type="button" class="mt-8 h-12 w-full rounded-2xl border border-error/40 text-[14.5px] font-bold text-error disabled:opacity-50" :disabled="busy" @click="leave">{{ t('Leave the batch') }}</button>
        </template>
    </div>
</template>
