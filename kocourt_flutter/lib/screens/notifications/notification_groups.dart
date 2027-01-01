import '../../core/lang.dart';

/// Matchday: notifications grouped per venue and day ("Kick Arena · Today · 3 updates").
/// Notifications without a venue (chat, account) stay on their own. Order follows the
/// newest notification in each group.
class NotificationGroup {
  NotificationGroup(this.courtName, this.day, this.items);
  final String? courtName;
  final String day; // "YYYY-MM-DD", or '' when unknown
  final List<Map<String, dynamic>> items;

  bool get single => items.length == 1;
}

List<NotificationGroup> groupNotifications(List<Map<String, dynamic>> list) {
  final byKey = <String, NotificationGroup>{};
  final order = <String>[];
  for (final n in list) {
    final created = '${n['created_at'] ?? ''}';
    final day = created.length >= 10 ? created.substring(0, 10) : '';
    final court = n['court_id'];
    final key = court == null || '$court'.isEmpty || day.isEmpty ? 'one:${n['id']}' : 'court:$court|$day';
    final group = byKey[key];
    if (group == null) {
      byKey[key] = NotificationGroup(n['court_name'] as String?, day, [n]);
      order.add(key);
    } else {
      group.items.add(n);
    }
  }
  return [for (final k in order) byKey[k]!];
}

/// "Today", "Yesterday" or "Tue 25 Nov" for a group's day.
String groupDayLabel(String day, DateTime now) {
  final d = DateTime.tryParse(day);
  if (d == null) return '';
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return tr('Today');
  if (diff == 1) return tr('Yesterday');
  final days = [tr('Mon'), tr('Tue'), tr('Wed'), tr('Thu'), tr('Fri'), tr('Sat'), tr('Sun')];
  final months = [tr('Jan'), tr('Feb'), tr('Mar'), tr('Apr'), tr('May'), tr('Jun'), tr('Jul'), tr('Aug'), tr('Sep'), tr('Oct'), tr('Nov'), tr('Dec')];
  return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';
}

/// Where tapping a notification takes the player, or null when there is nowhere to go.
/// Works for the notifications list and for push data (which may carry a group or booking id).
String? notificationRoute(Map<String, dynamic> n) {
  int? id(String key) {
    final v = int.tryParse('${n[key] ?? ''}');
    return v != null && v > 0 ? v : null;
  }

  switch ('${n['type'] ?? ''}') {
    case 'booking_invite':
    case 'squad_payment':
      // Added to someone else's game: their booking is not in your list, so open its pass.
      return id('booking_id') != null ? '/booking-confirmation/${id('booking_id')}' : '/bookings';
    case 'booking':
      // A paid booking's push carries it: open its ticket.
      return id('booking_id') != null ? '/booking-confirmation/${id('booking_id')}' : '/bookings';
    case 'refund':
      return '/payment-history';
    case 'cancellation':
    case 'invite':
    case 'slot_chat':
      return '/bookings';
    case 'match_join':
      return '/games';
    case 'enquiry':
      return '/enquiries';
    case 'balance':
      // A hall booking's balance or the day before it: its ticket.
      return id('payment_id') != null ? '/hall-booking/${id('payment_id')}' : '/bookings';
    case 'chat':
    case 'chat_group':
    case 'chat_message':
      return id('group_id') != null ? '/chats/${id('group_id')}' : '/chats';
    case 'message':
      return id('booking_id') != null ? '/chat/${id('booking_id')}' : '/messages';
    case 'tournament':
      return id('tournament_id') != null ? '/events/${id('tournament_id')}' : '/events';
    case 'membership':
    case 'subscription':
      return '/subscriptions';
    case 'help':
      return id('help_id') != null ? '/help/${id('help_id')}' : '/help';
  }
  final court = id('court_id');
  return court != null ? '/courts/$court' : null;
}
