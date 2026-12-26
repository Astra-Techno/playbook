<script setup>
// Licence checks inside the admin frame (the same reviews as before, docs/services/LICENCES.md).
import LicenceReviews from '../components/LicenceReviews.vue'
const emit = defineEmits(['counts'])
</script>

<template>
    <div class="mx-auto max-w-3xl">
        <p class="mb-4 text-sm text-slate-500">Electricians, pest and termite control, health care and vets stay hidden from customers until their licence is approved here.</p>
        <div class="rounded-xl border border-slate-200 bg-white p-4 shadow-sm sm:p-5">
            <LicenceReviews @count="emit('counts')" />
        </div>
    </div>
</template>
