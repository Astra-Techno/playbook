<script setup>
// The ticket every booking shows, the same as the app's KoTicket: navy photo header with the
// kind and a countdown pill, the facts, a tear line, then the QR and its 8-letter code.
import { computed, ref, watchEffect } from 'vue'
import QRCode from 'qrcode'
import { t } from '../../i18n'

const props = defineProps({
    name: { type: String, required: true },
    photo: { type: String, default: '' },
    kind: { type: String, default: '' },
    area: { type: String, default: '' },
    badge: { type: String, default: '' },
    facts: { type: Array, default: () => [] }, // [{ label, value }]
    qrPayload: { type: String, default: '' },
    code: { type: String, default: '' },
    noQr: { type: String, default: '' },
    footer: { type: String, default: '' },
    dimmed: { type: Boolean, default: false },
})

const qr = ref('')
watchEffect(async () => {
    qr.value = props.qrPayload
        ? await QRCode.toDataURL(props.qrPayload, { margin: 0, width: 336, errorCorrectionLevel: 'M', color: { dark: '#16284C', light: '#FFFFFF' } })
        : ''
})
const spaced = computed(() => (props.code.length === 8 ? `${props.code.slice(0, 4)} ${props.code.slice(4)}` : props.code))
</script>

<template>
    <article class="overflow-hidden rounded-[22px] bg-white shadow-[0_14px_34px_rgba(22,40,76,0.10)]" :class="dimmed && 'opacity-60'">
        <header class="relative h-[124px] bg-primary">
            <img @error="(e) => (e.target.style.display = 'none')" v-if="photo" :src="photo" alt="" class="absolute inset-0 h-full w-full object-cover opacity-45" loading="lazy" />
            <div class="absolute inset-0 bg-gradient-to-t from-primary via-primary/60 to-transparent" />
            <span v-if="badge" class="absolute right-3 top-3 rounded-full bg-amber-brand px-2.5 py-1 text-[12px] font-extrabold text-primary">{{ badge }}</span>
            <div class="absolute inset-x-4 bottom-3">
                <span v-if="kind" class="rounded-[5px] bg-amber-brand px-1.5 py-0.5 text-[10px] font-extrabold uppercase tracking-[0.08em] text-primary">{{ kind }}</span>
                <h2 class="mt-1 truncate text-[19px] font-extrabold leading-tight text-white">{{ name }}</h2>
                <p v-if="area" class="truncate text-[12.5px] text-white/85">{{ area }}</p>
            </div>
        </header>

        <div class="flex justify-between gap-2 px-[18px] pb-3 pt-3.5">
            <div v-for="(f, i) in facts" :key="i" :class="i === 0 ? 'text-left' : i === facts.length - 1 ? 'text-right' : 'text-center'">
                <p class="text-[10.5px] font-bold uppercase tracking-[0.08em] text-on-surface-variant">{{ f.label }}</p>
                <p class="font-score text-[21px] font-bold leading-tight text-primary">{{ f.value }}</p>
            </div>
        </div>

        <div class="relative h-5" aria-hidden="true">
            <span class="absolute -left-2.5 top-0 h-5 w-5 rounded-full bg-surface" />
            <span class="absolute -right-2.5 top-0 h-5 w-5 rounded-full bg-surface" />
            <span class="absolute inset-x-4 top-1/2 border-t-2 border-dashed border-outline-variant" />
        </div>

        <div class="flex flex-col items-center px-5 pb-5 pt-2 text-center">
            <template v-if="qr">
                <div class="rounded-2xl border border-outline-variant p-2.5">
                    <img :src="qr" :alt="t('Check-in QR code')" class="h-[168px] w-[168px]" />
                </div>
                <p class="mt-3 font-score text-[22px] font-bold tracking-[0.3em] text-primary">{{ spaced }}</p>
            </template>
            <p v-else-if="noQr" class="rounded-xl bg-cream px-4 py-3 text-[14px] font-semibold text-primary">{{ noQr }}</p>
            <p v-if="footer" class="mt-2 text-[12.5px] text-on-surface-variant">{{ footer }}</p>
        </div>
    </article>
</template>
