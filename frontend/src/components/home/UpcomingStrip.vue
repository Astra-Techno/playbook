<script setup>
// Home's Upcoming strip: what the signed-in customer has coming, every kind of booking.
import { onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import axios from 'axios'
import { CalendarClock } from 'lucide-vue-next'
import { upcomingRows, upcomingCard } from '../../utils/upcoming'
import { t } from '../../i18n'

const router = useRouter()
const cards = ref([])

onMounted(async () => {
    try {
        const res = await axios.get('/explore/upcoming')
        cards.value = upcomingRows(res.data).slice(0, 8).map(i => upcomingCard(i))
    } catch { /* no strip */ }
})
</script>

<template>
    <section v-if="cards.length" class="mt-4" aria-labelledby="upcoming-h">
        <div class="flex items-center justify-between px-5">
            <h2 id="upcoming-h" class="text-[17px] font-bold text-on-surface">{{ t('Upcoming') }}</h2>
            <button type="button" class="text-[13px] font-bold text-primary" @click="router.push('/bookings')">{{ t('All bookings') }}</button>
        </div>
        <div class="mt-2 flex gap-3 overflow-x-auto px-5 pb-1 scrollbar-hide">
            <button v-for="(c, i) in cards" :key="i" type="button" class="w-[240px] shrink-0 rounded-2xl border p-3.5 text-left transition active:scale-[0.98]"
                :class="c.urgent ? 'border-primary/40 bg-primary/5' : 'border-surface-variant/50 bg-surface-container-lowest'"
                @click="router.push(c.route)">
                <p class="flex items-center gap-1.5 text-[12px] font-bold" :class="c.urgent ? 'text-primary' : 'text-on-surface-variant'">
                    <CalendarClock :size="14" />{{ c.top }}
                </p>
                <p class="mt-1 truncate text-[15px] font-bold text-on-surface">{{ c.title }}</p>
                <p v-if="c.line" class="mt-0.5 line-clamp-2 text-[12.5px] text-on-surface-variant">{{ c.line }}</p>
            </button>
        </div>
    </section>
</template>
