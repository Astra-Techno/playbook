<script setup>
// Asked once, on the first visit: which language to read KoCourt in. Changed later in Profile.
import { chooseLanguage, languageChosen } from '@/utils/i18n'
</script>

<template>
  <div v-if="!languageChosen" class="absolute inset-0 z-[320] flex items-end bg-black/50">
    <div class="w-full rounded-t-3xl bg-white px-5 pb-[max(2rem,env(safe-area-inset-bottom,0px))] pt-6" role="dialog" aria-modal="true" aria-labelledby="lang-title">
      <h3 id="lang-title" class="text-xl font-extrabold leading-snug text-on-surface">Choose your language<span lang="ta" class="block text-lg">மொழியைத் தேர்ந்தெடுக்கவும்</span></h3>
      <div class="mt-5 grid grid-cols-2 gap-3">
        <button type="button" class="rounded-2xl border-2 border-outline-variant py-4 text-lg font-bold text-on-surface active:border-primary" @click="chooseLanguage('en')">English</button>
        <button type="button" lang="ta" class="rounded-2xl border-2 border-outline-variant py-4 text-lg font-bold text-on-surface active:border-primary" @click="chooseLanguage('ta')">தமிழ்</button>
      </div>
      <p class="mt-4 text-center text-[13px] text-on-surface-variant">You can change this in Profile. <span lang="ta">இதைச் சுயவிவரத்தில் மாற்றலாம்.</span></p>
    </div>
  </div>
</template>
