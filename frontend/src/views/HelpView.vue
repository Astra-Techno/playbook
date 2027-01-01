<script setup>
// Help, the same as the app's HelpScreen (step 6): your help chats, which booking, the topics
// and quick answers. A topic opens a box to write in; sending opens the chat.
import { computed, onMounted, ref } from 'vue'
import axios from 'axios'
import { useRoute, useRouter } from 'vue-router'
import { ChevronRight, X } from 'lucide-vue-next'
import { t } from '../i18n'
import { fill } from '../utils/ticket'
import { clockRange, rupees } from '../utils/format'
import { useAuthStore } from '../stores/auth'
import { useToastStore } from '../stores/toast'
import { HELP_TOPICS, topicLabel, topicHint, helpBookings, quickAnswers, cancelDay } from '../utils/trust'

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const toast = useToastStore()
const bookings = ref([])
const chats = ref([])
const loaded = ref(false)
const picked = ref(route.query.booking ? Number(route.query.booking) : null)
const asking = ref(null)
const answer = ref(null)
const text = ref('')
const sending = ref(false)

const firstName = computed(() => String(auth.user?.name || '').trim().split(' ')[0])
const booking = computed(() => bookings.value.find((b) => String(b.id) === String(picked.value)) || null)
const when = (b) => `${cancelDay(b.start_time)} · ${clockRange(b.start_time, b.end_time)}`
const statusLabel = (s) => ({ open: t('Waiting for a reply'), answered: t('Answered'), solved: t('Solved') }[s] || s)

async function load() {
    try {
        const [b, c] = await Promise.all([axios.get(`/bookings?user_id=${auth.user?.id}`), axios.get('/help')])
        const rows = Array.isArray(b.data?.records) ? b.data.records : Array.isArray(b.data) ? b.data : []
        let list = helpBookings(rows)
        // A booking opened from its ticket stays first even when it is older than a month.
        if (picked.value && !list.some((r) => String(r.id) === String(picked.value))) {
            const row = rows.find((r) => String(r.id) === String(picked.value))
            if (row) list = [row, ...list]
        }
        bookings.value = list
        if (!picked.value && list.length) picked.value = Number(list[0].id)
        chats.value = Array.isArray(c.data?.chats) ? c.data.chats : []
    } catch { /* the topics still show */ }
    loaded.value = true
}
onMounted(load)

const ask = (topic) => { asking.value = topic; text.value = '' }
async function send() {
    const body = text.value.trim()
    if (!body || sending.value) return
    sending.value = true
    try {
        const withBooking = !(asking.value === 'other' && !picked.value) && booking.value
        const res = await axios.post('/help', { topic: asking.value, message: body, ...(withBooking ? { booking_id: booking.value.id } : {}) })
        asking.value = null
        router.push(`/help/${res.data.chat.id}`)
    } catch (e) {
        toast.error(e?.response?.data?.message || t('Could not send. Try again.'))
    } finally { sending.value = false }
}
</script>

<template>
    <div class="min-h-full bg-cream px-5 pb-28 pt-2">
        <div class="rounded-[20px] bg-primary px-[18px] py-4 text-white">
            <p class="text-[20px] font-extrabold">{{ firstName ? fill('Hi {0}, how can we help?', [firstName]) : t('How can we help?') }}</p>
            <p class="mt-1 text-[13.5px] text-white/85">{{ t('Chat with KoCourt or the place. Write in Tamil or English.') }}</p>
        </div>

        <template v-if="chats.length">
            <p class="mb-2 mt-5 px-0.5 text-[12px] font-extrabold uppercase tracking-[0.08em] text-on-surface-variant">{{ t('YOUR HELP CHATS') }}</p>
            <div class="divide-y divide-outline-variant overflow-hidden rounded-[18px] border border-outline-variant bg-white">
                <button v-for="c in chats" :key="c.id" type="button" class="flex w-full items-center gap-3 px-4 py-3 text-left" @click="router.push(`/help/${c.id}`)">
                    <span class="min-w-0 flex-1">
                        <span class="block text-[15px] font-bold text-on-surface">{{ topicLabel(c.topic) }}</span>
                        <span class="block truncate text-[13px] text-on-surface-variant">{{ [c.court_name, c.last].filter(Boolean).join(' · ') }}</span>
                    </span>
                    <span class="shrink-0 text-[12.5px] font-bold" :class="c.status === 'answered' ? 'text-secondary' : 'text-on-surface-variant'">{{ statusLabel(c.status) }}</span>
                </button>
            </div>
        </template>

        <template v-if="bookings.length">
            <p class="mb-2 mt-5 px-0.5 text-[12px] font-extrabold uppercase tracking-[0.08em] text-on-surface-variant">{{ t('WHICH BOOKING?') }}</p>
            <div class="-mx-5 flex gap-2.5 overflow-x-auto px-5 pb-1 scrollbar-hide">
                <button v-for="b in bookings" :key="b.id" type="button" class="w-[236px] shrink-0 rounded-2xl border bg-white px-3.5 py-2.5 text-left"
                    :class="String(b.id) === String(picked) ? 'border-2 border-primary' : 'border-outline-variant'" :aria-pressed="String(b.id) === String(picked)" @click="picked = Number(b.id)">
                    <span class="block text-[12.5px] font-extrabold text-secondary">{{ when(b) }}</span>
                    <span class="block truncate text-[15px] font-extrabold text-primary">{{ b.court_name }}</span>
                    <span class="block truncate text-[12.5px] text-on-surface-variant">{{ [b.sub_court_name || b.space_name, Number(b.total_price) > 0 ? rupees(Number(b.total_price)) : ''].filter(Boolean).join(' · ') }}</span>
                </button>
            </div>
        </template>

        <div class="mt-4 divide-y divide-outline-variant overflow-hidden rounded-[18px] border border-outline-variant bg-white">
            <button v-for="topic in HELP_TOPICS" :key="topic" type="button" class="flex w-full items-center gap-3 px-4 py-3.5 text-left" @click="ask(topic)">
                <span class="min-w-0 flex-1">
                    <span class="block text-[16px] font-bold text-on-surface">{{ topicLabel(topic) }}</span>
                    <span v-if="topicHint(topic)" class="block text-[13px] text-on-surface-variant">{{ topicHint(topic) }}</span>
                </span>
                <ChevronRight :size="20" class="shrink-0 text-on-surface-variant" />
            </button>
        </div>

        <p class="mb-2 mt-5 px-0.5 text-[12px] font-extrabold uppercase tracking-[0.08em] text-on-surface-variant">{{ t('QUICK ANSWERS') }}</p>
        <div class="flex flex-wrap gap-2">
            <button v-for="[q, a] in quickAnswers()" :key="q" type="button" class="min-h-9 rounded-full border border-outline-variant bg-white px-3.5 text-[13.5px] font-bold text-on-surface" @click="answer = [q, a]">{{ q }}</button>
        </div>

        <Teleport to="body">
            <div v-if="asking" class="fixed inset-0 z-[410] flex items-end justify-center bg-black/40 sm:items-center" @click.self="asking = null">
                <section role="dialog" aria-modal="true" aria-labelledby="ask-h" class="w-full max-w-[430px] rounded-t-3xl bg-cream p-5 pb-[max(1rem,env(safe-area-inset-bottom))] sm:rounded-3xl">
                    <div class="flex items-start">
                        <div class="min-w-0 flex-1">
                            <h2 id="ask-h" class="text-[18px] font-extrabold text-primary">{{ topicLabel(asking) }}</h2>
                            <p v-if="booking && !(asking === 'other' && !picked)" class="text-[13px] text-on-surface-variant">{{ booking.court_name }} · {{ when(booking) }}</p>
                        </div>
                        <button type="button" class="rounded-full p-1.5 hover:bg-cream-deep" :aria-label="t('Close')" @click="asking = null"><X :size="20" /></button>
                    </div>
                    <textarea v-model="text" rows="4" maxlength="2000" class="input-field mt-3 w-full resize-none" :placeholder="t('Tell us what happened')" :aria-label="t('Tell us what happened')" autofocus />
                    <button type="button" class="mt-3 h-[52px] w-full rounded-full bg-amber-brand text-[16px] font-extrabold text-primary disabled:opacity-50" :disabled="!text.trim() || sending" @click="send">{{ t('Send') }}</button>
                </section>
            </div>
            <div v-if="answer" class="fixed inset-0 z-[410] flex items-end justify-center bg-black/40 sm:items-center" @click.self="answer = null">
                <section role="dialog" aria-modal="true" aria-labelledby="ans-h" class="w-full max-w-[430px] rounded-t-3xl bg-white p-5 pb-[max(1rem,env(safe-area-inset-bottom))] sm:rounded-3xl">
                    <div class="flex items-start">
                        <h2 id="ans-h" class="flex-1 text-[18px] font-extrabold text-primary">{{ answer[0] }}</h2>
                        <button type="button" class="rounded-full p-1.5 hover:bg-cream-deep" :aria-label="t('Close')" @click="answer = null"><X :size="20" /></button>
                    </div>
                    <p class="mt-2 text-[14.5px] leading-relaxed text-on-surface">{{ answer[1] }}</p>
                    <button type="button" class="btn-secondary mt-4 w-full py-3 font-bold" @click="answer = null">{{ t('OK') }}</button>
                </section>
            </div>
        </Teleport>
    </div>
</template>
