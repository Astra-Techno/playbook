<script setup>
// The admin command menu: ⌘K (Ctrl+K on Windows) or "/" opens it; type to jump to a page or to
// search businesses, users or bookings; ↑ ↓ to move, Enter to go, Esc to close.
// Each page also has a two-key shortcut ("G then B" for Businesses), shown in the menu and on the
// sidebar, which works anywhere on the admin pages except while typing in a field.
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import { Search, CornerDownLeft, Store, Users, CalendarCheck } from 'lucide-vue-next'

const props = defineProps({
    // The sidebar's pages, already narrowed to what this person may use: { to, label, icon, key }.
    pages: { type: Array, required: true },
})
const open = defineModel('open', { type: Boolean, default: false })

const router = useRouter()
const text = ref('')
const at = ref(0)
const input = ref(null)
const isMac = typeof navigator !== 'undefined' && /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent)
const modKey = isMac ? '⌘' : 'Ctrl'

const searches = computed(() => {
    const q = text.value.trim()
    if (!q) return []
    return [
        { id: 's-biz', label: `Search businesses for “${q}”`, icon: Store, go: { path: '/admin/businesses', query: { q } } },
        { id: 's-users', label: `Search users for “${q}”`, icon: Users, go: { path: '/admin/users', query: { q } } },
        { id: 's-book', label: `Search bookings for “${q}”`, icon: CalendarCheck, go: { path: '/admin/bookings', query: { q } } },
    ]
})
const rows = computed(() => {
    const q = text.value.trim().toLowerCase()
    const pages = props.pages
        .filter(p => !q || p.label.toLowerCase().includes(q))
        .map(p => ({ id: p.to, label: p.label, icon: p.icon, key: p.key, go: p.to, hint: 'Page' }))
    return [...pages, ...searches.value]
})
watch(rows, () => { at.value = 0 })

const close = () => { open.value = false }
const choose = (row) => {
    if (!row) return
    close()
    router.push(row.go)
}
const onKeydown = (e) => {
    if (e.key === 'ArrowDown') { e.preventDefault(); at.value = (at.value + 1) % Math.max(rows.value.length, 1) }
    else if (e.key === 'ArrowUp') { e.preventDefault(); at.value = (at.value - 1 + rows.value.length) % Math.max(rows.value.length, 1) }
    else if (e.key === 'Enter') { e.preventDefault(); choose(rows.value[at.value]) }
    else if (e.key === 'Escape') { e.preventDefault(); close() }
}
watch(open, async (v) => {
    if (!v) return
    text.value = ''
    at.value = 0
    await nextTick()
    input.value?.focus()
})

// Anywhere on the admin pages: ⌘K / Ctrl+K or "/" opens the menu; "G" then a letter jumps.
let pendingG = 0
const typing = (el) => el && (el.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName))
const onGlobal = (e) => {
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); open.value = !open.value; return }
    if (open.value || typing(e.target) || e.metaKey || e.ctrlKey || e.altKey) return
    if (e.key === '/') { e.preventDefault(); open.value = true; return }
    const k = e.key.toLowerCase()
    if (k === 'g') { pendingG = Date.now(); return }
    if (pendingG && Date.now() - pendingG < 1200) {
        pendingG = 0
        const page = props.pages.find(p => p.key === k)
        if (page) { e.preventDefault(); router.push(page.to) }
    }
}
onMounted(() => window.addEventListener('keydown', onGlobal))
onBeforeUnmount(() => window.removeEventListener('keydown', onGlobal))

</script>

<template>
    <Teleport to="body">
        <div v-if="open" class="fixed inset-0 z-[500] flex items-start justify-center bg-slate-900/40 px-4 pt-[12vh]" @click.self="close">
            <div class="w-full max-w-lg overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-2xl" role="dialog" aria-modal="true" aria-label="Command menu">
                <label class="flex items-center gap-3 border-b border-slate-200 px-4">
                    <Search :size="18" class="shrink-0 text-slate-400" />
                    <input ref="input" v-model="text" type="text" placeholder="Go to a page, or search businesses, users, bookings"
                        class="h-14 w-full bg-transparent text-[15px] text-slate-900 outline-none placeholder:text-slate-400"
                        role="combobox" aria-expanded="true" aria-controls="admin-command-list" :aria-activedescendant="rows[at] ? `cmd-${at}` : undefined"
                        @keydown="onKeydown" />
                    <kbd class="kbd">Esc</kbd>
                </label>
                <ul id="admin-command-list" role="listbox" class="max-h-[50vh] overflow-y-auto p-2">
                    <li v-for="(row, i) in rows" :id="`cmd-${i}`" :key="row.id" role="option" :aria-selected="i === at"
                        class="flex cursor-pointer items-center gap-3 rounded-lg px-3 py-2.5 text-sm"
                        :class="i === at ? 'bg-primary/10 text-primary' : 'text-slate-700'"
                        @mousemove="at = i" @click="choose(row)">
                        <component :is="row.icon" :size="17" class="shrink-0" />
                        <span class="flex-1 truncate font-medium">{{ row.label }}</span>
                        <span v-if="row.key" class="flex items-center gap-1 text-[11px] text-slate-400"><kbd class="kbd">G</kbd><kbd class="kbd">{{ row.key.toUpperCase() }}</kbd></span>
                        <CornerDownLeft v-if="i === at" :size="14" class="shrink-0" />
                    </li>
                    <li v-if="!rows.length" class="px-3 py-6 text-center text-sm text-slate-500">Type to search businesses, users and bookings.</li>
                </ul>
                <div class="flex items-center gap-4 border-t border-slate-100 bg-slate-50 px-4 py-2 text-[11px] text-slate-500">
                    <span><kbd class="kbd">↑</kbd> <kbd class="kbd">↓</kbd> move</span>
                    <span><kbd class="kbd">↵</kbd> go</span>
                    <span class="ml-auto"><kbd class="kbd">{{ modKey }}</kbd> <kbd class="kbd">K</kbd> open anywhere</span>
                </div>
            </div>
        </div>
    </Teleport>
</template>

<style scoped>
.kbd {
    display: inline-flex;
    min-width: 1.35rem;
    height: 1.35rem;
    align-items: center;
    justify-content: center;
    border-radius: 5px;
    border: 1px solid #E2E8F0;
    border-bottom-width: 2px;
    background: #fff;
    padding: 0 .3rem;
    font: 600 11px/1 ui-sans-serif, system-ui, sans-serif;
    color: #475569;
}
</style>
