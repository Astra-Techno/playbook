<script setup>
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { Bell, ChevronLeft } from 'lucide-vue-next'
import { useAuthStore } from '../stores/auth'
import { useNotificationsStore } from '../stores/notifications'
import LangSwitch from './LangSwitch.vue'
import { sectionGreeting } from '../utils/sections'
import { t } from '../i18n'

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()

const isHome    = computed(() => route.path === '/' || !!route.meta.isHome)
// Sports and the other section pages: the customer app's header (place, greeting, bell, avatar).
const isSection = computed(() => route.name === 'sports' || route.name === 'section')
const isDetail  = computed(() => !isSection.value && (!!route.params.id || route.meta.isDetail))
const firstName = computed(() => (auth.user?.name || '').trim().split(' ')[0] || '')
const greeting  = computed(() => sectionGreeting(route.name === 'sports' ? 'sports' : String(route.params.key || ''), firstName.value, t))
// Shrinks a long greeting until it fits on its line, as the app does, rather than cutting it.
const greetingEl = ref(null)
const greetingSize = ref(25)
// Too long even at the smallest size (Tamil, mostly): two lines at a readable size instead.
const greetingWraps = ref(false)
let fitting = 0
async function fitGreeting() {
    const run = ++fitting
    greetingWraps.value = false
    greetingSize.value = 25
    await nextTick()
    const el = greetingEl.value
    while (run === fitting && el && greetingSize.value > 16 && el.scrollWidth > el.clientWidth) {
        greetingSize.value -= 1
        await nextTick()
    }
    if (run === fitting && el && el.scrollWidth > el.clientWidth) {
        greetingWraps.value = true
        greetingSize.value = 18
    }
}
watch([greeting, isSection], fitGreeting)
// Measure again once the fonts (Noto Sans Tamil comes later) have loaded.
onMounted(() => {
    fitGreeting()
    window.addEventListener('resize', fitGreeting)
    document.fonts?.ready.then(fitGreeting)
    document.fonts?.addEventListener?.('loadingdone', fitGreeting)
})
onUnmounted(() => {
    window.removeEventListener('resize', fitGreeting)
    document.fonts?.removeEventListener?.('loadingdone', fitGreeting)
})
const title     = computed(() => route.meta.title || '')

// First and last word, as the apps do: "Ravi Kumar" → RK, "S. R. Lakshmi Narayanan" → SN.
const userInitials = computed(() => {
    const parts = (auth.user?.name || '').trim().split(/\s+/).filter(Boolean)
    if (!parts.length) return '?'
    return (parts[0][0] + (parts.length > 1 ? parts[parts.length - 1][0] : '')).toUpperCase()
})

const notifications    = useNotificationsStore()
const hasNotifications = computed(() => notifications.count > 0)
</script>

<template>
    <!-- Sports and section pages: as in the customer app -->
    <header v-if="isSection" class="sticky top-0 z-40 bg-surface"
        :style="{ paddingTop: 'max(0.5rem, env(safe-area-inset-top, 0px))' }">
        <div class="flex items-center gap-2.5 px-5 pb-1.5 pt-1">
            <div class="min-w-0 flex-1">
                <div id="header-subtitle" class="flex min-h-[18px] items-center gap-1 text-[12px]"></div>
                <h1 ref="greetingEl" class="font-display font-black leading-[1.15] text-on-surface" :class="greetingWraps ? 'line-clamp-2' : 'truncate'" :style="{ fontSize: greetingSize + 'px' }">{{ greeting }}</h1>
            </div>
            <button type="button" :aria-label="t('Open notifications')" @click="router.push(auth.isLoggedIn ? '/notifications' : '/login')"
                class="relative flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-outline-variant bg-white active:scale-95">
                <Bell :size="20" class="text-on-surface" />
                <span v-if="notifications.count > 0" class="absolute -right-0.5 -top-0.5 flex h-[18px] min-w-[18px] items-center justify-center rounded-full bg-red-500 px-1 text-[10px] font-extrabold text-white">
                    {{ notifications.count > 9 ? '9+' : notifications.count }}</span>
            </button>
            <button v-if="auth.isLoggedIn" type="button" :aria-label="t('Profile')" @click="router.push('/profile')"
                class="ko-avatar flex h-11 w-11 shrink-0 items-center justify-center overflow-hidden rounded-full text-[15px] font-extrabold active:scale-95">
                <img v-if="auth.user?.avatar_url" :src="auth.user.avatar_url" alt="" class="h-full w-full object-cover" />
                <span v-else>{{ userInitials }}</span>
            </button>
            <button v-else type="button" class="h-11 shrink-0 rounded-[13px] bg-primary px-3.5 text-[14px] font-bold text-white" @click="router.push('/login')">{{ t('Sign in') }}</button>
        </div>
    </header>

    <!-- Frosted glass header — matches Kinetic Stadium design -->
    <header v-else class="sticky top-0 z-40 border-b border-surface-variant/30"
        style="background:rgba(248,249,250,0.85);backdrop-filter:blur(20px);-webkit-backdrop-filter:blur(20px)">

        <div class="px-5 flex items-center justify-between gap-3"
            :style="{ paddingTop: 'max(0.75rem, env(safe-area-inset-top, 0px))', paddingBottom: '0.75rem' }">

            <!-- Left -->
            <div class="flex items-center gap-3 flex-1 min-w-0">
                <button v-if="isDetail" @click="router.back()"
                    class="w-9 h-9 rounded-full bg-surface-container flex items-center justify-center shrink-0 active:scale-90 transition-transform border border-surface-variant/40">
                    <ChevronLeft :size="20" :stroke-width="2.5" class="text-on-surface" />
                </button>

                <!-- Home: logo + divider + location -->
                <template v-if="isHome">
                    <img src="/logo.png" alt="Reservd" class="h-8 w-auto object-contain shrink-0" />
                    <div class="w-px h-4 bg-surface-variant/40 shrink-0"></div>
                    <div id="header-subtitle" class="flex items-center gap-1 cursor-pointer"></div>
                </template>

                <!-- Inner pages: subtitle + title -->
                <div v-else class="min-w-0">
                    <p class="text-[11px] font-semibold text-on-surface-variant leading-none mb-0.5">
                        <span id="header-subtitle"></span>
                    </p>
                    <h1 class="text-[16px] font-bold text-on-surface leading-tight truncate">
                        <span v-if="isDetail" id="header-subject"></span>
                        <span v-else>{{ (route.meta.lang ? t(title) : title) || 'Reservd' }}</span>
                    </h1>
                </div>
            </div>

            <!-- Right: actions -->
            <div class="flex items-center gap-2 shrink-0">
                <div id="header-action" class="flex items-center gap-2"></div>
                <!-- Language lives on Profile (and For you), as in the app -->
                <LangSwitch v-if="isHome" />

                <template v-if="auth.isLoggedIn">
                    <button @click="router.push('/notifications')"
                        class="relative w-10 h-10 flex items-center justify-center rounded-full border border-surface-variant/20 hover:bg-surface-container-low active:scale-90 transition-all">
                        <Bell :size="20" :stroke-width="2" class="text-on-surface" />
                        <span v-if="hasNotifications"
                            class="absolute top-1.5 right-1.5 w-2 h-2 bg-primary rounded-full border-2 border-white">
                        </span>
                    </button>
                    <!-- Avatar with primary ring — from design -->
                    <button @click="router.push('/profile')"
                        class="w-10 h-10 rounded-full p-0.5 border border-primary/20 bg-gradient-to-tr from-primary/10 to-transparent active:scale-90 transition-transform shrink-0">
                        <div class="w-full h-full rounded-full overflow-hidden bg-surface-container flex items-center justify-center">
                            <img v-if="auth.user?.avatar_url" :src="auth.user.avatar_url" class="w-full h-full object-cover" />
                            <span v-else class="text-[12px] font-bold text-on-surface">{{ userInitials }}</span>
                        </div>
                    </button>
                </template>
                <button v-else @click="router.push('/login')"
                    class="text-[13px] font-bold text-on-primary bg-primary px-4 py-2 rounded-xl active:scale-95 transition-transform shadow-fab">
                    Sign in
                </button>
            </div>
        </div>

        <div id="header-extra"></div>
    </header>
</template>
