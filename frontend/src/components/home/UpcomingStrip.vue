<script setup>
// Home's Upcoming strip: what the signed-in customer has coming, every kind of booking.
import { onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import axios from 'axios'
import { ChevronRight, ReceiptText } from 'lucide-vue-next'
import { upcomingRows, upcomingCard } from '../../utils/upcoming'
import { t } from '../../i18n'

const router = useRouter()
const cards = ref([])

onMounted(async () => {
    try {
        const res = await axios.get('/explore/upcoming')
        cards.value = upcomingRows(res.data).slice(0, 8).map(i => {
            const start = i.start ? new Date(String(i.start).replace(' ', 'T')) : null
            const ok = start && !isNaN(start)
            return { ...upcomingCard(i), day: ok ? start.getDate() : null, month: ok ? start.toLocaleString('en-IN', { month: 'short' }).toUpperCase() : '' }
        })
    } catch { /* no strip */ }
})
</script>

<template>
    <section v-if="cards.length" aria-labelledby="upcoming-h">
        <div class="flex items-center px-5 pb-2.5 pt-[22px]">
            <h2 id="upcoming-h" class="flex-1 truncate text-[18.5px] font-extrabold text-on-surface">{{ t('Upcoming') }}</h2>
            <button type="button" class="flex items-center text-[13.5px] font-bold text-primary" @click="router.push('/bookings')">{{ t('All bookings') }}<ChevronRight :size="17" /></button>
        </div>
        <div class="flex gap-2.5 overflow-x-auto px-5 pb-1 scrollbar-hide">
            <button v-for="(c, i) in cards" :key="i" type="button"
                class="flex w-[272px] shrink-0 items-center gap-3 rounded-[18px] border p-2.5 text-left transition active:scale-[0.98]"
                :class="c.urgent ? 'border-amber-600/40 bg-[#FFF4DF]' : 'border-outline-variant bg-white'"
                @click="router.push(c.route)">
                <!-- A ticket stub: the day and month, navy, or amber when it needs the customer -->
                <span class="flex h-[58px] w-[54px] shrink-0 flex-col items-center justify-center rounded-[13px]" :class="c.urgent ? 'bg-amber-brand text-primary' : 'bg-primary text-white'">
                    <template v-if="c.day">
                        <span class="text-[21px] font-extrabold leading-none">{{ c.day }}</span>
                        <span class="mt-0.5 text-[10.5px] font-extrabold tracking-[0.8px]" :class="c.urgent ? 'text-primary' : 'text-amber-brand'">{{ c.month }}</span>
                    </template>
                    <ReceiptText v-else :size="20" />
                </span>
                <span class="min-w-0 flex-1">
                    <span class="block truncate text-[12px] font-extrabold" :class="c.urgent ? 'text-amber-800' : 'text-primary'">{{ c.top }}</span>
                    <span class="block truncate text-[15.5px] font-extrabold text-on-surface">{{ c.title }}</span>
                    <span v-if="c.line" class="block truncate text-[12.5px] text-on-surface-variant">{{ c.line }}</span>
                </span>
                <ChevronRight :size="18" class="shrink-0 text-outline" />
            </button>
        </div>
    </section>
</template>
