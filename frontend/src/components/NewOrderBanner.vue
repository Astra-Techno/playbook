<script setup>
// The new-order popup on the business pages (stores/newOrders.js), like the business app's.
import { computed, ref } from 'vue'
import { BellRing, X } from 'lucide-vue-next'
import { useNewOrdersStore } from '../stores/newOrders'
import { t } from '../i18n'

const orders = useNewOrdersStore()
const latest = computed(() => orders.showing[orders.showing.length - 1] || null)
const more = computed(() => Math.max(0, orders.showing.length - 1))
const askable = ref(orders.canAskAlerts())
const ask = async () => { await orders.askAlerts(); askable.value = orders.canAskAlerts() }
const seeAll = (go) => { orders.dismiss(); go('/notifications') }
</script>

<template>
    <Transition
        enter-active-class="transition duration-200 ease-out"
        enter-from-class="opacity-0 -translate-y-4"
        leave-active-class="transition duration-150 ease-in"
        leave-to-class="opacity-0 -translate-y-4">
        <div v-if="latest" :key="latest.id" data-test="new-order-banner" role="alert"
            class="pointer-events-auto flex items-start gap-3 rounded-[18px] border border-outline-variant bg-white p-3.5 pr-2 shadow-xl">
            <div class="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-primary">
                <BellRing :size="20" class="text-amber-brand" />
            </div>
            <div class="min-w-0 flex-1">
                <p class="truncate text-[15px] font-extrabold text-primary">{{ latest.title }}</p>
                <p v-if="latest.body" class="mt-0.5 line-clamp-2 text-[13px] text-on-surface-variant">{{ latest.body }}</p>
                <div class="mt-2 flex flex-wrap items-center gap-x-3 gap-y-1">
                    <button type="button" data-test="new-order-view"
                        class="h-[34px] rounded-full bg-amber-brand px-4 text-[13px] font-extrabold text-primary"
                        @click="orders.view(latest)">{{ t('View') }}</button>
                    <RouterLink v-if="more" v-slot="{ navigate }" to="/notifications" custom>
                        <button type="button" class="text-[13px] font-bold text-primary" @click="seeAll(() => navigate())">{{ t('+{0} more').replace('{0}', more) }}</button>
                    </RouterLink>
                    <button v-if="askable" type="button" class="text-[12.5px] font-semibold text-on-surface-variant underline underline-offset-2" @click="ask">
                        {{ t('Alert me in other tabs too') }}
                    </button>
                </div>
            </div>
            <button type="button" data-test="new-order-close" :aria-label="t('Close')"
                class="flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-on-surface-variant hover:bg-surface-container"
                @click="orders.dismiss()"><X :size="18" /></button>
        </div>
    </Transition>
</template>
