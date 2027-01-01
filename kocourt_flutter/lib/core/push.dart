import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../screens/notifications/notification_groups.dart';
import 'lang.dart';

/// Push for customers: customer notices only (business ones go to KoCourt Partner). A push that
/// arrives while the app is open shows as a banner with Open, and the bell's count refreshes.
class PlayerPush {
  static void start(GoRouter router, AuthProvider auth, {ToastProvider? toast, NotificationsProvider? bell}) {
    AppPush.start(
      openRoute: router.push,
      auth: auth,
      app: 'customer',
      routeFor: notificationRoute,
      onOpenApp: (note) {
        final userId = auth.userId;
        if (bell != null && userId != null) bell.fetch(userId);
        if (toast == null || note.title.isEmpty) return;
        final route = note.route;
        toast.show(
          note.body.isEmpty ? note.title : '${note.title}: ${note.body}',
          actionLabel: route != null ? tr('View') : null,
          onAction: route != null ? () => router.push(route) : null,
        );
      },
    );
  }
}
