<script setup>
// The venue's own photo, or a plain tile in its sport's colour saying the photo is coming.
// Never a stock picture: a player should not see a court that isn't there.
import { ref, watch, computed } from 'vue'
import KoSportIcon from './KoSportIcon.vue'
import { sportTint } from '@/utils/sport'
import { t } from '@/utils/i18n'

const props = defineProps({
  src: { type: [String, null], default: null },
  type: { type: [String, null], default: null },
  alt: { type: String, default: '' },
  iconSize: { type: Number, default: 56 },
  label: { type: Boolean, default: true }, // off for thumbnails too small for words
})
const failed = ref(false)
watch(() => props.src, () => { failed.value = false })
const tint = computed(() => sportTint(props.type))
</script>

<template>
  <img v-if="src && !failed" :src="src" :alt="alt" loading="lazy" class="h-full w-full object-cover" @error="failed = true" />
  <div v-else class="flex h-full w-full flex-col items-center justify-center gap-2" role="img" :aria-label="alt ? `${alt}. ${t('Photo coming')}` : t('Photo coming')"
    :style="{ background: `linear-gradient(160deg, ${tint.bg}, #fff 130%)`, color: tint.fg }">
    <KoSportIcon :type="type" :size="iconSize" tint="#ffffff" />
    <span v-if="label" class="text-[13px] font-bold">{{ t('Photo coming') }}</span>
  </div>
</template>
