<script setup>
// My enquiries (GET /enquiries/mine): open ones first, in groups when sent to several
// businesses together, with the lowest price marked; pay a price, or withdraw. Then the rest.
import { computed, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import axios from 'axios'
import { Inbox, Tag } from 'lucide-vue-next'
import { useToastStore } from '../stores/toast'
import { rupees, friendlyDay } from '../utils/format'
import { myEnquiries, enquiryOpen, enquiryGroups, cheapestQuote, enquiryWordAmong, canPayQuote, enquiryLines, firstStart, bookedPaymentId, siblingsOpen, siteVisitLine } from '../utils/hall'
import { pay } from '../utils/checkout'
import { t } from '../i18n'

const router = useRouter()
const toast = useToastStore()
const rows = ref(null)
const busy = ref(null)
const failed = ref(false)

async function load() {
    failed.value = false
    try { rows.value = myEnquiries((await axios.get('/enquiries/mine')).data) } catch { rows.value = rows.value || []; failed.value = true }
}
onMounted(load)

const open = computed(() => enquiryGroups((rows.value || []).filter(enquiryOpen)))
const closed = computed(() => (rows.value || []).filter(e => !enquiryOpen(e)))
const tone = (e) => ({ quoted: 'bg-primary/10 text-primary', booked: 'bg-secondary/10 text-secondary', new: 'bg-amber-100 text-amber-800' }[e.status] || 'bg-surface-container text-on-surface-variant')

async function payQuote(e) {
    busy.value = e.id
    const n = siblingsOpen(e, rows.value)
    const r = await pay({
        type: 'day',
        payload: { court_id: e.place_id, enquiry_id: e.id },
        summary: [e.place, ...enquiryLines(e), ...(n ? [`Your ${n === 1 ? 'other enquiry is' : `${n} other enquiries are`} withdrawn when this is paid`] : [])],
        eventStart: firstStart(e),
    })
    busy.value = null
    if (r.ok) { toast.success('Booked. Your advance is paid.'); load() } else if (!r.cancelled) toast.error(r.error || 'Payment did not go through. Nothing was booked.')
}

async function withdraw(e) {
    const words = e.status === 'quoted' ? 'The price is dropped and your dates are freed for others.' : 'The business is told you no longer need it.'
    if (!window.confirm(`Withdraw this enquiry?\n\n${words}`)) return
    busy.value = e.id
    try {
        await axios.post(`/enquiries/${e.id}/withdraw`)
        toast.success('Enquiry withdrawn.')
        load()
    } catch (err) {
        toast.error(err.response?.data?.message || 'The enquiry could not be withdrawn.')
    } finally { busy.value = null }
}
</script>

<template>
    <div class="min-h-full bg-white px-5 pb-10 pt-3">
        <div v-if="rows === null" class="space-y-3"><div v-for="i in 3" :key="i" class="h-32 animate-pulse rounded-2xl bg-surface-container" /></div>

        <div v-else-if="!rows.length" class="py-16 text-center">
            <Inbox :size="40" class="mx-auto text-on-surface-variant/50" />
            <p class="mt-3 text-[16px] font-bold text-on-surface">{{ t('No enquiries yet') }}</p>
            <p class="mt-1 text-[14px] text-on-surface-variant">{{ t('Ask a hall or a caterer for a price, and it shows here.') }}</p>
            <button type="button" class="btn-primary mt-5" @click="router.push('/sections/venues')">{{ t('Find a hall') }}</button>
        </div>

        <template v-else>
            <p v-if="failed" class="mb-3 rounded-2xl bg-error-container p-3 text-[13.5px] text-error">{{ t('Could not refresh. Showing what we had.') }}</p>

            <section v-if="open.length" aria-labelledby="open-h">
                <h2 id="open-h" class="mb-2 text-[15px] font-bold text-on-surface-variant">{{ t('Open enquiries') }}</h2>
                <div v-for="(group, gi) in open" :key="gi" class="mb-4" :class="group.length > 1 ? 'rounded-3xl border border-dashed border-surface-variant p-2' : ''">
                    <p v-if="group.length > 1" class="px-2 pb-2 pt-1 text-[12.5px] font-semibold text-on-surface-variant">{{ t('Sent together') }} · {{ group.length }}</p>
                    <article v-for="e in group" :key="e.id" class="mb-2 rounded-2xl border border-surface-variant/50 bg-white p-4 last:mb-0">
                        <div class="flex items-start justify-between gap-3">
                            <button type="button" class="min-w-0 text-left" @click="router.push(`/places/${e.place_id}`)">
                                <p class="truncate text-[16px] font-bold text-on-surface">{{ e.place }}</p>
                                <p class="text-[13px] text-on-surface-variant">{{ e.event_type }}<template v-if="e.guests"> · {{ e.guests }} {{ t('guests') }}</template></p>
                            </button>
                            <span class="shrink-0 rounded-full px-2.5 py-1 text-[11.5px] font-bold" :class="tone(e)">{{ t(enquiryWordAmong(e, rows)) }}</span>
                        </div>
                        <p v-for="l in enquiryLines(e)" :key="l" class="mt-1.5 text-[13.5px] text-on-surface">{{ l }}</p>
                        <p v-if="siteVisitLine(e, t)" class="mt-1 text-[13.5px] font-bold text-primary">{{ siteVisitLine(e, t) }}</p>
                        <p v-if="e.venue" class="mt-0.5 text-[12.5px] text-on-surface-variant">{{ t('At') }} {{ e.venue }}</p>

                        <div v-if="e.status === 'quoted' && e.quote" class="mt-3 rounded-xl bg-surface-container-low p-3">
                            <p class="flex items-center gap-2 text-[18px] font-bold text-on-surface">
                                {{ rupees(e.quote.price) }}
                                <span v-if="cheapestQuote(group) === e.id" class="inline-flex items-center gap-1 rounded-full bg-secondary/10 px-2 py-0.5 text-[11px] font-bold text-secondary"><Tag :size="11" />{{ t('Lowest price') }}</span>
                            </p>
                            <p v-if="e.quote.note" class="mt-0.5 text-[13px] text-on-surface-variant">{{ e.quote.note }}</p>
                            <p v-if="e.quote.token" class="mt-1 text-[13px] font-bold text-on-surface">{{ t('Pay a token of {0} now to book the date. The rest is due later.').replace('{0}', rupees(e.quote.token)) }}</p>
                            <p v-if="e.quote.expires_at" class="mt-0.5 text-[12px] text-on-surface-variant">{{ t('Held until') }} {{ friendlyDay(e.quote.expires_at) }}</p>
                        </div>

                        <div class="mt-3 flex items-center gap-2">
                            <button v-if="canPayQuote(e)" type="button" class="btn-primary flex-1" :disabled="busy !== null" @click="payQuote(e)">{{ e.quote?.token ? t('Pay {0} token to book').replace('{0}', rupees(e.quote.token)) : t('Pay advance and book') }}</button>
                            <button type="button" class="h-11 shrink-0 rounded-xl border border-surface-variant px-4 text-[14px] font-bold text-on-surface-variant disabled:opacity-50" :disabled="busy !== null" @click="withdraw(e)">{{ t('Withdraw') }}</button>
                        </div>
                    </article>
                </div>
            </section>

            <section v-if="closed.length" class="mt-6" aria-labelledby="closed-h">
                <h2 id="closed-h" class="mb-2 text-[15px] font-bold text-on-surface-variant">{{ t('Earlier') }}</h2>
                <ul class="space-y-2">
                    <li v-for="e in closed" :key="e.id" class="flex items-center justify-between gap-3 rounded-2xl border border-surface-variant/40 p-3.5">
                        <div class="min-w-0">
                            <p class="truncate text-[14.5px] font-bold text-on-surface">{{ e.place }}</p>
                            <p class="truncate text-[12.5px] text-on-surface-variant">{{ enquiryLines(e)[0] }}</p>
                        </div>
                        <button v-if="e.status === 'booked' && bookedPaymentId(e)" type="button" class="shrink-0 text-[13px] font-bold text-primary" @click="router.push(`/hall-booking/${bookedPaymentId(e)}`)">{{ t('See booking') }}</button>
                        <span v-else class="shrink-0 rounded-full px-2.5 py-1 text-[11.5px] font-bold" :class="tone(e)">{{ t(enquiryWordAmong(e, rows)) }}</span>
                    </li>
                </ul>
            </section>
        </template>
    </div>
</template>
