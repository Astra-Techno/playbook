<script setup>
// Rewards, the same as the app's RewardsScreen: Reservd points and level, stamp cards from
// places, invite a friend and the points history (GET /rewards).
import { ref, computed, onMounted } from 'vue'
import axios from 'axios'
import { Gift, Share2, Check, Store } from 'lucide-vue-next'
import { useToastStore } from '../stores/toast'
import { rupees, friendlyDay } from '../utils/format'
import { t, label } from '../i18n'
import { fill } from '../utils/ticket'
import { stampLine, tierLine, formatCount } from '../utils/offers'

const toast = useToastStore()
const data = ref(null)
const error = ref('')
const code = ref('')
const sending = ref(false)
const n = (v) => Math.round(Number(v) || 0)

async function load() {
    try {
        data.value = (await axios.get('/rewards')).data
        error.value = ''
    } catch (e) {
        error.value = e?.response?.data?.message || t('Rewards could not be loaded.')
    }
}
onMounted(load)

const tier = computed(() => data.value?.tier || {})
const progress = computed(() => {
    const next = tier.value.next
    if (!next) return 100
    const from = n(tier.value.from)
    return Math.min(100, Math.max(0, ((n(tier.value.bookings) - from) / Math.max(1, n(next.at) - from)) * 100))
})
const invite = computed(() => data.value?.invite || {})
const shareText = computed(() => fill('Book sports courts, halls and services on Reservd. Use my code {0} and we both get ₹{1} when you make your first booking: https://www.kocourt.com', [invite.value.code, n(invite.value.reward_rupees)]))

async function share() {
    try {
        if (navigator.share) await navigator.share({ text: shareText.value })
        else { await navigator.clipboard.writeText(shareText.value); toast.success(t('Copied')) }
    } catch { /* closed */ }
}

async function enterCode() {
    const text = code.value.trim()
    if (!text) return
    sending.value = true
    try {
        await axios.post('/rewards/invite', { code: text })
        toast.success(t('Done. You both get the points when your first booking is paid.'))
        code.value = ''
        await load()
    } catch (e) {
        toast.error(e?.response?.data?.message || t('That code could not be used.'))
    } finally { sending.value = false }
}
</script>

<template>
    <div class="page-gutter pb-10 pt-2">
        <div v-if="!data" class="py-16 text-center">
            <template v-if="error">
                <p class="text-on-surface-variant">{{ error }}</p>
                <button type="button" class="btn-secondary mt-3" @click="load">{{ t('Try again') }}</button>
            </template>
            <div v-else class="mx-auto h-40 animate-pulse rounded-[22px] bg-cream-deep" />
        </div>
        <template v-else>
            <section class="relative overflow-hidden rounded-[22px] bg-primary p-[18px] text-white">
                <span class="absolute -right-[60px] -top-[60px] h-[150px] w-[150px] rounded-full bg-[#233B66]" />
                <div class="relative">
                    <p class="text-[12px] font-extrabold tracking-[0.1em] text-amber-brand">{{ fill('{0} MEMBER', [label(tier, 'name').toUpperCase()]) }}</p>
                    <p class="mt-1.5 flex items-baseline gap-2"><span class="font-score text-[36px] font-bold leading-none">{{ formatCount(data.points) }}</span><span class="text-[16px] font-bold">{{ t('points') }}</span></p>
                    <p class="text-[13.5px] text-white/85">{{ fill('Worth {0} on your next booking', [rupees(Number(data.worth) || 0)]) }}</p>
                    <div class="mt-3.5 h-[7px] overflow-hidden rounded bg-[#34507F]"><div class="h-full rounded bg-amber-brand" :style="{ width: `${progress}%` }" /></div>
                    <p class="mt-2 text-[12.5px] text-white/85">{{ tierLine(tier) }} · {{ fill('{0} points for every ₹10', [n(data.rate?.earn_per_10)]) }}</p>
                </div>
            </section>
            <p class="mt-2 px-1 text-[12.5px] leading-snug text-on-surface-variant">{{ t("Points pay toward Reservd's fee when you book. Places' offers are separate and come off the price.") }}</p>

            <template v-if="data.stamps?.length">
                <h2 class="kicker">{{ t('STAMP CARDS') }}</h2>
                <div v-for="c in data.stamps" :key="c.offer_id" class="mb-2.5 rounded-2xl border border-outline-variant/70 bg-white p-3.5">
                    <router-link :to="`/courts/${c.court_id}`" class="flex items-center gap-2.5">
                        <img v-if="c.photo" v-photo :src="c.photo" alt="" class="h-10 w-10 rounded-[10px] object-cover" @error="c.photo = null" />
                        <span v-else class="grid h-10 w-10 place-items-center rounded-[10px] bg-cream-deep text-primary"><Store :size="20" /></span>
                        <span class="min-w-0">
                            <span class="block text-[15px] font-extrabold text-primary">{{ c.place }}</span>
                            <span class="block text-[12.5px] text-on-surface-variant">{{ label(c, 'title') }} · {{ stampLine(n(c.have), n(c.need)) }}</span>
                        </span>
                    </router-link>
                    <div class="mt-3 flex flex-wrap gap-2" :aria-label="stampLine(n(c.have), n(c.need))">
                        <span v-for="i in n(c.need)" :key="i" class="grid h-[26px] w-[26px] place-items-center rounded-full border-[1.4px]"
                            :class="i <= n(c.have) ? 'border-primary bg-primary text-amber-brand' : 'border-outline bg-white'"><Check v-if="i <= n(c.have)" :size="15" /></span>
                        <span class="grid h-[26px] w-[26px] place-items-center rounded-full bg-amber-brand text-[7.5px] font-black text-primary">{{ t('FREE') }}</span>
                    </div>
                </div>
            </template>

            <h2 class="kicker">{{ t('INVITE') }}</h2>
            <div class="flex items-center gap-3 rounded-2xl bg-[#FFF1D9] p-3.5">
                <span class="grid h-[42px] w-[42px] shrink-0 place-items-center rounded-xl bg-amber-brand text-primary"><Gift :size="22" /></span>
                <div class="min-w-0">
                    <p class="text-[15.5px] font-extrabold text-primary">{{ fill('Invite a friend, both get ₹{0}', [n(invite.reward_rupees)]) }}</p>
                    <p class="text-[12.5px] text-on-surface-variant">{{ t('When they make their first booking') }}</p>
                    <p v-if="n(invite.friends) > 0" class="text-[12.5px] font-bold text-secondary">{{ fill('{0} friends joined so far', [n(invite.friends)]) }}</p>
                </div>
            </div>
            <div class="mt-2.5 flex gap-2.5">
                <p class="grid h-[50px] flex-1 select-all place-items-center rounded-[14px] border-[1.2px] border-primary bg-white font-score text-[18px] font-bold tracking-[3px] text-primary">{{ invite.code }}</p>
                <button type="button" class="inline-flex h-[50px] items-center gap-1.5 rounded-[14px] bg-primary px-5 font-extrabold text-white" @click="share"><Share2 :size="18" />{{ t('Share') }}</button>
            </div>
            <template v-if="invite.can_enter">
                <p class="mt-3.5 font-extrabold text-primary">{{ t("Have a friend's code?") }}</p>
                <form class="mt-1.5 flex gap-2.5" @submit.prevent="enterCode">
                    <input v-model="code" class="input-field flex-1 uppercase" :placeholder="t('ENTER CODE')" :aria-label="t('ENTER CODE')" />
                    <button type="submit" class="h-[50px] rounded-[14px] border border-primary px-5 font-extrabold text-primary disabled:opacity-60" :disabled="sending">{{ t('Apply') }}</button>
                </form>
            </template>
            <p v-else-if="invite.entered && !invite.rewarded" class="mt-2.5 text-[12.5px] font-bold text-secondary">{{ t("Your friend's code is saved. The points come with your first paid booking.") }}</p>

            <template v-if="data.history?.length">
                <h2 class="kicker">{{ t('POINTS HISTORY') }}</h2>
                <ul class="divide-y divide-outline-variant/60 rounded-2xl border border-outline-variant/70 bg-white">
                    <li v-for="(h, i) in data.history" :key="i" class="flex items-center justify-between px-4 py-2.5">
                        <span>
                            <span class="block text-[14px] font-bold text-primary">{{ label(h, 'what') }}</span>
                            <span class="block text-[12.5px] text-on-surface-variant">{{ friendlyDay(String(h.at).replace(' ', 'T')) }}</span>
                        </span>
                        <span class="font-score text-[15px] font-bold" :class="n(h.points) > 0 ? 'text-secondary' : 'text-on-surface-variant'">{{ n(h.points) > 0 ? '+' : '' }}{{ n(h.points) }}</span>
                    </li>
                </ul>
            </template>
        </template>
    </div>
</template>

<style scoped>
.kicker { @apply mb-2 mt-5 px-1 text-[12px] font-extrabold uppercase tracking-[0.08em] text-on-surface-variant; }
</style>
