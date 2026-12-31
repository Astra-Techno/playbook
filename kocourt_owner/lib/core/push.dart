import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../screens/owner/owner_copy.dart';
import 'new_orders.dart';

/// Where tapping a push (or a notice) takes the business, or null to stay put.
String? ownerNoticeRoute(Map<String, dynamic> n) {
  int? id(String key) {
    final v = int.tryParse('${n[key] ?? ''}');
    return v != null && v > 0 ? v : null;
  }

  final court = id('court_id');
  switch ('${n['type'] ?? ''}') {
    case 'booking':
    case 'cancellation':
      return court != null ? '/venues/$court/calendar' : '/venues';
    case 'checkin':
      // "Did Raju come?": that booking; several at one time: the day's calendar.
      if (id('booking_id') != null) return '/booking/${id('booking_id')}';
      return court != null ? '/venues/$court/calendar' : '/venues';
    case 'owner_day':
      return court != null ? '/venues/$court/calendar' : '/venues';
    case 'message':
      return id('booking_id') != null ? '/chat/${id('booking_id')}' : '/messages';
    case 'help':
      return id('help_id') != null ? '/help/${id('help_id')}' : '/notifications';
    case 'membership':
    case 'subscription':
      return court != null ? '/venues/$court/members' : '/venues';
    case 'tournament':
      return id('tournament_id') != null ? '/events/${id('tournament_id')}' : '/events';
    case 'payment_alert':
      return '/admin';
  }
  // Reviews, enquiries, appointments, visits, classes, licences and listing changes: the business.
  return court != null ? '/venues/$court' : '/notifications';
}

/// Push for businesses: only notices to the business (new bookings, cancellations, enquiries,
/// messages, approvals). A push that arrives while the app is open shows as a banner.
class OwnerPush {
  static void start(GoRouter router, AuthProvider auth, {ToastProvider? toast, NotificationsProvider? bell, NewOrders? orders}) {
    AppPush.start(
      openRoute: router.push,
      auth: auth,
      app: 'business',
      routeFor: ownerNoticeRoute,
      onOpenApp: (note) {
        final userId = auth.userId;
        if (bell != null && userId != null) bell.fetch(userId);
        // The new-order popup shows it (with View), so the same notice never shows twice.
        if (orders != null) {
          orders.checkNow();
          return;
        }
        if (toast == null || note.title.isEmpty) return;
        final route = note.route;
        toast.show(
          note.body.isEmpty ? note.title : '${note.title}: ${note.body}',
          actionLabel: route != null ? ot('View') : null,
          onAction: route != null ? () => router.push(route) : null,
        );
      },
    );
  }
}
