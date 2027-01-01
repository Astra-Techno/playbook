<script setup>
import SkeletonBlock from '../components/ui/SkeletonBlock.vue'
import IconSelect from '../components/ui/IconSelect.vue'
import { sectionIcon, sectionTint } from '../utils/sections'
import { kindIcon } from '../utils/near'
import { t, label } from '../i18n'
import { ref, computed, onMounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { useAuthStore } from '../stores/auth'
import { useToastStore } from '../stores/toast'
import {
    ArrowLeft, Check, Camera, Loader2, LocateFixed,
    Wind, Flag, Target, Activity, CircleDot, Layers3, Dumbbell, Waves, Swords,
    Sun, Moon, Lock, ChevronDown, Plus, Trash2,
    Hourglass, ShieldCheck,
} from 'lucide-vue-next'

const route  = useRoute()
const router = useRouter()
const auth   = useAuthStore()
const toast  = useToastStore()

const isCreate   = route.params.id === 'new' || !route.params.id
const courtId    = isCreate ? null : parseInt(route.params.id)
const loading    = ref(isCreate ? false : true)
const saving   = ref(false)
const geoLoading = ref(false)
const uploadLoading = ref(false)
const imagePreview = ref(null)
const showPeakHours = ref(false)

// Gallery photos (existing courts only)
const galleryPhotos   = ref([])
// Once listed, changes to the main details wait for the Reservd team.
const needsApproval = ref(false)
const pending = ref(null)
const FIELD_NAMES = { name: 'Name', location: 'Location', lat: 'Location', lng: 'Location', landmark: 'Landmark', image_url: 'Cover photo', description: 'Description', contact_phone: 'Phone number' }
const waitingNames = computed(() => {
    const names = new Set(Object.keys(pending.value?.changes || {}).map(k => t(FIELD_NAMES[k] || k)))
    const n = pending.value?.photos?.length || 0
    if (n) names.add(n === 1 ? t('1 new photo') : t('{0} new photos').replace('{0}', n))
    return [...names]
})
const refreshPending = () => axios.get(`/courts/${courtId}`).then(r => { pending.value = r.data?.court?.pending_changes || null }).catch(() => {})
const galleryUploading = ref(false)
const deletingPhotoId  = ref(null)

const uploadGalleryPhoto = async (event) => {
    const file = event.target.files[0]
    if (!file) return
    galleryUploading.value = true
    try {
        const fd = new FormData()
        fd.append('image', file)
        const uploadRes = await axios.post('/upload', fd, { headers: { 'Content-Type': 'multipart/form-data' } })
        const url = uploadRes.data.url
        const res = await axios.post('/court-photos', { court_id: courtId, owner_id: auth.user?.id, url })
        galleryPhotos.value.push({ id: res.data.id, url, pending: !!res.data.pending })
        if (res.data.pending) { toast.success(t('Photo added. It shows once Reservd approves it.')); refreshPending() } else toast.success('Photo added')
    } catch { toast.error('Upload failed') }
    finally { galleryUploading.value = false; event.target.value = '' }
}

const deleteGalleryPhoto = async (photo) => {
    deletingPhotoId.value = photo.id
    try {
        await axios.delete(`/court-photos/${photo.id}`, { data: { owner_id: auth.user?.id } })
        galleryPhotos.value = galleryPhotos.value.filter(p => p.id !== photo.id)
        if (needsApproval.value) refreshPending()
    } catch { toast.error('Failed to delete') }
    finally { deletingPhotoId.value = null }
}

const form = ref({
    name: '', location: '', type: isCreate ? '' : 'shuttle', hourly_rate: '',
    description: '', image_url: '',
    lat: null, lng: null,
    open_time: '06:00', close_time: '22:00',
    morning_peak_start: '05:00', morning_peak_end: '09:00',
    evening_peak_start: '17:00', evening_peak_end: '21:00',
    peak_members_only: false,
    amenities: [],
})

const AMENITIES_LIST = ['Parking', 'Floodlights', 'Changing Room', 'Shower', 'Equipment Rental', 'Cafeteria', 'WiFi', 'First Aid']

const sportOptions = [
    { id: 'shuttle',  label: 'Badminton',  icon: Wind },
    { id: 'turf',     label: 'Football',   icon: Flag },
    { id: 'gym',      label: 'Gym',        icon: Dumbbell },
    { id: 'cricket',  label: 'Cricket',    icon: Target },
    { id: 'tennis',   label: 'Tennis',     icon: Activity },
    { id: 'swimming', label: 'Swimming',   icon: Waves },
    { id: 'boxing',   label: 'Boxing',     icon: Swords },
    { id: 'basket',   label: 'Basketball', icon: CircleDot },
    { id: 'other',    label: 'Other',      icon: Layers3 },
]

const pageTitle = computed(() => isCreate ? t('Add a business') : isBusiness.value ? t('Edit business') : t('Edit Venue'))
const saveLabel = computed(() => isCreate ? t('Save') : t('Save Changes'))
// A hall, service, salon, home service or class: no sport, hours or amenities here;
// those are set in Business setup.
const placeModel = ref(null)
const savedCategory = ref('')
// Adding: the category (sports, halls, beauty...) and then its sub category.
const kinds = ref([])
const sector = ref('')
const kindKey = ref('')
const tab = ref(0)
const isBusiness = computed(() => isCreate ? (!!sector.value && sector.value !== 'sports') : (!!placeModel.value && placeModel.value !== 'slot'))
const sectors = computed(() => {
    const out = [{ key: 'sports', label: t('Sports venue') }]
    for (const k of kinds.value) if (!out.some(s => s.key === k.sector)) out.push({ key: k.sector, label: label(k, 'sector_label') })
    if (!kinds.value.length) out.push({ key: 'other', label: t('Another business') })
    return out
})
const subKinds = computed(() => kinds.value.filter(k => k.sector === sector.value))
// Rows for the coloured dropdowns: each category's icon and tint, as on the customer Home.
const look = (section, icon) => ({ icon: icon || sectionIcon(section), ...sectionTint(section) })
const sectorOptions = computed(() => sectors.value.map(s => ({ value: s.key, label: s.label, ...look(s.key) })))
const sportRows = computed(() => sportOptions.map(o => ({ value: o.id, label: t(o.label), ...look('sports', o.icon) })))
const kindRows = computed(() => subKinds.value.map(k => ({ value: k.key, label: label(k), ...look(k.sector, kindIcon(k.icon, k.sector)) })))
const savedKind = computed(() => kinds.value.find(k => k.key === savedCategory.value) || null)
const tabs = computed(() => ['Photos', 'More details', ...(isBusiness.value ? [] : ['Facilities'])])

onMounted(async () => {
    if (!auth.isLoggedIn) { router.replace('/login'); return }
    axios.get('/places/categories').then(r => {
        kinds.value = (r.data?.categories || []).filter(c => c.model !== 'slot' && c.key !== 'sports' && c.sector)
    }).catch(() => {})
    if (isCreate) return
    try {
        const [courtRes, photosRes] = await Promise.all([
            axios.get(`/courts/${courtId}`),
            axios.get(`/court-photos?court_id=${courtId}`).catch(() => ({ data: { photos: [] } })),
        ])
        galleryPhotos.value = photosRes.data.photos || []
        const court = courtRes.data.court || null
        if (court) axios.get(`/places/${court.id}`).then(r => { placeModel.value = r.data?.category?.model || null; savedCategory.value = r.data?.category?.key || '' }).catch(() => {})
        if (!court) { router.replace('/my-venues'); return }
        Object.assign(form.value, {
            name:               court.name,
            location:           court.location || '',
            type:               court.type,
            hourly_rate:        court.hourly_rate,
            description:        court.description || '',
            image_url:          court.image_url || '',
            lat:                court.lat || null,
            lng:                court.lng || null,
            open_time:          court.open_time?.slice(0,5)          || '06:00',
            close_time:         court.close_time?.slice(0,5)         || '22:00',
            morning_peak_start: court.morning_peak_start?.slice(0,5) || '05:00',
            morning_peak_end:   court.morning_peak_end?.slice(0,5)   || '09:00',
            evening_peak_start: court.evening_peak_start?.slice(0,5) || '17:00',
            evening_peak_end:   court.evening_peak_end?.slice(0,5)   || '21:00',
            peak_members_only:  !!court.peak_members_only,
            amenities:          Array.isArray(court.amenities) ? [...court.amenities] : [],
        })
        needsApproval.value = !!court.changes_need_approval
        pending.value = court.pending_changes || null
        // The form shows what the owner asked for while it waits, so a second edit builds on it.
        for (const [k, v] of Object.entries(pending.value?.changes || {})) if (k in form.value) form.value[k] = v ?? ''
    } catch { toast.error('Could not load court') }
    finally { loading.value = false }
})

const toggleAmenity = (tag) => {
    const idx = form.value.amenities.indexOf(tag)
    if (idx >= 0) form.value.amenities.splice(idx, 1)
    else form.value.amenities.push(tag)
}

const handleImageSelect = async (event) => {
    const file = event.target.files[0]
    if (!file) return
    const reader = new FileReader()
    reader.onload = (e) => { imagePreview.value = e.target.result }
    reader.readAsDataURL(file)
    uploadLoading.value = true
    try {
        const fd = new FormData()
        fd.append('image', file)
        const res = await axios.post('/upload', fd, { headers: { 'Content-Type': 'multipart/form-data' } })
        form.value.image_url = res.data.url
        toast.success('Photo uploaded!')
    } catch { toast.error('Upload failed'); imagePreview.value = null }
    finally { uploadLoading.value = false; event.target.value = '' }
}

const detectLocation = () => {
    if (!navigator.geolocation) { toast.error('Geolocation not supported'); return }
    geoLoading.value = true
    navigator.geolocation.getCurrentPosition(
        async (pos) => {
            form.value.lat = pos.coords.latitude
            form.value.lng = pos.coords.longitude
            try {
                const r = await fetch(
                    `https://nominatim.openstreetmap.org/reverse?lat=${form.value.lat}&lon=${form.value.lng}&format=json`,
                    { headers: { 'Accept-Language': 'en' } }
                )
                const d = await r.json()
                const suburb = d.address?.suburb || d.address?.neighbourhood || ''
                const city   = d.address?.city   || d.address?.town || d.address?.village || ''
                form.value.location = [suburb, city].filter(Boolean).join(', ')
            } catch {}
            geoLoading.value = false
            toast.success('Location pinned!')
        },
        () => { geoLoading.value = false; toast.error('Location permission denied') },
        { timeout: 8000 }
    )
}

const save = async () => {
    if (isCreate && !sector.value) { toast.error(t('Choose a category.')); return }
    if (isCreate && ((sector.value === 'sports' && !form.value.type) || (isBusiness.value && subKinds.value.length && !kindKey.value))) {
        toast.error(t('Choose a sub category.')); return
    }
    if (!form.value.name.trim() || !form.value.hourly_rate) {
        toast.error('Name and rate are required'); return
    }
    saving.value = true
    try {
        if (isCreate) {
            const body = isBusiness.value ? { ...form.value, type: 'other', amenities: [] } : form.value
            const res = await axios.post('/courts', { ...body, owner_id: auth.user?.id })
            toast.success(t('Saved'))
            // A business goes straight on to its setup, with the sub category already chosen.
            if (isBusiness.value && res.data?.id) {
                router.replace({ path: `/my-venues/${res.data.id}/setup`, query: kindKey.value ? { category: kindKey.value } : {} })
                return
            }
        } else {
            const res = await axios.put(`/courts/${courtId}`, { ...form.value, owner_id: auth.user?.id })
            toast.success(res.data?.pending_changes ? t('Saved. Changes to your name, location, photos or details show once Reservd approves them.') : 'Service updated!')
        }
        router.replace('/my-venues')
    } catch { toast.error(isCreate ? 'Failed to add venue' : 'Update failed') }
    finally { saving.value = false }
}
</script>

<template>
    <div class="min-h-full bg-white">

        <!-- Sticky top bar -->
        <div class="sticky top-0 z-30 bg-white border-b border-gray-100 px-4 py-3.5 flex items-center gap-3"
            style="box-shadow: 0 1px 6px rgba(0,0,0,0.06)">
            <button @click="router.back()"
                class="w-9 h-9 rounded-xl bg-gray-100 flex items-center justify-center active:scale-90 transition-transform shrink-0">
                <ArrowLeft :size="20" class="text-on-surface-variant" />
            </button>
            <h1 class="flex-1 font-extrabold text-on-surface text-base truncate">{{ pageTitle }}</h1>
            <button @click="save" :disabled="saving || uploadLoading"
                class="flex items-center gap-1.5 bg-primary text-white font-bold text-sm px-4 py-2 rounded-xl disabled:opacity-50 active:scale-95 transition-all">
                <Loader2 v-if="saving" :size="14" class="animate-spin" />
                <Check v-else :size="14" />
                {{ t('Save') }}
            </button>
        </div>

        <!-- Loading -->
        <SkeletonBlock v-if="loading" />

        <div v-else class="px-4 py-5 space-y-4 pb-8">

            <!-- ── Changes wait for the Reservd team once listed ── -->
            <div v-if="!isCreate && needsApproval" class="flex gap-2.5 rounded-2xl p-3"
                :class="waitingNames.length ? 'bg-amber-100/70' : 'bg-slate-100'" role="status">
                <component :is="waitingNames.length ? Hourglass : ShieldCheck" :size="18" class="shrink-0 mt-0.5" :class="waitingNames.length ? 'text-amber-700' : 'text-primary'" />
                <div>
                    <p class="text-[13.5px] font-bold text-primary">{{ waitingNames.length ? t('Waiting for Reservd approval') : t('Changes are checked by Reservd') }}</p>
                    <p class="text-[12.5px] text-on-surface-variant leading-snug mt-0.5">{{ waitingNames.length ? waitingNames.join(', ') + '. ' + t('Customers see your old details until then.') : t('Name, location, photos, description and phone number show once the Reservd team approves them. Prices and hours change at once.') }}</p>
                </div>
            </div>

            <!-- ── Business type: category, then sub category ── -->
            <div class="bg-white rounded-2xl px-4 py-4 ring-1 ring-slate-100 shadow-sm space-y-3">
                <p class="text-[15px] font-extrabold text-on-surface">{{ t('Business type') }}</p>
                <template v-if="isCreate">
                    <IconSelect v-model="sector" @change="kindKey = ''; form.type = ''" :options="sectorOptions" :label="t('Category')" :placeholder="t('Choose a category')" />
                    <IconSelect v-if="sector === 'sports'" :key="'sub-sports'" v-model="form.type" :options="sportRows" :label="t('Sub category')" :placeholder="t('Choose a sub category')" />
                    <IconSelect v-else-if="kindRows.length" :key="'sub-' + sector" v-model="kindKey" :options="kindRows" :label="t('Sub category')" :placeholder="t('Choose a sub category')" />
                </template>
                <template v-else-if="!isBusiness">
                    <IconSelect :model-value="'sports'" :options="sectorOptions.filter(o => o.value === 'sports')" :label="t('Category')" disabled />
                    <IconSelect v-model="form.type" :options="sportRows" :label="t('Sub category')" :disabled="needsApproval" />
                </template>
                <template v-else>
                    <IconSelect model-value="saved" :options="[{ value: 'saved', label: savedKind ? label(savedKind, 'sector_label') : t('Another business'), ...look(savedKind?.sector) }]" :label="t('Category')" disabled />
                    <IconSelect model-value="saved" :options="[{ value: 'saved', label: savedKind ? label(savedKind) : savedCategory, ...look(savedKind?.sector, savedKind && kindIcon(savedKind.icon, savedKind.sector)) }]" :label="t('Sub category')" disabled />
                    <p class="text-[12px] text-outline">{{ t('Your business type is set. To change it, contact the Reservd team.') }}</p>
                </template>
            </div>
            <template v-if="!isCreate || sector">
            <!-- ── Basic Info ── -->
            <div class="bg-white rounded-2xl ring-1 ring-slate-100 shadow-sm divide-y divide-slate-50">
                <div class="px-4 py-3">
                                        <label class="block text-xs font-semibold text-on-surface-variant mb-1">{{ isBusiness ? t('Business name *') : t('Venue Name *') }}</label>
                    <input v-model="form.name" type="text" :placeholder="!isBusiness ? t('e.g. GS Sports Arena') : (isCreate ? sector : savedKind?.sector) === 'venues' ? t('e.g. Lakshmi Mahal') : t('Your shop or business name')"
                        class="w-full rounded-xl border border-gray-200 px-4 py-3 text-sm focus:outline-none focus:ring-2 focus:border border-gray-200 bg-white" />
                </div>
                <div class="px-4 py-3">
                    <label class="block text-xs font-semibold text-on-surface-variant mb-1">{{ isBusiness ? t('Starting price (₹) *') : t('Base Rate per Hour (₹) *') }}</label>
                    <p class="text-[11px] text-outline mt-1.5">{{ isBusiness ? (isCreate ? t('Your lowest price, shown on your listing. You set your full prices in the next step.') : t('Your lowest price, shown on your listing. Change your full prices in Business setup.')) : t('You can set per-court rates from the Services section') }}</p>
                    <input v-model="form.hourly_rate" type="number" placeholder="500"
                        class="w-full rounded-xl border border-gray-200 px-4 py-3 text-sm focus:outline-none focus:ring-2 focus:border border-gray-200 bg-white" />
                </div>
            </div>
            <!-- ── Location ── -->
            <div class="bg-white rounded-2xl px-4 py-4 ring-1 ring-slate-100 shadow-sm">
                <p class="text-[10px] font-black text-outline uppercase tracking-widest mb-3">{{ t('Location') }}</p>
                <div class="flex gap-2">
                    <input v-model="form.location" type="text" :placeholder="t('City or area name')"
                        class="flex-1 rounded-xl border border-gray-200 px-4 py-3 text-sm focus:outline-none focus:ring-2 focus:border border-gray-200 bg-white" />
                    <button @click="detectLocation" :disabled="geoLoading"
                        class="w-12 h-12 rounded-xl bg-gray-100 flex items-center justify-center shrink-0 active:scale-95 transition-transform disabled:opacity-50">
                        <Loader2 v-if="geoLoading" :size="18" class="animate-spin text-on-surface" />
                        <LocateFixed v-else :size="18" class="text-on-surface" />
                    </button>
                </div>
                <p v-if="form.lat && form.lng" class="text-[11px] text-free font-semibold mt-2">
                    📍 GPS: {{ Number(form.lat).toFixed(4) }}, {{ Number(form.lng).toFixed(4) }}
                </p>
            </div>
            <!-- ── Tabs: the rest, grouped ── -->
            <div class="flex gap-1 rounded-2xl bg-gray-100 p-1" role="tablist">
                <button v-for="(name, i) in tabs" :key="name" type="button" role="tab" :aria-selected="tab === i" @click="tab = i"
                    class="flex-1 rounded-xl py-2.5 text-[13.5px] font-bold transition-colors"
                    :class="tab === i ? 'bg-primary text-white' : 'text-on-surface-variant'">{{ t(name) }}</button>
            </div>
            <template v-if="tab === 0">
            <!-- ── Photo ── -->
            <div class="bg-white rounded-2xl overflow-hidden ring-1 ring-slate-100 shadow-sm">
                <div class="px-4 pt-4 pb-2">
                    <p class="text-[10px] font-black text-outline uppercase tracking-widest">{{ t('Photo') }}</p>
                </div>
                <div class="relative h-48 bg-gray-100 cursor-pointer">
                    <img v-if="imagePreview || form.image_url"
                        :src="imagePreview || form.image_url"
                        class="w-full h-full object-cover" />
                    <div v-else class="absolute inset-0 flex flex-col items-center justify-center gap-2 text-outline">
                        <Camera :size="36" />
                        <p class="text-sm font-medium text-outline">{{ t('Tap to add a photo') }}</p>
                    </div>
                    <label class="absolute inset-0 cursor-pointer">
                        <input type="file" accept="image/jpeg,image/png,image/webp"
                            class="hidden" @change="handleImageSelect" />
                    </label>
                    <div v-if="uploadLoading" class="absolute inset-0 bg-white/80 flex items-center justify-center">
                        <Loader2 :size="28" class="animate-spin text-on-surface" />
                    </div>
                    <!-- Edit overlay -->
                    <div v-if="!uploadLoading && (imagePreview || form.image_url)"
                        class="absolute bottom-3 right-3">
                        <label class="flex items-center gap-1.5 bg-black/60 text-white text-xs font-bold px-3 py-1.5 rounded-full cursor-pointer">
                            <Camera :size="12" /> {{ t('Change') }}
                            <input type="file" accept="image/jpeg,image/png,image/webp"
                                class="hidden" @change="handleImageSelect" />
                        </label>
                    </div>
                </div>
            </div>
            <!-- ── Gallery Photos (edit only) ── -->
            <div v-if="!isCreate" class="bg-white rounded-2xl px-4 py-4 ring-1 ring-slate-100 shadow-sm">
                <p class="text-[10px] font-black text-outline uppercase tracking-widest mb-3">{{ t('Gallery Photos') }}</p>
                <div class="grid grid-cols-3 gap-2">
                    <!-- Existing photos -->
                    <div v-for="photo in galleryPhotos" :key="photo.id"
                        class="relative aspect-square rounded-xl overflow-hidden bg-gray-100">
                        <img :src="photo.url" class="w-full h-full object-cover" />
                        <span v-if="photo.pending" class="absolute inset-x-0 bottom-0 bg-amber-400 text-primary text-[10.5px] font-bold text-center py-0.5">{{ t('Waiting') }}</span>
                        <button @click="deleteGalleryPhoto(photo)" :disabled="deletingPhotoId === photo.id"
                            class="absolute top-1 right-1 w-6 h-6 rounded-full bg-black/60 flex items-center justify-center active:scale-90 transition-transform">
                            <Loader2 v-if="deletingPhotoId === photo.id" :size="11" class="animate-spin text-white" />
                            <Trash2 v-else :size="11" class="text-white" />
                        </button>
                    </div>
                    <!-- Upload button -->
                    <label class="aspect-square rounded-xl border-2 border-dashed border-gray-200 flex flex-col items-center justify-center gap-1 cursor-pointer hover:border-black transition-colors"
                        :class="galleryUploading ? 'pointer-events-none opacity-60' : ''">
                        <Loader2 v-if="galleryUploading" :size="20" class="animate-spin text-outline" />
                        <template v-else>
                            <Plus :size="18" class="text-outline" />
                            <span class="text-[10px] font-semibold text-outline">{{ t('Add') }}</span>
                        </template>
                        <input type="file" accept="image/jpeg,image/png,image/webp" class="hidden" @change="uploadGalleryPhoto" />
                    </label>
                </div>
                <p class="text-[11px] text-outline mt-2">{{ t('These appear in the court\'s photo gallery for players.') }}</p>
            </div>
            </template>
            <template v-if="tab === 1">
            <div class="bg-white rounded-2xl ring-1 ring-slate-100 shadow-sm">
                <div class="px-4 py-3">
                    <label class="block text-xs font-semibold text-on-surface-variant mb-1">{{ t('Description') }}</label>
                    <textarea v-model="form.description" rows="3" :placeholder="isBusiness ? t('What you offer, and anything customers should know') : t('Describe your venue, facilities, etc.')"
                        class="w-full rounded-xl border border-gray-200 px-4 py-3 text-sm resize-none focus:outline-none focus:ring-2 focus:border border-gray-200 bg-white">
                    </textarea>
                </div>
            </div>
            </template>
            <template v-if="tab === 2 && !isBusiness">
            <!-- ── Operating Hours ── -->
            <div class="bg-white rounded-2xl px-4 py-4 ring-1 ring-slate-100 shadow-sm">
                <p class="text-[10px] font-black text-outline uppercase tracking-widest mb-3">{{ t('Operating Hours') }}</p>
                <div class="grid grid-cols-2 gap-3">
                    <div>
                        <label class="text-[11px] font-semibold text-outline block mb-1.5">{{ t('Opens') }}</label>
                        <input v-model="form.open_time" type="time"
                            class="w-full rounded-xl border border-gray-200 px-4 py-3 text-sm focus:outline-none focus:ring-2 focus:border border-gray-200 bg-white" />
                    </div>
                    <div>
                        <label class="text-[11px] font-semibold text-outline block mb-1.5">{{ t('Closes') }}</label>
                        <input v-model="form.close_time" type="time"
                            class="w-full rounded-xl border border-gray-200 px-4 py-3 text-sm focus:outline-none focus:ring-2 focus:border border-gray-200 bg-white" />
                    </div>
                </div>
            </div>

            <!-- ── Peak Hours ── -->
            <div class="bg-white rounded-2xl ring-1 ring-slate-100 shadow-sm overflow-hidden">
                <button @click="showPeakHours = !showPeakHours"
                    class="w-full flex items-center justify-between px-4 py-4">
                    <p class="text-[10px] font-black text-outline uppercase tracking-widest">{{ t('Peak Hours') }}</p>
                    <ChevronDown :size="16" class="text-outline transition-transform"
                        :class="showPeakHours ? 'rotate-180' : ''" />
                </button>

                <div v-if="showPeakHours" class="px-4 pb-4 space-y-3">
                <div class="flex items-center justify-between mb-1">
                    <p class="text-xs text-on-surface-variant">{{ t('Restrict peak slots to members only') }}</p>
                    <label class="relative flex items-center cursor-pointer">
                        <input type="checkbox" v-model="form.peak_members_only" class="sr-only peer" />
                        <div class="w-10 h-5 bg-slate-200 rounded-full peer peer-checked:bg-primary transition-colors"></div>
                        <div class="absolute top-0.5 left-0.5 w-4 h-4 bg-white rounded-full shadow transition-transform peer-checked:translate-x-5"></div>
                    </label>
                </div>

                <div class="space-y-3">
                    <!-- Morning peak -->
                    <div class="bg-amber-50 rounded-xl p-3">
                        <div class="flex items-center gap-1.5 mb-2.5">
                            <Sun :size="13" class="text-ending" />
                            <span class="text-xs font-bold text-ending">{{ t('Morning Peak') }}</span>
                        </div>
                        <div class="grid grid-cols-2 gap-2">
                            <div>
                                <label class="text-[10px] font-semibold text-ending block mb-1">{{ t('From') }}</label>
                                <input v-model="form.morning_peak_start" type="time"
                                    class="w-full rounded-lg border border-amber-200 bg-white px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-amber-300" />
                            </div>
                            <div>
                                <label class="text-[10px] font-semibold text-ending block mb-1">{{ t('To') }}</label>
                                <input v-model="form.morning_peak_end" type="time"
                                    class="w-full rounded-lg border border-amber-200 bg-white px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-amber-300" />
                            </div>
                        </div>
                    </div>

                    <!-- Evening peak -->
                    <div class="bg-indigo-50 rounded-xl p-3">
                        <div class="flex items-center gap-1.5 mb-2.5">
                            <Moon :size="13" class="text-indigo-500" />
                            <span class="text-xs font-bold text-indigo-700">{{ t('Evening Peak') }}</span>
                        </div>
                        <div class="grid grid-cols-2 gap-2">
                            <div>
                                <label class="text-[10px] font-semibold text-indigo-600 block mb-1">{{ t('From') }}</label>
                                <input v-model="form.evening_peak_start" type="time"
                                    class="w-full rounded-lg border border-indigo-200 bg-white px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-indigo-300" />
                            </div>
                            <div>
                                <label class="text-[10px] font-semibold text-indigo-600 block mb-1">{{ t('To') }}</label>
                                <input v-model="form.evening_peak_end" type="time"
                                    class="w-full rounded-lg border border-indigo-200 bg-white px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-indigo-300" />
                            </div>
                        </div>
                    </div>
                </div>

                <div v-if="form.peak_members_only" class="mt-3 flex items-center gap-2 bg-amber-50 border border-amber-100 rounded-xl px-3 py-2.5">
                    <Lock :size="13" class="text-ending shrink-0" />
                    <p class="text-[11px] text-ending font-medium">{{ t('Walk-in bookings will be blocked during these windows') }}</p>
                </div>
                </div>
            </div>
            <!-- ── Amenities ── -->
            <div class="bg-white rounded-2xl px-4 py-4 ring-1 ring-slate-100 shadow-sm">
                <p class="text-[10px] font-black text-outline uppercase tracking-widest mb-3">{{ t('Amenities') }}</p>
                <div class="flex flex-wrap gap-2">
                    <button v-for="tag in AMENITIES_LIST" :key="tag"
                        type="button"
                        @click="toggleAmenity(tag)"
                        class="px-3.5 py-2 rounded-full text-xs font-semibold border-2 transition-all"
                        :class="form.amenities.includes(tag)
                            ? 'bg-primary border-black text-white'
                            : 'bg-white border-gray-200 text-on-surface-variant'">
                        {{ tag }}
                    </button>
                </div>
            </div>
            </template>
            </template>

            <!-- ── Save button ── -->
            <button @click="save" :disabled="saving || uploadLoading"
                class="w-full bg-primary text-white font-extrabold py-4 rounded-2xl flex items-center justify-center gap-2 shadow-md active:scale-[0.98] transition-all disabled:opacity-50">
                <Loader2 v-if="saving" :size="18" class="animate-spin" />
                <Check v-else :size="18" />
                {{ saveLabel }}
            </button>

        </div>
    </div>
</template>
