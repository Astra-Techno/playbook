<script setup>
// Round actions under a ticket: Calendar, Call, Directions, Share, the place's page.
defineProps({ actions: { type: Array, default: () => [] } }) // [{ icon, label, href?, onClick? }]
</script>

<template>
    <div class="mt-3 flex justify-around">
        <component :is="a.href ? 'a' : 'button'" v-for="a in actions" :key="a.label" :href="a.href"
            :target="a.href && !a.href.startsWith('tel:') ? '_blank' : undefined" :rel="a.href ? 'noopener' : undefined"
            :type="a.href ? undefined : 'button'" class="flex w-20 flex-col items-center gap-1.5 text-[12.5px] font-bold text-primary" @click="a.onClick?.()">
            <span class="grid h-12 w-12 place-items-center rounded-2xl bg-cream-deep"><component :is="a.icon" :size="20" /></span>
            {{ a.label }}
        </component>
    </div>
</template>
