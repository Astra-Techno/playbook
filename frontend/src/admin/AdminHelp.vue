<script setup>
// Help inbox (step 6, docs/trust/TRUST.md): customers' help chats, open ones first. Pick one to
// read it with its booking and refund, and answer as KoCourt help. Admin pages stay English.
import { ref, computed, watch, onBeforeUnmount } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { when } from './format'
import { LifeBuoy, Send, Loader2, ExternalLink } from 'lucide-vue-next'

const route = useRoute()
const router = useRouter()
const toast = useToastStore()
const TOPICS = { refund: 'Refund has not come', closed: 'Place closed or not ready', charge: 'Charged the wrong amount', change: 'Change or cancel', other: 'Something else' }
const STAGES = { done: 'In their account', sent: 'Sent to the bank', asked: 'Asked', problem: 'Needs a look' }
const TABS = [['', 'All'], ['open', 'Waiting'], ['answered', 'Answered'], ['solved', 'Solved']]
const status = computed(() => (TABS.some(([k]) => k === route.query.status) ? route.query.status : ''))
const chats = ref([])
const loading = ref(false)
const load = async () => {
    loading.value = true
    try { chats.value = (await axios.get('/help/inbox', { params: status.value ? { status: status.value } : {} })).data.chats || [] }
    catch (e) { toast.error(e.response?.data?.message || 'Could not load help chats') }
    finally { loading.value = false }
}
watch(status, load, { immediate: true })

const openId = computed(() => (route.query.chat ? Number(route.query.chat) : null))
const chat = ref(null)
const reply = ref('')
const sending = ref(false)
const fetchChat = async () => {
    if (!openId.value) { chat.value = null; return }
    try { chat.value = (await axios.get(`/help/${openId.value}`)).data.chat } catch { chat.value = null; toast.error('Could not open that chat') }
}
watch(openId, fetchChat, { immediate: true })
const timer = setInterval(() => { if (openId.value) fetchChat() }, 15000)
onBeforeUnmount(() => clearInterval(timer))
const pick = (c) => router.replace({ query: { ...route.query, chat: String(c.id) } })
const send = async () => {
    const body = reply.value.trim()
    if (!body || sending.value) return
    sending.value = true
    try {
        chat.value = (await axios.post(`/help/${openId.value}/messages`, { message: body })).data.chat
        reply.value = ''
        load()
    } catch (e) { toast.error(e.response?.data?.message || 'Could not send') }
    finally { sending.value = false }
}
const who = (m) => (m.side === 'customer' ? m.name || 'Customer' : m.side === 'kocourt' ? 'KoCourt help' : chat.value?.court_name || 'The place')
const money = (v) => `₹${Number(v || 0).toLocaleString('en-IN')}`
</script>

<template>
    <div class="space-y-5">
        <div class="flex gap-2" role="tablist" aria-label="Status">
            <button v-for="[k, label] in TABS" :key="k" role="tab" :aria-selected="status === k" class="chip" :class="status === k ? 'chip-on' : ''"
                @click="router.replace({ query: k ? { status: k } : {} })">{{ label }}</button>
        </div>

        <div class="grid gap-5 lg:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
            <section class="rounded-xl border border-slate-200 bg-white shadow-sm">
                <ul class="divide-y divide-slate-100 text-sm" :class="loading ? 'opacity-60' : ''">
                    <li v-for="c in chats" :key="c.id">
                        <button type="button" class="w-full p-4 text-left hover:bg-slate-50" :class="openId === c.id ? 'bg-slate-50' : ''" @click="pick(c)">
                            <div class="flex items-start justify-between gap-2">
                                <p class="font-semibold text-slate-900">{{ TOPICS[c.topic] || c.topic }}</p>
                                <span class="shrink-0 rounded-full px-2 py-0.5 text-xs font-semibold"
                                    :class="c.status === 'open' ? 'bg-amber-100 text-amber-800' : c.status === 'answered' ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-600'">
                                    {{ c.status === 'open' ? 'Waiting' : c.status === 'answered' ? 'Answered' : 'Solved' }}
                                </span>
                            </div>
                            <p class="mt-0.5 text-xs text-slate-500">{{ c.customer || 'Customer' }}<span v-if="c.court_name"> · {{ c.court_name }}</span> · {{ when(c.updated_at) }}</p>
                            <p v-if="c.last" class="mt-1 truncate text-slate-600">{{ c.last_side === 'customer' ? '' : 'You: ' }}{{ c.last }}</p>
                        </button>
                    </li>
                </ul>
                <div v-if="!loading && !chats.length" class="flex flex-col items-center gap-2 p-10 text-center">
                    <LifeBuoy :size="28" class="text-slate-400" />
                    <p class="text-sm text-slate-500">No help chats here.</p>
                </div>
            </section>

            <section v-if="chat" class="flex max-h-[75vh] flex-col rounded-xl border border-slate-200 bg-white shadow-sm">
                <div class="border-b border-slate-100 p-4">
                    <p class="font-semibold text-slate-900">{{ TOPICS[chat.topic] || chat.topic }} · {{ chat.customer || 'Customer' }}</p>
                    <p class="text-xs text-slate-500">
                        <span v-if="chat.court_name">{{ chat.court_name }}</span>
                        <template v-if="chat.booking"> · booking #{{ chat.booking.id }}, {{ when(chat.booking.start_time) }}, {{ chat.booking.status }}, {{ money(chat.booking.total_price) }}</template>
                    </p>
                    <p v-if="chat.refund" class="mt-1.5 text-xs text-slate-700">
                        Refund {{ money(chat.refund.amount) }}: <b>{{ STAGES[chat.refund.stage] || chat.refund.stage }}</b> ({{ chat.refund.status }}), asked {{ chat.refund.asked_on }}
                        <span v-if="chat.refund.reference"> · {{ chat.refund.reference }}</span>
                    </p>
                    <RouterLink v-if="chat.booking" :to="{ path: '/admin/bookings', query: { q: String(chat.booking.id) } }" class="mt-1.5 inline-flex items-center gap-1 text-xs font-medium text-slate-700 underline">
                        Open the booking <ExternalLink :size="12" />
                    </RouterLink>
                </div>
                <div class="flex-1 space-y-3 overflow-y-auto p-4 text-sm">
                    <div v-for="m in chat.messages" :key="m.id" class="flex" :class="m.side === 'customer' ? 'justify-start' : 'justify-end'">
                        <div class="max-w-[80%] rounded-xl px-3 py-2" :class="m.side === 'customer' ? 'bg-slate-100 text-slate-900' : 'bg-slate-900 text-white'">
                            <p class="text-xs font-semibold opacity-70">{{ who(m) }} · {{ when(m.at) }}</p>
                            <p class="mt-0.5 whitespace-pre-wrap">{{ m.body }}</p>
                        </div>
                    </div>
                </div>
                <form class="flex items-end gap-2 border-t border-slate-100 p-3" @submit.prevent="send">
                    <textarea v-model="reply" rows="2" maxlength="2000" aria-label="Answer" placeholder="Answer as KoCourt help. The customer gets a notification."
                        class="min-h-[44px] flex-1 resize-y rounded-lg border border-slate-200 px-3 py-2 text-sm focus:border-slate-400 focus:outline-none" />
                    <button type="submit" class="btn-dark" :disabled="!reply.trim() || sending">
                        <Loader2 v-if="sending" :size="16" class="animate-spin" /><Send v-else :size="16" /> Send
                    </button>
                </form>
            </section>
            <section v-else class="hidden items-center justify-center rounded-xl border border-dashed border-slate-200 p-10 text-sm text-slate-500 lg:flex">Pick a chat to read and answer it.</section>
        </div>
    </div>
</template>

<style scoped>
.chip { @apply inline-flex h-8 items-center gap-1.5 whitespace-nowrap rounded-full border border-slate-200 bg-white px-3 text-sm font-medium text-slate-600 transition hover:border-slate-300 hover:text-slate-900; }
.chip-on { @apply border-slate-900 bg-slate-900 text-white hover:border-slate-900 hover:text-white; }
.btn-dark { @apply inline-flex h-10 items-center justify-center gap-2 rounded-lg bg-slate-900 px-4 text-sm font-semibold text-white hover:bg-slate-800 disabled:opacity-50; }
</style>
