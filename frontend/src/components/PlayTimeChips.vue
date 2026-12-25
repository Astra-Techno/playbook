<script setup>
// "When are you playing?" chips; the choice is shared across pages (utils/playTime.js).
import { t } from '@/utils/i18n'
import { PLAY_TIMES, playTime } from '@/utils/playTime'
</script>

<template>
  <div class="flex gap-2 overflow-x-auto scrollbar-hide" role="group" :aria-label="t('When are you playing?')">
    <button v-for="p in PLAY_TIMES" :key="p.id" type="button" :aria-pressed="playTime === p.id"
      class="shrink-0 rounded-full border px-3.5 py-2 text-[14px] font-bold transition-colors"
      :class="playTime === p.id ? 'border-primary bg-primary text-on-primary' : 'border-outline-variant bg-white text-on-surface'"
      @click="playTime = p.id">{{ t(p.label) }}</button>
  </div>
</template>
