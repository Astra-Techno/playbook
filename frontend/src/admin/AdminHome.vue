<script setup>
// The customer Home's banners and collections (GET/POST/PUT/DELETE /admin/home-cards).
// A banner is a big card in the carousel at the top of Home; a collection is a small coloured
// card that shows how many places near the customer it holds. Both open a section's page.
// Until an admin adds a banner (or a collection), Home shows the built-in ones.
import { ref, computed, inject } from 'vue'
import axios from 'axios'
import { useToastStore } from '../stores/toast'
import { Plus, Loader2, Pencil, Trash2, Eye, EyeOff } from 'lucide-vue-next'
import { sectionArt } from '../utils/sections'

const toast = useToastStore()
const me = inject('adminMe', ref({ permissions: [] }))
const canEdit = computed(() => (me.value.permissions || []).includes('businesses'))

const SECTION_NAMES = {
    sports: 'Sports', venues: 'Halls and venues', events: 'Wedding services', vehicles: 'Vehicles', home: 'Home services',
    repairs: 'Repairs', beauty: 'Beauty', health: 'Health', learning: 'Classes', everyday: 'Everyday', pets: 'Pets',
}
const TONES = {
    navy: ['#22396B', '#16284C'], blue: ['#2E5C9A', '#1B3A6B'], bronze: ['#A86A1C', '#6E4110'],
    wine: ['#8A2846', '#5A1E2E'], green: ['#1F7A55', '#14523A'], plum: ['#5B3A7A', '#2D1B3D'],
}
const toneBg = (tone) => { const [a, b] = TONES[tone] || TONES.navy; return `linear-gradient(135deg,${a},${b})` }

const data = ref(null)
const load = async () => {
    try { data.value = (await axios.get('/admin/home-cards')).data } catch (e) { toast.error(e.response?.data?.message || 'Could not load the Home cards') }
}
load()
const of = (place) => (data.value?.cards || []).filter(c => c.place === place)
const today = new Date().toISOString().slice(0, 10)
const state = (c) => {
    if (!c.active) return { words: 'Hidden', tone: 'bg-slate-100 text-slate-600' }
    if (c.ends_on && c.ends_on < today) return { words: 'Ended', tone: 'bg-slate-100 text-slate-600' }
    if (c.starts_on && c.starts_on > today) return { words: `From ${c.starts_on}`, tone: 'bg-amber-100 text-amber-800' }
    return { words: 'On Home', tone: 'bg-emerald-100 text-emerald-800' }
}

const blank = (place) => ({
    place, title: '', title_ta: '', line: '', line_ta: '', badge: '', badge_ta: '', cta: '', cta_ta: '',
    section: 'venues', art: 'venues', tone: 'navy', sort_order: of(place).length, active: true, starts_on: '', ends_on: '',
})
const editing = ref(null)
const error = ref('')
const busy = ref(false)
const add = (place) => { error.value = ''; editing.value = blank(place) }
const edit = (c) => { error.value = ''; editing.value = { ...blank(c.place), ...Object.fromEntries(Object.entries(c).map(([k, v]) => [k, v ?? ''])) } }
const pickSection = (s) => { if (!editing.value.art || editing.value.art === editing.value.section) editing.value.art = s; editing.value.section = s }

const save = async () => {
    error.value = ''
    busy.value = true
    const body = { ...editing.value }
    delete body.id
    try {
        if (editing.value.id) await axios.put(`/admin/home-cards/${editing.value.id}`, body)
        else await axios.post('/admin/home-cards', body)
        toast.success(editing.value.id ? 'Saved. Home shows it on the next visit.' : 'Added to Home.')
        editing.value = null
        await load()
    } catch (e) {
        error.value = e.response?.data?.message || 'Could not save. Try again.'
    } finally { busy.value = false }
}
const toggle = async (c) => {
    try {
        await axios.put(`/admin/home-cards/${c.id}`, { ...c, active: !c.active })
        await load()
    } catch (e) { toast.error(e.response?.data?.message || 'Could not change it') }
}
const remove = async (c) => {
    if (!window.confirm(`Remove "${c.title}" from Home?`)) return
    try {
        await axios.delete(`/admin/home-cards/${c.id}`)
        toast.success('Removed from Home.')
        await load()
    } catch (e) { toast.error(e.response?.data?.message || 'Could not remove it') }
}
const isBanner = computed(() => editing.value?.place === 'banner')
</script>

<template>
    <div class="mx-auto max-w-4xl space-y-6">
        <p class="text-sm text-slate-500">The big banners at the top of the customer Home and the coloured collection cards further down. Each opens a section. Until you add your own, Home shows the built-in ones (listed in grey below).</p>

        <div v-if="!data" class="flex items-center gap-2 text-sm text-slate-500"><Loader2 :size="16" class="animate-spin" /> Loading…</div>

        <template v-else>
            <section v-for="place in ['banner', 'collection']" :key="place" class="rounded-xl border border-slate-200 bg-white p-4 shadow-sm sm:p-5">
                <div class="mb-3 flex items-center gap-3">
                    <h2 class="flex-1 text-base font-semibold text-slate-900">{{ place === 'banner' ? 'Banners' : 'Collections' }}</h2>
                    <button v-if="canEdit" type="button" class="btn-solid" @click="add(place)"><Plus :size="14" /> Add {{ place }}</button>
                </div>
                <ul v-if="of(place).length" class="divide-y divide-slate-100">
                    <li v-for="c in of(place)" :key="c.id" class="flex items-center gap-3 py-2.5">
                        <span class="relative flex h-12 w-20 shrink-0 items-end overflow-hidden rounded-lg p-1.5" :style="{ background: toneBg(c.tone) }">
                            <img v-if="sectionArt(c.art)" :src="sectionArt(c.art)" alt="" class="absolute bottom-0.5 right-0.5 h-8 w-8 object-contain" />
                        </span>
                        <span class="min-w-0 flex-1">
                            <span class="block truncate text-sm font-medium text-slate-900">{{ c.title }}</span>
                            <span class="block truncate text-xs text-slate-500">{{ SECTION_NAMES[c.section] || c.section }}<template v-if="c.line"> · {{ c.line }}</template> · order {{ c.sort_order }}</span>
                        </span>
                        <span class="shrink-0 rounded-full px-2 py-0.5 text-xs font-medium" :class="state(c).tone">{{ state(c).words }}</span>
                        <template v-if="canEdit">
                            <button type="button" class="icon-btn" :aria-label="c.active ? 'Hide' : 'Show'" :title="c.active ? 'Hide' : 'Show'" @click="toggle(c)"><EyeOff v-if="c.active" :size="16" /><Eye v-else :size="16" /></button>
                            <button type="button" class="icon-btn" aria-label="Change" title="Change" @click="edit(c)"><Pencil :size="16" /></button>
                            <button type="button" class="icon-btn text-rose-700" aria-label="Remove" title="Remove" @click="remove(c)"><Trash2 :size="16" /></button>
                        </template>
                    </li>
                </ul>
                <template v-else>
                    <p class="mb-2 text-xs text-slate-500">Showing the built-in {{ place }}s:</p>
                    <ul class="divide-y divide-slate-100 opacity-70">
                        <li v-for="(c, i) in data.defaults[place]" :key="i" class="flex items-center gap-3 py-2">
                            <span class="h-8 w-14 shrink-0 rounded-md" :style="{ background: toneBg(c.tone) }"></span>
                            <span class="min-w-0 flex-1 truncate text-sm text-slate-700">{{ c.title }} <span class="text-xs text-slate-500">· {{ SECTION_NAMES[c.section] }}</span></span>
                        </li>
                    </ul>
                </template>
            </section>
        </template>

        <!-- Add or change -->
        <div v-if="editing" class="fixed inset-0 z-50 flex items-start justify-center overflow-y-auto bg-black/40 p-4" @click.self="editing = null">
            <form class="my-6 w-full max-w-2xl rounded-xl bg-white p-5 shadow-xl" @submit.prevent="save">
                <h2 class="mb-4 text-lg font-semibold text-slate-900">{{ editing.id ? 'Change' : 'Add' }} {{ editing.place }}</h2>

                <!-- Preview -->
                <div class="mb-4 flex justify-center rounded-lg bg-[#F8F3E9] p-4">
                    <div v-if="isBanner" class="relative flex h-[200px] w-[340px] flex-col overflow-hidden rounded-3xl py-4 pl-[18px] pr-[120px] text-white" :style="{ background: toneBg(editing.tone) }">
                        <img v-if="sectionArt(editing.art)" :src="sectionArt(editing.art)" alt="" class="absolute bottom-3 right-2.5 h-[104px] w-[104px] object-contain" />
                        <span v-if="editing.badge" class="relative self-start truncate rounded-md bg-amber-brand px-2 py-1 text-[11px] font-extrabold tracking-[0.8px] text-primary">{{ editing.badge }}</span>
                        <span class="relative mt-auto line-clamp-2 text-[20px] font-extrabold leading-[1.12]">{{ editing.title || 'Title' }}</span>
                        <span v-if="editing.line" class="relative mt-1 line-clamp-2 text-[12.5px] text-white/90">{{ editing.line }}</span>
                        <span class="relative mt-2.5 inline-flex h-9 items-center self-start rounded-full bg-amber-brand px-4 text-[13px] font-extrabold text-primary">{{ editing.cta || 'See all' }}</span>
                    </div>
                    <div v-else class="relative flex h-[92px] w-[170px] flex-col overflow-hidden rounded-[18px] py-[11px] pl-3 pr-14 text-white" :style="{ background: toneBg(editing.tone) }">
                        <img v-if="sectionArt(editing.art)" :src="sectionArt(editing.art)" alt="" class="absolute bottom-1 right-1 h-[58px] w-[58px] object-contain" />
                        <span class="relative line-clamp-2 text-[14.5px] font-extrabold leading-[1.15]">{{ editing.title || 'Title' }}</span>
                        <span class="relative mt-auto truncate text-[12px] text-white/90">12 places</span>
                    </div>
                </div>

                <div class="grid gap-3 sm:grid-cols-2">
                    <label class="lbl">Title<input v-model="editing.title" maxlength="80" required class="field" /></label>
                    <label class="lbl">Title in Tamil<input v-model="editing.title_ta" maxlength="160" class="field" /></label>
                    <template v-if="isBanner">
                        <label class="lbl">Line under the title<input v-model="editing.line" maxlength="120" class="field" /></label>
                        <label class="lbl">Line in Tamil<input v-model="editing.line_ta" maxlength="240" class="field" /></label>
                        <label class="lbl">Tag (small, in capitals)<input v-model="editing.badge" maxlength="30" placeholder="WEDDING SEASON" class="field" /></label>
                        <label class="lbl">Tag in Tamil<input v-model="editing.badge_ta" maxlength="60" class="field" /></label>
                        <label class="lbl">Button<input v-model="editing.cta" maxlength="30" placeholder="See dates" class="field" /></label>
                        <label class="lbl">Button in Tamil<input v-model="editing.cta_ta" maxlength="60" class="field" /></label>
                    </template>
                    <label class="lbl">Opens the section
                        <select :value="editing.section" class="field" @change="pickSection($event.target.value)">
                            <option v-for="s in data.sections" :key="s" :value="s">{{ SECTION_NAMES[s] || s }}</option>
                        </select>
                    </label>
                    <label class="lbl">Picture
                        <select v-model="editing.art" class="field">
                            <option v-for="a in data.arts" :key="a" :value="a">{{ SECTION_NAMES[a] || a }}</option>
                        </select>
                    </label>
                    <div class="lbl sm:col-span-2">Colour
                        <div class="mt-1 flex flex-wrap gap-2">
                            <button v-for="tn in data.tones" :key="tn" type="button" class="h-9 w-14 rounded-lg ring-offset-2" :class="editing.tone === tn ? 'ring-2 ring-primary' : ''"
                                :style="{ background: toneBg(tn) }" :aria-label="tn" :title="tn" @click="editing.tone = tn"></button>
                        </div>
                    </div>
                    <label class="lbl">First day (blank: from now)<input v-model="editing.starts_on" type="date" class="field" /></label>
                    <label class="lbl">Last day (blank: no end)<input v-model="editing.ends_on" type="date" class="field" /></label>
                    <label class="lbl">Order (smaller comes first)<input v-model.number="editing.sort_order" type="number" class="field" /></label>
                    <label class="mt-6 flex items-center gap-2 text-sm text-slate-700"><input v-model="editing.active" type="checkbox" /> Show on Home</label>
                </div>
                <p v-if="error" class="mt-3 text-sm text-rose-700" role="alert">{{ error }}</p>
                <div class="mt-5 flex justify-end gap-2">
                    <button type="button" class="btn-line" @click="editing = null">Cancel</button>
                    <button type="submit" class="btn-solid" :disabled="busy"><Loader2 v-if="busy" :size="14" class="animate-spin" /> Save</button>
                </div>
            </form>
        </div>
    </div>
</template>

<style scoped>
.btn-line { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg border border-slate-200 bg-white px-3 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-60; }
.btn-solid { @apply inline-flex h-9 items-center justify-center gap-2 rounded-lg bg-primary px-3 text-sm font-semibold text-white hover:bg-primary/90 disabled:opacity-60; }
.icon-btn { @apply inline-flex h-8 w-8 items-center justify-center rounded-lg text-slate-600 hover:bg-slate-100; }
.field { @apply mt-1 block h-10 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm text-slate-900 focus:border-primary focus:outline-none; }
.lbl { @apply block text-sm font-medium text-slate-700; }
</style>
