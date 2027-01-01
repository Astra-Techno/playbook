// Help (docs/trust/TRUST.md): which bookings to offer, the topics, quick answers and the
// refund card's words. Design: the step 6 Help and HelpChat boards.
import '../../core/lang.dart';

/// The topics a customer picks from, in the order shown.
const helpTopics = ['refund', 'closed', 'charge', 'change', 'other'];

String topicLabel(String topic) => switch (topic) {
      'refund' => tr('My refund has not come'),
      'closed' => tr('The place was closed or not ready'),
      'charge' => tr('I was charged the wrong amount'),
      'change' => tr('Change or cancel this booking'),
      _ => tr('Something else'),
    };

String? topicHint(String topic) => switch (topic) {
      'refund' => tr('See where it is, or ask us'),
      _ => null,
    };

/// Bookings to ask about: upcoming ones soonest first, then the last 30 days newest first. At most [max].
List<Map<String, dynamic>> helpBookings(List rows, DateTime now, {int max = 8}) {
  final upcoming = <(DateTime, Map<String, dynamic>)>[];
  final past = <(DateTime, Map<String, dynamic>)>[];
  for (final r in rows) {
    if (r is! Map) continue;
    final start = DateTime.tryParse('${r['start_time'] ?? ''}'.replaceFirst(' ', 'T'));
    if (start == null || int.tryParse('${r['id']}') == null) continue;
    final row = Map<String, dynamic>.from(r);
    if (start.isAfter(now)) {
      upcoming.add((start, row));
    } else if (now.difference(start).inDays <= 30) {
      past.add((start, row));
    }
  }
  upcoming.sort((a, b) => a.$1.compareTo(b.$1));
  past.sort((a, b) => b.$1.compareTo(a.$1));
  return [...upcoming, ...past].take(max).map((e) => e.$2).toList();
}

/// "Refund sent", "Refund asked", "Refund in your account", "Refund needs a look".
String refundStageLabel(String? stage) => switch (stage) {
      'done' => tr('Refund in your account'),
      'problem' => tr('Refund needs a look'),
      'asked' => tr('Refund asked'),
      _ => tr('Refund sent'),
    };

/// Who wrote a message, as the customer sees it.
String helpSideName(String side, String? placeName) => switch (side) {
      'kocourt' => tr('Reservd help'),
      'business' => (placeName ?? '').isEmpty ? tr('The place') : placeName!,
      _ => tr('You'),
    };

/// Quick answers shown under the topics: a question and its answer.
List<(String, String)> quickAnswers() => [
      (tr('When does my refund come?'),
          tr('A refund goes back to how you paid. Banks take 5 to 7 working days after Reservd sends it. Pick the booking above, then "My refund has not come" to see where it is.')),
      (tr('How do I cancel?'),
          tr('In Bookings, tap the booking, then Cancel booking. Its ticket shows how much comes back if you cancel now.')),
      (tr('Show my ticket'), tr('Your tickets are in Bookings. Show the QR code at the desk.')),
    ];
