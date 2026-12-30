<script setup>
// "Book again" on Home: the customer's weekly habit at a sports place, when its next date is free
// (GET /explore/again). The same as the app's BookAgainCard.
import { onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import axios from 'axios'
import { RotateCcw } from 'lucide-vue-next'
import { t } from '../../i18n'
import { useAuthStore } from '../../stores/auth'
import { againTitle, againLine, againButton, againLink, againKey, AGAIN_HIDDEN_KEY } from '../../utils/saved'

const auth = useAuthStore()
const router = useRouter()
const again = ref(null)

onMounted(async () => {
    if (!auth.isLoggedIn) return
    try {
        const res = await axios.get('/explore/again')
        const a = res.data?.again
        if (a && localStorage.getItem(AGAIN_HIDDEN_KEY) !== againKey(a)) again.value = a
    } catch { /* no suggestion */ }
})
const notNow = () => { localStorage.setItem(AGAIN_HIDDEN_KEY, againKey(again.value)); again.value = null }
</script>

<template>
    <div v-if="again" data-book-again class="mx-5 mt-3.5 rounded-[20px] bg-cream px-4 py-3.5">
        <p class="flex items-center gap-1.5 text-[11.5px] font-extrabold uppercase tracking-[1px] text-amber-700"><RotateCcw :size="16" />{{ t('Book again') }}</p>
        <p class="mt-1.5 text-[18px] font-extrabold leading-[1.25] text-on-surface">{{ againTitle(again) }}</p>
        <p class="mt-1 text-[13.5px] leading-[1.35] text-on-surface-variant">{{ againLine(again) }}</p>
        <div class="mt-3 flex flex-wrap items-center gap-2">
            <button type="button" class="h-11 rounded-[14px] bg-amber-brand px-5 text-[15px] font-extrabold text-primary" @click="router.push(againLink(again))">{{ againButton(again) }}</button>
            <button type="button" class="h-11 px-3 text-[14.5px] font-bold text-primary" @click="notNow">{{ t('Not now') }}</button>
        </div>
    </div>
</template>
