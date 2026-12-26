<script setup>
// Where a business stands, as a word with a dot. Colour only repeats the word, never replaces it.
const props = defineProps({ status: { type: String, required: true }, label: { type: String, required: true } })
const tone = {
    live: 'bg-emerald-50 text-emerald-800 ring-emerald-600/20 [--dot:theme(colors.emerald.500)]',
    paused: 'bg-slate-100 text-slate-700 ring-slate-500/20 [--dot:theme(colors.slate.400)]',
    licence: 'bg-amber-50 text-amber-800 ring-amber-600/20 [--dot:theme(colors.amber.500)]',
    pending_review: 'bg-sky-50 text-sky-800 ring-sky-600/20 [--dot:theme(colors.sky.500)]',
    changes_requested: 'bg-amber-50 text-amber-800 ring-amber-600/20 [--dot:theme(colors.amber.500)]',
    approved: 'bg-sky-50 text-sky-800 ring-sky-600/20 [--dot:theme(colors.sky.500)]',
    draft: 'bg-slate-100 text-slate-700 ring-slate-500/20 [--dot:theme(colors.slate.400)]',
    claim: 'bg-amber-50 text-amber-800 ring-amber-600/20 [--dot:theme(colors.amber.500)]',
    suspended: 'bg-rose-50 text-rose-800 ring-rose-600/20 [--dot:theme(colors.rose.500)]',
}
</script>

<template>
    <span class="inline-flex items-center gap-1.5 whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-medium ring-1 ring-inset" :class="tone[props.status] || tone.draft">
        <span class="h-1.5 w-1.5 rounded-full bg-[var(--dot)]" aria-hidden="true" />{{ props.label }}
    </span>
</template>
