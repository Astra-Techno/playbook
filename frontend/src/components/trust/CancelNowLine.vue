<script setup>
// On the ticket: "Cancel now and ₹414 comes back", and when free cancelling ends. As in the app.
import { computed } from 'vue'
import { cancelNow } from '../../utils/trust'

const props = defineProps({ cancel: { type: Object, required: true } })
const line = computed(() => cancelNow(props.cancel))
</script>

<template>
    <div v-if="line" class="rounded-2xl border px-3.5 py-3" :class="line.good ? 'border-secondary bg-[#E6F4EE]' : 'border-outline-variant bg-cream-deep'">
        <p class="text-[14px] font-extrabold" :class="line.good ? 'text-secondary' : 'text-primary'">{{ line.title }}</p>
        <p v-if="line.ends" class="mt-0.5 text-[12.5px] text-on-surface-variant">{{ line.ends }}</p>
    </div>
</template>
