<script setup>
// A help chat, the same as the app's HelpChatScreen (step 6): the booking, the customer's
// words, the refund card, answers, and "Did this solve it?". Reservd's team and the business
// open the same page from their help inbox and answer as "Reservd help" or as the place.
import { computed, nextTick, onBeforeUnmount, onMounted, ref } from 'vue'
import axios from 'axios'
import { useRoute, useRouter } from 'vue-router'
import { ReceiptText, CheckCircle2, RefreshCw, SendHorizontal } from 'lucide-vue-next'
import { t } from '../i18n'
import { fill } from '../utils/ticket'
import { clock, rupees } from '../utils/format'
import { useToastStore } from '../stores/toast'
import { topicLabel, refundStageLabel, helpSideName, cancelDay } from '../utils/trust'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const chat = ref(null)
const failed = ref(false)
const text = ref('')
const sending = ref(false)
const list = ref(null)
let timer = null

const you = computed(() => chat.value?.you || 'customer')
const staff = computed(() => you.value !== 'customer')
const status = computed(() => {
    const s = chat.value?.status
    return s === 'solved' ? t('Solved') : s === 'answered' ? t('Answered') : staff.value ? t('Waiting for a reply') : t('We will answer here')
})
const title = computed(() => (staff.value ? chat.value?.customer || t('Customer') : t('Reservd help')))
const booking = computed(() => chat.value?.booking || null)
const refund = computed(() => chat.value?.refund || null)
const refundGood = computed(() => ['done', 'sent'].includes(refund.value?.stage))
const nameOf = (m) => (m.side === 'customer' ? (staff.value ? m.name || t('Customer') : t('You')) : helpSideName(m.side, chat.value?.court_name))

const scrollDown = async () => { await nextTick(); list.value?.scrollTo?.({ top: list.value.scrollHeight }) }
async function load(first = false) {
    try {
        const res = await axios.get(`/help/${route.params.id}`)
        const next = res.data?.chat
        const grew = (next?.messages?.length || 0) !== (chat.value?.messages?.length || 0)
        chat.value = next
        failed.value = false
        if (first || grew) scrollDown()
    } catch { if (!chat.value) failed.value = true }
}
onMounted(() => { load(true); timer = setInterval(() => load(), 10000) })
onBeforeUnmount(() => clearInterval(timer))

async function send() {
    const body = text.value.trim()
    if (!body || sending.value) return
    sending.value = true
    try {
        const res = await axios.post(`/help/${route.params.id}/messages`, { message: body })
        chat.value = res.data.chat
        text.value = ''
        scrollDown()
    } catch { toast.error(t('Could not send. Try again.')) } finally { sending.value = false }
}
async function solved(yes) {
    try { chat.value = (await axios.post(`/help/${route.params.id}/solved`, { solved: yes })).data.chat } catch { toast.error(t('Could not send. Try again.')) }
}
</script>

<template>
    <div class="flex h-[100dvh] flex-col bg-cream">
        <header class="flex items-center gap-3 border-b border-outline-variant bg-white px-4 pb-2.5 pt-[max(0.75rem,env(safe-area-inset-top))]">
            <button type="button" class="-ml-1 rounded-full p-1.5 text-primary hover:bg-cream-deep" :aria-label="t('Back')" @click="router.back()">
                <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 18-6-6 6-6" /></svg>
            </button>
            <span class="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-primary text-[20px] font-black text-amber-brand">{{ staff ? String(title).slice(0, 1).toUpperCase() : 'K' }}</span>
            <div class="min-w-0">
                <p class="truncate text-[17px] font-extrabold text-on-surface">{{ title }}</p>
                <p v-if="chat" class="text-[12.5px] font-bold text-secondary">{{ status }}</p>
            </div>
        </header>

        <div v-if="failed" class="flex flex-1 items-center justify-center"><button type="button" class="btn-secondary" @click="load(true)">{{ t('Try again') }}</button></div>
        <div v-else-if="!chat" class="flex-1 p-4"><div class="h-[200px] animate-pulse rounded-2xl bg-white/70" /></div>
        <template v-else>
            <div ref="list" class="flex-1 overflow-y-auto px-4 pb-4 pt-3">
                <div v-if="booking" class="flex items-center gap-2.5 rounded-2xl border border-outline-variant bg-white px-3.5 py-3">
                    <ReceiptText :size="18" class="shrink-0 text-primary" />
                    <p class="min-w-0 flex-1 truncate text-[14px] text-on-surface-variant">
                        <b class="font-extrabold text-on-surface">{{ chat.court_name }}</b> · {{ cancelDay(booking.start_time) }}<template v-if="booking.status === 'cancelled'"> · {{ t('cancelled') }}</template>
                    </p>
                    <router-link :to="`/booking-confirmation/${booking.id}`" class="shrink-0 text-[14px] font-extrabold text-primary">{{ t('Ticket') }}</router-link>
                </div>
                <p class="mt-3 text-center"><span class="rounded-full bg-cream-deep px-3 py-1 text-[12.5px] font-bold text-on-surface">{{ topicLabel(chat.topic) }}</span></p>

                <template v-for="(m, i) in chat.messages" :key="m.id">
                    <div class="mt-3 flex" :class="m.side === you ? 'justify-end' : 'justify-start'">
                        <div class="max-w-[82%]">
                            <p v-if="m.side !== you" class="mb-1 px-1 text-[12px] font-bold text-on-surface-variant">{{ nameOf(m) }}</p>
                            <div class="rounded-2xl px-3.5 py-2.5 text-[15px] leading-snug"
                                :class="m.side === you ? 'rounded-br-md bg-primary text-white' : 'rounded-bl-md border border-outline-variant bg-white text-on-surface'">
                                <p class="whitespace-pre-wrap">{{ m.body }}</p>
                                <p class="mt-1 text-right text-[11px]" :class="m.side === you ? 'text-white/70' : 'text-on-surface-variant'">{{ clock(m.at) }}</p>
                            </div>
                        </div>
                    </div>
                    <!-- The refund for this booking, after the customer's first message -->
                    <div v-if="i === 0 && refund" class="mt-2.5 w-[260px] rounded-2xl border px-3.5 py-2.5" :class="refundGood ? 'border-secondary bg-[#E6F4EE]' : 'border-amber-brand bg-[#FFF4DF]'">
                        <p class="flex items-center gap-1.5 text-[12px] font-extrabold uppercase tracking-[0.05em]" :class="refundGood ? 'text-secondary' : 'text-[#B45309]'">
                            <CheckCircle2 v-if="refund.stage === 'done'" :size="16" /><RefreshCw v-else :size="16" />{{ refundStageLabel(refund.stage) }}
                        </p>
                        <p class="mt-1 text-[18px] font-extrabold text-primary">{{ rupees(Number(refund.amount) || 0) }}</p>
                        <p class="text-[12px] text-on-surface-variant">{{ [refund.bank_reference ? fill('Reference {0}', [refund.bank_reference]) : '', refund.asked_on ? fill('Asked {0}', [cancelDay(refund.asked_on)]) : ''].filter(Boolean).join(' · ') }}</p>
                    </div>
                </template>

                <div v-if="!staff && chat.status === 'answered'" class="mt-4 rounded-[18px] border border-outline-variant bg-white px-4 py-3 text-center">
                    <p class="text-[15px] font-extrabold text-primary">{{ t('Did this solve it?') }}</p>
                    <div class="mt-2.5 flex justify-center gap-2.5">
                        <button type="button" class="rounded-full bg-primary px-6 py-2 text-[14px] font-extrabold text-white" @click="solved(true)">{{ t('Yes, thanks') }}</button>
                        <button type="button" class="rounded-full border border-primary px-6 py-2 text-[14px] font-extrabold text-primary" @click="solved(false)">{{ t('No') }}</button>
                    </div>
                </div>
            </div>

            <form class="flex items-end gap-2 border-t border-outline-variant bg-cream px-3 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-2.5" @submit.prevent="send">
                <textarea v-model="text" rows="1" maxlength="2000" class="input-field max-h-32 min-h-[46px] flex-1 resize-none rounded-full" :placeholder="t('Write a message')" :aria-label="t('Write a message')"
                    @keydown.enter.exact.prevent="send" />
                <button type="submit" class="grid h-[46px] w-[46px] shrink-0 place-items-center rounded-full bg-amber-brand text-primary disabled:opacity-40" :disabled="!text.trim() || sending" :aria-label="t('Send')">
                    <SendHorizontal :size="20" />
                </button>
            </form>
        </template>
    </div>
</template>
