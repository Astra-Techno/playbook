<script setup>
import SkeletonBlock from '../components/ui/SkeletonBlock.vue'
import PlaceHero from '../components/place/PlaceHero.vue'
import { placeStats } from '../utils/placePage'
import { t } from '../i18n'
import { rupees } from '../utils/format'
import { ref, onMounted, watch, computed } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { useAuthStore } from '../stores/auth'
import { useToastStore } from '../stores/toast'
import {
    ChevronLeft, ChevronRight, MapPin, Star, Clock,
    Calendar, CheckCircle2, XCircle, Info,
    Wind, Flag, Target, Activity, CircleDot, Layers3, Dumbbell, Waves, Swords,
    Heart, Lock, Sun, Moon, Crown, Infinity, BadgeCheck,
    UserPlus, X, Search, Loader2, Users, LayoutGrid, RefreshCw
} from 'lucide-vue-next'
import MatchSheet from '../components/MatchSheet.vue'
import AddonsSheet from '../components/AddonsSheet.vue'
import { weeklyDates } from '../utils/weekly'
import { createOrder, idempotencyKey, ask } from '../utils/checkout'
import OffersHere from '../components/offers/OffersHere.vue'
import { offerHourPrice } from '../utils/offers'
import FullSlotSheet from '../components/saved/FullSlotSheet.vue'
import { savedIds } from '../utils/saved'

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const toast = useToastStore()

const court = ref(null)
const spaces = ref([])
const selectedSpace = ref(null)
const plans = ref([])
const activeTab = ref('booking')
const loading = ref(true)
const bookingLoading = ref(false)

// "Add kit?" sheet: resolves with { id: qty } or null when dismissed.
const addonsSheet = ref({ open: false, list: [], resolve: null })
const pickAddons = (list) => new Promise((resolve) => { addonsSheet.value = { open: true, list, resolve } })
const onAddonsDone = (counts) => {
    const r = addonsSheet.value.resolve
    addonsSheet.value = { open: false, list: [], resolve: null }
    r?.(counts)
}
const subscribeLoading = ref(null)  // holds plan_id being subscribed

const selectedDate  = ref('')
// Rebook from the Home "Your crew" card: preselect day, space and hours once slots load.
const pendingRebook = ref(null)
const rebookSquad = String(route.query.squad || '').split(',').map(Number).filter((n) => n > 0)
const selectedSlots = ref([]) // multi-select
const bookedSlots   = ref([])
const blockedSlots  = ref([])
const matchSheet    = ref(false)
const activeSub = ref(null)     // user's active subscription for this court
const lockedSlotPeak = ref(null) // 'morning' | 'evening' when user taps a locked slot
const reviews = ref([])
const avgRating = ref(null)
const reviewCount = ref(0)
const isFavorited = ref(false)
const favLoading = ref(false)
const courtPhotos = ref([])
const busyDays = ref([])   // day numbers (1-31) with bookings this month

// Lightbox
const lightbox = ref({ show: false, idx: 0 })
const lightboxImages = computed(() => {
    const hero = court.value?.image_url
        ? [{ id: 'hero', url: court.value.image_url }]
        : []
    return [...hero, ...courtPhotos.value]
})
const openLightbox = (idx) => { lightbox.value = { show: true, idx } }

// The numbers under the photo, as on every business page: rating, the price an hour, bookings this month.
const heroStats = computed(() => placeStats(
    { ...(court.value?.summary || {}), rating: avgRating.value ?? court.value?.summary?.rating, reviews: reviewCount.value || court.value?.summary?.reviews || 0 },
    court.value?.hourly_rate != null ? { value: rupees(court.value.hourly_rate), label: t('an hour') } : null,
    t,
))
const lightboxPrev = () => {
    lightbox.value.idx = (lightbox.value.idx - 1 + lightboxImages.value.length) % lightboxImages.value.length
}
const lightboxNext = () => {
    lightbox.value.idx = (lightbox.value.idx + 1) % lightboxImages.value.length
}

// Review form
const showReviewForm  = ref(false)
const reviewRating    = ref(0)
const hoverRating     = ref(0)
const reviewComment   = ref('')
const reviewSubmitting = ref(false)
const userPastBooking = ref(null)   // past booking_id for this court
const alreadyReviewed = ref(false)

// Recurring booking
const isRecurring      = ref(false)
const recurringDays    = ref([])   // day-of-week numbers 0–6
const recurringEndDate = ref('')
const recurringLoading = ref(false)

// Slot taken — offer “find other venues free at this time”
const slotConflictPrompt = ref({ show: false, slotStart: '', slotEnd: '' })

// Add Players modal — shown after a successful booking
const addPlayers = ref({
    show: false, bookingIds: [], slotLabel: '',
    regulars: [], regularsLoading: false,
    phone: '', searchResult: null, searching: false, notFound: false,
    selected: [],   // [{ id, name, phone, avatar_url }]
    submitting: false,
})

const isSelected = (id) => addPlayers.value.selected.some(p => p.id === id)

const toggleRegular = (u) => {
    if (isSelected(u.id)) {
        addPlayers.value.selected = addPlayers.value.selected.filter(p => p.id !== u.id)
    } else {
        addPlayers.value.selected.push(u)
    }
}

const searchPlayer = async () => {
    const phone = addPlayers.value.phone.trim()
    if (phone.length < 10) return
    addPlayers.value.searching = true
    addPlayers.value.searchResult = null
    addPlayers.value.notFound = false
    try {
        const res = await axios.get(`/users/search?phone=${encodeURIComponent(phone)}`)
        if (res.data.user) {
            const u = res.data.user
            if (u.id === auth.user?.id || isSelected(u.id)) {
                addPlayers.value.notFound = true
            } else {
                addPlayers.value.searchResult = u
            }
        } else {
            addPlayers.value.notFound = true
        }
    } catch { addPlayers.value.notFound = true }
    finally { addPlayers.value.searching = false }
}

const addPlayerToList = (u) => {
    if (!isSelected(u.id)) addPlayers.value.selected.push(u)
    addPlayers.value.searchResult = null
    addPlayers.value.phone = ''
    addPlayers.value.notFound = false
}

const removePlayer = (id) => {
    addPlayers.value.selected = addPlayers.value.selected.filter(p => p.id !== id)
}

const shareCourt = async () => {
    const url = `${window.location.origin}/courts/${court.value?.id}`
    const text = `${court.value?.name || 'Check out this venue'} — ${court.value?.location || ''}`
    if (navigator.share) {
        try { await navigator.share({ title: court.value?.name, text, url }) } catch {}
    } else {
        window.open(`https://wa.me/?text=${encodeURIComponent(text + ' ' + url)}`, '_blank')
    }
}

const shareWhatsApp = () => {
    const { slotLabel } = addPlayers.value
    const courtName = court.value?.name || 'a court'
    const appUrl = window.location.origin
    const msg = `Hey! I've booked a slot at *${courtName}*${slotLabel ? ' on ' + slotLabel : ''}. Come join me! 🏸\n${appUrl}`
    window.open(`https://wa.me/?text=${encodeURIComponent(msg)}`, '_blank')
}

const submitPlayers = async () => {
    const { bookingIds, selected } = addPlayers.value
    if (!selected.length) { addPlayers.value.show = false; router.push('/bookings'); return }
    addPlayers.value.submitting = true
    try {
        await Promise.all(bookingIds.map(bid =>
            axios.post('/booking-players', {
                booking_id: bid,
                invited_by: auth.user?.id,
                user_ids: selected.map(p => p.id),
            })
        ))
        toast.success(`${selected.length} player${selected.length > 1 ? 's' : ''} notified!`)
    } catch { /* non-critical */ }
    finally {
        addPlayers.value.submitting = false
        addPlayers.value.show = false
        router.push('/bookings')
    }
}

const openAddPlayers = async (bookingIds, startTime) => {
    // Format slot label: "Wed, 16 Apr · 06:00 PM"
    let slotLabel = ''
    if (startTime) {
        const d = new Date(`${startTime.replace(' ', 'T')}`)
        slotLabel = d.toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short' }) +
                    ' · ' + d.toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit', hour12: true })
    }
    addPlayers.value = {
        show: true, bookingIds, slotLabel,
        regulars: [], regularsLoading: true,
        phone: '', searchResult: null, searching: false, notFound: false,
        selected: [], submitting: false,
    }
    try {
        const res = await axios.get(`/courts/${court.value.id}/regulars?exclude_user=${auth.user?.id}`)
        addPlayers.value.regulars = res.data.players || []
    } catch { addPlayers.value.regulars = [] }
    finally { addPlayers.value.regularsLoading = false }
}

// Parse "YYYY-MM-DD HH:MM:SS" as local time (avoids browser UTC timezone shift)
const parseLocal = (dt) => { const [d, t] = String(dt).split(' '); return new Date(`${d}T${t || '00:00:00'}`) }

// 14-day date options
const today = new Date()
const dateOptions = Array.from({ length: 14 }, (_, i) => {
    const d = new Date(today)
    d.setDate(today.getDate() + i)
    const value = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
    return {
        value,
        day: d.getDate(),
        weekday: d.toLocaleDateString('en-IN', { weekday: 'short' }),
        isToday: i === 0,
        isTomorrow: i === 1,
    }
})

// Build slot list based on court operating hours
const TIME_SLOTS = computed(() => {
    const openH  = court.value ? parseInt((court.value.open_time  || '06:00').split(':')[0]) : 6
    const closeH = court.value ? parseInt((court.value.close_time || '22:00').split(':')[0]) : 22
    return Array.from({ length: closeH - openH }, (_, i) => {
        const hour = openH + i
        const h12  = hour > 12 ? hour - 12 : (hour === 0 ? 12 : hour)
        const ampm = hour >= 12 ? 'PM' : 'AM'
        return {
            hour,
            label: `${h12}:00 ${ampm}`,
            short: `${h12}${ampm}`,
            pad:   String(hour).padStart(2, '0') + ':00',
        }
    })
})

// ── Peak hour helpers ─────────────────────────────────────────────────────────

const slotPeakType = (slot) => {
    if (!court.value) return null
    const time = slot.pad + ':00'
    const mps  = court.value.morning_peak_start || '05:00:00'
    const mpe  = court.value.morning_peak_end   || '09:00:00'
    const eps  = court.value.evening_peak_start || '17:00:00'
    const epe  = court.value.evening_peak_end   || '21:00:00'
    if (time >= mps && time < mpe) return 'morning'
    if (time >= eps && time < epe) return 'evening'
    return null
}

const subCoversSlot = (subSlotType, peakType) => {
    if (!subSlotType) return false
    if (subSlotType === 'unlimited' || subSlotType === 'full_day') return true
    return subSlotType === peakType
}

/** Subscription required during peak for the selected space (venue default or per-space override). */
const effectivePeakMembersOnly = computed(() => {
    if (!court.value) return false
    const sp = selectedSpace.value
    if (!sp) {
        if (spaces.value.length > 0) return false
        return !!court.value.peak_members_only
    }
    const o = sp.peak_members_override
    if (o === null || o === undefined || o === '') return !!court.value.peak_members_only
    return Number(o) === 1
})

const spaceForcesPeakMembers = computed(() => {
    const sp = selectedSpace.value
    if (!sp) return false
    const o = sp.peak_members_override
    if (o === null || o === undefined || o === '') return false
    return Number(o) === 1
})

/** Use grouped morning/evening grid when the venue uses peak rules or this space forces member-only peaks. */
const usePeakSlotLayout = computed(() => {
    if (!court.value) return false
    return !!court.value.peak_members_only || spaceForcesPeakMembers.value
})

const isPeakLocked = (slot) => {
    if (!effectivePeakMembersOnly.value) return false
    const pt = slotPeakType(slot)
    if (!pt) return false
    return !subCoversSlot(activeSub.value?.slot_type, pt)
}

// ── Slot state ────────────────────────────────────────────────────────────────

const bookingCoversSpace = (booking) => {
    if (!selectedSpace.value) return true
    const spaceId = booking.sub_court_id
    if (spaceId === null || spaceId === undefined || spaceId === '') return true
    return String(spaceId) === String(selectedSpace.value.id)
}

const isBooked = (slot) => {
    const s = `${selectedDate.value} ${slot.pad}:00`
    const e = `${selectedDate.value} ${String(slot.hour + 1).padStart(2, '0')}:00:00`
    const overlapping = bookedSlots.value.filter(b =>
        bookingCoversSpace(b) && s < b.end_time && e > b.start_time
    )
    if (selectedSpace.value?.booking_mode === 'shared') {
        return overlapping.length >= parseInt(selectedSpace.value.capacity || 1)
    }
    return overlapping.length > 0
}

const slotRemainingCapacity = (slot) => {
    if (!selectedSpace.value || selectedSpace.value.booking_mode !== 'shared') return null
    const s = `${selectedDate.value} ${slot.pad}:00`
    const e = `${selectedDate.value} ${String(slot.hour + 1).padStart(2, '0')}:00:00`
    const count = bookedSlots.value.filter(b =>
        bookingCoversSpace(b) &&
        s < b.end_time && e > b.start_time
    ).length
    return Math.max(0, parseInt(selectedSpace.value.capacity || 1) - count)
}

const isBlocked = (slot) => {
    const s = `${selectedDate.value} ${slot.pad}:00`
    const e = `${selectedDate.value} ${String(slot.hour + 1).padStart(2, '0')}:00:00`
    return blockedSlots.value.some((b) => {
        const rec = Number(b.repeat_annually) === 1
        let overlaps = false
        if (rec) {
            if (selectedDate.value.slice(5, 10) !== b.start_time.slice(5, 10)) return false
            const rs = `${selectedDate.value} ${b.start_time.slice(11, 19)}`
            const re = `${selectedDate.value} ${b.end_time.slice(11, 19)}`
            overlaps = s < re && e > rs
        } else {
            overlaps = s < b.end_time && e > b.start_time
        }
        if (!overlaps) return false
        const bid = b.sub_court_id
        if (selectedSpace.value) {
            return !bid || String(bid) === String(selectedSpace.value.id)
        }
        if (!spaces.value.length) return true
        return !bid
    })
}

const isPastSlot = (slot) => {
    if (!selectedDate.value || slot?.hour == null) return false
    const [y, m, d] = selectedDate.value.split('-').map(Number)
    if (!y || !m || !d) return false
    return new Date(y, m - 1, d, slot.hour, 0, 0, 0).getTime() < Date.now()
}

const slotState = (slot) => {
    if (!selectedDate.value) return 'idle'
    if (isPastSlot(slot)) return 'past'
    if (isBlocked(slot)) return 'blocked'
    if (isBooked(slot)) return 'booked'
    if (selectedSlots.value.some(s => s.hour === slot.hour)) return 'selected'
    if (isPeakLocked(slot)) {
        return slotPeakType(slot) === 'morning' ? 'peak_morning' : 'peak_evening'
    }
    return 'free'
}

// ── Sport metadata ────────────────────────────────────────────────────────────

const sportInfo = {
    shuttle:  { label: 'Badminton',   cls: 'bg-blue-100 text-blue-700',    icon: Wind     },
    turf:     { label: 'Football',    cls: 'bg-green-100 text-free',   icon: Flag     },
    gym:      { label: 'Gym',         cls: 'bg-gray-100 text-on-surface', icon: Dumbbell },
    cricket:  { label: 'Cricket',     cls: 'bg-orange-100 text-orange-700', icon: Target   },
    tennis:   { label: 'Tennis',      cls: 'bg-yellow-100 text-yellow-700', icon: Activity },
    swimming: { label: 'Swimming',    cls: 'bg-cyan-100 text-cyan-700',     icon: Waves    },
    boxing:   { label: 'Boxing',      cls: 'bg-red-100 text-due',       icon: Swords   },
    basket:   { label: 'Basketball',  cls: 'bg-rose-100 text-rose-700',     icon: CircleDot},
    other:    { label: 'Other',       cls: 'bg-gray-100 text-on-surface-variant',   icon: Layers3  },
}
const getSport = (t) => sportInfo[t] || sportInfo.other

const sportImages = {
    shuttle:  'https://images.unsplash.com/photo-1626224583764-f87db24ac4ea?w=600&q=80',
    turf:     'https://images.unsplash.com/photo-1579952363873-27f3bade9f55?w=600&q=80',
    gym:      'https://images.unsplash.com/photo-1534438327276-14e5300c3a48?w=600&q=80',
    cricket:  'https://images.unsplash.com/photo-1540747913346-19212a4b8277?w=600&q=80',
    tennis:   'https://images.unsplash.com/photo-1554068865-24cecd4e34b8?w=600&q=80',
    basket:   'https://images.unsplash.com/photo-1546519638-68e109498ffc?w=600&q=80',
    swimming: 'https://images.unsplash.com/photo-1576013551627-0cc20b96c2a7?w=600&q=80',
    boxing:   'https://images.unsplash.com/photo-1549719386-74dfcbf7dbed?w=600&q=80',
}
const heroImg = computed(() =>
    court.value?.image_url || sportImages[court.value?.type] || sportImages.turf
)

const slotPrices  = ref({})   // hour (0-23) → effective_price for selected date
const pricesLoading = ref(false)

const fetchSlotPrices = async () => {
    if (!selectedDate.value || !court.value) return
    pricesLoading.value = true
    try {
        const params = new URLSearchParams({
            court_id: court.value.id,
            date: selectedDate.value,
        })
        if (selectedSpace.value?.id) params.set('sub_court_id', selectedSpace.value.id)
        const res = await axios.get(`/pricing-rules/calculate-day?${params}`)
        slotPrices.value = res.data.prices || {}
    } catch {
        slotPrices.value = {}
    } finally {
        pricesLoading.value = false
    }
}

// The place's offers (GET /places/{id}/offers): "Offers here", and slot prices after an offer.
const offers = ref([])
const loadOffers = () => axios.get(`/places/${court.value.id}/offers`)
    .then((r) => { offers.value = r.data?.offers || [] })
    .catch(() => { offers.value = [] })
const slotOffer = (slot) => (slotPrices.value[slot.hour] === undefined ? null : offerHourPrice(offers.value, selectedDate.value, slot.hour, Number(slotPrices.value[slot.hour])))

// price for a specific slot (1 hour) — looks up by hour
const slotPrice = (slot) => {
    const h = parseInt(slot.split(':')[0])
    if (slotPrices.value[h] !== undefined) return slotPrices.value[h]
    if (selectedSpace.value?.hourly_rate) return parseFloat(selectedSpace.value.hourly_rate)
    return court.value ? parseFloat(court.value.hourly_rate) : 0
}

const price = computed(() => {
    if (selectedSpace.value?.hourly_rate) return parseFloat(selectedSpace.value.hourly_rate)
    return court.value ? parseFloat(court.value.hourly_rate) : 0
})

// Squad split estimate shown under the total (matches the app's SquadSplit).
const squad = ref(1)
const perHead = computed(() => Math.ceil(totalPrice.value / Math.max(1, squad.value)))

const totalPrice = computed(() => {
    if (selectedSlots.value.length === 0) return 0
    return selectedSlots.value.reduce((sum, slot) => sum + slotPrice(slot.pad), 0)
})

// Computed slot groups for clean template rendering
const morningPeakSlots = computed(() => TIME_SLOTS.value.filter(s => slotPeakType(s) === 'morning'))
const eveningPeakSlots = computed(() => TIME_SLOTS.value.filter(s => slotPeakType(s) === 'evening'))
const offPeakSlots     = computed(() => TIME_SLOTS.value.filter(s => slotPeakType(s) === null))

// Plan slot display
const slotMeta = {
    morning:   { label: 'Morning',   icon: Sun,      cls: 'bg-amber-100 text-ending' },
    evening:   { label: 'Evening',   icon: Moon,     cls: 'bg-indigo-100 text-indigo-700' },
    full_day:  { label: 'Full Day',  icon: BadgeCheck,cls: 'bg-gray-100 text-on-surface' },
    unlimited: { label: 'Unlimited', icon: Infinity, cls: 'bg-gray-100 text-on-surface-variant' },
}

// Plans filtered by the currently selected space (sub-court)
// If a space is selected → show only that space's plans
// If no space selected → show court-level plans (sub_court_id null); fall back to all if none exist
const filteredPlans = computed(() => {
    if (selectedSpace.value) {
        return plans.value.filter(p => String(p.sub_court_id) === String(selectedSpace.value.id))
    }
    const courtLevel = plans.value.filter(p => !p.sub_court_id)
    return courtLevel.length ? courtLevel : plans.value
})

// Which plans are relevant for the locked slot type (to highlight on membership tab)
const recommendedPlanIds = computed(() => {
    if (!lockedSlotPeak.value || !filteredPlans.value.length) return []
    return filteredPlans.value
        .filter(p => {
            const st = p.slot_type || 'unlimited'
            return st === 'unlimited' || st === 'full_day' || st === lockedSlotPeak.value
        })
        .map(p => p.id)
})

// ── Data fetching ─────────────────────────────────────────────────────────────

onMounted(async () => {
    try {
        const res = await axios.get(`/courts/${route.params.id}`)
        court.value = res.data.court || null
        if (court.value) {
            const [plansRes, reviewsRes, photosRes, spacesRes] = await Promise.all([
                axios.get(`/plans?court_id=${court.value.id}`),
                axios.get(`/reviews?court_id=${court.value.id}`),
                axios.get(`/court-photos?court_id=${court.value.id}`).catch(() => ({ data: { photos: [] } })),
                axios.get(`/sub-courts?court_id=${court.value.id}`).catch(() => ({ data: { sub_courts: [] } })),
            ])
            spaces.value = spacesRes.data.sub_courts || []
            plans.value = plansRes.data.records || []
            reviews.value = reviewsRes.data.records || []
            avgRating.value = reviewsRes.data.avg_rating || null
            reviewCount.value = reviewsRes.data.count || 0
            courtPhotos.value = photosRes.data.photos || []
            loadOffers()
            // Fetch busy days for current month
            const now = new Date()
            const month = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`
            axios.get(`/bookings/busy-days?court_id=${court.value.id}&month=${month}`)
                .then(r => { busyDays.value = r.data.busy_days || [] })
                .catch(() => {})

            // Check user's active subscription + favorites + past bookings
            if (auth.isLoggedIn) {
                try {
                    const [subRes, favRes, bkRes] = await Promise.all([
                        axios.get(`/subscriptions?user_id=${auth.user?.id}&court_id=${court.value.id}`),
                        axios.get(`/favorites?user_id=${auth.user?.id}`),
                        axios.get(`/bookings?user_id=${auth.user?.id}`),
                    ])
                    activeSub.value   = subRes.data.active || null
                    isFavorited.value = (favRes.data.ids || []).includes(court.value.id)
                    // Find a past booking for this court
                    const now = new Date()
                    const past = (bkRes.data.records || []).find(b =>
                        b.court_id == court.value.id && parseLocal(b.start_time) <= now
                    )
                    userPastBooking.value = past || null
                    // Check if user already left a review
                    alreadyReviewed.value = reviews.value.some(r => r.user_id == auth.user?.id)
                } catch { activeSub.value = null }
            }
        }
    } catch { court.value = null }
    finally { loading.value = false }
    const q = route.query
    if (court.value && /^\d{4}-\d{2}-\d{2}$/.test(String(q.date || '')) && Number(q.start) >= 0 && Number(q.end) > Number(q.start)) {
        pendingRebook.value = { start: Number(q.start), end: Number(q.end) }
        if (q.space) selectedSpace.value = spaces.value.find((sp) => String(sp.id) === String(q.space)) || null
        selectedDate.value = String(q.date)
    }
})

watch(selectedSpace, () => {
    selectedSlots.value = []
    fetchSlotPrices()
})

watch(selectedDate, async (date) => {
    selectedSlots.value = []
    lockedSlotPeak.value = null
    bookedSlots.value  = []
    blockedSlots.value = []
    fetchSlotPrices()
    if (date && court.value) {
        try {
            const [bRes, blkRes] = await Promise.all([
                axios.get(`/bookings?court_id=${court.value.id}&date=${date}`),
                axios.get(`/blocked-slots?court_id=${court.value.id}&date=${date}`),
            ])
            bookedSlots.value  = bRes.data.records || []
            blockedSlots.value = blkRes.data.blocks || []
        } catch { bookedSlots.value = []; blockedSlots.value = [] }
    }
    if (pendingRebook.value) {
        const { start, end } = pendingRebook.value
        pendingRebook.value = null
        const wanted = TIME_SLOTS.value.filter((sl) => sl.hour >= start && sl.hour < end)
        if (wanted.length && wanted.every((sl) => slotState(sl) === 'free')) {
            selectedSlots.value = wanted
            toast.info('Same time as last game picked. Check and pay.')
        } else {
            toast.error('That time is taken this week. Pick another slot.')
        }
    }
})

// ── Reviews ───────────────────────────────────────────────────────────────────

const submitReview = async () => {
    if (!reviewRating.value) { toast.error('Please select a rating'); return }
    if (!userPastBooking.value) return
    reviewSubmitting.value = true
    try {
        const courtId = Number(court.value.id)
        const rating = Number(reviewRating.value)
        const bookingId = Number(userPastBooking.value?.id)
        await axios.post('/reviews', {
            court_id: courtId,
            rating,
            comment: reviewComment.value.trim(),
            ...(auth.user?.id ? { user_id: Number(auth.user.id) } : {}),
            ...(bookingId > 0 ? { booking_id: bookingId } : {}),
        })
        toast.success('Review submitted!')
        // Refresh reviews
        const res = await axios.get(`/reviews?court_id=${court.value.id}`)
        reviews.value     = res.data.records || []
        avgRating.value   = res.data.avg_rating || null
        reviewCount.value = res.data.count || 0
        alreadyReviewed.value = true
        showReviewForm.value  = false
        reviewRating.value    = 0
        reviewComment.value   = ''
    } catch (e) {
        const msg = e.response?.data?.message || 'Could not submit review'
        toast.error(msg)
        if (e.response?.status === 409) alreadyReviewed.value = true
    } finally {
        reviewSubmitting.value = false
    }
}

// ── Favorites ─────────────────────────────────────────────────────────────────

// The heart changes at once; the server answer settles it, and a failure turns it back.
const toggleFavorite = async () => {
    if (!auth.isLoggedIn) { router.push('/login'); return }
    if (favLoading.value) return
    const before = isFavorited.value
    isFavorited.value = !before
    favLoading.value = true
    try {
        const res = await axios.post('/favorites', { user_id: auth.user?.id, court_id: court.value.id })
        isFavorited.value = res.data.favorited
        const ids = new Set(savedIds.value)
        res.data.favorited ? ids.add(Number(court.value.id)) : ids.delete(Number(court.value.id))
        savedIds.value = ids
    } catch {
        isFavorited.value = before
        toast.error('Could not update favorites')
    }
    finally { favLoading.value = false }
}

// ── Cashfree helpers ──────────────────────────────────────────────────────────

const loadCashfreeScript = () =>
    new Promise((resolve) => {
        if (window.Cashfree) { resolve(true); return }
        const s = document.createElement('script')
        s.src     = 'https://sdk.cashfree.com/js/v3/cashfree.js'
        s.onload  = () => resolve(true)
        s.onerror = () => resolve(false)
        document.head.appendChild(s)
    })

/**
 * Create a Cashfree order, open the checkout modal, then call onSuccess.
 * @param {number}   amount    - amount in ₹
 * @param {string}   type      - 'booking' | 'subscription'
 * @param {object}   payload   - stored in DB for the verify step
 * @param {Function} onSuccess - called with { order_id } after payment succeeds
 */
let paying = false
// A double tap on Pay never opens two payments.
const openCashfree = async (...args) => {
    if (paying) return
    paying = true
    try { await openCashfreeOnce(...args) } finally { paying = false }
}
const openCashfreeOnce = async (amount, type, payload, onSuccess, info = {}) => {
    // The API recalculates prices and snapshots the accepted commercial policy.
    let orderData
    try {
        let quote = (await axios.post('/payments/quote', { type, payload })).data
        // The same review sheet as halls and the app: the place, when, the price, the terms.
        const place = {
            name: court.value?.name || '',
            kind: court.value?.kind || t('Sports venue'),
            area: court.value?.location || '',
            photo: lightboxImages.value?.[0]?.url || heroImg.value || '',
        }
        const accepted = await ask(quote, type, info.summary || [], null, { place, start: info.start || null, end: info.end || null, payload })
        if (!accepted) return
        quote = accepted.quote
        amount = quote.amount
        orderData = await createOrder({ amount, type, payload: accepted.payload, quote_hash: quote.quote_hash, idempotency_key: idempotencyKey() })
    } catch (e) {
        toast.error(e.response?.data?.message || 'Could not initiate payment. Try again.')
        return
    }

    // 2a. Demo mode — Cashfree not configured, skip payment UI
    if (orderData.demo) {
        toast.info(`Demo mode — ₹${amount} payment simulated`)
        await onSuccess({ order_id: orderData.order_id })
        return
    }

    // 2b. Real Cashfree checkout
    const loaded = await loadCashfreeScript()
    if (!loaded) { toast.error('Payment gateway unavailable. Check your internet.'); return }

    const cashfree = window.Cashfree({ mode: orderData.env })

    cashfree.checkout({
        paymentSessionId: orderData.payment_session_id,
        redirectTarget:   '_modal',
    }).then(async (result) => {
        if (result.error) {
            toast.error(result.error.message || 'Payment failed or cancelled')
            return
        }
        if (result.paymentDetails || result.redirect) {
            await onSuccess({ order_id: orderData.order_id })
        }
    }).catch(() => {
        toast.error('Payment window closed')
    })
}

// ── Actions ───────────────────────────────────────────────────────────────────

/** The review sheet's lines for the chosen hours: start and end when they run together. */
const reviewInfo = (days) => {
    const hours = selectedSlots.value.map(s => Number(s.hour)).filter(n => !Number.isNaN(n)).sort((a, b) => a - b)
    const day = days[0] ? new Date(`${days[0]}T00:00:00`) : null
    if (!day || !hours.length) return {}
    const at = (h) => new Date(day.getFullYear(), day.getMonth(), day.getDate(), h)
    const together = hours[hours.length - 1] - hours[0] === hours.length - 1
    const n = hours.length
    return {
        start: at(hours[0]),
        end: together ? at(hours[hours.length - 1] + 1) : null,
        summary: [
            court.value?.name || '',
            [selectedSpace.value?.name, n === 1 ? t('1 hour') : `${n} ${t('hours')}`, days.length > 1 ? `${days.length} ${t('days')}` : ''].filter(Boolean).join(' · '),
        ],
    }
}

// A taken hour: offer to watch it, and the next free hour today (step 5 "Tell me when it frees up").
const fullSlot = ref(null)
const nextFreeAfter = (hour) => TIME_SLOTS.value.find((s) => s.hour > hour && ['free', 'selected'].includes(slotState(s))) || null
const handleSlotClick = (slot) => {
    const state = slotState(slot)
    if (state === 'booked') {
        const next = nextFreeAfter(slot.hour)
        fullSlot.value = { hour: slot.hour, next }
        return
    }
    if (state === 'blocked' || state === 'past') return

    if (state === 'peak_morning' || state === 'peak_evening') {
        const pt = slotPeakType(slot)
        lockedSlotPeak.value = pt
        // Switch to membership tab to show subscribe options
        activeTab.value = 'membership'
        toast.error(`${pt === 'morning' ? 'Morning' : 'Evening'} peak is members only. Subscribe below!`)
        return
    }

    lockedSlotPeak.value = null
    const idx = selectedSlots.value.findIndex(s => s.hour === slot.hour)
    if (idx >= 0) {
        selectedSlots.value.splice(idx, 1)
    } else {
        selectedSlots.value.push(slot)
        selectedSlots.value.sort((a, b) => a.hour - b.hour)
    }
}

// dates: weekly booking passes every date in the series; one payment covers all of them.
const confirmBooking = async (dates = null) => {
    if (spaces.value.length && !selectedSpace.value) { toast.error('Choose a space first'); return }
    if (!selectedDate.value || !selectedSlots.value.length) { toast.error('Choose a date and time slot'); return }
    if (selectedSlots.value.some(isPastSlot)) {
        selectedSlots.value = selectedSlots.value.filter(slot => !isPastSlot(slot))
        toast.error('That time has already passed')
        return
    }
    if (!auth.isLoggedIn) { router.push('/login'); return }

    // Group consecutive selected hours into continuous time ranges.
    // e.g. [8,9,10, 12] → [{8:00–11:00}, {12:00–13:00}]
    const sorted = [...selectedSlots.value].sort((a, b) => a.hour - b.hour)
    const groups = sorted.reduce((acc, slot) => {
        const last = acc[acc.length - 1]
        if (last && slot.hour === last[last.length - 1].hour + 1) {
            last.push(slot)
        } else {
            acc.push([slot])
        }
        return acc
    }, [])

    const days = Array.isArray(dates) && dates.length ? dates : [selectedDate.value]
    const slots = days.flatMap(day => groups.map(group => ({
        start_time:  `${day} ${group[0].pad}:00`,
        end_time:    `${day} ${String(group[group.length - 1].hour + 1).padStart(2, '0')}:00:00`,
        total_price: group.reduce((sum, s) => sum + slotPrice(s.pad), 0),
    })))
    if (slots.length > 48) { toast.error('That is more than 48 slots. Choose fewer days or an earlier end date.'); return }

    // Add-ons (bat, balls, bibs): only asked when the venue rents kit.
    let addons = []
    try {
        const list = (await axios.get(`/courts/${court.value.id}/addons`)).data?.addons || []
        if (list.length) {
            const picked = await pickAddons(list)
            if (picked === null) return
            addons = Object.entries(picked).filter(([, q]) => q > 0).map(([id, q]) => ({ item_id: Number(id), quantity: q }))
        }
    } catch { /* no add-on list (older server): book without kit */ }

    bookingLoading.value = true

    await openCashfree(
        totalPrice.value * days.length,
        'booking',
        {
            user_id: auth.user?.id, court_id: court.value.id,
            sub_court_id: selectedSpace.value?.id || null,
            slots, type: 'hourly', total_price: totalPrice.value * days.length,
            ...(addons.length ? { addons } : {}),
        },
        async ({ order_id }) => {
            try {
                const vRes = await axios.post('/payments/verify', { order_id })
                const bookingIds = (vRes.data.booking_ids || [])
                if (rebookSquad.length && bookingIds.length) {
                    await axios.post('/booking-players', { booking_id: bookingIds[0], user_ids: rebookSquad })
                        .catch(() => toast.info('Booked. Add your squad from the pass.'))
                }
                toast.success(`${bookingIds.length} slot${bookingIds.length === 1 ? '' : 's'} booked!`)
                if (days.length > 1) {
                    isRecurring.value = false
                    recurringDays.value = []
                }
                if (bookingIds.length === 1) {
                    router.replace(`/booking-confirmation/${bookingIds[0]}`)
                    return
                }
                openAddPlayers(bookingIds, slots[0]?.start_time)
            } catch (err) {
                if (err.response?.status === 409) {
                    toast.error('One or more slots were just taken — please reselect')
                    const r = await axios.get(`/bookings?court_id=${court.value.id}&date=${selectedDate.value}`)
                    bookedSlots.value = r.data.records || []
                    selectedSlots.value = []
                } else {
                    toast.error(err.response?.data?.message || 'Booking failed after payment')
                }
            } finally { bookingLoading.value = false }
        },
        reviewInfo(days)
    )

    bookingLoading.value = false
}

const confirmRecurring = async () => {
    if (spaces.value.length && !selectedSpace.value) { toast.error('Choose a space first'); return }
    if (!selectedDate.value || !selectedSlots.value.length) return
    if (!recurringDays.value.length || !recurringEndDate.value) {
        toast.error('Select days and end date'); return
    }
    // Weekly games are paid like any booking: one checkout covers every date (max 12 weeks).
    const dates = weeklyDates(selectedDate.value, recurringEndDate.value, recurringDays.value)
    if (!dates.length) { toast.error('No dates match those days before the end date'); return }
    recurringLoading.value = true
    try { await confirmBooking(dates) } finally { recurringLoading.value = false }
}

const goFindOtherVenues = () => {
    const { slotStart, slotEnd } = slotConflictPrompt.value
    slotConflictPrompt.value.show = false
    const d = selectedDate.value
    let startHM = ''
    if (slotStart) {
        if (slotStart.includes(' ')) startHM = slotStart.split(' ')[1].slice(0, 5)
        else if (slotStart.includes('T')) startHM = slotStart.slice(11, 16)
    }
    if (!startHM) startHM = '18:00'
    let duration = 60
    if (slotStart && slotEnd) {
        const ms = new Date(slotEnd.replace(' ', 'T')).getTime() - new Date(slotStart.replace(' ', 'T')).getTime()
        if (ms > 0) duration = Math.min(240, Math.max(15, Math.round(ms / 60000)))
    }
    const q = {
        date: d,
        start: startHM,
        duration: String(duration),
    }
    if (court.value?.lat != null && court.value?.lng != null) {
        q.lat = String(court.value.lat)
        q.lng = String(court.value.lng)
    } else {
        // Fall back to cached GPS from HomeView
        try {
            const cached = JSON.parse(localStorage.getItem('kocourt_gps_cache') || 'null')
            if (cached?.lat && cached?.lng) {
                q.lat = String(cached.lat)
                q.lng = String(cached.lng)
            }
        } catch {}
    }
    router.push({ path: '/find-courts', query: q })
}

const subscribePlan = async (plan) => {
    if (!auth.isLoggedIn) { router.push('/login'); return }
    subscribeLoading.value = plan.id

    await openCashfree(
        parseFloat(plan.price),
        'subscription',
        {
            user_id:       auth.user?.id,
            plan_id:       plan.id,
            court_id:      court.value.id,
            slot_type:     plan.slot_type || 'unlimited',
            duration_days: plan.duration_days,
        },
        async ({ order_id }) => {
            try {
                await axios.post('/payments/verify', { order_id })
                toast.success(`Subscribed to ${plan.name}!`)
                const subRes = await axios.get(`/subscriptions?user_id=${auth.user?.id}&court_id=${court.value.id}`)
                activeSub.value = subRes.data.active || null
                lockedSlotPeak.value = null
                activeTab.value = 'booking'
            } catch (err) {
                toast.error(err.response?.data?.message || 'Subscription failed after payment')
            } finally { subscribeLoading.value = null }
        },
        { summary: [court.value?.name || '', `${plan.name || t('Membership')} · ${plan.duration_days || 30} ${t('days')}`] }
    )

    subscribeLoading.value = null
}
</script>

<template>
    <div class="min-h-full bg-cream">

        <!-- Loading -->
        <SkeletonBlock v-if="loading" kind="page" />

        <!-- Not found -->
        <div v-else-if="!court" class="flex flex-col items-center justify-center py-24 gap-3">
            <XCircle :size="48" class="text-gray-300" />
            <p class="text-on-surface-variant font-medium">{{ t('Court not found') }}</p>
            <button @click="router.push('/')" class="mt-2 bg-primary text-white font-semibold px-6 py-2.5 rounded-xl">
                {{ t('Go Home') }}
            </button>
        </div>

        <template v-else>
            <PlaceHero :photos="lightboxImages.length ? lightboxImages.map(p => p.url) : [heroImg]" :kind="getSport(court.type).label" :name="court.name"
                :where="court.location || t('Location not set')" :verified="!!court.is_verified" :place-id="court.id" :stats="heroStats" :place="court"
                @share="shareCourt" @open="openLightbox">
                <template #top>
                    <div class="flex items-center justify-between px-5 pt-[max(3rem,calc(env(safe-area-inset-top,0px)+0.75rem))]">
                        <button @click="router.back()" :aria-label="t('Back')"
                            class="w-11 h-11 rounded-full bg-white/95 shadow-premium flex items-center justify-center text-primary">
                            <ChevronLeft :size="22" />
                        </button>
                        <button @click="toggleFavorite" :aria-pressed="isFavorited" :aria-label="t('Save')"
                            class="w-11 h-11 rounded-full bg-white/95 shadow-premium flex items-center justify-center text-primary">
                            <Heart :size="20" :class="isFavorited ? 'fill-red-500 text-due' : ''" />
                        </button>
                    </div>
                </template>
            </PlaceHero>

            <div class="px-6 pt-5 pb-6">
                <div class="flex flex-wrap gap-2">
                    <span class="inline-flex items-center gap-1.5 rounded-full border border-outline-variant bg-white px-3 py-1.5 text-[13px] font-semibold text-on-surface">
                        <Clock :size="14" class="text-primary" />{{ court.open_time?.slice(0,5) || '06:00' }} – {{ court.close_time?.slice(0,5) || '22:00' }}
                    </span>
                    <span v-if="activeSub" class="inline-flex items-center gap-1 rounded-full bg-amber-brand px-3 py-1.5 text-[13px] font-bold text-primary">
                        <Crown :size="14" /> {{ t('Member') }}
                    </span>
                    <span v-for="tag in (court.amenities || [])" :key="tag"
                        class="rounded-full border border-outline-variant bg-white px-3 py-1.5 text-[13px] font-semibold text-on-surface">{{ tag }}</span>
                </div>

                <hr class="border-gray-200 my-8" />

                <!-- Peak hours info (venue or per-space) -->
                <div v-if="usePeakSlotLayout" class="mt-3 bg-cream border border-outline-variant rounded-xl px-3 py-2.5 flex items-start gap-2.5 shadow-sm">
                    <Lock :size="14" :stroke-width="2.5" class="text-ending shrink-0 mt-0.5" />
                    <p class="text-xs text-amber-800 font-semibold leading-snug">
                        <template v-if="effectivePeakMembersOnly">
                            {{ t('Peak times need an active membership:') }} <span class="text-ending/80">{{ court.morning_peak_start?.slice(0,5) }}–{{ court.morning_peak_end?.slice(0,5) }}</span> &amp;
                            <span class="text-ending/80">{{ court.evening_peak_start?.slice(0,5) }}–{{ court.evening_peak_end?.slice(0,5) }}</span>
                        </template>
                        <template v-else>
                            {{ t('Rush-hour bands below —') }} <span class="text-ending/80">{{ court.morning_peak_start?.slice(0,5) }}–{{ court.morning_peak_end?.slice(0,5) }}</span> &amp;
                            <span class="text-ending/80">{{ court.evening_peak_start?.slice(0,5) }}–{{ court.evening_peak_end?.slice(0,5) }}</span>{{ t('. This space is') }} <strong>{{ t('open to everyone') }}</strong> {{ t('during those windows.') }}
                        </template>
                    </p>
                </div>
            </div>

            <div v-if="offers.length" class="page-gutter pb-4"><OffersHere :offers="offers" /></div>

            <!-- Select space first (above tabs) — booking, memberships, and players all use this -->
            <div v-if="spaces.length > 0" class="bg-white px-4 pt-4 pb-3 border-b border-gray-100">
                <div class="flex items-center justify-between mb-2">
                    <div class="flex items-center gap-2">
                        <span class="text-[10px] font-black text-on-surface bg-gray-100 px-2 py-0.5 rounded-lg shrink-0">1</span>
                        <h3 class="font-score text-[13px] font-bold text-on-surface-variant uppercase tracking-[0.08em]">{{ t('Select Space') }}</h3>
                    </div>
                    <button v-if="selectedSpace" type="button" @click="selectedSpace = null"
                        class="text-[11px] font-bold text-outline flex items-center gap-1">
                        <X :size="11" /> {{ t('Clear') }}
                    </button>
                </div>
                <p class="text-[11px] text-on-surface-variant mb-2.5 leading-relaxed">
                    {{ t('Pick a court, lane, or room first — then use the tabs below for slots, memberships, or players for that space.') }}
                </p>
                <div class="flex gap-2.5 overflow-x-auto scrollbar-hide pb-1">
                    <button v-for="sp in spaces" :key="sp.id" type="button"
                        @click="selectedSpace = (selectedSpace?.id === sp.id ? null : sp)"
                        class="shrink-0 flex flex-col items-start rounded-2xl border-2 overflow-hidden w-36 transition-all active:scale-[0.97]"
                        :class="selectedSpace?.id === sp.id ? 'border-black shadow-md shadow-sm' : 'border-gray-200 bg-white'">
                        <div class="w-full h-20 bg-gray-100 flex items-center justify-center overflow-hidden">
                            <img v-photo v-if="sp.image_url" :src="sp.image_url" class="w-full h-full object-cover" onerror="this.style.display='none'" />
                            <LayoutGrid v-else :size="22" class="text-gray-300" />
                        </div>
                        <div class="p-2.5 w-full" :class="selectedSpace?.id === sp.id ? 'bg-primary text-white' : 'bg-white'">
                            <p class="text-xs font-extrabold truncate">{{ sp.name }}</p>
                            <p class="text-[11px] mt-0.5" :class="selectedSpace?.id === sp.id ? 'text-white/70' : 'text-outline'">
                                {{ sp.hourly_rate ? `₹${sp.hourly_rate}/hr` : t('Venue rate') }}
                            </p>
                            <div class="flex items-center gap-1 mt-1 text-[10px] font-bold"
                                :class="selectedSpace?.id === sp.id ? 'text-white/70' : (sp.booking_mode === 'shared' ? 'text-cyan-500' : 'text-outline')">
                                <Users v-if="sp.booking_mode === 'shared'" :size="10" />
                                <Lock v-else :size="10" />
                                {{ sp.booking_mode === 'shared' ? `${sp.capacity} spots` : t('Exclusive') }}
                            </div>
                        </div>
                    </button>
                </div>
            </div>

            <!-- After a space is chosen (or venue has no sub-courts), show tabs + actions -->
            <template v-if="!spaces.length || selectedSpace">
            <!-- Tabs -->
            <div class="bg-white border-b border-gray-100 flex px-5 sticky top-0 z-30">
                <button @click="activeTab = 'booking'"
                    class="flex-1 py-3.5 text-sm font-bold border-b-2 transition-colors"
                    :class="activeTab === 'booking' ? 'border-black text-on-surface' : 'border-transparent text-outline'">
                    {{ t('Book a Slot') }}
                </button>
                <button @click="activeTab = 'membership'"
                    class="flex-1 py-3.5 text-sm font-bold border-b-2 transition-colors relative"
                    :class="activeTab === 'membership' ? 'border-black text-on-surface' : 'border-transparent text-outline'">
                    {{ t('Memberships') }}
                    <span v-if="activeSub" class="absolute top-2.5 right-3 w-2 h-2 bg-gray-100 rounded-full"></span>
                </button>
                <button @click="activeTab = 'players'"
                    class="flex-1 py-3.5 text-sm font-bold border-b-2 transition-colors"
                    :class="activeTab === 'players' ? 'border-black text-on-surface' : 'border-transparent text-outline'">
                    {{ t('Players') }}
                </button>
            </div>

            <!-- Tab Content -->
            <div class="px-4 py-5" :class="activeTab === 'booking'
                ? 'pb-[calc(11rem+env(safe-area-inset-bottom,0px))]'
                : 'pb-6'">

                <!-- BOOKING TAB -->
                <div v-if="activeTab === 'booking'">
                    <!-- Step 2: Date (only after space is chosen when venue has multiple spaces) -->
                    <template v-if="!spaces.length || selectedSpace">
                        <h3 class="font-score text-[13px] font-bold text-on-surface-variant uppercase tracking-[0.08em] mb-3 flex items-center gap-2">
                            <span v-if="spaces.length" class="text-[10px] font-black text-on-surface bg-gray-100 px-2 py-0.5 rounded-lg shrink-0">2</span>
                            {{ t('Select Date') }}
                        </h3>
                        <div class="flex gap-2 overflow-x-auto scrollbar-hide pb-1 mb-6">
                            <button
                                v-for="d in dateOptions" :key="d.value"
                                type="button"
                                @click="selectedDate = d.value"
                                class="flex flex-col items-center px-3.5 py-3 rounded-2xl border-2 min-w-[58px] transition-all shrink-0 relative"
                                :class="selectedDate === d.value
                                    ? 'bg-primary border-black text-white'
                                    : 'bg-white border-gray-200 text-on-surface-variant'">
                                <span class="font-score text-[10px] font-bold uppercase tracking-[0.08em] leading-none mb-1"
                                    :class="selectedDate === d.value ? 'text-white/70' : 'text-outline'">
                                    {{ d.weekday }}
                                </span>
                                <span class="text-xl font-extrabold leading-none">{{ d.day }}</span>
                                <span v-if="d.isToday || d.isTomorrow"
                                    class="text-[9px] font-bold mt-1 leading-none"
                                    :class="selectedDate === d.value ? 'text-white/70' : 'text-on-surface'">
                                    {{ d.isToday ? 'TODAY' : 'TMR' }}
                                </span>
                                <span v-else-if="busyDays.includes(d.day)"
                                    class="absolute bottom-1.5 w-1 h-1 rounded-full"
                                    :class="selectedDate === d.value ? 'bg-white/60' : 'bg-amber-400'">
                                </span>
                            </button>
                        </div>
                    </template>

                    <!-- Step 3: Time slots -->
                    <div v-if="!spaces.length || selectedSpace">
                        <div class="flex items-center justify-between mb-3 flex-wrap gap-1">
                            <h3 class="font-score text-[13px] font-bold text-on-surface-variant uppercase tracking-[0.08em] flex items-center gap-2">
                                <span v-if="spaces.length" class="text-[10px] font-black text-on-surface bg-gray-100 px-2 py-0.5 rounded-lg shrink-0">3</span>
                                {{ t('Select Time') }}
                            </h3>
                            <div v-if="selectedDate" class="flex items-center gap-2 text-[10px] font-semibold flex-wrap">
                                <span class="flex items-center gap-1 text-on-surface">
                                    <span class="w-3 h-3 rounded-sm bg-primary inline-block"></span> {{ t('Chosen') }}
                                </span>
                                <span class="flex items-center gap-1 text-outline">
                                    <span class="w-3 h-3 rounded-sm bg-slate-200 inline-block"></span> {{ t('Booked') }}
                                </span>
                                <span v-if="usePeakSlotLayout" class="flex items-center gap-1 text-ending">
                                    <span class="w-3 h-3 rounded-sm bg-amber-200 inline-block border border-amber-300"></span>
                                    <Lock :size="10" /> {{ t('Peak') }}
                                </span>
                            </div>
                        </div>

                        <div v-if="!selectedDate"
                            class="bg-gray-100 rounded-2xl flex flex-col items-center py-10 mb-6">
                            <Calendar :size="30" class="text-gray-300 mb-2" />
                            <p class="text-sm text-outline font-medium">{{ t('Select a date first') }}</p>
                        </div>

                        <div v-else class="mb-6 space-y-4">

                        <!-- Flat grid when peak grouping not used -->
                        <template v-if="!usePeakSlotLayout">
                            <div class="grid grid-cols-4 gap-2">
                                <button
                                    v-for="slot in TIME_SLOTS" :key="slot.hour"
                                    @click="handleSlotClick(slot)"
                                    class="py-2.5 rounded-xl text-xs font-bold border-2 transition-all text-center flex flex-col items-center justify-center gap-0.5"
                                    :class="{
                                        'bg-primary border-black text-white shadow-sm': slotState(slot) === 'selected',
                                        'bg-gray-100 border-gray-100 text-gray-300 cursor-not-allowed': slotState(slot) === 'past',
                                        'bg-gray-100 border-gray-100 text-gray-400 line-through cursor-pointer': slotState(slot) === 'booked',
                                        'bg-red-50 border-red-200 text-due cursor-not-allowed': slotState(slot) === 'blocked',
                                        'bg-white border-gray-200 text-on-surface-variant hover:border-black/40 hover:bg-gray-100 active:scale-95 cursor-pointer': slotState(slot) === 'free',
                                    }">
                                    {{ slot.short }}
                                    <span v-if="slotPrices[slot.hour] !== undefined && slotState(slot) !== 'booked' && slotState(slot) !== 'blocked' && slotState(slot) !== 'past'"
                                        class="text-[9px] font-normal leading-none"
                                        :class="slotState(slot) === 'selected' ? 'text-white/70' : 'text-outline'">
                                        <template v-if="slotOffer(slot) !== null"><s class="opacity-60">{{ rupees(slotPrices[slot.hour]) }}</s> <b class="font-bold text-secondary">{{ rupees(slotOffer(slot)) }}</b></template><template v-else>{{ rupees(slotPrices[slot.hour]) }}</template>
                                    </span>
                                    <span v-else-if="slotRemainingCapacity(slot) !== null && slotState(slot) !== 'booked' && slotState(slot) !== 'past'"
                                        class="text-[9px] font-normal leading-none"
                                        :class="slotState(slot) === 'selected' ? 'text-white/70' : 'text-cyan-500'">
                                        {{ slotRemainingCapacity(slot) }} {{ t('left') }}
                                    </span>
                                </button>
                            </div>
                        </template>

                        <!-- Peak court: grouped sections -->
                        <template v-else>
                            <!-- Morning peak -->
                            <div v-if="morningPeakSlots.length">
                                <div class="flex items-center gap-1.5 mb-2 text-[11px] font-semibold text-ending">
                                    <Sun :size="12" />
                                    {{ t('Morning peak') }} · {{ court.morning_peak_start?.slice(0,5) }} – {{ court.morning_peak_end?.slice(0,5) }}
                                    <span v-if="activeSub && subCoversSlot(activeSub.slot_type, 'morning')" class="text-on-surface font-bold ml-1">{{ t('✓ Access granted') }}</span>
                                    <Lock v-else :size="11" class="ml-0.5" />
                                </div>
                                <div class="grid grid-cols-4 gap-2">
                                    <button v-for="slot in morningPeakSlots" :key="slot.hour"
                                        @click="handleSlotClick(slot)"
                                        class="py-3 rounded-xl text-xs font-bold border-2 transition-all text-center relative flex flex-col items-center justify-center gap-0.5"
                                        :class="{
                                            'bg-primary border-black text-white shadow-sm': slotState(slot) === 'selected',
                                            'bg-gray-100 border-gray-100 text-gray-300 cursor-not-allowed': slotState(slot) === 'past',
                                        'bg-gray-100 border-gray-100 text-gray-400 line-through cursor-pointer': slotState(slot) === 'booked',
                                            'bg-red-50 border-red-200 text-due cursor-not-allowed': slotState(slot) === 'blocked',
                                            'bg-amber-100 border-amber-200 text-ending cursor-pointer': slotState(slot) === 'peak_morning',
                                            'bg-white border-gray-200 text-on-surface-variant hover:border-black/40 hover:bg-gray-100 active:scale-95 cursor-pointer': slotState(slot) === 'free',
                                        }">
                                        {{ slot.short }}
                                        <span v-if="slotPrices[slot.hour] !== undefined && slotState(slot) !== 'booked' && slotState(slot) !== 'blocked' && slotState(slot) !== 'past'"
                                            class="text-[9px] font-normal leading-none"
                                            :class="slotState(slot) === 'selected' ? 'text-white/70' : 'text-outline'">
                                            <template v-if="slotOffer(slot) !== null"><s class="opacity-60">{{ rupees(slotPrices[slot.hour]) }}</s> <b class="font-bold text-secondary">{{ rupees(slotOffer(slot)) }}</b></template><template v-else>{{ rupees(slotPrices[slot.hour]) }}</template>
                                        </span>
                                        <Lock v-if="slotState(slot) === 'peak_morning'" :size="8" class="absolute top-1 right-1 opacity-60" />
                                    </button>
                                </div>
                            </div>

                            <!-- Evening peak -->
                            <div v-if="eveningPeakSlots.length">
                                <div class="flex items-center gap-1.5 mb-2 text-[11px] font-semibold text-indigo-600">
                                    <Moon :size="12" />
                                    {{ t('Evening peak') }} · {{ court.evening_peak_start?.slice(0,5) }} – {{ court.evening_peak_end?.slice(0,5) }}
                                    <span v-if="activeSub && subCoversSlot(activeSub.slot_type, 'evening')" class="text-on-surface font-bold ml-1">{{ t('✓ Access granted') }}</span>
                                    <Lock v-else :size="11" class="ml-0.5" />
                                </div>
                                <div class="grid grid-cols-4 gap-2">
                                    <button v-for="slot in eveningPeakSlots" :key="slot.hour"
                                        @click="handleSlotClick(slot)"
                                        class="py-3 rounded-xl text-xs font-bold border-2 transition-all text-center relative flex flex-col items-center justify-center gap-0.5"
                                        :class="{
                                            'bg-primary border-black text-white shadow-sm': slotState(slot) === 'selected',
                                            'bg-gray-100 border-gray-100 text-gray-300 cursor-not-allowed': slotState(slot) === 'past',
                                        'bg-gray-100 border-gray-100 text-gray-400 line-through cursor-pointer': slotState(slot) === 'booked',
                                            'bg-red-50 border-red-200 text-due cursor-not-allowed': slotState(slot) === 'blocked',
                                            'bg-indigo-100 border-indigo-200 text-indigo-700 cursor-pointer': slotState(slot) === 'peak_evening',
                                            'bg-white border-gray-200 text-on-surface-variant hover:border-black/40 hover:bg-gray-100 active:scale-95 cursor-pointer': slotState(slot) === 'free',
                                        }">
                                        {{ slot.short }}
                                        <span v-if="slotPrices[slot.hour] !== undefined && slotState(slot) !== 'booked' && slotState(slot) !== 'blocked' && slotState(slot) !== 'past'"
                                            class="text-[9px] font-normal leading-none"
                                            :class="slotState(slot) === 'selected' ? 'text-white/70' : 'text-outline'">
                                            <template v-if="slotOffer(slot) !== null"><s class="opacity-60">{{ rupees(slotPrices[slot.hour]) }}</s> <b class="font-bold text-secondary">{{ rupees(slotOffer(slot)) }}</b></template><template v-else>{{ rupees(slotPrices[slot.hour]) }}</template>
                                        </span>
                                        <Lock v-if="slotState(slot) === 'peak_evening'" :size="8" class="absolute top-1 right-1 opacity-60" />
                                    </button>
                                </div>
                            </div>

                            <!-- Off-peak (open to all) -->
                            <div v-if="offPeakSlots.length">
                                <p class="text-[11px] font-semibold text-outline mb-2">{{ t('Off-peak · open to all') }}</p>
                                <div class="grid grid-cols-4 gap-2">
                                    <button v-for="slot in offPeakSlots" :key="slot.hour"
                                        @click="handleSlotClick(slot)"
                                        class="py-3 rounded-xl text-xs font-bold border-2 transition-all text-center flex flex-col items-center justify-center gap-0.5"
                                        :class="{
                                            'bg-primary border-black text-white shadow-sm': slotState(slot) === 'selected',
                                            'bg-gray-100 border-gray-100 text-gray-300 cursor-not-allowed': slotState(slot) === 'past',
                                        'bg-gray-100 border-gray-100 text-gray-400 line-through cursor-pointer': slotState(slot) === 'booked',
                                            'bg-white border-gray-200 text-on-surface-variant hover:border-black/40 hover:bg-gray-100 active:scale-95 cursor-pointer': slotState(slot) === 'free',
                                        }">
                                        {{ slot.short }}
                                        <span v-if="slotPrices[slot.hour] !== undefined && slotState(slot) !== 'booked' && slotState(slot) !== 'past'"
                                            class="text-[9px] font-normal leading-none"
                                            :class="slotState(slot) === 'selected' ? 'text-white/70' : 'text-outline'">
                                            <template v-if="slotOffer(slot) !== null"><s class="opacity-60">{{ rupees(slotPrices[slot.hour]) }}</s> <b class="font-bold text-secondary">{{ rupees(slotOffer(slot)) }}</b></template><template v-else>{{ rupees(slotPrices[slot.hour]) }}</template>
                                        </span>
                                    </button>
                                </div>
                            </div>
                        </template>
                        </div>
                    </div>

                    <!-- Booking Summary -->
                    <div v-if="selectedSlots.length && selectedDate"
                        class="bg-gray-100 border border-black/20 rounded-2xl p-4">
                        <div class="flex items-center gap-2 mb-3">
                            <CheckCircle2 :size="16" class="text-on-surface" />
                            <span class="text-sm font-bold text-on-surface">{{ t('Booking Summary') }}</span>
                        </div>
                        <div class="space-y-1.5 text-sm">
                            <div v-if="selectedSpace" class="flex justify-between">
                                <span class="text-on-surface-variant">{{ t('Space') }}</span>
                                <span class="font-semibold text-on-surface">{{ selectedSpace.name }}</span>
                            </div>
                            <div class="flex justify-between">
                                <span class="text-on-surface-variant">{{ t('Date') }}</span>
                                <span class="font-semibold text-on-surface">
                                    {{ new Date(selectedDate + 'T00:00:00').toLocaleDateString('en-IN', { dateStyle: 'medium' }) }}
                                </span>
                            </div>
                            <div class="flex justify-between items-start">
                                <span class="text-on-surface-variant">{{ t('Slots') }}</span>
                                <div class="flex flex-wrap gap-1 justify-end max-w-[60%]">
                                    <span v-for="s in selectedSlots" :key="s.hour"
                                        class="bg-gray-100 text-on-surface text-xs font-semibold px-2 py-0.5 rounded-full">
                                        {{ s.short }}
                                    </span>
                                </div>
                            </div>
                            <div class="flex justify-between">
                                <span class="text-on-surface-variant">{{ t('Duration') }}</span>
                                <span class="font-semibold text-on-surface">{{ selectedSlots.length }} hour{{ selectedSlots.length > 1 ? 's' : '' }}</span>
                            </div>
                            <div v-if="selectedSlots.length > 1" class="flex justify-between text-xs text-outline">
                                <span>{{ rupees(price) }} × {{ selectedSlots.length }} {{ t('slots') }}</span>
                                <span>{{ rupees(totalPrice) }}</span>
                            </div>
                        </div>
                        <div class="flex justify-between items-center pt-3 mt-3 border-t border-black/20">
                            <span class="font-bold text-on-surface-variant">{{ t('Total payable') }}</span>
                            <span class="font-score text-2xl font-bold tabular-nums text-on-surface">{{ rupees(totalPrice) }}</span>
                        </div>
                        <!-- Squad split (same as the app): an estimate per player; one person still pays. -->
                        <div class="flex items-center justify-between pt-3 mt-3 border-t border-black/10">
                            <span class="text-on-surface-variant">{{ t('Players') }}</span>
                            <div class="flex items-center gap-2">
                                <button type="button" class="h-8 w-8 rounded-full border border-outline-variant font-bold disabled:opacity-30"
                                    :disabled="squad <= 1" :aria-label="t('One player fewer')" @click="squad--">−</button>
                                <span class="w-5 text-center font-score text-lg font-bold">{{ squad }}</span>
                                <button type="button" class="h-8 w-8 rounded-full border border-primary font-bold text-primary disabled:opacity-30"
                                    :disabled="squad >= 30" :aria-label="t('One player more')" @click="squad++">+</button>
                                <span class="ml-1 font-score text-lg font-bold text-primary tabular-nums">{{ rupees(perHead) }} {{ t('each') }}</span>
                            </div>
                        </div>
                    </div>

                    <!-- REVIEWS SECTION -->
                    <div class="mt-6">
                        <div class="flex items-center justify-between mb-3">
                            <h3 class="section-title">{{ t('Reviews') }}</h3>
                            <div v-if="reviewCount > 0" class="flex items-center gap-1.5">
                                <Star :size="14" class="fill-amber-400 text-ending" />
                                <span class="font-bold text-on-surface text-sm">{{ avgRating }}</span>
                                <span class="text-xs text-outline">({{ reviewCount }})</span>
                            </div>
                        </div>

                        <!-- Write a Review button -->
                        <div v-if="auth.isLoggedIn && userPastBooking && !alreadyReviewed && !showReviewForm"
                            class="mb-4">
                            <button @click="showReviewForm = true"
                                class="w-full flex items-center justify-center gap-2 py-3 rounded-2xl border-2 border-dashed border-black/30 text-on-surface text-sm font-bold active:scale-[0.98] transition-transform hover:bg-gray-50">
                                <Star :size="15" class="fill-amber-400 text-ending" />
                                {{ t('Write a Review') }}
                            </button>
                        </div>

                        <!-- Already reviewed badge -->
                        <div v-if="alreadyReviewed" class="mb-4 flex items-center gap-2 text-xs font-bold text-free bg-emerald-50 px-4 py-2.5 rounded-xl">
                            <CheckCircle2 :size="14" />
                            {{ t('You\'ve reviewed this court') }}
                        </div>

                        <!-- Review Form -->
                        <div v-if="showReviewForm"
                            class="mb-4 bg-gray-50 rounded-2xl p-4 ring-1 border border-gray-200">
                            <p class="text-sm font-black text-on-surface mb-3">{{ t('Your Rating') }}</p>

                            <!-- Star selector -->
                            <div class="flex gap-2 mb-4">
                                <button v-for="n in 5" :key="n"
                                    @click="reviewRating = n"
                                    @mouseenter="hoverRating = n"
                                    @mouseleave="hoverRating = 0"
                                    class="active:scale-110 transition-transform">
                                    <Star :size="32"
                                        :class="n <= (hoverRating || reviewRating) ? 'fill-amber-400 text-ending' : 'fill-slate-200 text-slate-200'" />
                                </button>
                            </div>

                            <!-- Comment -->
                            <textarea v-model="reviewComment"
                                :placeholder="t('Share your experience (optional)…')"
                                rows="3"
                                class="w-full text-sm rounded-xl bg-white border border-gray-200 px-4 py-3 resize-none focus:ring-2 focus:border border-gray-200 focus:border-black/40 outline-none placeholder:text-gray-300 mb-3">
                            </textarea>

                            <div class="flex gap-2">
                                <button @click="showReviewForm = false; reviewRating = 0; reviewComment = ''"
                                    class="flex-1 py-2.5 rounded-xl border border-gray-200 text-sm font-bold text-on-surface-variant active:scale-95 transition-transform">
                                    {{ t('Cancel') }}
                                </button>
                                <button @click="submitReview"
                                    :disabled="!reviewRating || reviewSubmitting"
                                    class="flex-1 py-2.5 rounded-xl bg-primary text-white text-sm font-bold disabled:opacity-40 active:scale-95 transition-transform flex items-center justify-center gap-1.5">
                                    <span v-if="reviewSubmitting">{{ t('Submitting…') }}</span>
                                    <span v-else>{{ t('Submit Review') }}</span>
                                </button>
                            </div>
                        </div>

                        <div v-if="reviews.length === 0" class="text-center py-8">
                            <Star :size="32" class="text-slate-200 mx-auto mb-2" />
                            <p class="text-sm text-outline">{{ t('No reviews yet. Be the first!') }}</p>
                        </div>

                        <div v-else class="space-y-3">
                            <div v-for="review in reviews" :key="review.id"
                                class="bg-white rounded-2xl p-4 border border-gray-100">
                                <div class="flex items-start justify-between gap-2 mb-2">
                                    <div class="flex items-center gap-2">
                                        <div class="w-8 h-8 rounded-full bg-gray-100 flex items-center justify-center shrink-0">
                                            <span class="text-xs font-bold text-on-surface">
                                                {{ (review.user_name || 'U').charAt(0).toUpperCase() }}
                                            </span>
                                        </div>
                                        <div>
                                            <span class="text-sm font-semibold text-on-surface">{{ review.user_name || t('Player') }}</span>
                                            <p class="text-[10px] text-outline">{{ review.created_at ? new Date(review.created_at).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }) : '' }}</p>
                                        </div>
                                    </div>
                                    <div class="flex gap-0.5">
                                        <Star v-for="n in 5" :key="n" :size="12"
                                            :class="n <= review.rating ? 'fill-amber-400 text-ending' : 'fill-slate-200 text-slate-200'" />
                                    </div>
                                </div>
                                <p v-if="review.comment" class="text-sm text-on-surface-variant leading-relaxed">{{ review.comment }}</p>
                                <!-- Owner reply -->
                                <div v-if="review.owner_reply" class="mt-2.5 bg-white rounded-xl px-3 py-2.5 border-l-2 border-black/40">
                                    <p class="text-[10px] font-bold text-on-surface mb-1">{{ t('Owner\'s Response') }}</p>
                                    <p class="text-xs text-on-surface-variant leading-relaxed">{{ review.owner_reply }}</p>
                                </div>
                            </div>
                        </div>
                    </div>
                </div>

                <!-- MEMBERSHIP TAB -->
                <div v-else-if="activeTab === 'membership'">

                    <!-- Active subscription banner -->
                    <div v-if="activeSub"
                        class="bg-gray-100 border border-black/20 rounded-2xl p-4 mb-5 flex items-start gap-3">
                        <div class="w-9 h-9 bg-primary rounded-xl flex items-center justify-center shrink-0">
                            <Crown :size="17" class="text-white" />
                        </div>
                        <div class="flex-1 min-w-0">
                            <p class="font-bold text-on-surface text-sm">{{ t('Active Membership') }}</p>
                            <p class="text-xs text-on-surface mt-0.5">
                                <span class="font-semibold capitalize">{{ activeSub.slot_type?.replace('_', ' ') }}</span> {{ t('access') }}
                                · {{ t('expires') }} {{ new Date(activeSub.end_date).toLocaleDateString('en-IN', { dateStyle: 'medium' }) }}
                            </p>
                        </div>
                        <span class="text-[10px] font-bold bg-primary text-white px-2 py-1 rounded-full capitalize">{{ t('Active') }}</span>
                    </div>

                    <!-- Prompt when coming from locked slot -->
                    <div v-if="lockedSlotPeak && !activeSub"
                        class="bg-amber-50 border border-amber-200 rounded-2xl p-4 mb-5 flex items-start gap-3">
                        <Lock :size="18" class="text-ending shrink-0 mt-0.5" />
                        <div>
                            <p class="font-bold text-amber-800 text-sm">{{ t('Subscription needed') }}</p>
                            <p class="text-xs text-ending mt-0.5">
                                {{ lockedSlotPeak === 'morning' ? t('Morning peak slots need a membership.') : t('Evening peak slots need a membership.') }}
                                {{ t('Choose a plan below to unlock access.') }}
                            </p>
                        </div>
                    </div>

                    <div v-if="filteredPlans.length === 0" class="flex flex-col items-center py-12 text-center">
                        <Info :size="40" class="text-gray-300 mb-3" />
                        <p class="font-bold text-on-surface-variant">{{ t('No plans yet') }}</p>
                        <p class="text-sm text-outline mt-1">
                            {{ selectedSpace ? selectedSpace.name + ' has no membership plans.' : t('This court hasn\'t set up membership plans yet.') }}
                        </p>
                    </div>

                    <div v-else class="space-y-4">
                        <div v-for="(plan, i) in filteredPlans" :key="plan.id"
                            class="bg-white rounded-2xl p-5 border-2 relative overflow-hidden transition-all"
                            :class="[
                                recommendedPlanIds.includes(plan.id) && !activeSub ? 'border-amber-400 ring-2 ring-amber-200' :
                                (i === 0 ? 'border-black' : 'border-gray-200')
                            ]">
                            <!-- Tags -->
                            <div class="absolute top-0 right-0 flex gap-1 flex-col items-end">
                                <div v-if="i === 0" class="bg-primary text-white text-[10px] font-extrabold px-3 py-1 rounded-bl-xl tracking-wider">
                                    {{ t('POPULAR') }}
                                </div>
                                <div v-if="recommendedPlanIds.includes(plan.id) && !activeSub"
                                    class="bg-amber-500 text-white text-[10px] font-extrabold px-3 py-1 rounded-bl-xl tracking-wider mr-0 mt-0">
                                    {{ t('RECOMMENDED') }}
                                </div>
                            </div>

                            <div class="flex items-start justify-between mb-3 pr-2">
                                <div>
                                    <h3 class="font-extrabold text-on-surface">{{ plan.name }}</h3>
                                    <p v-if="plan.description" class="text-sm text-on-surface-variant mt-0.5">{{ plan.description }}</p>
                                    <!-- Slot type badge -->
                                    <span v-if="plan.slot_type"
                                        class="inline-flex items-center gap-1 mt-2 text-[11px] font-bold px-2 py-0.5 rounded-full"
                                        :class="(slotMeta[plan.slot_type] || slotMeta.unlimited).cls">
                                        <component :is="(slotMeta[plan.slot_type] || slotMeta.unlimited).icon" :size="11" />
                                        {{ (slotMeta[plan.slot_type] || slotMeta.unlimited).label }}
                                    </span>
                                </div>
                                <div class="text-right shrink-0">
                                    <p class="text-2xl font-extrabold text-on-surface">{{ rupees(plan.price) }}</p>
                                    <p class="text-xs text-outline">{{ plan.duration_days }} {{ t('days') }}</p>
                                </div>
                            </div>

                            <button
                                @click="!auth.isLoggedIn ? router.push('/login') : subscribePlan(plan)"
                                :disabled="subscribeLoading === plan.id || (activeSub && subCoversSlot(activeSub.slot_type, plan.slot_type || 'unlimited'))"
                                class="w-full font-bold py-3 rounded-xl text-sm active:scale-95 transition-all flex items-center justify-center gap-2"
                                :class="activeSub && subCoversSlot(activeSub.slot_type, plan.slot_type || 'unlimited')
                                    ? 'bg-gray-100 text-outline cursor-not-allowed'
                                    : 'bg-primary text-white'">
                                <span v-if="subscribeLoading === plan.id" class="w-4 h-4 border-2 border-white/30 border-t-white rounded-full animate-spin"></span>
                                <template v-else>
                                    <CheckCircle2 v-if="activeSub && subCoversSlot(activeSub.slot_type, plan.slot_type || 'unlimited')" :size="15" />
                                    <Crown v-else :size="15" />
                                    {{ activeSub && subCoversSlot(activeSub.slot_type, plan.slot_type || 'unlimited') ? t('Already subscribed') : t('Subscribe Now') }}
                                </template>
                            </button>
                        </div>
                    </div>
                </div>

                <!-- PLAYERS TAB -->
                <div v-else-if="activeTab === 'players'" class="py-4">
                    <p v-if="spaces.length && selectedSpace" class="text-[11px] text-on-surface-variant text-center mb-4 px-2">
                        {{ t('Match board for') }} <strong>{{ selectedSpace.name }}</strong> {{ t('— change space above anytime.') }}
                    </p>
                    <div class="text-center py-6 px-4">
                        <div class="w-16 h-16 bg-gray-100 rounded-2xl flex items-center justify-center mx-auto mb-3">
                            <Users :size="28" class="text-on-surface" />
                        </div>
                        <p class="font-extrabold text-on-surface text-base">{{ t('Find Players') }}</p>
                        <p class="text-sm text-outline mt-1 mb-5">{{ t('See who\'s looking for game partners at this venue') }}</p>
                        <button @click="auth.isLoggedIn ? matchSheet = true : router.push('/login')"
                            class="bg-primary text-white font-bold px-8 py-3 rounded-2xl text-sm flex items-center gap-2 mx-auto">
                            <Users :size="14" />
                            {{ t('Open Match Board') }}
                        </button>
                    </div>
                </div>
            </div>

            <!-- Sticky Bottom Button -->
            <div class="fixed left-1/2 z-40 w-full max-w-[430px] -translate-x-1/2 border-t border-gray-200 bg-white px-6 pt-4 pb-3 bottom-[calc(4.5rem+env(safe-area-inset-bottom,0px))]">

                <!-- Booking tab button -->
                <template v-if="activeTab === 'booking'">
                    <!-- Recurring toggle (shown when slots selected) -->
                    <div v-if="selectedSlots.length && selectedDate" class="mb-3">
                        <button @click="isRecurring = !isRecurring"
                            class="flex items-center gap-2 text-xs font-bold px-3 py-1.5 rounded-xl transition-colors"
                            :class="isRecurring ? 'bg-primary text-white' : 'bg-gray-100 text-on-surface-variant'">
                            <RefreshCw :size="12" />
                            {{ t('Make it Recurring') }}
                        </button>
                        <!-- Recurring config -->
                        <div v-if="isRecurring" class="mt-2 bg-white rounded-xl p-3 space-y-2">
                            <p class="text-[11px] font-bold text-on-surface-variant">{{ t('Repeat on') }}</p>
                            <div class="flex gap-1.5 flex-wrap">
                                <button v-for="(day, i) in ['Su','Mo','Tu','We','Th','Fr','Sa']" :key="i"
                                    @click="recurringDays.includes(i) ? recurringDays.splice(recurringDays.indexOf(i),1) : recurringDays.push(i)"
                                    class="w-8 h-8 rounded-full text-[11px] font-bold transition-colors"
                                    :class="recurringDays.includes(i) ? 'bg-primary text-white' : 'bg-white text-on-surface-variant ring-1 ring-slate-200'">
                                    {{ day }}
                                </button>
                            </div>
                            <div>
                                <p class="text-[11px] font-bold text-on-surface-variant mb-1">{{ t('Repeat until') }}</p>
                                <input type="date" v-model="recurringEndDate"
                                    :min="selectedDate"
                                    class="w-full text-xs border border-gray-200 rounded-xl px-3 py-2 focus:outline-none focus:ring-2 focus:border border-gray-200 bg-white" />
                            </div>
                        </div>
                    </div>

                    <template v-if="!isRecurring">
                        <div class="flex items-center justify-between gap-4">
                            <div v-if="selectedSlots.length && selectedDate" class="min-w-0">
                                <p class="text-on-surface font-bold text-[18px]">{{ rupees(totalPrice) }}</p>
                                <p class="text-on-surface-variant text-[13px]">{{ selectedSlots.length }} {{ selectedSlots.length > 1 ? t('slots selected') : t('slot selected') }}<template v-if="squad > 1"> · {{ rupees(perHead) }} {{ t('each') }}</template></p>
                            </div>
                            <div v-else class="min-w-0">
                                <p class="text-on-surface font-bold text-[18px]">{{ rupees(price) }}</p>
                                <p class="text-on-surface-variant text-[13px] underline decoration-gray-300 underline-offset-2">{{ t('per hour') }}</p>
                            </div>
                            <button
                                @click="confirmBooking"
                                :disabled="!selectedSlots.length || !selectedDate || bookingLoading"
                                class="shrink-0 bg-amber-brand text-primary font-extrabold text-[16px] px-7 py-4 rounded-full flex items-center justify-center gap-2 shadow-float active:scale-95 disabled:opacity-50 disabled:scale-100 min-w-[140px]">
                                <span v-if="bookingLoading" class="w-5 h-5 border-2 border-primary/30 border-t-primary rounded-full animate-spin"></span>
                                <span v-else-if="selectedSlots.length && selectedDate">{{ t('Continue to pay') }}</span>
                                <span v-else-if="!selectedDate">{{ t('Pick date') }}</span>
                                <span v-else>{{ t('Pick time') }}</span>
                            </button>
                        </div>
                    </template>
                    <button v-else
                        @click="confirmRecurring"
                        :disabled="!recurringDays.length || !recurringEndDate || recurringLoading"
                        class="w-full bg-amber-brand text-primary font-extrabold py-4 rounded-full flex items-center justify-center gap-2 shadow-float active:scale-95 disabled:opacity-50 disabled:scale-100">
                        <span v-if="recurringLoading" class="w-5 h-5 border-2 border-primary/30 border-t-primary rounded-full animate-spin"></span>
                        <RefreshCw v-else :size="16" />
                        <span>{{ t('Review and pay for weekly slots') }}</span>
                    </button>
                </template>

                <!-- Membership tab: Go back to booking when subscribed -->
                <button v-else-if="activeSub"
                    @click="activeTab = 'booking'"
                    class="w-full bg-primary text-white font-bold py-4 rounded-2xl flex items-center justify-center gap-2">
                    <Crown :size="17" />
                    {{ t('Book a Slot (Member Access)') }}
                </button>
            </div>
            </template>

            <div v-else class="px-4 py-10 pb-8 text-center bg-white border-b border-gray-100">
                <LayoutGrid :size="34" class="text-gray-300 mx-auto mb-3" />
                <p class="text-sm font-semibold text-on-surface">{{ t('Choose a space to continue') }}</p>
                <p class="text-xs text-on-surface-variant mt-2 max-w-[280px] mx-auto leading-relaxed">
                    {{ t('Book a Slot, Memberships, and Players unlock after you pick a court in') }} <strong>{{ t('Select Space') }}</strong> {{ t('above.') }}
                </p>
            </div>
        </template>
    </div>

    <!-- Add Players Bottom Sheet ──────────────────────────────────────────── -->
    <Transition
        enter-active-class="transition duration-300 ease-out"
        enter-from-class="opacity-0"
        enter-to-class="opacity-100"
        leave-active-class="transition duration-200 ease-in"
        leave-from-class="opacity-100"
        leave-to-class="opacity-0">
        <div v-if="addPlayers.show" class="fixed inset-0 bg-black/50 z-50 flex items-end" @click.self="submitPlayers">
            <div class="bg-white w-full rounded-t-3xl px-5 pt-5 pb-10 max-h-[90vh] flex flex-col" style="max-height:90dvh">

                <!-- Header -->
                <div class="flex items-center justify-between mb-1 shrink-0">
                    <div>
                        <p class="font-score text-[10px] font-bold text-on-surface uppercase tracking-[0.08em] mb-0.5">{{ t('Booking Confirmed!') }}</p>
                        <h3 class="font-bold text-on-surface text-base">{{ t('Invite Players') }}</h3>
                    </div>
                    <button @click="submitPlayers" class="w-8 h-8 rounded-full bg-gray-100 flex items-center justify-center">
                        <X :size="16" class="text-on-surface-variant" />
                    </button>
                </div>
                <!-- Slot info -->
                <p v-if="addPlayers.slotLabel" class="text-xs text-outline mb-4 shrink-0">{{ court?.name }} · {{ addPlayers.slotLabel }}</p>
                <div v-else class="mb-4"></div>

                <!-- Scrollable body -->
                <div class="flex-1 overflow-y-auto scrollbar-hide space-y-5 min-h-0">

                    <!-- ① Regular players -->
                    <div class="shrink-0">
                        <p class="font-score text-[13px] font-bold text-on-surface-variant uppercase tracking-[0.08em] mb-2">{{ t('Regular Players') }}</p>
                        <!-- Loading -->
                        <div v-if="addPlayers.regularsLoading" class="flex gap-3">
                            <div v-for="i in 4" :key="i" class="flex flex-col items-center gap-1.5 animate-pulse">
                                <div class="w-12 h-12 rounded-full bg-gray-100"></div>
                                <div class="w-10 h-2.5 rounded bg-gray-100"></div>
                            </div>
                        </div>
                        <!-- Players -->
                        <div v-else-if="addPlayers.regulars.length" class="flex gap-3 flex-wrap">
                            <button v-for="p in addPlayers.regulars" :key="p.id"
                                @click="toggleRegular(p)"
                                class="flex flex-col items-center gap-1 active:scale-90 transition-transform">
                                <div class="relative w-12 h-12 rounded-full flex items-center justify-center text-sm font-bold border-2 transition-all"
                                    :class="isSelected(p.id)
                                        ? 'bg-primary text-white border-black'
                                        : 'bg-gray-100 text-on-surface border-transparent'">
                                    <img v-if="p.avatar_url" :src="p.avatar_url" class="w-full h-full rounded-full object-cover" />
                                    <span v-else>{{ p.name?.[0]?.toUpperCase() }}</span>
                                    <div v-if="isSelected(p.id)"
                                        class="absolute -top-1 -right-1 w-4 h-4 bg-primary rounded-full border-2 border-white flex items-center justify-center">
                                        <CheckCircle2 :size="10" class="text-white" />
                                    </div>
                                </div>
                                <span class="text-[10px] font-semibold text-on-surface-variant max-w-[48px] truncate">{{ p.name?.split(' ')[0] }}</span>
                            </button>
                        </div>
                        <p v-else class="text-xs text-outline italic">{{ t('No regulars found for this court yet') }}</p>
                    </div>

                    <!-- ② Phone search -->
                    <div class="shrink-0">
                        <p class="font-score text-[13px] font-bold text-on-surface-variant uppercase tracking-[0.08em] mb-2">{{ t('Search by Phone') }}</p>
                        <div class="flex gap-2">
                            <div class="flex-1 relative">
                                <input v-model="addPlayers.phone" @keyup.enter="searchPlayer"
                                    type="tel" :placeholder="t('Enter phone number')"
                                    class="input-field pr-10 w-full" maxlength="15" />
                                <Loader2 v-if="addPlayers.searching" :size="16"
                                    class="absolute right-3 top-1/2 -translate-y-1/2 text-outline animate-spin" />
                            </div>
                            <button @click="searchPlayer"
                                class="w-11 h-11 rounded-xl bg-primary flex items-center justify-center shrink-0 active:scale-95 transition-transform">
                                <Search :size="18" class="text-white" />
                            </button>
                        </div>
                        <!-- Result -->
                        <div v-if="addPlayers.searchResult"
                            class="mt-2 p-3 rounded-xl bg-white border border-gray-100 flex items-center gap-3">
                            <div class="w-9 h-9 rounded-full bg-gray-100 flex items-center justify-center shrink-0 text-sm font-bold text-on-surface">
                                {{ addPlayers.searchResult.name?.[0]?.toUpperCase() }}
                            </div>
                            <div class="flex-1 min-w-0">
                                <p class="font-semibold text-on-surface text-sm truncate">{{ addPlayers.searchResult.name }}</p>
                                <p class="text-xs text-outline">{{ addPlayers.searchResult.phone }}</p>
                            </div>
                            <button @click="addPlayerToList(addPlayers.searchResult)"
                                class="flex items-center gap-1 text-xs font-bold px-3 py-1.5 rounded-lg bg-primary text-white active:scale-95 transition-transform">
                                <UserPlus :size="13" /> {{ t('Add') }}
                            </button>
                        </div>
                        <p v-else-if="addPlayers.notFound" class="text-xs text-outline mt-2">{{ t('No registered player found with that number') }}</p>
                    </div>

                    <!-- ③ Selected list -->
                    <div v-if="addPlayers.selected.length" class="shrink-0">
                        <p class="font-score text-[13px] font-bold text-on-surface-variant uppercase tracking-[0.08em] mb-2">
                            {{ t('Invited') }} ({{ addPlayers.selected.length }})
                        </p>
                        <div class="space-y-2">
                            <div v-for="p in addPlayers.selected" :key="p.id"
                                class="flex items-center gap-3 p-2.5 rounded-xl bg-gray-50 border border-black/10">
                                <div class="w-8 h-8 rounded-full bg-black/15 flex items-center justify-center shrink-0 text-xs font-bold text-on-surface">
                                    <img v-if="p.avatar_url" :src="p.avatar_url" class="w-full h-full rounded-full object-cover" />
                                    <span v-else>{{ p.name?.[0]?.toUpperCase() }}</span>
                                </div>
                                <span class="flex-1 text-sm font-semibold text-on-surface-variant truncate">{{ p.name }}</span>
                                <button @click="removePlayer(p.id)"
                                    class="w-6 h-6 rounded-full bg-red-50 flex items-center justify-center active:scale-90 transition-transform">
                                    <X :size="11" class="text-due" />
                                </button>
                            </div>
                        </div>
                    </div>

                </div><!-- end scroll -->

                <!-- Actions -->
                <div class="flex gap-2 mt-4 shrink-0">
                    <!-- WhatsApp share -->
                    <button @click="shareWhatsApp"
                        class="flex items-center justify-center gap-1.5 px-4 py-3 rounded-xl bg-[#25D366]/10 text-[#25D366] font-bold text-sm active:scale-95 transition-transform shrink-0">
                        <svg class="w-4 h-4 fill-current" viewBox="0 0 24 24"><path d="M17.472 14.382c-.297-.149-1.758-.867-2.03-.967-.273-.099-.471-.148-.67.15-.197.297-.767.966-.94 1.164-.173.199-.347.223-.644.075-.297-.15-1.255-.463-2.39-1.475-.883-.788-1.48-1.761-1.653-2.059-.173-.297-.018-.458.13-.606.134-.133.298-.347.446-.52.149-.174.198-.298.298-.497.099-.198.05-.371-.025-.52-.075-.149-.669-1.612-.916-2.207-.242-.579-.487-.5-.669-.51-.173-.008-.371-.01-.57-.01-.198 0-.52.074-.792.372-.272.297-1.04 1.016-1.04 2.479 0 1.462 1.065 2.875 1.213 3.074.149.198 2.096 3.2 5.077 4.487.709.306 1.262.489 1.694.625.712.227 1.36.195 1.871.118.571-.085 1.758-.719 2.006-1.413.248-.694.248-1.289.173-1.413-.074-.124-.272-.198-.57-.347m-5.421 7.403h-.004a9.87 9.87 0 01-5.031-1.378l-.361-.214-3.741.982.998-3.648-.235-.374a9.86 9.86 0 01-1.51-5.26c.001-5.45 4.436-9.884 9.888-9.884 2.64 0 5.122 1.03 6.988 2.898a9.825 9.825 0 012.893 6.994c-.003 5.45-4.437 9.884-9.885 9.884m8.413-18.297A11.815 11.815 0 0012.05 0C5.495 0 .16 5.335.157 11.892c0 2.096.547 4.142 1.588 5.945L.057 24l6.305-1.654a11.882 11.882 0 005.683 1.448h.005c6.554 0 11.89-5.335 11.893-11.893a11.821 11.821 0 00-3.48-8.413Z"/></svg>
                        {{ t('Share') }}
                    </button>
                    <button @click="submitPlayers" :disabled="addPlayers.submitting"
                        class="btn-primary flex-1 flex items-center justify-center gap-2 text-sm">
                        <Loader2 v-if="addPlayers.submitting" :size="15" class="animate-spin" />
                        <template v-else>
                            <UserPlus :size="15" />
                            {{ addPlayers.selected.length ? `${t('Tell players:')} ${addPlayers.selected.length}` : t('Skip') }}
                        </template>
                    </button>
                </div>

            </div>
        </div>
    </Transition>

    <MatchSheet v-if="court" v-model="matchSheet" :court="court" />

    <!-- Photo Lightbox ──────────────────────────────────────────────────────── -->
    <Transition
        enter-active-class="transition duration-200 ease-out"
        enter-from-class="opacity-0"
        enter-to-class="opacity-100"
        leave-active-class="transition duration-150 ease-in"
        leave-from-class="opacity-100"
        leave-to-class="opacity-0">
        <div v-if="lightbox.show"
            class="fixed inset-0 z-[100] bg-primary flex flex-col"
            @click.self="lightbox.show = false">
            <!-- Top bar -->
            <div class="flex items-center justify-between px-4 pt-[max(1rem,env(safe-area-inset-top,0px))] pb-3 shrink-0">
                <span class="text-white/60 text-sm font-medium">
                    {{ lightbox.idx + 1 }} / {{ lightboxImages.length }}
                </span>
                <button @click="lightbox.show = false"
                    class="w-9 h-9 rounded-full bg-white/10 flex items-center justify-center">
                    <X :size="18" class="text-white" />
                </button>
            </div>
            <!-- Image -->
            <div class="flex-1 flex items-center justify-center px-2 min-h-0">
                <img :src="lightboxImages[lightbox.idx]?.url"
                    class="max-w-full max-h-full object-contain rounded-lg"
                    :alt="court?.name" />
            </div>
            <!-- Prev / Next -->
            <div class="flex items-center justify-between px-4 py-6 pb-[max(1.5rem,env(safe-area-inset-bottom,0px))] shrink-0">
                <button @click="lightboxPrev"
                    class="w-11 h-11 rounded-full bg-white/10 flex items-center justify-center active:bg-white/20 transition-colors"
                    :class="lightboxImages.length <= 1 ? 'invisible' : ''">
                    <ChevronLeft :size="22" class="text-white" />
                </button>
                <!-- Dots -->
                <div class="flex gap-1.5">
                    <div v-for="(_, i) in lightboxImages" :key="i"
                        class="w-1.5 h-1.5 rounded-full transition-colors"
                        :class="i === lightbox.idx ? 'bg-white' : 'bg-white/30'" />
                </div>
                <button @click="lightboxNext"
                    class="w-11 h-11 rounded-full bg-white/10 flex items-center justify-center active:bg-white/20 transition-colors"
                    :class="lightboxImages.length <= 1 ? 'invisible' : ''">
                    <ChevronRight :size="22" class="text-white" />
                </button>
            </div>
        </div>
    </Transition>

    <!-- Slot taken — find other venues at this time ───────────────────────── -->
    <FullSlotSheet v-if="fullSlot && court" :place-id="court.id" :date="selectedDate" :hour="fullSlot.hour"
        :space-id="selectedSpace?.id ?? null" :space-name="selectedSpace?.name || ''" :many-spaces="spaces.length > 1"
        :next-free="fullSlot.next ? fullSlot.next.short.replace(/(AM|PM)$/, ' $1') : ''"
        @pick-next="handleSlotClick(fullSlot.next)" @close="fullSlot = null" />

    <Transition
        enter-active-class="transition duration-300 ease-out"
        enter-from-class="opacity-0"
        enter-to-class="opacity-100"
        leave-active-class="transition duration-150 ease-in"
        leave-from-class="opacity-100"
        leave-to-class="opacity-0">
        <div v-if="slotConflictPrompt.show" class="fixed inset-0 bg-black/50 z-[60] flex items-end" @click.self="slotConflictPrompt.show = false">
            <div class="bg-white w-full rounded-t-3xl px-5 pt-5 pb-10">
                <div class="flex items-center justify-between mb-3">
                    <div class="w-10 h-10 bg-black/15 rounded-full flex items-center justify-center">
                        <MapPin :size="20" class="text-on-surface" />
                    </div>
                    <button @click="slotConflictPrompt.show = false" class="w-8 h-8 rounded-full bg-gray-100 flex items-center justify-center">
                        <X :size="16" class="text-on-surface-variant" />
                    </button>
                </div>
                <h3 class="font-black text-on-surface text-lg mb-1">{{ t('Slot just taken') }}</h3>
                <p class="text-sm text-on-surface-variant mb-5">{{ t('See other venues near this one that still have space for the same time.') }}</p>
                <div class="flex gap-3">
                    <button @click="slotConflictPrompt.show = false" class="flex-1 py-3.5 rounded-2xl bg-gray-100 text-on-surface-variant font-bold text-sm active:scale-95 transition-transform">
                        {{ t('Dismiss') }}
                    </button>
                    <button @click="goFindOtherVenues"
                        class="flex-1 py-3.5 rounded-2xl bg-primary text-white font-bold text-sm flex items-center justify-center gap-2 active:scale-95 transition-transform">
                        <MapPin :size="16" />
                        {{ t('Find available') }}
                    </button>
                </div>
            </div>
        </div>
    </Transition>

    <AddonsSheet :open="addonsSheet.open" :addons="addonsSheet.list" @done="onAddonsDone" />
</template>
