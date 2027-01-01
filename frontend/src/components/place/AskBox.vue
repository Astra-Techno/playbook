<script setup>
// "Tell us what you need": a sentence such as "haircut and shave tomorrow evening" goes to the booking
// assistant (POST /places/:id/assist) and the page fills in what it understood from the place's real free
// times. Nothing is booked here; the customer still confirms on the usual sheet. Same as the app's AskBox.
import { onBeforeUnmount, ref } from 'vue'
import axios from 'axios'
import { Sparkles, ArrowRight, Loader2, Mic } from 'lucide-vue-next'
import { useToastStore } from '../../stores/toast'
import { t, lang } from '../../i18n'

const props = defineProps({ placeId: { type: [Number, String], required: true }, hint: { type: String, default: '' } })
const emit = defineEmits(['reply'])
const toast = useToastStore()
const text = ref('')
const busy = ref(false)

// Voice: the browser's own speech recognition, in Tamil or English as the page is set. The words go into
// the box and are sent as typed; where the browser has none, the microphone is not shown.
const Recognition = typeof window !== 'undefined' ? (window.SpeechRecognition || window.webkitSpeechRecognition) : null
const listening = ref(false)
let rec = null
function listen() {
    if (!Recognition) return
    if (listening.value) { rec?.stop(); return }
    rec = new Recognition()
    rec.lang = lang.value === 'ta' ? 'ta-IN' : 'en-IN'
    rec.interimResults = true
    rec.maxAlternatives = 1
    let heard = ''
    rec.onresult = (e) => {
        heard = Array.from(e.results).map(r => r[0]?.transcript || '').join(' ').trim()
        text.value = heard
    }
    rec.onerror = (e) => {
        if (e.error === 'not-allowed' || e.error === 'service-not-allowed') toast.error(t('Allow the microphone to speak, or type instead.'))
        else if (e.error !== 'aborted' && e.error !== 'no-speech') toast.error(t('Could not hear that. Please type instead.'))
    }
    rec.onend = () => { listening.value = false; rec = null; if (heard) send() }
    listening.value = true
    try { rec.start() } catch { listening.value = false; rec = null }
}
onBeforeUnmount(() => rec?.abort())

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
            <input id="ask-box" v-model="text" class="h-12 min-w-0 flex-1 bg-transparent text-[14px] outline-none" maxlength="300" :placeholder="listening ? t('Listening…') : hint" enterkeyhint="send" />
            <button v-if="Recognition" type="button" class="grid h-9 w-9 shrink-0 place-items-center rounded-full" :class="listening ? 'bg-amber-brand text-primary animate-pulse' : 'bg-surface-variant/40 text-primary'" :aria-label="listening ? t('Stop listening') : t('Speak')" :aria-pressed="listening" @click="listen">
                <Mic class="h-4 w-4" aria-hidden="true" />
            </button>
            <button type="submit" class="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-primary text-white disabled:opacity-50" :disabled="busy || !text.trim()" :aria-label="t('Fill it in')">
                <Loader2 v-if="busy" class="h-4 w-4 animate-spin" aria-hidden="true" />
                <ArrowRight v-else class="h-4 w-4" aria-hidden="true" />
            </button>
        </div>
    </form>
</template>
