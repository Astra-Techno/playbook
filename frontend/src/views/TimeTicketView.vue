<script setup>
// One appointment (/appointments/:id) or home visit (/visits/:id): when, what, the total paid
// at the shop or after the work, where, and cancel while the business still allows it.
// To change the time, the customer cancels and books again, as in the app.
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { CalendarDays, MapPin, Navigation, Phone, Truck } from 'lucide-vue-next'
import { rupees } from '../utils/format'
import { appointmentState, appointmentWhen, visitState, durationWord } from '../utils/timeslots'
import { t } from '../i18n'
import { useToastStore } from '../stores/toast'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const visit = computed(() => route.name === 'visit')
const item = ref(null)
const failed = ref(false)
const busy = ref(false)

async function load() {
    failed.value = false
    try {
        const res = await axios.get(`/${visit.value ? 'visits' : 'appointments'}/${route.params.id}`)
        item.value = (visit.value ? res.data?.visit : res.data?.appointment) || null
        if (!item.value) failed.value = true
    } catch { failed.value = true }
}
onMounted(load)

const state = computed(() => (item.value ? (visit.value ? visitState(item.value) : appointmentState(item.value)) : ''))
const when = computed(() => (item.value ? (visit.value ? item.value.window : appointmentWhen(item.value)) : ''))
const stampClass = computed(() => ({
    Cancelled: 'bg-error/10 text-error', Missed: 'bg-error/10 text-error', Done: 'bg-surface-container text-on-surface-variant',
    Past: 'bg-surface-container text-on-surface-variant', 'On the way': 'bg-amber-100 text-amber-800',
}[state.value] || 'bg-secondary/10 text-secondary'))
const canCancel = computed(() => item.value?.can_cancel && item.value.status !== 'cancelled' && ['Booked'].includes(state.value))
const directions = computed(() => (item.value?.lat && item.value?.lng ? `https://www.google.com/maps/dir/?api=1&destination=${item.value.lat},${item.value.lng}` : ''))

async function cancel() {
    if (!window.confirm(t(visit.value ? 'Cancel this visit?' : 'Cancel this appointment?'))) return
    busy.value = true
    try {
        const res = await axios.post(`/${visit.value ? 'visits' : 'appointments'}/${route.params.id}/cancel`, {})
        toast.success(res.data?.message || t('Cancelled.'))
        await load()
    } catch (e) {
        toast.error(e.response?.data?.message || e.response?.data?.error || t('Could not cancel. Try again.'))
    } finally { busy.value = false }
}
const again = () => router.push(`/places/${item.value.place_id}`)
</script>

<template>
    <div class="page-gutter pb-28 pt-3">
        <Teleport to="#header-subject"><span v-if="item">{{ item.place }}</span></Teleport>

        <div v-if="failed" class="rounded-2xl bg-surface-container-low p-6 text-center">
            <p class="text-[15px] font-semibold text-on-surface">{{ t('Could not open this booking.') }}</p>
            <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
        </div>
        <div v-else-if="!item" class="space-y-3"><div v-for="i in 3" :key="i" class="h-24 animate-pulse rounded-2xl bg-surface-container" /></div>

        <template v-else>
            <article class="rounded-3xl border border-surface-variant/60 p-5">
                <div class="flex items-start justify-between gap-3">
                    <div class="min-w-0">
                        <h1 class="text-[20px] font-bold leading-tight text-on-surface">{{ item.place }}</h1>
                        <p v-if="!visit && item.location" class="mt-1 flex items-center gap-1 text-[13px] text-on-surface-variant"><MapPin :size="14" />{{ item.location }}</p>
                    </div>
                    <span class="shrink-0 rounded-full px-2.5 py-1 text-[11.5px] font-bold uppercase tracking-wide" :class="stampClass">{{ t(state) }}</span>
                </div>
                <p class="mt-4 flex items-center gap-2 text-[15px] font-semibold text-on-surface">
                    <CalendarDays :size="17" class="text-secondary" />
                    <span>{{ visit ? `${t('Arrives')} ${when}` : when }}</span>
                </p>
                <p v-if="state === 'On the way'" class="mt-2 flex items-center gap-2 rounded-xl bg-amber-50 p-2.5 text-[13.5px] font-semibold text-amber-800"><Truck :size="16" />{{ t('They are on the way to you.') }}</p>
            </article>

            <h2 class="mb-2 mt-6 text-[16px] font-bold text-on-surface">{{ visit ? t('The work') : t('Services') }}</h2>
            <ul class="rounded-2xl bg-surface-container-low p-4 text-[14px]">
                <li v-for="m in item.items || []" :key="m.id" class="flex justify-between py-1">
                    <span class="text-on-surface">{{ m.name }} <span v-if="m.minutes" class="text-on-surface-variant">· {{ durationWord(m.minutes) }}</span></span>
                    <span class="font-semibold text-on-surface">{{ rupees(m.price) }}</span>
                </li>
                <li class="mt-2 flex justify-between border-t border-surface-variant/50 pt-2 font-bold">
                    <span>{{ t('Total') }}</span><span>{{ rupees(item.total) }}</span>
                </li>
                <li v-if="item.status !== 'cancelled'" class="mt-1 text-[12.5px] text-on-surface-variant">{{ item.pay === 'after_work' ? t('Pay after the work is done.') : t('Pay at the shop after the service.') }}</li>
            </ul>

            <template v-if="visit">
                <h2 class="mb-2 mt-6 text-[16px] font-bold text-on-surface">{{ t('Where') }}</h2>
                <p class="rounded-2xl bg-surface-container-low p-4 text-[14px] text-on-surface">{{ item.address }}</p>
            </template>
            <p v-if="item.note" class="mt-3 text-[13.5px] text-on-surface-variant">{{ t('Your note') }}: {{ item.note }}</p>

            <div class="mt-5 flex flex-wrap gap-2">
                <a v-if="!visit && directions" :href="directions" target="_blank" rel="noopener" class="inline-flex h-10 items-center gap-1.5 rounded-full border border-surface-variant/60 px-4 text-[13.5px] font-bold text-on-surface"><Navigation :size="15" />{{ t('Directions') }}</a>
                <a v-if="item.contact_phone" :href="`tel:${item.contact_phone}`" class="inline-flex h-10 items-center gap-1.5 rounded-full border border-surface-variant/60 px-4 text-[13.5px] font-bold text-on-surface"><Phone :size="15" />{{ t('Call') }}</a>
                <button v-if="item.place_id" type="button" class="inline-flex h-10 items-center rounded-full border border-surface-variant/60 px-4 text-[13.5px] font-bold text-on-surface" @click="again">{{ t('Book again') }}</button>
            </div>

            <template v-if="canCancel">
                <p class="mt-6 text-[12.5px] text-on-surface-variant">{{ t('To change the time, cancel and book again.') }}</p>
                <button type="button" class="mt-2 h-12 w-full rounded-2xl border border-error/40 text-[14.5px] font-bold text-error disabled:opacity-50" :disabled="busy" @click="cancel">{{ visit ? t('Cancel visit') : t('Cancel appointment') }}</button>
            </template>
        </template>
    </div>
</template>
