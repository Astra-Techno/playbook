import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../screens/app_shell.dart';
import '../screens/owner/owner_copy.dart';
import '../screens/owner/booking_detail_screen.dart';
import '../screens/login/login_screen.dart';
import '../screens/owner/owner_dashboard_screen.dart';
import '../screens/owner/venue_detail_screen.dart';
import '../screens/owner/business_calendar.dart';
import '../screens/owner/edit_venue_screen.dart';
import '../screens/owner/manage_plans_screen.dart';
import '../screens/owner/venue_earnings_screen.dart';
import '../screens/owner/spaces_screen.dart';
import '../screens/owner/space_detail_screen.dart';
import '../screens/owner/venue_members_screen.dart';
import '../screens/owner/staff_screen.dart';
import '../screens/owner/pricing_screen.dart';
import '../screens/owner/offers_screen.dart';
import '../screens/owner/block_slots_screen.dart';
import '../screens/chat/chat_screen.dart';
import '../screens/chat/chat_threads_screen.dart';
import '../screens/notifications/notifications_screen.dart';
import '../screens/owner/customer_help_screen.dart';
import '../screens/owner/scan_check_in_screen.dart';
import '../screens/admin/admin_screen.dart';
import '../screens/admin/ledger_screen.dart';
import '../screens/owner/payout_settings_screen.dart';
import '../screens/owner/events_screen.dart';
import '../screens/owner/event_detail_screen.dart';
import '../screens/onboarding/onboarding_cases_screen.dart';
import '../screens/onboarding/onboarding_case_screen.dart';

/// Auth redirects for the owner shell. Public legal pages stay reachable
/// while signed out. Someone outside the admin team (full admins and admin staff) is sent
/// home from `/admin`.
String? ownerRouteRedirect({
  required bool loggedIn,
  required bool isAdminTeam,
  required String location,
}) {
  final isLoginRoute = location == '/login';
  final isAdminRoute = location == '/admin';
  final isPublicRoute = location == '/refund-policy' || location == '/contact';

  if (loggedIn && isLoginRoute) return '/';
  if (!loggedIn && !isLoginRoute && !isPublicRoute) return '/login';
  if (isAdminRoute && !isAdminTeam) return '/';
  return null;
}

CustomTransitionPage<void> _slideFadePage(Widget child, GoRouterState state) {
  return CustomTransitionPage(
    key: state.pageKey,
    // Keyed by path: going from /courts/1 to /courts/2 reuses the page, and without
    // this the screen kept showing the first id's data.
    child: KeyedSubtree(key: ValueKey(state.uri.path), child: _BackHome(child: child)),
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    transitionsBuilder: pushPageTransition,
  );
}

GoRouter createOwnerRouter(AuthProvider auth) {
  return GoRouter(
    navigatorKey: GlobalKey<NavigatorState>(),
    initialLocation: '/',
    refreshListenable: auth,
    errorBuilder: (context, state) => NotFoundScreen(
      title: ot("We can't find that page"),
      message: ot('The link may be old or mistyped.'),
      buttonLabel: ot('Go to Home'),
      onHome: () => context.go('/'),
    ),
    redirect: (context, state) => ownerRouteRedirect(
      loggedIn: auth.isLoggedIn,
      isAdminTeam: auth.isAdminTeam,
      location: state.matchedLocation,
    ),
    routes: [
      // Main owner shell
      GoRoute(
        path: '/',
        builder: (context, state) => const OwnerAppShell(),
      ),

      // Auth
      GoRoute(
        path: '/login',
        pageBuilder: (_, state) => _slideFadePage(const LoginScreen(), state),
      ),
      GoRoute(path: '/refund-policy', builder: (context, state) => const RefundCancellationScreen()),
      GoRoute(path: '/contact', builder: (context, state) => const ContactSupportScreen()),

      // Venue management
      GoRoute(path: '/venues', builder: (context, state) => const OwnerDashboardScreen()),
      GoRoute(path: '/venues/new', builder: (context, state) => const EditVenueScreen()),
      GoRoute(
        path: '/venues/:id',
        builder: (_, state) => VenueDetailScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/edit',
        builder: (_, state) => EditVenueScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/venues/:id/calendar',
        // Each kind of business gets its own calendar: a caterer's month, a salon's day, court hours for sports.
        builder: (_, state) => BusinessCalendarScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/spaces',
        builder: (_, state) => SpacesScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/spaces/:spaceId',
        builder: (_, state) => SpaceDetailScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
          spaceId: int.tryParse(state.pathParameters['spaceId'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/staff',
        builder: (_, state) => StaffScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/members',
        builder: (_, state) => VenueMembersScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/earnings',
        builder: (_, state) => VenueEarningsScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/pricing',
        builder: (_, state) => PricingScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/offers',
        builder: (_, state) => OffersScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/plans',
        builder: (_, state) => ManagePlansScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/venues/:id/block',
        builder: (_, state) => BlockSlotsScreen(
          courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),

      // Venue onboarding: an executive's setups, and one setup (the owner confirms it there)
      GoRoute(path: '/onboarding', builder: (context, state) => const OnboardingCasesScreen()),
      GoRoute(
        path: '/onboarding/:id',
        builder: (_, state) => OnboardingCaseScreen(
          caseId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),

      // Chat
      GoRoute(path: '/messages', builder: (context, state) => const ChatThreadsScreen()),
      GoRoute(
        path: '/chat/:bookingId',
        builder: (_, state) => ChatScreen(
          bookingId: int.tryParse(state.pathParameters['bookingId'] ?? '') ?? 0,
        ),
      ),

      // One booking, opened from a "Did they come?" notice.
      GoRoute(
        path: '/booking/:id',
        builder: (_, state) => BookingDetailScreen(bookingId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
      ),

      // Notifications
      GoRoute(path: '/notifications', builder: (context, state) => const NotificationsScreen()),
      // A customer's help chat, opened from its push.
      GoRoute(
        path: '/help/:id',
        builder: (context, state) => CustomerHelpChatScreen(chatId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
      ),
      GoRoute(path: '/scan', pageBuilder: (_, state) => _slideFadePage(const ScanCheckInScreen(), state)),

      // Admin
      GoRoute(path: '/admin', builder: (context, state) => const AdminScreen()),
      GoRoute(path: '/ledger', builder: (context, state) => const LedgerScreen()),
      GoRoute(path: '/payout-settings', builder: (context, state) => const PayoutSettingsScreen()),
      GoRoute(path: '/events', builder: (context, state) => const EventsScreen()),
      GoRoute(
        path: '/events/:id',
        builder: (_, state) => EventDetailScreen(
          tournamentId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
    ],
  );
}

/// A page opened with nothing under it (from a notification) goes back to the first tab
/// instead of closing the app.
class _BackHome extends StatelessWidget {
  const _BackHome({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final below = Navigator.of(context).canPop();
    return PopScope(
      canPop: below,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) GoRouter.of(context).go('/');
      },
      child: child,
    );
  }
}
