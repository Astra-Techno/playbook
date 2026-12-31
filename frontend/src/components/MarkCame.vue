<script setup>
// "Did they come?" with Came / No-show, for a booking that ended with nobody marking it.
// The same as the business app's Bookings list (POST /bookings/:id/attendance).
import { ref } from 'vue'
import axios from 'axios'
import { t } from '../i18n'
import { useToastStore } from '../stores/toast'

const props = defineProps({ booking: { type: Object, required: true } })
const emit = defineEmits(['marked'])
const toast = useToastStore()
const busy = ref(false)

async function mark(action) {
    if (busy.value) return
    busy.value = true
    try {
        await axios.post(`/bookings/${props.booking.id}/attendance`, { action })
        emit('marked', action === 'no_show' ? 'no_show' : 'checked_in')
        toast.success(action === 'no_show' ? t('Marked as a no-show.') : t('Marked as came.'))
    } catch (e) {
        toast.error(e.response?.data?.message || t('Could not mark this booking.'))
    } finally {
        busy.value = false
    }
}
</script>

<template>
    <div class="mt-2.5 pt-2.5 border-t border-slate-100 flex items-center gap-2" data-test="mark-came">
        <p class="flex-1 text-xs font-bold text-on-surface-variant">{{ t('Did they come?') }}</p>
        <button type="button" :disabled="busy" data-test="mark-no-show" @click="mark('no_show')"
            class="text-xs font-bold px-3 py-1.5 rounded-xl ring-1 ring-slate-200 text-due disabled:opacity-50">{{ t('No-show') }}</button>
        <button type="button" :disabled="busy" data-test="mark-came-btn" @click="mark('came')"
            class="text-xs font-bold px-3.5 py-1.5 rounded-xl bg-primary text-white disabled:opacity-50">{{ t('Came') }}</button>
    </div>
</template>
