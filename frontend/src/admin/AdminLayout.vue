<script setup>
// The admin dashboard's own frame (docs/admin/DASHBOARD.md): a sidebar on wide screens, a
// slide-out menu on phones, a top bar with search, and the page below it.
import { ref, computed, watch, onMounted, provide } from 'vue'
import { RouterView, RouterLink, useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { useAuthStore } from '../stores/auth'
import AdminCommand from './AdminCommand.vue'
import {
    LifeBuoy, Tag, FilePen,
    LayoutDashboard, GalleryHorizontal, Store, BadgeCheck, Settings, HandCoins, FileCheck2, MapPinned, CalendarCheck, Wallet, Users, Flag, ShieldCheck, History, Menu, X, Search, LogOut, ArrowLeft, ChevronRight,
} from 'lucide-vue-next'

const auth = useAuthStore()
const route = useRoute()
const router = useRouter()
const menuOpen = ref(false)
const commandOpen = ref(false)
const modKey = typeof navigator !== 'undefined' && /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent) ? '⌘' : 'Ctrl'
const query = ref('')
const me = ref({ permissions: [] })
const pending = ref({ licences: 0 })

provide('adminMe', me)

const nav = [
    { group: 'Dashboard', items: [
        { to: '/admin', label: 'Overview', key: 'o', icon: LayoutDashboard, exact: true },
        { to: '/admin/businesses', label: 'Businesses', key: 'b', icon: Store },
        { to: '/admin/licences', label: 'Licence checks', key: 'l', icon: BadgeCheck, badge: 'licences' },
        { to: '/admin/changes', label: 'Business changes', key: 'g', icon: FilePen, badge: 'changes' },
        { to: '/admin/bookings', label: 'Bookings', key: 'k', icon: CalendarCheck },
        { to: '/admin/money', label: 'Money', key: 'm', icon: Wallet, badge: 'refunds' },
        { to: '/admin/payouts', label: 'Owner payouts', key: 'p', icon: HandCoins, badge: 'payouts' },
        { to: '/admin/claims', label: 'Ownership claims', key: 'c', icon: FileCheck2, badge: 'claims' },
        { to: '/admin/help', label: 'Help inbox', key: 'e', icon: LifeBuoy },
        { to: '/admin/demand', label: 'Demand', key: 'd', icon: MapPinned },
        { to: '/admin/sample-offers', label: 'Sample offers', key: 'f', icon: Tag },
        { to: '/admin/home', label: 'Customer Home', key: 'n', icon: GalleryHorizontal },
    ] },
    { group: 'People', items: [
        { to: '/admin/users', label: 'Users', key: 'u', icon: Users },
        { to: '/admin/reports', label: 'Reports', key: 'r', icon: Flag, badge: 'reports' },
        { to: '/admin/team', label: 'Admin team', key: 't', icon: ShieldCheck, need: 'staff' },
        { to: '/admin/log', label: 'Admin log', key: 'h', icon: History },
    ] },
    // Fees, taxes and policies: still calls only full admins may make.
    { group: 'More', items: [
        { to: '/admin/settings', label: 'Commercial settings', key: 's', icon: Settings, need: 'staff' },
    ] },
]
// Each person sees what they may use; the server checks every call again.
const shownNav = computed(() => nav
    .map(g => ({ ...g, items: g.items.filter(i => !i.need || (me.value.permissions || []).includes(i.need)) }))
    .filter(g => g.items.length))

const allPages = computed(() => shownNav.value.flatMap(g => g.items))

const active = (item) => item.exact ? route.path === item.to : route.path.startsWith(item.to)
const title = computed(() => route.meta.title || 'Admin')
const initials = computed(() => (auth.user?.name || 'A').split(/\s+/).map(w => w[0]).slice(0, 2).join('').toUpperCase())

const search = () => {
    const q = query.value.trim()
    router.push({ path: '/admin/businesses', query: q ? { q } : {} })
    menuOpen.value = false
}
const signOut = () => { auth.logout(); router.push('/') }

const loadCounts = async () => {
    try { me.value = (await axios.get('/admin/me')).data } catch { /* the route guard already checked the role */ }
    try {
        const o = (await axios.get('/admin/overview')).data
        for (const a of o.attention || []) pending.value[a.key] = a.count
    } catch { /* counts are a nicety */ }
}

watch(() => route.fullPath, () => { menuOpen.value = false })
watch(() => route.query.q, (q) => { if (route.path === '/admin/businesses') query.value = q || '' }, { immediate: true })
onMounted(loadCounts)
</script>

<template>
    <div class="admin-shell flex h-full w-full overflow-hidden bg-slate-50 text-slate-900">
        <!-- Sidebar: fixed on wide screens, a drawer on phones -->
        <div v-if="menuOpen" class="fixed inset-0 z-40 bg-slate-900/40 lg:hidden" @click="menuOpen = false" />
        <aside
            class="fixed inset-y-0 left-0 z-50 flex w-64 flex-col border-r border-slate-200 bg-white transition-transform duration-200 lg:static lg:translate-x-0"
            :class="menuOpen ? 'translate-x-0 shadow-2xl' : '-translate-x-full'"
            aria-label="Admin menu">
            <div class="flex h-16 shrink-0 items-center gap-3 border-b border-slate-200 px-5">
                <div class="flex h-9 w-9 items-center justify-center rounded-lg bg-primary text-sm font-extrabold text-white">K</div>
                <div class="min-w-0 flex-1">
                    <p class="text-sm font-bold leading-tight">KoCourt</p>
                    <p class="text-xs text-slate-500">Admin</p>
                </div>
                <button class="rounded-md p-1.5 text-slate-500 hover:bg-slate-100 lg:hidden" aria-label="Close menu" @click="menuOpen = false">
                    <X :size="18" />
                </button>
            </div>
            <nav class="flex-1 overflow-y-auto px-3 py-4">
                <div v-for="g in shownNav" :key="g.group" class="mb-6">
                    <p class="px-3 pb-2 text-[11px] font-semibold uppercase tracking-wider text-slate-400">{{ g.group }}</p>
                    <RouterLink v-for="item in g.items" :key="item.to" :to="item.to"
                        :title="`${item.label} (G then ${item.key.toUpperCase()})`"
                        :aria-keyshortcuts="`g ${item.key}`"
                        class="group mb-0.5 flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors"
                        :class="active(item) ? 'bg-primary/10 text-primary' : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900'"
                        :aria-current="active(item) ? 'page' : undefined">
                        <component :is="item.icon" :size="18" class="shrink-0" />
                        <span class="flex-1 truncate">{{ item.label }}</span>
                        <span v-if="item.badge && pending[item.badge]"
                            class="rounded-full bg-amber-100 px-2 py-0.5 text-[11px] font-semibold text-amber-800">{{ pending[item.badge] }}</span>
                        <span v-else class="hidden text-[10px] font-semibold uppercase tracking-wider text-slate-400 opacity-0 transition-opacity group-hover:opacity-100 lg:inline">G {{ item.key }}</span>
                    </RouterLink>
                </div>
            </nav>
            <div class="border-t border-slate-200 p-3">
                <RouterLink to="/" class="flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium text-slate-600 hover:bg-slate-100">
                    <ArrowLeft :size="18" /> Back to KoCourt
                </RouterLink>
            </div>
        </aside>

        <!-- Main column -->
        <div class="flex min-w-0 flex-1 flex-col">
            <header class="flex h-16 shrink-0 items-center gap-3 border-b border-slate-200 bg-white px-4 sm:px-6">
                <button class="-ml-1 rounded-md p-2 text-slate-600 hover:bg-slate-100 lg:hidden" aria-label="Open menu" @click="menuOpen = true">
                    <Menu :size="20" />
                </button>
                <div class="min-w-0">
                    <nav class="hidden items-center gap-1 text-xs text-slate-500 sm:flex" aria-label="Breadcrumb">
                        <RouterLink to="/admin" class="hover:text-slate-700">Admin</RouterLink>
                        <ChevronRight :size="12" />
                        <span class="text-slate-700">{{ title }}</span>
                    </nav>
                    <h1 class="truncate text-base font-bold sm:text-lg sm:leading-tight">{{ title }}</h1>
                </div>
                <form class="ml-auto hidden w-full max-w-sm md:block" role="search" @submit.prevent="search">
                    <label class="relative block">
                        <span class="sr-only">Search businesses</span>
                        <Search :size="16" class="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
                        <input v-model="query" type="search" placeholder="Search businesses, owners, phone, ID"
                            aria-keyshortcuts="Control+K Meta+K"
                            class="h-9 w-full rounded-lg border border-slate-200 bg-slate-50 pl-9 pr-16 text-sm outline-none transition focus:border-primary focus:bg-white focus:ring-2 focus:ring-primary/20" />
                        <button type="button" class="absolute right-1.5 top-1/2 flex min-h-7 -translate-y-1/2 items-center gap-0.5 rounded-md border border-slate-200 bg-white px-1.5 text-[11px] font-semibold text-slate-500 hover:text-slate-800"
                            :title="`Command menu (${modKey} K)`" @click="commandOpen = true">{{ modKey }} K</button>
                    </label>
                </form>
                <div class="ml-auto flex items-center gap-2 md:ml-2">
                    <div class="hidden text-right sm:block">
                        <p class="text-sm font-semibold leading-tight">{{ auth.user?.name }}</p>
                        <p class="text-xs text-slate-500">{{ me.role === 'admin_staff' ? 'Admin staff' : 'Admin' }}</p>
                    </div>
                    <div class="flex h-9 w-9 items-center justify-center rounded-full bg-slate-900 text-xs font-bold text-white">{{ initials }}</div>
                    <button class="rounded-md p-2 text-slate-500 hover:bg-slate-100 hover:text-slate-800" title="Sign out" aria-label="Sign out" @click="signOut">
                        <LogOut :size="18" />
                    </button>
                </div>
            </header>
            <form class="border-b border-slate-200 bg-white px-4 py-2 md:hidden" role="search" @submit.prevent="search">
                <label class="relative block">
                    <span class="sr-only">Search businesses</span>
                    <Search :size="16" class="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
                    <input v-model="query" type="search" placeholder="Search businesses"
                        class="h-9 w-full rounded-lg border border-slate-200 bg-slate-50 pl-9 pr-3 text-sm outline-none focus:border-primary focus:bg-white" />
                </label>
            </form>
            <AdminCommand v-model:open="commandOpen" :pages="allPages" />
            <main class="flex-1 overflow-y-auto">
                <div class="mx-auto w-full max-w-7xl px-4 py-5 sm:px-6 sm:py-6">
                    <RouterView @counts="loadCounts" />
                </div>
            </main>
        </div>
    </div>
</template>
