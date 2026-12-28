<script setup>
// The next booking on top of My bookings: navy, with its QR, one tap from the desk.
import { onMounted, ref } from 'vue'
import QRCode from 'qrcode'
import { t } from '../../i18n'
import { loadPass, nextKicker } from '../../utils/ticket'

const props = defineProps({ entry: { type: Object, required: true } })
const qr = ref('')
onMounted(async () => {
    if (!props.entry.passId) return
    const { payload } = await loadPass(props.entry.passId)
    if (payload) qr.value = await QRCode.toDataURL(payload, { margin: 0, width: 172, color: { dark: '#16284C', light: '#FFFFFF' } })
})
</script>

<template>
    <RouterLink :to="entry.route" class="mb-1.5 flex items-center gap-3.5 rounded-[22px] bg-primary p-4 shadow-[0_12px_28px_rgba(22,40,76,0.22)]">
        <div class="min-w-0 flex-1">
            <p class="text-[11px] font-extrabold tracking-[0.06em] text-amber-brand">{{ nextKicker(entry.start) }}</p>
            <p class="mt-1 line-clamp-2 text-[18px] font-extrabold leading-tight text-white">{{ entry.name }}</p>
            <p v-if="entry.line" class="truncate text-[13px] text-white/85">{{ entry.line }}</p>
            <span class="mt-3 inline-flex h-10 items-center rounded-full bg-amber-brand px-[18px] text-[14px] font-extrabold text-primary">{{ t('Show ticket') }}</span>
        </div>
        <div v-if="qr" class="shrink-0 rounded-xl bg-white p-1.5">
            <img :src="qr" :alt="t('Check-in QR code')" class="h-[86px] w-[86px]" />
        </div>
    </RouterLink>
</template>
