<script setup>
// A taken hour on a court's page: "9–10 AM is full. Want a message if it frees up?" (the same as the
// app's full_slot_sheet.dart). Tell me watches the hour (POST /places/{id}/watch).
import { ref } from 'vue'
import { useRouter } from 'vue-router'
import axios from 'axios'
import { BellRing } from 'lucide-vue-next'
import { t } from '../../i18n'
import { useAuthStore } from '../../stores/auth'
import { useToastStore } from '../../stores/toast'
import { hoursLabel } from '../../utils/saved'

const props = defineProps({
    placeId: { type: [Number, String], required: true },
    date: { type: String, required: true },
    hour: { type: Number, required: true },
    spaceId: { type: [Number, String], default: null },
    spaceName: { type: String, default: '' },
    manySpaces: { type: Boolean, default: false },
    /** The next free hour's label ("10 AM"), or '' when none is left today. */
    nextFree: { type: String, default: '' },
})
const emit = defineEmits(['close', 'pick-next'])
const auth = useAuthStore()
const toast = useToastStore()
const router = useRouter()
const anyCourt = ref(props.manySpaces)
const saving = ref(false)
const done = ref(false)

const watch = async () => {
    if (!auth.isLoggedIn) { emit('close'); router.push('/login'); return }
    saving.value = true
    try {
        await axios.post(`/places/${props.placeId}/watch`, {
            day: props.date, start_hour: props.hour, end_hour: props.hour + 1,
            ...(!anyCourt.value && props.spaceId ? { sub_court_id: props.spaceId } : {}),
        })
        done.value = true
    } catch (e) {
        toast.error(t(e?.response?.data?.message || "Couldn't save. Try again."))
    } finally { saving.value = false }
}
</script>

<template>
    <div class="fixed inset-0 z-[70] flex items-end justify-center bg-black/40" @click.self="emit('close')">
        <div class="w-full max-w-[430px] rounded-t-3xl bg-cream px-5 pb-[max(1rem,env(safe-area-inset-bottom))] pt-5" role="dialog" :aria-label="t('{0} is full').replace('{0}', hoursLabel(hour, hour + 1))">
            <h2 class="text-[20px] font-extrabold text-on-surface">{{ done ? t("We'll tell you") : t('{0} is full').replace('{0}', hoursLabel(hour, hour + 1)) }}</h2>
            <p class="mt-1.5 text-[14.5px] leading-[1.4] text-on-surface-variant">
                {{ done ? t('If someone cancels, we send you a message straight away. The first to book gets it. See it in Saved.') : t('Want a message if it frees up? The first to book gets it.') }}
            </p>
            <div v-if="!done && manySpaces" class="mt-3.5 flex flex-wrap gap-2">
                <button type="button" class="min-h-9 rounded-full border px-3.5 text-[13.5px] font-bold" :class="anyCourt ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface'" :aria-pressed="anyCourt" @click="anyCourt = true">{{ t('Any court') }}</button>
                <button v-if="spaceName" type="button" class="min-h-9 rounded-full border px-3.5 text-[13.5px] font-bold" :class="!anyCourt ? 'border-primary bg-primary text-white' : 'border-outline-variant bg-white text-on-surface'" :aria-pressed="!anyCourt" @click="anyCourt = false">{{ t('Only {0}').replace('{0}', spaceName) }}</button>
            </div>
            <button v-if="done" type="button" class="btn-secondary mt-4 h-[52px] w-full" @click="emit('close')">{{ t('Done') }}</button>
            <template v-else>
                <button type="button" class="mt-4 flex h-[52px] w-full items-center justify-center gap-2 rounded-2xl bg-amber-brand text-[16px] font-extrabold text-primary disabled:opacity-60" :disabled="saving" @click="watch">
                    <BellRing :size="20" />{{ t('Tell me') }}
                </button>
                <button v-if="nextFree" type="button" class="mt-2 h-12 w-full text-[14.5px] font-bold text-primary" @click="emit('pick-next'); emit('close')">{{ t('Pick {0} instead').replace('{0}', nextFree) }}</button>
                <p v-else class="mt-2.5 text-center text-[13px] text-on-surface-variant">{{ t('No later hour is free today. Try another date.') }}</p>
            </template>
        </div>
    </div>
</template>
