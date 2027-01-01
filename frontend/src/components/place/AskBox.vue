<script setup>
// "Tell us what you need": a sentence such as "haircut and shave tomorrow evening" goes to the booking
// assistant (POST /places/:id/assist) and the page fills in what it understood from the place's real free
// times. Nothing is booked here; the customer still confirms on the usual sheet. Same as the app's AskBox.
import { ref } from 'vue'
import axios from 'axios'
import { Sparkles, ArrowRight, Loader2 } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import { t } from '../../i18n'

const props = defineProps({ placeId: { type: [Number, String], required: true }, hint: { type: String, default: '' } })
const emit = defineEmits(['reply'])
const toast = useToastStore()
const text = ref('')
const busy = ref(false)

async function send() {
    const said = text.value.trim()
    if (!said || busy.value) return
    busy.value = true
    try {
        const res = await axios.post(`/places/${props.placeId}/assist`, { text: said })
        if (res.data && typeof res.data === 'object') emit('reply', res.data)
    } catch (e) {
        toast.error(e?.response?.data?.message || t('Could not read that. Please pick below.'))
    } finally { busy.value = false }
}
</script>

<template>
    <form class="mb-6" @submit.prevent="send">
        <label class="mb-1.5 block text-[13px] font-bold text-on-surface" for="ask-box">{{ t('Tell us what you need') }}</label>
        <div class="flex items-center gap-2 rounded-2xl border border-surface-variant/60 bg-white px-3 focus-within:border-primary">
            <Sparkles class="h-4 w-4 shrink-0 text-primary" aria-hidden="true" />
            <input id="ask-box" v-model="text" class="h-12 min-w-0 flex-1 bg-transparent text-[14px] outline-none" maxlength="300" :placeholder="hint" enterkeyhint="send" />
            <button type="submit" class="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-primary text-white disabled:opacity-50" :disabled="busy || !text.trim()" :aria-label="t('Fill it in')">
                <Loader2 v-if="busy" class="h-4 w-4 animate-spin" aria-hidden="true" />
                <ArrowRight v-else class="h-4 w-4" aria-hidden="true" />
            </button>
        </div>
    </form>
</template>
