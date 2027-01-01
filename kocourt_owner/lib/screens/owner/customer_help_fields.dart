import 'owner_copy.dart';

/// Customer help (step 6, docs/trust/TRUST.md): the words the business app shows for a help
/// chat from a customer. Kept apart from the screen so tests can check them.

/// What the customer asked about.
String helpTopicLabel(String? topic) => switch (topic) {
      'refund' => ot('Refund has not come'),
      'closed' => ot('Place closed or not ready'),
      'charge' => ot('Charged the wrong amount'),
      'change' => ot('Change or cancel'),
      _ => ot('Something else'),
    };

/// Waiting (for you), Answered or Solved.
String helpStatusLabel(String? status) => switch (status) {
      'open' => ot('Waiting for you'),
      'answered' => ot('Answered'),
      _ => ot('Solved'),
    };

/// Where the refund is, in the business's words.
String helpRefundStage(String? stage) => switch (stage) {
      'done' => ot('Refund in their account'),
      'problem' => ot('Refund needs a look'),
      'asked' => ot('Refund asked'),
      _ => ot('Refund sent to the bank'),
    };

/// Who wrote a message, as the business sees it.
String helpSender(String? side, String? customer) => switch (side) {
      'customer' => (customer ?? '').isEmpty ? ot('Customer') : customer!,
      'kocourt' => ot('Reservd help'),
      _ => ot('You'),
    };

/// The rows of GET /help/inbox, as maps.
List<Map<String, dynamic>> helpRows(Object? data) {
  final list = data is Map ? data['chats'] : null;
  if (list is! List) return const [];
  return [for (final r in list) if (r is Map) Map<String, dynamic>.from(r)];
}
