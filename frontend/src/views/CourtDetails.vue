<script setup>
import { rupees } from '../utils/format'
import { ref, onMounted, watch, computed, nextTick } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import axios from 'axios'
import { useAuthStore } from '../stores/auth'
import { useToastStore } from '../stores/toast'
import {
    ChevronLeft, ChevronRight, MapPin, Star, Clock,
    CheckCircle2, XCircle, Info,
    Wind, Flag, Target, Activity, CircleDot, Layers3, Dumbbell, Waves, Swords,
    Share2, Heart, Lock, Sun, Moon, Crown, Infinity, BadgeCheck,
    UserPlus, X, Search, Loader2, Users, RefreshCw, Images
} from 'lucide-vue-next'
import MatchSheet from '../components/MatchSheet.vue'
import AddonsSheet from '../components/AddonsSheet.vue'
import PayReviewSheet from '../components/PayReviewSheet.vue'
import VenuePhoto from '../components/VenuePhoto.vue'
import { weeklyDates } from '../utils/weekly'
import { clockRange } from '../utils/format'
import { hourLabel } from '../utils/playTime'
import { hourRows, courtsFor, courtToTick, nextFree, runs, runWindow, hourGone } from '../utils/dayBoard'
import { loginRoute, pickQuery, pickFromQuery } from '../utils/returnPath'
import { refundLines } from '../utils/refundTerms'
import { t, dayText, momentText, weekdayText } from '../utils/i18n'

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
const selectedHours = ref([])      // time first: 0-23, kept sorted
const board = ref(null)            // GET /courts/day-board: every court's hours and prices for the day
const boardLoading = ref(false)
const boardError = ref(false)
const timeStep = ref(null)         // the "Pick a time" part of the page
const fullCard = ref(null)
const fullHour = ref(null)         // a full hour the player tapped or came for: offer what else is free
// What the page was opened with: Home's "Free 6 PM", a rebook, or a choice made before signing in.
const wanted = pickFromQuery(route.query)
const rebookSquad = wanted?.squad || []
const matchSheet    = ref(false)
const activeSub = ref(null)     // user's active subscription for this court
const lockedSlotPeak = ref(null) // 'morning' | 'evening' when user taps a locked slot
const reviews = ref([])
const avgRating = ref(null)
const reviewCount = ref(0)
const isFavorited = ref(false)
const favLoading = ref(false)
const courtPhotos = ref([])

// Lightbox
const lightbox = ref({ show: false, idx: 0 })
const lightboxImages = computed(() => {
    const hero = court.value?.image_url
        ? [{ id: 'hero', url: court.value.image_url }]
        : []
    return [...hero, ...courtPhotos.value]
})
const openLightbox = (idx) => { lightbox.value = { show: true, idx } }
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
const isRecurring      = ref(!!wanted?.repeat.length)
const recurringDays    = ref(wanted?.repeat || [])   // day-of-week numbers 0–6
const recurringEndDate = ref(wanted?.until || '')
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
        date: d,
        isToday: i === 0,
        isTomorrow: i === 1,
    }
})

const subCoversSlot = (subSlotType, peakType) => {
    if (!subSlotType) return false
    if (subSlotType === 'unlimited' || subSlotType === 'full_day') return true
    return subSlotType === peakType
}

// ── Time first, then the court ────────────────────────────────────────────────

const covers = (peak) => subCoversSlot(activeSub.value?.slot_type, peak)
const hours = computed(() => hourRows(board.value, { date: selectedDate.value, covers }))
const courts = computed(() => courtsFor(board.value, selectedHours.value, covers))
/** Several courts: the player picks one after the time. A single court needs no picking. */
const manyCourts = computed(() => (board.value?.spaces.length || 0) > 1)
const chosenCourt = computed(() => {
    if (!manyCourts.value) return courts.value[0]?.free ? courts.value[0] : null
    return courts.value.find((c) => c.free && String(c.id) === String(selectedSpace.value?.id)) || null
})
const freeCourts = computed(() => courts.value.filter((c) => c.free))
const hasMemberHours = computed(() => (board.value?.spaces || []).some((sp) => sp.slots.some((s) => s.members)))
const dayIsOver = computed(() => hours.value.length > 0 && hours.value.every((h) => h.state === 'past'))

const rangeText = (list) => runs(list).map((run) => {
    const w = runWindow(selectedDate.value, run)
    return clockRange(w.start_time, w.end_time)
}).join(', ')

// The court the player tapped (or came for) stays theirs while they change the time.
const preferredCourt = ref(wanted?.space ?? null)
const tickCourt = () => {
    const court = courtToTick(courts.value, preferredCourt.value ?? undefined)
    selectedSpace.value = court?.id != null ? spaces.value.find((sp) => String(sp.id) === String(court.id)) || null : null
}

const pickCourt = (c) => {
    if (!c.free) return
    preferredCourt.value = c.id
    tickCourt()
}
/** Why a court can't be picked for these hours. */
const courtNote = (c) => {
    if (c.taken.length) return selectedHours.value.length > 1 ? t('Not free at {0}', c.taken.map(hourLabel).join(', ')) : t('Not free')
    if (c.locked.length) return t('For members')
    return c.left != null ? t('{0} left', c.left) : t('Free')
}

/** The label under an hour: "2 free", "3 left", "Full". */
const hourNote = (row) => {
    if (row.state === 'past') return t('Past')
    if (row.state === 'full') return t('Full')
    if (row.state === 'members') return t('Members')
    if (row.left != null) return t('{0} left', row.left)
    return manyCourts.value ? t('{0} free', row.free) : ''
}

const tapHour = (row) => {
    if (row.state === 'past') return
    if (row.state === 'full') { fullHour.value = row.hour; return }
    if (row.state === 'members') {
        lockedSlotPeak.value = row.members
        activeTab.value = 'membership'
        toast.error(t('That time is for members. See the plans below.'))
        return
    }
    lockedSlotPeak.value = null
    fullHour.value = null
    const at = selectedHours.value.indexOf(row.hour)
    selectedHours.value = at >= 0
        ? selectedHours.value.filter((h) => h !== row.hour)
        : [...selectedHours.value, row.hour].sort((a, b) => a - b)
    tickCourt()
}

watch(fullHour, async (hour) => {
    if (hour == null) return
    await nextTick()
    fullCard.value?.scrollIntoView({ block: 'center', behavior: 'smooth' })
})
const nextAfterFull = computed(() => (fullHour.value == null ? null : nextFree(hours.value, fullHour.value)))
const takeNextFree = () => {
    selectedHours.value = [nextAfterFull.value]
    fullHour.value = null
    tickCourt()
}

/** Loads one day and re-applies hours and court that are still free on it. */
let boardAsk = 0
const openDay = async (date, want = selectedHours.value) => {
    const ask = ++boardAsk
    selectedDate.value = date
    fullHour.value = null
    lockedSlotPeak.value = null
    boardLoading.value = true
    boardError.value = false
    try {
        const res = await axios.get('/courts/day-board', { params: { court_id: court.value.id, date } })
        if (ask !== boardAsk) return
        board.value = res.data
    } catch {
        if (ask !== boardAsk) return
        board.value = null
        boardError.value = true
    } finally {
        if (ask === boardAsk) boardLoading.value = false
    }
    const open = want.filter((h) => hours.value.some((r) => r.hour === h && r.state === 'free'))
    selectedHours.value = open
    // Came for an hour that has just filled up: say so and offer the next one.
    fullHour.value = open.length ? null : want.find((h) => hours.value.some((r) => r.hour === h && r.state === 'full')) ?? null
    tickCourt()
}

// ── Peak hours note ───────────────────────────────────────────────────────────

const peakText = computed(() => (court.value ? [
    clockRange(court.value.morning_peak_start || '05:00:00', court.value.morning_peak_end || '09:00:00'),
    clockRange(court.value.evening_peak_start || '17:00:00', court.value.evening_peak_end || '21:00:00'),
] : ['', '']))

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

/** Shown until a time and court are chosen. */
const priceText = computed(() => {
    const base = parseFloat(court.value?.hourly_rate) || 0
    const rate = (space) => parseFloat(space?.hourly_rate) || base
    if (selectedSpace.value) return rupees(rate(selectedSpace.value))
    const rates = spaces.value.length ? spaces.value.map(rate) : [base]
    const low = Math.min(...rates)
    return Math.max(...rates) > low ? t('from {0}', rupees(low)) : rupees(low)
})

// Squad split estimate shown under the total (matches the app's SquadSplit).
const squad = ref(1)
const perHead = computed(() => Math.ceil(totalPrice.value / Math.max(1, squad.value)))

const totalPrice = computed(() => chosenCourt.value?.total || 0)

// Plan slot display
const slotMeta = {
    morning:   { label: 'Morning',   icon: Sun,      cls: 'bg-amber-100 text-ending' },
    evening:   { label: 'Evening',   icon: Moon,     cls: 'bg-indigo-100 text-indigo-700' },
    full_day:  { label: 'Full Day',  icon: BadgeCheck,cls: 'bg-gray-100 text-on-surface' },
    unlimited: { label: 'Unlimited', icon: Infinity, cls: 'bg-gray-100 text-on-surface-variant' },
}

// Plans filtered by the currently selected space (sub-court)
// A chosen court shows its own plans; before one is chosen, every plan shows with its court's name.
const filteredPlans = computed(() => (selectedSpace.value
    ? plans.value.filter(p => String(p.sub_court_id) === String(selectedSpace.value.id))
    : plans.value))
const planCourt = (plan) => spaces.value.find((sp) => String(sp.id) === String(plan.sub_court_id))?.name || ''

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
    if (!court.value) return
    if (wanted) {
        await openDay(wanted.date, wanted.hours)
        // Came for a time: go to it (a full hour scrolls to what else is free).
        if (fullHour.value == null) timeStep.value?.scrollIntoView({ block: 'start' })
        if (wanted.book) return carryOn()
        if (wanted.squad.length && wanted.hours.length) {
            const same = selectedHours.value.length === wanted.hours.length
            same ? toast.info(t('Same time as last game picked. Check and pay.')) : toast.error(t('That time is taken this week. Pick another time.'))
        }
        return
    }
    await openDay(dateOptions[0].value)
    // Nothing left to play today: open on tomorrow.
    if (dayIsOver.value) await openDay(dateOptions[1].value)
})

/** Back from signing in with ?book=1: go straight on to paying for what was chosen. */
const carryOn = () => {
    const { book: _book, ...rest } = route.query
    router.replace({ query: rest }) // a refresh must not open payment again
    if (!auth.isLoggedIn) return
    if (selectedHours.value.length !== wanted.hours.length || !chosenCourt.value) {
        toast.error(t('That time was just taken. Pick another time.'))
        return
    }
    if (isRecurring.value) confirmRecurring()
    else confirmBooking()
}

/** Signs in and comes back here with the same day, hours and court, then carries on. */
const signInToBook = () => {
    const query = pickQuery({
        date: selectedDate.value, hours: selectedHours.value, space: selectedSpace.value?.id, squad: rebookSquad,
        ...(isRecurring.value ? { repeat: recurringDays.value, until: recurringEndDate.value } : {}),
    })
    router.push(loginRoute(router.resolve({ path: route.path, query: { ...query, book: '1' } }).fullPath))
}
const signIn = () => router.push(loginRoute(route.fullPath))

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

const toggleFavorite = async () => {
    if (!auth.isLoggedIn) { signIn(); return }
    favLoading.value = true
    try {
        const res = await axios.post('/favorites', { user_id: auth.user?.id, court_id: court.value.id })
        isFavorited.value = res.data.favorited
        toast.success(isFavorited.value ? 'Added to saved!' : 'Removed from saved')
    } catch { toast.error('Could not update favorites') }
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

// "Review and pay" sheet: resolves with 'online', 'venue' or null when closed.
const paySheet = ref({ open: false, resolve: null })
const reviewPayment = (content) => new Promise((resolve) => { paySheet.value = { ...content, open: true, resolve } })
const onPayChoice = (choice) => {
    const r = paySheet.value.resolve
    paySheet.value = { ...paySheet.value, open: false, resolve: null }
    r?.(choice)
}

/**
 * Shows the price and refund terms, then takes the payment and calls onSuccess.
 * @param {string}   type      - 'booking' | 'subscription'
 * @param {object}   payload   - stored in DB for the verify step
 * @param {object}   review    - { title, details, starts: Date[] } for the review sheet
 * @param {Function} onSuccess - called with { order_id } after payment succeeds
 * @param {Function} [onVenue] - given when this booking may be paid at the venue instead
 */
const openCashfree = async (type, payload, review, onSuccess, onVenue = null) => {
    // The API recalculates prices and snapshots the accepted commercial policy.
    let orderData
    let amount
    try {
        let quote = null
        try {
            quote = (await axios.post('/payments/quote', { type, payload })).data
        } catch (e) {
            // Online payment can be switched off while the venue still takes money at its desk.
            if (!onVenue || e.response?.status !== 422) throw e
        }
        const price = quote?.snapshot.price
        const row = (label, paise) => (paise ? [{ label: t(label), paise }] : [])
        const choice = await reviewPayment({
            title: review.title,
            details: review.details,
            rows: quote ? [
                ...row(type === 'subscription' ? 'Membership' : 'Court booking', price.venue.base),
                ...row('of this, kit rental', quote.snapshot.addons?.paise),
                ...row('GST', price.venue.tax),
                ...row('KoCourt fee', price.fee.base),
                ...row('GST on the fee', price.fee.tax),
            ] : [],
            total: quote ? price.total : Math.round(payload.total_price * 100),
            terms: quote ? refundLines(quote.snapshot.policy, {
                starts: review.starts, when: momentText, membership: type === 'subscription', feePaise: price.fee.total,
            }).map(({ key, values }) => t(key, ...values)) : [],
            payOnline: !!quote,
            payAtVenue: !!onVenue,
        })
        if (choice === 'venue') { await onVenue(); return }
        if (choice !== 'online') return
        amount = quote.amount
        const res = await axios.post('/payments/create-order', {
            amount, type, payload, quote_hash: quote.quote_hash,
        })
        orderData = res.data
    } catch (e) {
        if (type === 'booking' && e.response?.status === 409 && await offerOtherTimes()) return
        toast.error(e.response?.data?.message || t('Could not start the payment. Try again.'))
        return
    }

    // 2a. Demo mode — Cashfree not configured, skip payment UI
    if (orderData.demo) {
        toast.info(`Demo mode: ${rupees(amount)} payment simulated`)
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

/** The chosen court went while the player was deciding: reload the day and offer other times or venues. */
const offerOtherTimes = async () => {
    const hoursWanted = [...selectedHours.value]
    if (selectedSpace.value) preferredCourt.value = selectedSpace.value.id
    await openDay(selectedDate.value, hoursWanted)
    if (selectedHours.value.length === hoursWanted.length && chosenCourt.value) return false
    const window = runWindow(selectedDate.value, runs(hoursWanted)[0])
    slotConflictPrompt.value = { show: true, slotStart: window.start_time, slotEnd: window.end_time }
    return true
}

// dates: weekly booking passes every date in the series; one payment covers all of them.
const confirmBooking = async (dates = null) => {
    if (!selectedDate.value || !selectedHours.value.length) { toast.error(t('Pick a time first')); return }
    if (selectedHours.value.some((h) => hourGone(selectedDate.value, h))) {
        selectedHours.value = selectedHours.value.filter((h) => !hourGone(selectedDate.value, h))
        toast.error(t('That time has already passed'))
        return
    }
    if (!chosenCourt.value) { toast.error(t('Pick a court')); return }
    if (!auth.isLoggedIn) { signInToBook(); return }

    // Back-to-back hours become one booking: [8,9,10,12] is 8 to 11 and 12 to 1.
    const days = Array.isArray(dates) && dates.length ? dates : [selectedDate.value]
    const priceAt = (hour) => {
        const space = board.value.spaces.find((sp) => String(sp.id) === String(chosenCourt.value.id))
        return Number(space.slots.find((s) => s.hour === hour)?.price || 0)
    }
    const slots = days.flatMap((day) => runs(selectedHours.value).map((run) => ({
        ...runWindow(day, run),
        total_price: run.reduce((sum, h) => sum + priceAt(h), 0),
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

    const review = {
        title: [court.value.name, selectedSpace.value?.name].filter(Boolean).join(' · '),
        details: days.length > 1
            ? [t('{0} games, {1}', days.length, rangeText(selectedHours.value)), t('{0} to {1}', dayText(`${days[0]}T00:00:00`), dayText(`${days[days.length - 1]}T00:00:00`))]
            : [`${dayText(`${selectedDate.value}T00:00:00`)} · ${rangeText(selectedHours.value)}`],
        starts: slots.map((sl) => parseLocal(sl.start_time)),
    }
    // Only where the venue has switched it on, as in the app. Kit and weekly games are paid online.
    const venueAllowed = Number(court.value.pay_at_venue) === 1 && !addons.length && days.length === 1

    await openCashfree(
        'booking',
        {
            user_id: auth.user?.id, court_id: court.value.id,
            sub_court_id: selectedSpace.value?.id || null,
            slots, type: 'hourly', total_price: totalPrice.value * days.length,
            ...(addons.length ? { addons } : {}),
        },
        review,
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
                    toast.error(err.response?.data?.message || t('That time was just taken. Pick another time.'))
                    await offerOtherTimes()
                } else {
                    toast.error(err.response?.data?.message || 'Booking failed after payment')
                }
            } finally { bookingLoading.value = false }
        },
        venueAllowed ? () => bookPayAtVenue(slots) : null,
    )

    bookingLoading.value = false
}

/** Books each time range with nothing paid now; the venue collects at its desk. */
const bookPayAtVenue = async (slots) => {
    const ids = []
    const failed = []
    for (const { start_time, end_time } of slots) {
        try {
            const res = await axios.post('/bookings', {
                court_id: court.value.id,
                ...(selectedSpace.value ? { sub_court_id: selectedSpace.value.id } : {}),
                start_time, end_time, type: 'hourly', pay_at_venue: true,
            })
            if (Number(res.data?.id) > 0) ids.push(Number(res.data.id))
        } catch (err) {
            failed.push({ start_time, end_time, taken: err.response?.status === 409, message: err.response?.data?.message || t('not booked') })
        }
    }
    if (!ids.length && failed.some((f) => f.taken) && await offerOtherTimes()) return
    if (failed.length) toast.error(failed.map((f) => `${clockRange(f.start_time, f.end_time)}: ${f.message}`).join('. '))
    if (!ids.length) return
    if (rebookSquad.length) {
        await axios.post('/booking-players', { booking_id: ids[0], user_ids: rebookSquad })
            .catch(() => toast.info('Booked. Add your squad from the pass.'))
    }
    if (ids.length === 1) router.replace(`/booking-confirmation/${ids[0]}`)
    else openAddPlayers(ids, slots[0].start_time)
}

const confirmRecurring = async () => {
    if (!selectedDate.value || !selectedHours.value.length) return
    if (!recurringDays.value.length || !recurringEndDate.value) {
        toast.error('Select days and end date'); return
    }
    // Weekly games are paid like any booking: one checkout covers every date (max 12 weeks).
    const dates = weeklyDates(selectedDate.value, recurringEndDate.value, recurringDays.value)
    if (!dates.length) { toast.error('No dates match those days before the end date'); return }
    recurringLoading.value = true
    try { await confirmBooking(dates) } finally { recurringLoading.value = false }
}

const goFindOtherVenues = (hour = null) => {
    const { slotStart, slotEnd } = slotConflictPrompt.value
    slotConflictPrompt.value.show = false
    const d = selectedDate.value
    let startHM = slotStart ? slotStart.slice(11, 16) : '18:00'
    let duration = 60
    if (typeof hour === 'number') {
        startHM = `${String(hour).padStart(2, '0')}:00`
    } else if (slotStart && slotEnd) {
        const mins = Math.round((parseLocal(slotEnd) - parseLocal(slotStart)) / 60000)
        if (mins > 0) duration = Math.min(240, Math.max(15, mins))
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
    if (!auth.isLoggedIn) { signIn(); return }
    subscribeLoading.value = plan.id

    await openCashfree(
        'subscription',
        {
            user_id:       auth.user?.id,
            plan_id:       plan.id,
            court_id:      court.value.id,
            slot_type:     plan.slot_type || 'unlimited',
            duration_days: plan.duration_days,
        },
        { title: `${plan.name} · ${court.value.name}`, details: [t('{0} days from today', plan.duration_days)], starts: [] },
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
        }
    )

    subscribeLoading.value = null
}
</script>

<template>
    <div class="min-h-full bg-white">

        <!-- Loading -->
        <div v-if="loading" class="flex items-center justify-center h-64">
            <div class="w-8 h-8 border-2 border-black/20 border-t-black rounded-full animate-spin"></div>
        </div>

        <!-- Not found -->
        <div v-else-if="!court" class="flex flex-col items-center justify-center py-24 gap-3">
            <XCircle :size="48" class="text-gray-300" />
            <p class="text-on-surface-variant font-medium">Court not found</p>
            <button @click="router.push('/')" class="mt-2 bg-primary text-white font-semibold px-6 py-2.5 rounded-xl">
                Go Home
            </button>
        </div>

        <template v-else>
            <!-- Hero (square, prototype style) -->
            <div class="relative w-full aspect-square bg-gray-100" @click="openLightbox(0)">
                <VenuePhoto :src="court.image_url" :type="court.type" :alt="court.name" :icon-size="96" class="cursor-pointer" />
                <!-- Photo count badge -->
                <div v-if="lightboxImages.length > 1"
                    class="absolute bottom-3 right-3 flex items-center gap-1 bg-black/50 text-white text-xs font-bold px-2.5 py-1 rounded-full pointer-events-none">
                    <Images :size="11" />
                    {{ lightboxImages.length }}
                </div>

                <div class="absolute top-[max(3rem,calc(env(safe-area-inset-top,0px)+0.75rem))] inset-x-5 flex justify-between items-center z-10">
                    <button @click="router.back()"
                        class="w-11 h-11 rounded-full bg-white shadow-premium flex items-center justify-center text-on-surface hover:scale-105 active:scale-95 transition-transform">
                        <ChevronLeft :size="22" />
                    </button>
                    <div class="flex gap-3">
                        <button @click="shareCourt" class="w-11 h-11 rounded-full bg-white shadow-premium flex items-center justify-center text-on-surface hover:scale-105 active:scale-95 transition-transform">
                            <Share2 :size="20" />
                        </button>
                        <button @click="toggleFavorite" :disabled="favLoading"
                            class="w-11 h-11 rounded-full bg-white shadow-premium flex items-center justify-center text-on-surface hover:scale-105 active:scale-95 transition-transform">
                            <Heart :size="20" :class="isFavorited ? 'fill-red-500 text-due' : 'text-on-surface'" />
                        </button>
                    </div>
                </div>
            </div>

            <!-- Photo Gallery strip (extra photos) -->
            <div v-if="courtPhotos.length > 0" class="bg-white border-b border-gray-100 px-6 py-3">
                <div class="flex gap-2 overflow-x-auto scrollbar-hide">
                    <div v-for="(photo, i) in courtPhotos" :key="photo.id"
                        class="shrink-0 w-28 h-20 rounded-xl overflow-hidden bg-gray-100 cursor-pointer active:opacity-80 transition-opacity"
                        @click="openLightbox(i + 1)">
                        <img :src="photo.url" :alt="court.name"
                            class="w-full h-full object-cover"
                            onerror="this.style.display='none'" />
                    </div>
                </div>
            </div>

            <!-- Court Info -->
            <div class="px-6 pt-8 pb-6">
                <h1 class="text-[32px] font-bold text-on-surface tracking-tight leading-tight mb-2">{{ court.name }}</h1>
                <p class="text-ink-muted text-[16px] font-medium mb-3 flex items-center gap-1.5">
                    <MapPin :size="16" class="shrink-0" />
                    {{ court.location || 'Location not set' }}
                </p>
                <div class="flex items-center gap-4 flex-wrap mb-4">
                    <div class="flex items-center gap-1.5">
                        <Star :size="16" class="text-on-surface fill-black" />
                        <span class="text-[15px] font-bold text-on-surface">{{ avgRating || t('No reviews yet') }}</span>
                        <button v-if="reviewCount" type="button" class="text-[15px] text-on-surface-variant underline decoration-gray-300 underline-offset-4">
                            {{ reviewCount === 1 ? t('1 review') : t('{0} reviews', reviewCount) }}
                        </button>
                    </div>
                    <span :class="[getSport(court.type).cls, 'inline-flex items-center gap-1.5 px-3 py-1 rounded-full text-xs font-bold']">
                        <component :is="getSport(court.type).icon" :size="12" />
                        {{ t(getSport(court.type).label) }}
                    </span>
                    <span v-if="court.is_verified" class="inline-flex items-center gap-1 text-[13px] font-semibold text-on-surface-variant">
                        <BadgeCheck :size="14" /> {{ t('Verified') }}
                    </span>
                    <span v-if="activeSub" class="inline-flex items-center gap-1 text-[13px] font-bold text-on-surface">
                        <Crown :size="14" /> {{ t('Member') }}
                    </span>
                </div>
                <div class="flex items-center justify-between text-[15px]">
                    <span class="flex items-center gap-1.5 text-on-surface-variant font-medium">
                        <Clock :size="15" />
                        {{ clockRange(court.open_time || '06:00:00', court.close_time || '22:00:00') }}
                    </span>
                    <p class="text-on-surface font-bold text-[18px]">
                        {{ priceText }}<span class="font-normal text-[15px] text-on-surface-variant"> {{ t('/ hour') }}</span>
                    </p>
                </div>

                <div v-if="court.amenities && court.amenities.length" class="mt-4 flex flex-wrap gap-1.5">
                    <span v-for="tag in court.amenities" :key="tag"
                        class="bg-gray-100 text-on-surface-variant text-[11px] font-semibold px-2.5 py-1 rounded-full">
                        {{ tag }}
                    </span>
                </div>

                <hr class="border-gray-200 my-8" />

                <!-- Hours kept for members -->
                <div v-if="hasMemberHours" class="mt-3 bg-amber-50 border border-amber-100 rounded-xl px-3 py-2.5 flex items-start gap-2.5">
                    <Lock :size="14" :stroke-width="2.5" class="text-ending shrink-0 mt-0.5" />
                    <p class="text-[13px] text-amber-800 font-semibold leading-snug">{{ t('Peak times are for members: {0} and {1}', ...peakText) }}</p>
                </div>
            </div>

            <!-- Tabs -->
            <div class="bg-white border-b border-gray-100 flex px-5 sticky top-0 z-30">
                <button @click="activeTab = 'booking'"
                    class="flex-1 py-3.5 text-sm font-bold border-b-2 transition-colors"
                    :class="activeTab === 'booking' ? 'border-black text-on-surface' : 'border-transparent text-outline'">
                    {{ t('Book') }}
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
                    <!-- 1. Day -->
                    <h3 class="mb-3 text-base font-extrabold text-on-surface">{{ t('Pick a day') }}</h3>
                    <div class="flex gap-2 overflow-x-auto scrollbar-hide pb-1 mb-6">
                        <button
                            v-for="d in dateOptions" :key="d.value"
                            type="button"
                            :aria-pressed="selectedDate === d.value"
                            :aria-label="dayText(d.date)"
                            @click="openDay(d.value)"
                            class="flex flex-col items-center px-3 py-2.5 rounded-2xl border-2 min-w-[62px] transition-all shrink-0"
                            :class="selectedDate === d.value
                                ? 'bg-primary border-primary text-white'
                                : 'bg-white border-gray-200 text-on-surface-variant'">
                            <span class="text-[12px] font-bold leading-none mb-1.5">
                                {{ d.isToday ? t('Today') : d.isTomorrow ? t('Tomorrow') : weekdayText(d.date) }}
                            </span>
                            <span class="text-xl font-extrabold leading-none">{{ d.day }}</span>
                        </button>
                    </div>

                    <!-- 2. Time -->
                    <h3 ref="timeStep" class="scroll-mt-16 text-base font-extrabold text-on-surface">{{ t('Pick a time') }}</h3>
                    <p class="mb-3 mt-0.5 text-[13px] text-on-surface-variant">{{ t('Tap more than one hour to play longer.') }}</p>
                    <div v-if="boardLoading && !board" class="mb-6 grid grid-cols-4 gap-2">
                        <div v-for="i in 12" :key="i" class="h-[68px] animate-pulse rounded-xl bg-gray-100"></div>
                    </div>
                    <div v-else-if="boardError" class="mb-6 rounded-2xl bg-gray-100 px-4 py-8 text-center">
                        <p class="text-sm font-semibold text-on-surface">{{ t('The times could not be loaded.') }}</p>
                        <button type="button" class="mt-2 text-sm font-bold text-primary" @click="openDay(selectedDate)">{{ t('Try again') }}</button>
                    </div>
                    <p v-else-if="!hours.length" class="mb-6 rounded-2xl bg-gray-100 px-4 py-8 text-center text-sm font-semibold text-on-surface">{{ t('This venue is closed on this day.') }}</p>
                    <div v-else class="mb-6" :class="boardLoading ? 'opacity-60' : ''">
                        <div class="grid grid-cols-4 gap-2">
                            <button v-for="row in hours" :key="row.hour" type="button"
                                :disabled="row.state === 'past'"
                                :aria-pressed="selectedHours.includes(row.hour)"
                                @click="tapHour(row)"
                                class="flex min-h-[68px] flex-col items-center justify-center gap-0.5 rounded-xl border-2 px-0.5 py-2 text-center transition-all active:scale-95"
                                :class="selectedHours.includes(row.hour) ? 'border-primary bg-primary text-white'
                                    : row.state === 'free' ? 'border-gray-200 bg-white text-on-surface'
                                    : row.state === 'members' ? 'border-amber-200 bg-amber-50 text-ending'
                                    : fullHour === row.hour ? 'border-on-surface bg-gray-100 text-on-surface-variant'
                                    : 'border-gray-100 bg-gray-100 text-outline'">
                                <span class="text-[15px] font-bold leading-tight" :class="row.state === 'past' ? 'line-through' : ''">{{ hourLabel(row.hour) }}</span>
                                <span v-if="row.from != null" class="text-[12px] font-semibold leading-tight">{{ row.varies ? t('from {0}', rupees(row.from)) : rupees(row.from) }}</span>
                                <span v-if="hourNote(row)" class="flex items-center gap-0.5 text-[12px] leading-tight"
                                    :class="selectedHours.includes(row.hour) ? 'text-white' : row.state === 'free' ? 'font-semibold text-free' : ''">
                                    <Lock v-if="row.state === 'members'" :size="10" />{{ hourNote(row) }}
                                </span>
                            </button>
                        </div>

                        <!-- A full hour: the next free one here, or venues nearby at the same hour -->
                        <div v-if="fullHour != null" ref="fullCard" class="mt-3 rounded-2xl border border-outline-variant bg-white p-4" role="status">
                            <p class="text-sm font-bold text-on-surface">{{ t('{0} is full here.', hourLabel(fullHour)) }}</p>
                            <div class="mt-3 flex flex-wrap gap-2">
                                <button v-if="nextAfterFull != null" type="button" class="rounded-xl bg-primary px-4 py-2.5 text-sm font-bold text-on-primary" @click="takeNextFree">
                                    {{ t('Take {0} instead', hourLabel(nextAfterFull)) }}
                                </button>
                                <button type="button" class="rounded-xl border border-outline-variant bg-white px-4 py-2.5 text-sm font-bold text-on-surface" @click="goFindOtherVenues(fullHour)">
                                    {{ t('See venues free at {0}', hourLabel(fullHour)) }}
                                </button>
                            </div>
                        </div>
                    </div>

                    <!-- 3. Court -->
                    <div v-if="manyCourts" class="mb-6">
                        <h3 class="mb-3 text-base font-extrabold text-on-surface">{{ t('Pick a court') }}</h3>
                        <p v-if="!selectedHours.length" class="rounded-2xl bg-gray-100 px-4 py-4 text-sm text-on-surface-variant">{{ t('Pick a time to see which courts are free.') }}</p>
                        <template v-else>
                            <p v-if="!freeCourts.length" class="mb-2 text-sm font-semibold text-on-surface" role="status">{{ t('No single court is free for all of these hours. Try fewer hours.') }}</p>
                            <div class="space-y-2" role="radiogroup" :aria-label="t('Pick a court')">
                                <button v-for="c in courts" :key="c.id" type="button" role="radio"
                                    :aria-checked="chosenCourt?.id === c.id" :disabled="!c.free" @click="pickCourt(c)"
                                    class="flex w-full items-center gap-3 rounded-2xl border-2 px-4 py-3 text-left transition-all"
                                    :class="chosenCourt?.id === c.id ? 'border-primary bg-primary/5' : c.free ? 'border-gray-200 bg-white' : 'border-gray-100 bg-gray-100'">
                                    <span class="flex h-5 w-5 shrink-0 items-center justify-center rounded-full border-2" :class="chosenCourt?.id === c.id ? 'border-primary' : 'border-gray-300'">
                                        <span v-if="chosenCourt?.id === c.id" class="h-2.5 w-2.5 rounded-full bg-primary"></span>
                                    </span>
                                    <span class="min-w-0 flex-1">
                                        <span class="block truncate text-[15px] font-bold" :class="c.free ? 'text-on-surface' : 'text-outline'">{{ c.name }}</span>
                                        <span class="block text-[13px]" :class="c.free ? 'font-semibold text-free' : 'text-outline'">{{ courtNote(c) }}</span>
                                    </span>
                                    <span v-if="c.free" class="text-base font-extrabold tabular-nums text-on-surface">{{ rupees(c.total) }}</span>
                                </button>
                            </div>
                        </template>
                    </div>

                    <!-- Booking summary -->
                    <div v-if="chosenCourt" class="rounded-2xl border border-outline-variant bg-gray-50 p-4">
                        <div class="space-y-1.5 text-sm">
                            <div v-if="selectedSpace" class="flex justify-between gap-3">
                                <span class="text-on-surface-variant">{{ t('Court') }}</span>
                                <span class="font-semibold text-on-surface">{{ selectedSpace.name }}</span>
                            </div>
                            <div class="flex justify-between gap-3">
                                <span class="text-on-surface-variant">{{ t('Day') }}</span>
                                <span class="font-semibold text-on-surface">{{ dayText(`${selectedDate}T00:00:00`) }}</span>
                            </div>
                            <div class="flex justify-between gap-3">
                                <span class="text-on-surface-variant">{{ t('Time') }}</span>
                                <span class="text-right font-semibold text-on-surface">{{ rangeText(selectedHours) }}</span>
                            </div>
                        </div>
                        <div class="flex justify-between items-center pt-3 mt-3 border-t border-outline-variant">
                            <span class="font-bold text-on-surface-variant">{{ t('Court price') }}</span>
                            <span class="font-score text-2xl font-bold tabular-nums text-on-surface">{{ rupees(totalPrice) }}</span>
                        </div>
                        <!-- Squad split (same as the app): an estimate per player; one person still pays. -->
                        <div class="flex items-center justify-between pt-3 mt-3 border-t border-outline-variant">
                            <span class="text-on-surface-variant">{{ t('Players') }}</span>
                            <div class="flex items-center gap-2">
                                <button type="button" class="h-8 w-8 rounded-full border border-outline-variant font-bold disabled:opacity-30"
                                    :disabled="squad <= 1" aria-label="One player fewer" @click="squad--">−</button>
                                <span class="w-5 text-center font-score text-lg font-bold">{{ squad }}</span>
                                <button type="button" class="h-8 w-8 rounded-full border border-primary font-bold text-primary disabled:opacity-30"
                                    :disabled="squad >= 30" aria-label="One player more" @click="squad++">+</button>
                                <span class="ml-1 font-score text-lg font-bold text-primary tabular-nums">{{ t('{0} each', rupees(perHead)) }}</span>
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
                                {{ t('Write a review') }}
                            </button>
                        </div>

                        <!-- Already reviewed badge -->
                        <div v-if="alreadyReviewed" class="mb-4 flex items-center gap-2 text-xs font-bold text-free bg-emerald-50 px-4 py-2.5 rounded-xl">
                            <CheckCircle2 :size="14" />
                            You've reviewed this court
                        </div>

                        <!-- Review Form -->
                        <div v-if="showReviewForm"
                            class="mb-4 bg-gray-50 rounded-2xl p-4 ring-1 border border-gray-200">
                            <p class="text-sm font-black text-on-surface mb-3">Your Rating</p>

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
                                placeholder="Share your experience (optional)…"
                                rows="3"
                                class="w-full text-sm rounded-xl bg-white border border-gray-200 px-4 py-3 resize-none focus:ring-2 focus:border border-gray-200 focus:border-black/40 outline-none placeholder:text-gray-300 mb-3">
                            </textarea>

                            <div class="flex gap-2">
                                <button @click="showReviewForm = false; reviewRating = 0; reviewComment = ''"
                                    class="flex-1 py-2.5 rounded-xl border border-gray-200 text-sm font-bold text-on-surface-variant active:scale-95 transition-transform">
                                    Cancel
                                </button>
                                <button @click="submitReview"
                                    :disabled="!reviewRating || reviewSubmitting"
                                    class="flex-1 py-2.5 rounded-xl bg-primary text-white text-sm font-bold disabled:opacity-40 active:scale-95 transition-transform flex items-center justify-center gap-1.5">
                                    <span v-if="reviewSubmitting">Submitting…</span>
                                    <span v-else>Submit Review</span>
                                </button>
                            </div>
                        </div>

                        <div v-if="reviews.length === 0" class="text-center py-8">
                            <Star :size="32" class="text-slate-200 mx-auto mb-2" />
                            <p class="text-sm text-outline">{{ t('No reviews yet') }}</p>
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
                                            <span class="text-sm font-semibold text-on-surface">{{ review.user_name || 'Player' }}</span>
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
                                    <p class="text-[10px] font-bold text-on-surface mb-1">Owner's Response</p>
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
                            <p class="font-bold text-on-surface text-sm">Active Membership</p>
                            <p class="text-xs text-on-surface mt-0.5">
                                <span class="font-semibold capitalize">{{ activeSub.slot_type?.replace('_', ' ') }}</span> access
                                · expires {{ new Date(activeSub.end_date).toLocaleDateString('en-IN', { dateStyle: 'medium' }) }}
                            </p>
                        </div>
                        <span class="text-[10px] font-bold bg-primary text-white px-2 py-1 rounded-full capitalize">Active</span>
                    </div>

                    <!-- Prompt when coming from locked slot -->
                    <div v-if="lockedSlotPeak && !activeSub"
                        class="bg-amber-50 border border-amber-200 rounded-2xl p-4 mb-5 flex items-start gap-3">
                        <Lock :size="18" class="text-ending shrink-0 mt-0.5" />
                        <div>
                            <p class="font-bold text-amber-800 text-sm">Subscription needed</p>
                            <p class="text-xs text-ending mt-0.5">
                                {{ lockedSlotPeak === 'morning' ? 'Morning' : 'Evening' }} peak slots require a membership.
                                Choose a plan below to unlock access.
                            </p>
                        </div>
                    </div>

                    <div v-if="filteredPlans.length === 0" class="flex flex-col items-center py-12 text-center">
                        <Info :size="40" class="text-gray-300 mb-3" />
                        <p class="font-bold text-on-surface-variant">No plans yet</p>
                        <p class="text-sm text-outline mt-1">
                            {{ selectedSpace ? selectedSpace.name + ' has no membership plans.' : 'This court hasn\'t set up membership plans yet.' }}
                        </p>
                    </div>

                    <div v-else class="space-y-4">
                        <div v-for="plan in filteredPlans" :key="plan.id"
                            class="bg-white rounded-2xl p-5 border-2 relative overflow-hidden transition-all"
                            :class="[
                                recommendedPlanIds.includes(plan.id) && !activeSub ? 'border-amber-400 ring-2 ring-amber-200' :
                                'border-gray-200'
                            ]">
                            <!-- Tags -->
                            <div class="absolute top-0 right-0 flex gap-1 flex-col items-end">
                                <div v-if="recommendedPlanIds.includes(plan.id) && !activeSub"
                                    class="bg-amber-500 text-white text-[10px] font-extrabold px-3 py-1 rounded-bl-xl tracking-wider mr-0 mt-0">
                                    RECOMMENDED
                                </div>
                            </div>

                            <div class="flex items-start justify-between mb-3 pr-2">
                                <div>
                                    <h3 class="font-extrabold text-on-surface">{{ plan.name }}</h3>
                                    <p v-if="!selectedSpace && planCourt(plan)" class="text-sm font-semibold text-on-surface-variant">{{ planCourt(plan) }}</p>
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
                                    <p class="text-xs text-outline">{{ plan.duration_days }} days</p>
                                </div>
                            </div>

                            <button
                                @click="subscribePlan(plan)"
                                :disabled="subscribeLoading === plan.id || (activeSub && subCoversSlot(activeSub.slot_type, plan.slot_type || 'unlimited'))"
                                class="w-full font-bold py-3 rounded-xl text-sm active:scale-95 transition-all flex items-center justify-center gap-2"
                                :class="activeSub && subCoversSlot(activeSub.slot_type, plan.slot_type || 'unlimited')
                                    ? 'bg-gray-100 text-outline cursor-not-allowed'
                                    : 'bg-primary text-white'">
                                <span v-if="subscribeLoading === plan.id" class="w-4 h-4 border-2 border-white/30 border-t-white rounded-full animate-spin"></span>
                                <template v-else>
                                    <CheckCircle2 v-if="activeSub && subCoversSlot(activeSub.slot_type, plan.slot_type || 'unlimited')" :size="15" />
                                    <Crown v-else :size="15" />
                                    {{ activeSub && subCoversSlot(activeSub.slot_type, plan.slot_type || 'unlimited') ? 'Already subscribed' : 'Subscribe Now' }}
                                </template>
                            </button>
                        </div>
                    </div>
                </div>

                <!-- PLAYERS TAB -->
                <div v-else-if="activeTab === 'players'" class="py-4">
                    <div class="text-center py-6 px-4">
                        <div class="w-16 h-16 bg-gray-100 rounded-2xl flex items-center justify-center mx-auto mb-3">
                            <Users :size="28" class="text-on-surface" />
                        </div>
                        <p class="font-extrabold text-on-surface text-base">Find Players</p>
                        <p class="text-sm text-outline mt-1 mb-5">See who's looking for game partners at this venue</p>
                        <button @click="auth.isLoggedIn ? matchSheet = true : signIn()"
                            class="bg-primary text-white font-bold px-8 py-3 rounded-2xl text-sm flex items-center gap-2 mx-auto">
                            <Users :size="14" />
                            Open Match Board
                        </button>
                    </div>
                </div>
            </div>

            <!-- Sticky Bottom Button -->
            <div class="fixed left-1/2 z-40 w-full max-w-[430px] -translate-x-1/2 border-t border-gray-200 bg-white px-6 pt-4 pb-3"
                :class="auth.isLoggedIn ? 'bottom-[calc(4.5rem+env(safe-area-inset-bottom,0px))]' : 'bottom-0 pb-[max(0.75rem,env(safe-area-inset-bottom,0px))]'">

                <!-- Booking tab button -->
                <template v-if="activeTab === 'booking'">
                    <!-- Recurring toggle (shown when slots selected) -->
                    <div v-if="chosenCourt" class="mb-3">
                        <button @click="isRecurring = !isRecurring"
                            class="flex items-center gap-2 text-xs font-bold px-3 py-1.5 rounded-xl transition-colors"
                            :class="isRecurring ? 'bg-primary text-white' : 'bg-gray-100 text-on-surface-variant'">
                            <RefreshCw :size="12" />
                            {{ t('Play every week') }}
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
                            <div class="min-w-0">
                                <template v-if="chosenCourt">
                                    <p class="text-on-surface font-bold text-[18px]">{{ rupees(totalPrice) }}</p>
                                    <p class="truncate text-on-surface-variant text-[13px]">{{ [selectedSpace?.name, rangeText(selectedHours)].filter(Boolean).join(' · ') }}</p>
                                </template>
                                <template v-else>
                                    <p class="text-on-surface font-bold text-[18px]">{{ priceText }}</p>
                                    <p class="text-on-surface-variant text-[13px]">{{ t('per hour') }}</p>
                                </template>
                            </div>
                            <button
                                @click="confirmBooking()"
                                :disabled="!chosenCourt || bookingLoading"
                                class="shrink-0 bg-primary text-white font-bold text-[16px] px-7 py-4 rounded-xl flex items-center justify-center gap-2 shadow-float active:scale-95 disabled:opacity-50 disabled:scale-100 min-w-[140px]">
                                <span v-if="bookingLoading" class="w-5 h-5 border-2 border-white/30 border-t-white rounded-full animate-spin"></span>
                                <template v-else>{{ chosenCourt ? t('Continue to pay') : selectedHours.length ? t('Pick a court') : t('Pick a time') }}</template>
                            </button>
                        </div>
                    </template>
                    <button v-else
                        @click="confirmRecurring"
                        :disabled="!chosenCourt || !recurringDays.length || !recurringEndDate || recurringLoading"
                        class="w-full bg-primary text-white font-bold py-4 rounded-xl flex items-center justify-center gap-2 shadow-float active:scale-95 disabled:opacity-50 disabled:scale-100">
                        <span v-if="recurringLoading" class="w-5 h-5 border-2 border-white/30 border-t-white rounded-full animate-spin"></span>
                        <RefreshCw v-else :size="16" />
                        <span>{{ t('Review and pay for weekly games') }}</span>
                    </button>
                </template>

                <!-- Membership tab: Go back to booking when subscribed -->
                <button v-else-if="activeSub"
                    @click="activeTab = 'booking'"
                    class="w-full bg-primary text-white font-bold py-4 rounded-2xl flex items-center justify-center gap-2">
                    <Crown :size="17" />
                    {{ t('Book a time') }}
                </button>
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
                        <p class="font-score text-[10px] font-bold text-on-surface uppercase tracking-[0.08em] mb-0.5">Booking Confirmed!</p>
                        <h3 class="font-bold text-on-surface text-base">Invite Players</h3>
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
                        <p class="font-score text-[13px] font-bold text-on-surface-variant uppercase tracking-[0.08em] mb-2">Regular Players</p>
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
                        <p v-else class="text-xs text-outline italic">No regulars found for this court yet</p>
                    </div>

                    <!-- ② Phone search -->
                    <div class="shrink-0">
                        <p class="font-score text-[13px] font-bold text-on-surface-variant uppercase tracking-[0.08em] mb-2">Search by Phone</p>
                        <div class="flex gap-2">
                            <div class="flex-1 relative">
                                <input v-model="addPlayers.phone" @keyup.enter="searchPlayer"
                                    type="tel" placeholder="Enter phone number"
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
                                <UserPlus :size="13" /> Add
                            </button>
                        </div>
                        <p v-else-if="addPlayers.notFound" class="text-xs text-outline mt-2">No registered player found with that number</p>
                    </div>

                    <!-- ③ Selected list -->
                    <div v-if="addPlayers.selected.length" class="shrink-0">
                        <p class="font-score text-[13px] font-bold text-on-surface-variant uppercase tracking-[0.08em] mb-2">
                            Invited ({{ addPlayers.selected.length }})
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
                        Share
                    </button>
                    <button @click="submitPlayers" :disabled="addPlayers.submitting"
                        class="btn-primary flex-1 flex items-center justify-center gap-2 text-sm">
                        <Loader2 v-if="addPlayers.submitting" :size="15" class="animate-spin" />
                        <template v-else>
                            <UserPlus :size="15" />
                            {{ addPlayers.selected.length ? `Notify ${addPlayers.selected.length} Player${addPlayers.selected.length > 1 ? 's' : ''}` : 'Skip' }}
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
                <h3 class="font-black text-on-surface text-lg mb-1">{{ t('That time was just taken') }}</h3>
                <p class="text-sm text-on-surface-variant mb-5">{{ t('Pick another time here, or see venues nearby that are free then.') }}</p>
                <div class="flex gap-3">
                    <button @click="slotConflictPrompt.show = false" class="flex-1 py-3.5 rounded-2xl bg-gray-100 text-on-surface-variant font-bold text-sm active:scale-95 transition-transform">
                        {{ t('Another time') }}
                    </button>
                    <button @click="goFindOtherVenues()"
                        class="flex-1 py-3.5 rounded-2xl bg-primary text-white font-bold text-sm flex items-center justify-center gap-2 active:scale-95 transition-transform">
                        <MapPin :size="16" />
                        {{ t('Venues nearby') }}
                    </button>
                </div>
            </div>
        </div>
    </Transition>

    <PayReviewSheet :open="paySheet.open" :title="paySheet.title" :details="paySheet.details" :rows="paySheet.rows" :total="paySheet.total"
        :terms="paySheet.terms" :pay-online="paySheet.payOnline" :pay-at-venue="paySheet.payAtVenue" @choose="onPayChoice" />
    <AddonsSheet :open="addonsSheet.open" :addons="addonsSheet.list" @done="onAddonsDone" />
</template>
