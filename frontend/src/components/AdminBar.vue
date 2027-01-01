<script setup>
// The admin bar: shown on a business's owner pages (/my-venues/:id/...) when a Reservd admin
// who doesn't own the business is managing it. Every change they make there is written to the
// admin log (backend/src/AdminManage.php).
import { computed, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import axios from 'axios'
import { ShieldCheck } from 'lucide-vue-next'
import { useAuthStore } from '../stores/auth'

const route = useRoute()
const auth = useAuthStore()
const courtId = computed(() => (/^\/my-venues\/(\d+)/.exec(route.path) || [])[1] || null)
const court = ref(null)

watch([courtId, () => auth.isAdminTeam], async ([id, admin]) => {
    if (!id || !admin) { court.value = null; return }
    if (court.value && String(court.value.id) === String(id)) return
    try {
        const r = await axios.get(`/courts/${id}`)
        court.value = r.data.court ?? r.data
    } catch { court.value = null }
}, { immediate: true })

const shown = computed(() => !!court.value && courtId.value && String(court.value.owner_id) !== String(auth.user?.id))
</script>

<template>
    <div v-if="shown" class="flex items-center gap-2 bg-slate-900 px-4 py-2 text-[12.5px] text-white" role="status">
        <ShieldCheck :size="15" class="shrink-0 text-amber-300" />
        <p class="min-w-0 flex-1 leading-snug"><span class="font-bold">Managing {{ court.name }}</span> as Reservd admin. Your changes are logged.</p>
        <RouterLink :to="{ path: '/admin/businesses', query: { q: court.name, open: String(court.id) } }" class="shrink-0 rounded-full bg-white/15 px-3 py-1 font-semibold hover:bg-white/25">Back to admin</RouterLink>
    </div>
</template>
