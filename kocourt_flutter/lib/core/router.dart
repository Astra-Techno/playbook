import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../screens/profile/rewards_screen.dart';
import '../screens/play/play_screen.dart';
import '../screens/feed/feed_screen.dart';
import '../screens/home/not_on_kocourt_screen.dart';
import '../screens/events/event_detail_screen.dart';
import '../screens/events/events_screen.dart';
import '../screens/app_shell.dart';
import '../screens/login/login_screen.dart';
import '../screens/onboarding/onboarding_screen.dart';
import '../screens/court_details/court_details_screen.dart';
import '../screens/places/appointment_view.dart' show AppointmentScreen;
import '../screens/places/appointment_logic.dart' show linkFill, againIds;
import '../screens/places/visit_view.dart' show VisitScreen;
import '../screens/places/class_view.dart' show ClassScreen;
import '../screens/places/hall_booking_screen.dart';
import '../screens/places/my_enquiries_screen.dart';
import '../screens/places/place_screen.dart';
import '../screens/bookings/bookings_screen.dart';
import '../screens/bookings/booking_confirmation_screen.dart';
import '../screens/feed/create_post_screen.dart';
import '../screens/feed/post_detail_screen.dart';
import '../screens/notifications/notifications_screen.dart';
import '../screens/subscriptions/subscriptions_screen.dart';
import '../screens/matches/matches_screen.dart';
import '../screens/search/find_courts_screen.dart';
import '../screens/search/search_screen.dart';
import '../screens/saved/saved_screen.dart';
import '../screens/saved/reminders_screen.dart';
import '../screens/help/help_screen.dart';
import '../screens/help/help_chat_screen.dart';
import '../screens/reviews/reviews_screen.dart';
import '../screens/chat/chat_screen.dart';
import '../screens/chat/messages_screen.dart';
import '../screens/chat/group_chat_screen.dart';
import '../screens/chat/group_info_screen.dart';
import '../screens/static/faq_screen.dart';
import '../screens/static/terms_screen.dart';
import '../screens/static/privacy_screen.dart';
import '../screens/payments/payment_history_screen.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// A page opened with nothing under it (after a booking, or from a notification) goes back
/// to Home instead of closing the app.
class BackHome extends StatelessWidget {
  const BackHome({super.key, required this.child});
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

CustomTransitionPage<void> _slideFadePage(Widget child, GoRouterState state) {
  return CustomTransitionPage(
    key: state.pageKey,
    // Keyed by path: going from /courts/1 to /courts/2 reuses the page, and without
    // this the screen kept showing the first id's data.
    child: KeyedSubtree(key: ValueKey(state.uri.path), child: BackHome(child: child)),
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    transitionsBuilder: pushPageTransition,
  );
}

/// Booking passes rise like a ticket instead of wiping across.
CustomTransitionPage<void> _ticketPage(Widget child, GoRouterState state) {
  return CustomTransitionPage(
    key: state.pageKey,
    // Keyed by path: going from /courts/1 to /courts/2 reuses the page, and without
    // this the screen kept showing the first id's data.
    child: KeyedSubtree(key: ValueKey(state.uri.path), child: BackHome(child: child)),
    transitionDuration: const Duration(milliseconds: 520),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: ticketPageTransition,
  );
}

/// [showOnboarding]: first launch, so a signed-out player sees the intro once.
GoRouter createRouter(AuthProvider auth, {bool showOnboarding = false}) {
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: showOnboarding && !auth.isLoggedIn ? '/onboarding' : '/',
    refreshListenable: auth,
    errorBuilder: (context, state) => NotFoundScreen(onHome: () => context.go('/')),
    redirect: (context, state) {
      final loggedIn = auth.isLoggedIn;
      final isLoginRoute = state.matchedLocation == '/login';
      final isGuestRoute = state.matchedLocation == '/onboarding';
      final isPublic = state.matchedLocation == '/' ||
          state.matchedLocation == '/faq' ||
          state.matchedLocation == '/terms' ||
          state.matchedLocation == '/privacy' ||
          state.matchedLocation == '/refund-policy' ||
          state.matchedLocation == '/contact' ||
          state.matchedLocation == '/find-courts' ||
          state.matchedLocation == '/search' ||
          state.matchedLocation == '/play' ||
          state.matchedLocation == '/not-on-kocourt' ||
          state.matchedLocation.startsWith('/courts/') ||
          state.matchedLocation.startsWith('/places/') ||
          state.matchedLocation.startsWith('/feed');

      // Guest-only routes (login, onboarding). A sign-in opened from a page
      // (?return=1) closes itself and goes back to that page, so the player
      // keeps what they picked there.
      final returning = isLoginRoute && state.uri.queryParameters['return'] == '1';
      if (loggedIn && (isLoginRoute || isGuestRoute) && !returning) return '/';

      // Auth-required routes
      if (!loggedIn && !isPublic && !isLoginRoute && !isGuestRoute) return '/login';

      return null;
    },
    routes: [
      // Main app with bottom nav
      GoRoute(
        path: '/',
        builder: (_, _) => const AppShell(),
      ),

      // Auth
      GoRoute(
        path: '/login',
        pageBuilder: (_, state) => _slideFadePage(
          LoginScreen(
            returnOnSuccess: state.uri.queryParameters['return'] == '1',
            reason: state.uri.queryParameters['reason'],
          ),
          state,
        ),
      ),
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingScreen()),

      // Events (runs, camps, trials, tournaments)
      GoRoute(path: '/events', pageBuilder: (_, state) => _slideFadePage(const EventsScreen(), state)),
      GoRoute(
        path: '/events/:id',
        pageBuilder: (_, state) => _slideFadePage(
          EventDetailScreen(eventId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
          state,
        ),
      ),

      // Court details
      GoRoute(
        path: '/courts/:id',
        pageBuilder: (_, state) => _slideFadePage(
          CourtDetailsScreen(
            courtId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
            // ?date=YYYY-MM-DD&hour=18 opens that day with the hour picked
            // (Book the court, straight after posting a game).
            initialDate: state.uri.queryParameters['date'],
            initialHour: int.tryParse(state.uri.queryParameters['hour'] ?? ''),
            // Book again: &hours=2&space=5 picks two hours on that court.
            initialHours: int.tryParse(state.uri.queryParameters['hours'] ?? '') ?? 1,
            initialSpace: int.tryParse(state.uri.queryParameters['space'] ?? ''),
          ),
          state,
        ),
      ),

      // Halls, farm houses and studios
      GoRoute(
        path: '/places/:id',
        pageBuilder: (_, state) => _slideFadePage(PlaceScreen(placeId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0, again: againIds(state.uri.queryParameters['again']), link: linkFill(state.uri.queryParameters, DateTime.now())), state),
      ),
      GoRoute(path: '/enquiries', pageBuilder: (_, state) => _slideFadePage(const MyEnquiriesScreen(), state)),
      GoRoute(
        path: '/hall-booking/:paymentId',
        pageBuilder: (_, state) => _slideFadePage(HallBookingScreen(paymentId: int.tryParse(state.pathParameters['paymentId'] ?? '') ?? 0), state),
      ),
      GoRoute(
        path: '/appointments/:id',
        pageBuilder: (_, state) => _slideFadePage(AppointmentScreen(appointmentId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0), state),
      ),
      GoRoute(
        path: '/visits/:id',
        pageBuilder: (_, state) => _slideFadePage(VisitScreen(visitId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0), state),
      ),
      GoRoute(
        path: '/classes/:id',
        pageBuilder: (_, state) => _slideFadePage(ClassScreen(studentId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0), state),
      ),

      // Bookings
      GoRoute(
        path: '/bookings',
        pageBuilder: (_, state) => _slideFadePage(const BookingsScreen(standalone: true), state),
      ),
      GoRoute(
        path: '/booking-confirmation/:bookingId',
        pageBuilder: (_, state) => _ticketPage(
          BookingConfirmationScreen(
            bookingId: int.tryParse(state.pathParameters['bookingId'] ?? '') ?? 0,
            plannedSplit: int.tryParse(state.uri.queryParameters['split'] ?? ''),
          ),
          state,
        ),
      ),

      // Feed
      GoRoute(
        path: '/feed/:id',
        pageBuilder: (_, state) => _slideFadePage(
          PostDetailScreen(postId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
          state,
        ),
      ),
      GoRoute(path: '/feed', pageBuilder: (_, state) => _slideFadePage(const FeedScreen(), state)),
      GoRoute(path: '/post/create', pageBuilder: (_, state) => _slideFadePage(const CreatePostScreen(), state)),

      // Player
      GoRoute(path: '/subscriptions', pageBuilder: (_, state) => _slideFadePage(const SubscriptionsScreen(), state)),
      GoRoute(path: '/payment-history', pageBuilder: (_, state) => _slideFadePage(const PaymentHistoryScreen(), state)),
      GoRoute(path: '/notifications', pageBuilder: (_, state) => _slideFadePage(const NotificationsScreen(), state)),
      // One search for every section: /search?q=badminton&section=sports. Home passes its sections as extra.
      GoRoute(
        path: '/search',
        pageBuilder: (_, state) => _slideFadePage(
          SearchScreen(
            sections: state.extra is List ? [for (final s in state.extra as List) if (s is Map) Map<String, dynamic>.from(s)] : const [],
            initialQuery: state.uri.queryParameters['q'],
            initialSection: state.uri.queryParameters['section'],
          ),
          state,
        ),
      ),
      GoRoute(path: '/find-courts', pageBuilder: (_, state) => _slideFadePage(const FindCourtsScreen(), state)),
      GoRoute(path: '/not-on-kocourt', pageBuilder: (_, state) => _slideFadePage(NotOnKoCourtScreen(section: state.uri.queryParameters['section']), state)),
      GoRoute(path: '/reviews', pageBuilder: (_, state) => _slideFadePage(const ReviewsScreen(), state)),
      GoRoute(path: '/rewards', pageBuilder: (_, state) => _slideFadePage(const RewardsScreen(), state)),
      // Step 5: saved places and watched hours, and reminder choices (signed in).
      GoRoute(path: '/saved', pageBuilder: (_, state) => _slideFadePage(const SavedScreen(), state)),
      GoRoute(path: '/reminders', pageBuilder: (_, state) => _slideFadePage(const RemindersScreen(), state)),
      GoRoute(
        path: '/help',
        pageBuilder: (_, state) => _slideFadePage(HelpScreen(bookingId: int.tryParse(state.uri.queryParameters['booking'] ?? '')), state),
      ),
      GoRoute(
        path: '/help/:id',
        pageBuilder: (_, state) {
          final id = int.tryParse(state.pathParameters['id'] ?? '');
          return _slideFadePage(id == null ? const HelpScreen() : HelpChatScreen(chatId: id), state);
        },
      ),

      // Map
      GoRoute(path: '/games', pageBuilder: (_, state) => _slideFadePage(const MatchesScreen(), state)),
      // Games, events and classes: opened from the Sports part of Home.
      GoRoute(path: '/play', pageBuilder: (_, state) => _slideFadePage(const PlayScreen(), state)),

      // Chat (new system)
      // One inbox: People and Venues tabs. /messages opens it on Venues.
      GoRoute(path: '/chats', pageBuilder: (_, state) => _slideFadePage(const MessagesScreen(), state)),
      GoRoute(
        path: '/chats/:groupId',
        pageBuilder: (_, state) => _slideFadePage(
          GroupChatScreen(groupId: int.tryParse(state.pathParameters['groupId'] ?? '') ?? 0),
          state,
        ),
      ),
      GoRoute(
        path: '/chats/:groupId/info',
        pageBuilder: (_, state) => _slideFadePage(
          GroupInfoScreen(groupId: int.tryParse(state.pathParameters['groupId'] ?? '') ?? 0),
          state,
        ),
      ),

      // Legacy chat (booking-based)
      GoRoute(path: '/messages', pageBuilder: (_, state) => _slideFadePage(const MessagesScreen(initialTab: 1), state)),
      GoRoute(
        path: '/chat/:bookingId',
        pageBuilder: (_, state) => _slideFadePage(
          ChatScreen(bookingId: int.tryParse(state.pathParameters['bookingId'] ?? '') ?? 0),
          state,
        ),
      ),

      // Static
      GoRoute(path: '/faq', pageBuilder: (_, state) => _slideFadePage(const FaqScreen(), state)),
      GoRoute(path: '/terms', pageBuilder: (_, state) => _slideFadePage(const TermsScreen(), state)),
      GoRoute(path: '/privacy', pageBuilder: (_, state) => _slideFadePage(const PrivacyScreen(), state)),
      GoRoute(path: '/refund-policy', pageBuilder: (_, state) => _slideFadePage(const RefundCancellationScreen(), state)),
      GoRoute(path: '/contact', pageBuilder: (_, state) => _slideFadePage(const ContactSupportScreen(), state)),
    ],
  );
}
