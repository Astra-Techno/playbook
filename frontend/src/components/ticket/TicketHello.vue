<script setup>
import { CheckCircle2, XCircle } from 'lucide-vue-next'
defineProps({ text: { type: String, required: true }, cancelled: { type: Boolean, default: false } })
</script>

<template>
    <p class="mb-3 flex items-center justify-center gap-2 text-[15px] font-bold" :class="cancelled ? 'text-error' : 'text-primary'">
        <XCircle v-if="cancelled" :size="20" /><CheckCircle2 v-else :size="20" class="text-secondary" />{{ text }}
    </p>
</template>
