<script setup>
// Customer help for a business (step 6): help chats about the places this person owns or works
// at, waiting ones first. Opening one answers it as the place. As in the business app.
import { computed, onMounted, ref } from 'vue'
import axios from 'axios'
import { useRouter } from 'vue-router'
import { LifeBuoy } from 'lucide-vue-next'
import { t } from '../i18n'
import { timeAgo } from '../utils/format'
import { topicLabel } from '../utils/trust'

const router = useRouter()
const TABS = [['', 'All'], ['open', 'Waiting'], ['answered', 'Answered'], ['solved', 'Solved']]
const status = ref('')
const chats = ref([])
const loaded = ref(false)
const failed = ref(false)
const load = async () => {
    failed.value = false
    try { chats.value = (await axios.get('/help/inbox', { params: status.value ? { status: status.value } : {} })).data.chats || [] }
    catch { failed.value = true }
    loaded.value = true
}
onMounted(load)
const pick = (k) => { status.value = k; load() }
const waiting = computed(() => chats.value.filter((c) => c.status === 'open').length)
const badge = (s) => (s === 'open' ? t('Waiting') : s === 'answered' ? t('Answered') : t('Solved'))
</script>

<template>
    <div class="min-h-full bg-cream px-5 pb-28 pt-2">
        <p class="text-[14px] text-on-surface-variant">{{ t('Customers who need help with a booking at your place. Answer here; they get a notification.') }}</p>
        <div class="mt-3 flex gap-2 overflow-x-auto scrollbar-hide" role="tablist">
            <button v-for="[k, l] in TABS" :key="k" type="button" role="tab" :aria-selected="status === k" class="min-h-9 shrink-0 rounded-full border px-3.5 text-[13.5px] font-bold"
                :class="status === k ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface'" @click="pick(k)">
                {{ t(l) }}<span v-if="k === 'open' && !status && waiting" class="ml-1">· {{ waiting }}</span>
            </button>
        </div>
        <div v-if="failed" class="py-12 text-center"><button type="button" class="btn-secondary" @click="load">{{ t('Try again') }}</button></div>
        <div v-else-if="!loaded" class="mt-4 h-[200px] animate-pulse rounded-[18px] bg-white/70" />
        <div v-else-if="!chats.length" class="mt-10 flex flex-col items-center gap-2 text-center">
            <LifeBuoy :size="30" class="text-on-surface-variant" />
            <p class="text-[15px] font-bold text-on-surface">{{ t('No help chats') }}</p>
            <p class="text-[13.5px] text-on-surface-variant">{{ t('When a customer asks for help with a booking here, it shows up here.') }}</p>
        </div>
        <div v-else class="mt-4 divide-y divide-outline-variant overflow-hidden rounded-[18px] border border-outline-variant bg-white">
            <button v-for="c in chats" :key="c.id" type="button" class="flex w-full items-start gap-3 px-4 py-3 text-left" @click="router.push(`/help/${c.id}`)">
                <span class="min-w-0 flex-1">
                    <span class="block text-[15px] font-bold text-on-surface">{{ topicLabel(c.topic) }}</span>
                    <span class="block truncate text-[13px] text-on-surface-variant">{{ [c.customer, c.court_name, timeAgo(c.updated_at)].filter(Boolean).join(' · ') }}</span>
                    <span v-if="c.last" class="mt-0.5 block truncate text-[13px] text-on-surface">{{ c.last }}</span>
                </span>
                <span class="shrink-0 rounded-full px-2 py-0.5 text-[12px] font-bold"
                    :class="c.status === 'open' ? 'bg-[#FFF4DF] text-[#B45309]' : c.status === 'answered' ? 'bg-[#E6F4EE] text-secondary' : 'bg-cream-deep text-on-surface-variant'">{{ badge(c.status) }}</span>
            </button>
        </div>
    </div>
</template>
