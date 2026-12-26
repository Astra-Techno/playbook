<script setup>
// English or தமிழ், for the customer and business pages. Remembered per browser.
import { lang, setLang } from '../i18n'
</script>

<template>
    <div class="flex h-9 items-center rounded-full border border-surface-variant/40 bg-surface-container-lowest p-0.5 text-[12px] font-bold" role="group" aria-label="Language">
        <button type="button" class="h-8 rounded-full px-2.5 transition-colors" :aria-pressed="lang === 'en'"
            :class="lang === 'en' ? 'bg-on-surface text-white' : 'text-on-surface-variant'" @click="setLang('en')">EN</button>
        <button type="button" lang="ta" class="h-8 rounded-full px-2.5 transition-colors" :aria-pressed="lang === 'ta'"
            :class="lang === 'ta' ? 'bg-on-surface text-white' : 'text-on-surface-variant'" @click="setLang('ta')">தமிழ்</button>
    </div>
</template>
