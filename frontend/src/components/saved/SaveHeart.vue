<script setup>
// The heart on a place's page: keeps it in Saved (the same as the app's SaveHeart). A guest is sent to sign in.
import { computed, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import { Heart } from 'lucide-vue-next'
import { t } from '../../i18n'
import { useAuthStore } from '../../stores/auth'
import { useToastStore } from '../../stores/toast'
import { savedIds, loadSavedIds, toggleSaved } from '../../utils/saved'

const props = defineProps({ placeId: { type: [Number, String], required: true } })
const auth = useAuthStore()
const toast = useToastStore()
const router = useRouter()
const saved = computed(() => savedIds.value.has(Number(props.placeId)))

onMounted(() => { if (auth.isLoggedIn) loadSavedIds(auth.user?.id) })

const tap = async () => {
    if (!auth.isLoggedIn) { router.push('/login'); return }
    try { await toggleSaved(props.placeId, auth.user?.id) } catch { toast.error(t("Couldn't save. Try again.")) }
}
</script>

<template>
    <button type="button" class="flex h-11 w-11 items-center justify-center rounded-full bg-white/95 text-primary shadow-sm"
        :aria-pressed="saved" :aria-label="saved ? t('Saved. Tap to remove.') : t('Save')" @click="tap">
        <Heart :size="20" :class="saved ? 'fill-[#E11D48] text-[#E11D48]' : ''" />
    </button>
</template>
