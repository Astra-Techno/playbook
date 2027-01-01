<script setup>
// "Why you can trust this place", from GET /places/{id}/trust: the same rows as the app's sheet.
import { computed, onMounted, ref } from 'vue'
import axios from 'axios'
import { useRouter } from 'vue-router'
import { X, BadgeCheck, Star, CalendarDays, Lock, MessageCircle, ChevronRight } from 'lucide-vue-next'
import { t } from '../../i18n'
import { fill } from '../../utils/ticket'

const props = defineProps({ placeId: { type: [Number, String], required: true } })
const emit = defineEmits(['close'])
const router = useRouter()
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const trust = ref(null)
const failed = ref(false)

onMounted(async () => {
    try {
        const res = await axios.get(`/places/${props.placeId}/trust`)
        trust.value = res.data?.trust || null
        if (!trust.value) failed.value = true
    } catch { failed.value = true }
})

const rows = computed(() => {
    const tr = trust.value
    if (!tr) return []
    const out = []
    if (tr.verified) {
        const d = tr.verified_on ? new Date(`${String(tr.verified_on).slice(0, 10)}T00:00:00`) : null
        out.push({ icon: BadgeCheck, tone: 'amber', title: t('Verified by Reservd'),
            line: d && !Number.isNaN(d.getTime()) ? fill('Reservd checked this place on {0}.', [`${d.getDate()} ${t(MONTHS[d.getMonth()])} ${d.getFullYear()}`]) : t('Reservd checked this place.') })
    }
    const reviews = Number(tr.reviews) || 0
    out.push({ icon: Star, tone: 'amber', title: tr.rating != null && reviews > 0 ? fill('{0} from {1} people who came here', [tr.rating, reviews]) : t('No ratings yet'),
        line: t('Only people who booked through Reservd can rate.') })
    const booked = Number(tr.booked_month) || 0
    if (booked > 0) out.push({ icon: CalendarDays, tone: 'navy', title: booked === 1 ? t('Booked once this month') : fill('Booked {0} times this month', [booked]), line: t('On Reservd, by people near you.') })
    out.push({ icon: Lock, tone: 'green', title: t('Your money is safe'), line: t('You pay through Reservd. If the place cancels, all of it comes back.') })
    out.push({ icon: MessageCircle, tone: 'navy', title: t('Help when you need it'), line: t('Chat with Reservd about any booking.'), help: true })
    return out
})
const TILE = { amber: 'bg-[#FFF4DF] text-[#B45309]', navy: 'bg-cream-deep text-primary', green: 'bg-[#E6F4EE] text-secondary' }
const help = () => { emit('close'); router.push('/help') }
</script>

<template>
    <div class="fixed inset-0 z-[410] flex items-end justify-center bg-black/40 sm:items-center" @click.self="emit('close')">
        <section role="dialog" aria-modal="true" aria-labelledby="trust-h" class="w-full max-w-[430px] rounded-t-3xl bg-white px-5 pb-[max(1rem,env(safe-area-inset-bottom))] pt-3 sm:rounded-3xl">
            <div class="mx-auto mb-2 h-1 w-9 rounded-full bg-outline-variant sm:hidden" />
            <div class="flex items-center">
                <h2 id="trust-h" class="flex-1 text-[19px] font-extrabold text-primary">{{ t('Why you can trust this place') }}</h2>
                <button type="button" class="rounded-full p-1.5 hover:bg-cream-deep" :aria-label="t('Close')" @click="emit('close')"><X :size="20" /></button>
            </div>
            <p v-if="failed" class="py-8 text-center text-on-surface-variant">{{ t('Could not load this. Try again later.') }}</p>
            <div v-else-if="!trust" class="my-4 h-[260px] animate-pulse rounded-2xl bg-cream" />
            <ul v-else class="mt-1 divide-y divide-outline-variant">
                <li v-for="r in rows" :key="r.title">
                    <component :is="r.help ? 'button' : 'div'" :type="r.help ? 'button' : undefined" class="flex w-full items-start gap-3.5 py-3 text-left" @click="r.help && help()">
                        <span class="flex h-9 w-9 shrink-0 items-center justify-center rounded-[10px]" :class="TILE[r.tone]"><component :is="r.icon" :size="20" /></span>
                        <span class="min-w-0 flex-1">
                            <span class="block text-[15px] font-extrabold" :class="r.tone === 'green' ? 'text-secondary' : 'text-primary'">{{ r.title }}</span>
                            <span class="mt-0.5 block text-[13px] leading-snug text-on-surface-variant">{{ r.line }}</span>
                        </span>
                        <ChevronRight v-if="r.help" :size="20" class="mt-2 shrink-0 text-on-surface-variant" />
                    </component>
                </li>
            </ul>
        </section>
    </div>
</template>
