import { useAuthStore } from '../stores/auth'
import { createRouter, createWebHistory } from 'vue-router'
import { noticeRoute } from '../utils/noticeRoute'
import ForYouView from '../views/ForYouView.vue'

/** The page that is a business's calendar, from its kind: null for a sports venue's day view. */
export function calendarPageFor(model) {
    return model === 'session' || model === 'quote' ? 'month' : model === 'appointment' || model === 'visit' ? 'day' : model === 'class' ? 'classes' : null
}
async function calendarFor(id) {
    try {
        const { default: axios } = await import('axios')
        return calendarPageFor((await axios.get(`/places/${id}`)).data?.category?.model)
    } catch { return null }
}

const router = createRouter({
    history: createWebHistory(import.meta.env.BASE_URL),
    scrollBehavior: () => ({ top: 0 }),
    routes: [
        {
            // Home, "For you": the landing for every section.
            path: '/',
            name: 'home',
            component: ForYouView,
            meta: { title: 'Home', hideHeader: true, lang: true }
        },
        {
            // Sports and fitness, which used to be Home.
            path: '/sports',
            name: 'sports',
            component: () => import('../views/HomeView.vue'),
            meta: { title: 'Sports', showGreeting: true, isHome: true, lang: true }
        },
        {
            path: '/login',
            name: 'login',
            component: () => import('../views/LoginView.vue'),
            meta: { guestOnly: true, title: 'Welcome' },
        },
        {
            path: '/bookings',
            name: 'my-bookings',
            component: () => import('../views/MyBookingsView.vue'),
            meta: { title: 'My Bookings', lang: true, requiresAuth: true }
        },
        {
            path: '/courts/:id',
            name: 'court-details',
            component: () => import('../views/CourtDetails.vue'),
            meta: { hideHeader: true }
        },
        {
            // A section of Home other than Sports: Halls, Wedding services, Classes…
            path: '/sections/:key',
            name: 'section',
            component: () => import('../views/SectionView.vue'),
            meta: { isDetail: true, lang: true }
        },
        {
            // One search for every section: /search?q=badminton&section=sports (utils/search.js).
            path: '/search',
            name: 'search',
            component: () => import('../views/SearchView.vue'),
            meta: { lang: true, hideHeader: true }
        },
        {
            // A business that is not a sports venue (those open /courts/:id).
            path: '/places/:id',
            name: 'place',
            component: () => import('../views/PlaceView.vue'),
            meta: { lang: true, hideBottomNav: true }
        },
        {
            // Prices asked of halls and services, to pay or withdraw.
            path: '/enquiries',
            name: 'my-enquiries',
            component: () => import('../views/MyEnquiriesView.vue'),
            meta: { title: 'My enquiries', subtitle: 'Halls and services', requiresAuth: true, lang: true }
        },
        {
            // A hall or service booking's ticket, by its order (payment) id.
            path: '/hall-booking/:paymentId',
            name: 'hall-booking',
            component: () => import('../views/HallOrderView.vue'),
            meta: { requiresAuth: true, isDetail: true, lang: true }
        },
        {
            // An appointment at a salon or clinic, and a home visit: when, what, cancel.
            path: '/appointments/:id',
            name: 'appointment',
            component: () => import('../views/TimeTicketView.vue'),
            meta: { requiresAuth: true, isDetail: true, lang: true }
        },
        {
            // One student in a class: the batch, the next class, the fee, leave.
            path: '/classes/:id',
            name: 'class-student',
            component: () => import('../views/ClassView.vue'),
            meta: { requiresAuth: true, isDetail: true, lang: true }
        },
        {
            path: '/visits/:id',
            name: 'visit',
            component: () => import('../views/TimeTicketView.vue'),
            meta: { requiresAuth: true, isDetail: true, lang: true }
        },
        {
            path: '/profile',
            name: 'profile',
            component: () => import('../views/ProfileView.vue'),
            meta: { hideHeader: true, requiresAuth: true }
        },
        {
            path: '/feed',
            name: 'feed',
            component: () => import('../views/FeedView.vue'),
            meta: { title: 'Community Feed', subtitle: 'Live Updates' }
        },
        {
            path: '/matches',
            name: 'matches',
            component: () => import('../views/MatchRequestsView.vue'),
            meta: { title: 'Find a Game', subtitle: 'Open Match Requests' }
        },
        {
            path: '/db-test',
            name: 'db-test',
            component: () => import('../views/DbTestView.vue'),
            meta: { title: 'DB Connection Test', requiresAdmin: true }
        },
        {
            path: '/my-venues',
            name: 'my-venues',
            component: () => import('../views/OwnerDashboard.vue'),
            meta: { requiresAuth: true, title: 'My Venues', showGreeting: true, hideBottomNav: true },
        },
        {
            path: '/my-venues/new',
            name: 'add-venue',
            component: () => import('../views/EditServiceView.vue'),
            meta: { requiresAuth: true, title: 'Add a business' },
        },
        {
            path: '/my-venues/:id/plans',
            name: 'manage-plans',
            component: () => import('../views/ManagePlansView.vue'),
            meta: { requiresAuth: true, title: 'Manage Plans' },
        },
        {
            path: '/my-venues/:id',
            name: 'venue-detail',
            component: () => import('../views/VenueDetailView.vue'),
            meta: { requiresAuth: true, title: 'Venue Detail' },
        },
        {
            path: '/my-venues/:id/edit',
            name: 'edit-venue',
            component: () => import('../views/EditServiceView.vue'),
            meta: { requiresAuth: true, title: 'Edit Venue' },
        },
        {
            path: '/my-venues/:id/earnings',
            name: 'venue-earnings',
            component: () => import('../views/VenueEarningsView.vue'),
            meta: { requiresAuth: true, title: 'Earnings' },
        },
        {
            path: '/payout-settings',
            name: 'payout-settings',
            component: () => import('../views/PayoutSettingsView.vue'),
            meta: { requiresAuth: true, title: 'Payout Settings' },
        },
        {
            path: '/my-venues/:id/spaces',
            name: 'venue-spaces',
            component: () => import('../views/SpacesView.vue'),
            meta: { requiresAuth: true, title: 'Spaces' },
        },
        {
            path: '/my-venues/:id/spaces/:spaceId',
            name: 'space-detail',
            component: () => import('../views/SpaceDetailView.vue'),
            meta: { requiresAuth: true, title: 'Space Settings' },
        },
        {
            path: '/my-venues/:id/spaces/:spaceId/pricing',
            name: 'space-pricing',
            component: () => import('../views/PricingView.vue'),
            meta: { requiresAuth: true, title: 'Space Pricing' },
        },
        {
            path: '/my-venues/:id/spaces/:spaceId/plans',
            name: 'space-plans',
            component: () => import('../views/ManagePlansView.vue'),
            meta: { requiresAuth: true, title: 'Space Plans' },
        },
        {
            path: '/my-venues/:id/spaces/:spaceId/block',
            name: 'space-block',
            component: () => import('../views/BlockSlotsView.vue'),
            meta: { requiresAuth: true, title: 'Block Space Slots' },
        },
        {
            path: '/my-venues/:id/spaces/:spaceId/bookings',
            name: 'space-bookings',
            component: () => import('../views/SpaceBookingsView.vue'),
            meta: { requiresAuth: true, title: 'Space Bookings' },
        },
        {
            path: '/my-venues/:id/spaces/:spaceId/members',
            name: 'space-members',
            component: () => import('../views/SpaceMembersView.vue'),
            meta: { requiresAuth: true, title: 'Space Members' },
        },
        {
            path: '/my-venues/:id/members',
            name: 'venue-members',
            component: () => import('../views/VenueMembersView.vue'),
            meta: { requiresAuth: true, title: 'Members' },
        },
        {
            path: '/my-venues/:id/staff',
            name: 'venue-staff',
            component: () => import('../views/StaffView.vue'),
            meta: { requiresAuth: true, title: 'Staff' },
        },
        {
            path: '/my-venues/:id/pricing',
            name: 'venue-pricing',
            component: () => import('../views/PricingView.vue'),
            meta: { requiresAuth: true, title: 'Pricing' },
        },
        {
            path: '/my-venues/:id/block',
            name: 'venue-block',
            component: () => import('../views/BlockSlotsView.vue'),
            meta: { requiresAuth: true, title: 'Block Slots' },
        },
        {
            path: '/my-venues/:id/setup',
            name: 'business-setup',
            component: () => import('../views/business/BusinessSetupView.vue'),
            meta: { requiresAuth: true, title: 'Business setup' },
        },
        {
            path: '/my-venues/:id/month',
            name: 'business-month',
            component: () => import('../views/business/BusinessMonthView.vue'),
            meta: { requiresAuth: true, title: 'Calendar and diary' },
        },
        {
            path: '/my-venues/:id/enquiries',
            name: 'business-enquiries',
            component: () => import('../views/business/BusinessEnquiriesView.vue'),
            meta: { requiresAuth: true, title: 'Enquiries' },
        },
        {
            path: '/my-venues/:id/balances',
            name: 'business-balances',
            component: () => import('../views/business/BusinessBalancesView.vue'),
            meta: { requiresAuth: true, title: 'Balances' },
        },
        {
            path: '/my-venues/:id/menu',
            name: 'business-menu',
            component: () => import('../views/business/BusinessMenuView.vue'),
            meta: { requiresAuth: true, title: 'Menu of services' },
        },
        {
            path: '/my-venues/:id/day',
            name: 'business-day',
            component: () => import('../views/business/BusinessDayView.vue'),
            meta: { requiresAuth: true, title: 'The day' },
        },
        {
            path: '/my-venues/:id/classes',
            name: 'business-classes',
            component: () => import('../views/business/BusinessClassesView.vue'),
            meta: { requiresAuth: true, title: 'Classes' },
        },
        {
            path: '/my-venues/:id/licence',
            name: 'business-licence',
            component: () => import('../views/business/LicenceView.vue'),
            meta: { requiresAuth: true, title: 'Licence' },
        },
        {
            path: '/my-venues/:id/calendar',
            name: 'venue-calendar',
            component: () => import('../views/CalendarView.vue'),
            // Court hours are for sports. A notice about a caterer's, a hall's or a salon's booking
            // opens that business's own calendar, the same as the app.
            beforeEnter: async (to) => {
                const page = await calendarFor(to.params.id)
                return page ? { path: `/my-venues/${to.params.id}/${page}`, replace: true } : true
            },
            meta: { requiresAuth: true, title: 'Booking Calendar' },
        },
        {
            path: '/feed/:id',
            name: 'post-detail',
            component: () => import('../views/PostDetailView.vue'),
            meta: { title: 'Post Detail', subtitle: 'Community Feed' },
        },
        {
            path: '/map',
            name: 'map',
            component: () => import('../views/MapView.vue'),
            meta: { title: 'Map View', fullScreen: true },
        },
        {
            path: '/faq',
            name: 'faq',
            component: () => import('../views/FaqView.vue'),
            meta: { title: 'Help & FAQ' },
        },
        {
            path: '/terms',
            name: 'terms',
            component: () => import('../views/TermsView.vue'),
            meta: { title: 'Terms & Conditions' },
        },
        {
            path: '/privacy',
            name: 'privacy',
            component: () => import('../views/PrivacyView.vue'),
            meta: { title: 'Privacy Policy' },
        },
        {
            path: '/refund-policy',
            name: 'refund-policy',
            component: () => import('../views/RefundPolicyView.vue'),
            meta: { title: 'Refund & Cancellation Policy' },
        },
        {
            path: '/contact',
            name: 'contact',
            component: () => import('../views/ContactView.vue'),
            meta: { title: 'Contact KoCourt' },
        },
        {
            path: '/download',
            name: 'download',
            component: () => import('../views/DownloadView.vue'),
            meta: { title: 'Download KoCourt', fullScreen: true },
        },
        {
            path: '/apps',
            name: 'apps',
            component: () => import('../views/AppsView.vue'),
            meta: { requiresAdmin: true, title: 'App Builds' },
        },
        {
            path: '/rewards',
            name: 'rewards',
            component: () => import('../views/RewardsView.vue'),
            meta: { requiresAuth: true, title: 'Rewards' },
        },
        {
            path: '/saved',
            name: 'saved',
            component: () => import('../views/SavedView.vue'),
            meta: { requiresAuth: true, title: 'Saved' },
        },
        {
            path: '/reminders',
            name: 'reminders',
            component: () => import('../views/RemindersView.vue'),
            meta: { requiresAuth: true, title: 'Reminders' },
        },
        {
            path: '/help',
            name: 'help',
            component: () => import('../views/HelpView.vue'),
            meta: { requiresAuth: true, title: 'Help', lang: true },
        },
        {
            // A business's help chats from customers (step 6); KoCourt's team uses /admin/help.
            path: '/help/inbox',
            name: 'help-inbox',
            component: () => import('../views/HelpInboxView.vue'),
            meta: { requiresAuth: true, title: 'Customer help', lang: true },
        },
        {
            path: '/help/:id(\\d+)',
            name: 'help-chat',
            component: () => import('../views/HelpChatView.vue'),
            meta: { requiresAuth: true, hideHeader: true, hideBottomNav: true, lang: true },
        },
        {
            path: '/subscriptions',
            name: 'subscriptions',
            component: () => import('../views/SubscriptionsView.vue'),
            meta: { requiresAuth: true, title: 'My Memberships' },
        },
        {
            path: '/post/create',
            name: 'create-post',
            component: () => import('../views/CreatePostView.vue'),
            meta: { requiresAuth: true, title: 'Share Experience' },
        },
        {
            path: '/ledger',
            name: 'ledger',
            component: () => import('../views/LedgerView.vue'),
            meta: { requiresAuth: true, title: 'Ledger' },
        },
        {
            // The admin dashboard has its own wide frame (docs/admin/DASHBOARD.md).
            path: '/admin',
            component: () => import('../admin/AdminLayout.vue'),
            meta: { requiresAdmin: true, wide: true, hideHeader: true, hideBottomNav: true, fullScreen: true },
            children: [
                { path: '', name: 'admin', component: () => import('../admin/AdminOverview.vue'), meta: { title: 'Overview' } },
                { path: 'businesses', name: 'admin-businesses', component: () => import('../admin/AdminBusinesses.vue'), meta: { title: 'Businesses' } },
                { path: 'licences', name: 'admin-licences', component: () => import('../admin/AdminLicences.vue'), meta: { title: 'Licence checks' } },
                { path: 'changes', name: 'admin-changes', component: () => import('../admin/AdminChanges.vue'), meta: { title: 'Business changes' } },
                { path: 'bookings', name: 'admin-bookings', component: () => import('../admin/AdminBookings.vue'), meta: { title: 'Bookings' } },
                { path: 'money', name: 'admin-money', component: () => import('../admin/AdminMoney.vue'), meta: { title: 'Money' } },
                { path: 'users', name: 'admin-users', component: () => import('../admin/AdminUsers.vue'), meta: { title: 'Users' } },
                { path: 'reports', name: 'admin-reports', component: () => import('../admin/AdminReports.vue'), meta: { title: 'Reports' } },
                { path: 'team', name: 'admin-team', component: () => import('../admin/AdminTeam.vue'), meta: { title: 'Admin team' } },
                { path: 'log', name: 'admin-log', component: () => import('../admin/AdminLogPage.vue'), meta: { title: 'Admin log' } },
                // The old Tools page's jobs now have pages of their own.
                { path: 'tools', redirect: '/admin' },
                { path: 'claims', name: 'admin-claims', component: () => import('../admin/AdminClaims.vue'), meta: { title: 'Ownership claims' } },
                { path: 'payouts', name: 'admin-payouts', component: () => import('../admin/AdminPayouts.vue'), meta: { title: 'Owner payouts' } },
                { path: 'home', name: 'admin-home', component: () => import('../admin/AdminHome.vue'), meta: { title: 'Customer Home' } },
                { path: 'help', name: 'admin-help', component: () => import('../admin/AdminHelp.vue'), meta: { title: 'Help inbox' } },
                { path: 'sample-offers', name: 'admin-sample-offers', component: () => import('../admin/AdminSampleOffers.vue'), meta: { title: 'Sample offers' } },
                { path: 'demand', name: 'admin-demand', component: () => import('../admin/AdminDemand.vue'), meta: { title: 'Demand' } },
                { path: 'settings', name: 'commerce-settings', component: () => import('../admin/AdminSettings.vue'), meta: { title: 'Commercial settings' } },
            ],
        },
        {
            path: '/booking-confirmation/:bookingId',
            name: 'booking-confirmation',
            component: () => import('../views/BookingConfirmationView.vue'),
            meta: { title: 'Your ticket', requiresAuth: true },
        },
        {
            path: '/notifications',
            name: 'notifications',
            component: () => import('../views/NotificationsView.vue'),
            meta: { requiresAuth: true, title: 'Notifications' },
            // A push tapped while the site was closed comes here first, then goes to its page.
            beforeEnter: (to) => {
                if (!to.query.push) return true
                let data
                try { data = JSON.parse(String(to.query.push)) } catch { return { path: '/notifications' } }
                const target = noticeRoute(data)
                return target && target !== '/notifications' ? target : { path: '/notifications' }
            },
        },
        {
            path: '/find-courts',
            name: 'find-courts',
            component: () => import('../views/FindCourtsView.vue'),
            meta: { title: 'Available now' },
        },
        {
            path: '/chats',
            name: 'chats',
            component: () => import('../views/ChatListView.vue'),
            meta: { requiresAuth: true, title: 'Chats' },
        },
        {
            path: '/chats/new',
            name: 'new-chat',
            component: () => import('../views/NewChatView.vue'),
            meta: { requiresAuth: true, title: 'New Chat', hideBottomNav: true },
        },
        {
            path: '/chats/:id',
            name: 'chat-room',
            component: () => import('../views/ChatRoomView.vue'),
            meta: { requiresAuth: true, hideHeader: true, hideBottomNav: true, fullScreen: true },
        },
        {
            path: '/chats/:id/info',
            name: 'chat-info',
            component: () => import('../views/ChatInfoView.vue'),
            meta: { requiresAuth: true, hideHeader: true, hideBottomNav: true },
        },
        { path: '/waitlist', redirect: '/find-courts' },
        // legacy redirects
        // Links shared by older app builds used /court/:id
        { path: '/court/:id', redirect: to => `/courts/${to.params.id}` },
        { path: '/my-services', redirect: '/my-venues' },
        { path: '/my-services/:id/plans', redirect: to => `/my-venues/${to.params.id}/plans` },
        { path: '/my-services/:id/edit', redirect: to => `/my-venues/${to.params.id}/edit` },
        { path: '/owner/dashboard', redirect: '/my-venues' },
        { path: '/owner/court/:id/plans', redirect: to => `/my-venues/${to.params.id}/plans` },
    ],
})

const safeGetUser = () => {
    try {
        const str = localStorage.getItem('user')
        if (!str || str === 'undefined' || str === 'null') return null
        return JSON.parse(str)
    } catch {
        localStorage.removeItem('user')
        return null
    }
}

const ADMIN_TEAM = ['admin', 'admin_staff']
let roleChecked = false

router.beforeEach(async (to, from, next) => {
    const token = localStorage.getItem('token')
    let user = safeGetUser()
    const isLoggedIn = !!token && !!user

    if (to.meta.requiresAdmin && isLoggedIn && !ADMIN_TEAM.includes(user?.role) && !roleChecked) {
        // Someone just given admin access still has their old role saved: ask once.
        roleChecked = true
        await useAuthStore().refreshUser()
        user = safeGetUser()
    }
    if (to.meta.requiresAdmin && (!isLoggedIn || !ADMIN_TEAM.includes(user?.role))) {
        return next({ name: 'home' })
    }

    // Venue management routes require login (any user can manage venues)
    const isVenueRoute = to.path === '/ledger' || to.path.startsWith('/my-venues')
    if (isVenueRoute && !isLoggedIn) {
        return next({ name: 'login' })
    }

    if (to.meta.requiresAuth && !isLoggedIn) {
        return next({ name: 'login', query: { back: to.fullPath } })
    }

    if (to.meta.guestOnly && isLoggedIn) {
        return next({ name: 'home' })
    }

    next()
})

// The pages people open most are fetched while the browser is idle after the first page,
// so opening a section, a place, a court or My Bookings needs no wait for its code.
// Skipped on a slow or data-saving connection.
router.isReady().then(() => {
    const net = navigator.connection
    if (net?.saveData || /2g/.test(net?.effectiveType || '')) return
    const idle = window.requestIdleCallback || ((fn) => setTimeout(fn, 1500))
    idle(() => {
        for (const name of ['section', 'place', 'court-details', 'my-bookings', 'login']) {
            const route = router.getRoutes().find(r => r.name === name)
            const load = route?.components?.default
            if (typeof load === 'function') load().catch(() => {})
        }
    })
})

export default router
