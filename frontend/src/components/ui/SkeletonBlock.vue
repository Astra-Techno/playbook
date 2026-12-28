<script setup>
// Grey shapes where the content will be, with a soft shine passing over them, instead of a
// spinner: the page feels ready sooner and nothing jumps when the content arrives.
// kind: 'list' (cards), 'page' (a picture, a title, lines), 'chat' (message bubbles).
// The shine stops when the reader asks for reduced motion.
defineProps({
    kind: { type: String, default: 'list' },
    rows: { type: Number, default: 5 },
})
</script>

<template>
    <div role="status" aria-live="polite" aria-label="Loading" class="ko-skeleton">
        <template v-if="kind === 'page'">
            <div class="ko-bone h-56 w-full rounded-none" />
            <div class="space-y-3 px-5 pt-5">
                <div class="ko-bone h-6 w-2/3" />
                <div class="ko-bone h-3 w-2/5" />
                <div class="grid grid-cols-3 gap-2.5 pt-3">
                    <div v-for="i in 3" :key="i" class="ko-bone h-16 rounded-2xl" />
                </div>
                <div class="space-y-2.5 pt-3">
                    <div class="ko-bone h-3 w-full" />
                    <div class="ko-bone h-3 w-full" />
                    <div class="ko-bone h-3 w-3/5" />
                </div>
            </div>
        </template>
        <div v-else-if="kind === 'chat'" class="space-y-3 px-4 py-4">
            <div v-for="i in rows" :key="i" class="flex" :class="i % 2 ? 'justify-start' : 'justify-end'">
                <div class="ko-bone h-10 rounded-2xl" :class="i % 3 ? 'w-3/5' : 'w-2/5'" />
            </div>
        </div>
        <div v-else class="space-y-3 px-5 py-4">
            <div v-for="i in rows" :key="i" class="flex items-center gap-3.5 rounded-[18px] border border-[#EFE9DC] bg-white p-3.5">
                <div class="ko-bone h-[52px] w-[52px] shrink-0 rounded-[14px]" />
                <div class="min-w-0 flex-1 space-y-2.5">
                    <div class="ko-bone h-3.5" :class="i % 2 ? 'w-3/4' : 'w-1/2'" />
                    <div class="ko-bone h-2.5" :class="i % 2 ? 'w-2/5' : 'w-3/5'" />
                </div>
            </div>
        </div>
    </div>
</template>
