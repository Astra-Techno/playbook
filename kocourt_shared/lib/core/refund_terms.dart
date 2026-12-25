import 'player_copy.dart';

/// Refund terms at checkout as clock times: "Cancel before 6 AM today: full refund".
/// The policy comes with the payment quote. Same rules as the website's refundTerms.js.
/// Several separate games have no single clock time, so those say hours before each game.
List<String> refundLines(Map policy, {List<DateTime> starts = const [], DateTime? now, bool membership = false, num feePaise = 0}) {
  num n(String key) => num.tryParse('${policy[key]}') ?? 0;
  final at = now ?? DateTime.now();
  final lines = <String>[];
  if (membership) {
    lines.add(tr('Membership cancellations are reviewed by support'));
  } else if (policy['cancellation.enabled'] != true) {
    lines.add(tr('This venue does not allow cancellations by players'));
  } else {
    final full = n('cancellation.full_hours');
    final partial = n('cancellation.partial_hours');
    final percent = n('cancellation.partial_percent');
    final late = n('cancellation.late_percent');
    final hasPartial = percent > 0 && partial < full;
    if (starts.length == 1) {
      DateTime cut(num hours) => starts.first.subtract(Duration(minutes: (hours * 60).round()));
      final openFull = cut(full).isAfter(at);
      final openPartial = hasPartial && cut(partial).isAfter(at);
      if (openFull) lines.add(tr('Cancel before {0}: full refund', [trMoment(cut(full), now: at)]));
      if (openPartial) lines.add(tr('Cancel before {0}: {1}% refund', [trMoment(cut(partial), now: at), percent]));
      if (openFull || openPartial) {
        lines.add(late > 0 ? tr('After that: {0}% refund', [late]) : tr('After that: no refund'));
      } else {
        lines.add(late > 0 ? tr('If you cancel, you get {0}% back', [late]) : tr('No refund if you cancel: the game is too close'));
      }
    } else {
      lines.add(tr('Full refund up to {0} hours before each game', [full]));
      if (hasPartial) lines.add(tr('{0}% refund up to {1} hours before', [percent, partial]));
      lines.add(late > 0 ? tr('After that: {0}% refund', [late]) : tr('After that: no refund'));
    }
    if (feePaise > 0 && policy['cancellation.fee_refund'] == 'never') {
      lines.add(tr('The KoCourt fee is not refunded when you cancel'));
    } else if (feePaise > 0 && policy['cancellation.fee_refund'] == 'full_refund_only') {
      lines.add(tr('The KoCourt fee comes back only with a full refund'));
    }
  }
  lines.add(tr('If the venue cancels, you get the full amount back'));
  if (n('refund.expected_days') > 0) {
    lines.add(tr('Refunds reach your payment method in about {0} working days', [policy['refund.expected_days']]));
  }
  return lines;
}

/// When each game in a booking payload starts; back-to-back hours are one game.
List<DateTime> gameStarts(Map payload) {
  DateTime? time(Object? v) => DateTime.tryParse('${v ?? ''}'.replaceFirst(' ', 'T'));
  final slots = [
    for (final s in (payload['slots'] is List ? payload['slots'] as List : const []))
      if (s is Map && time(s['start_time']) != null) (start: time(s['start_time'])!, end: time(s['end_time'])),
  ]..sort((a, b) => a.start.compareTo(b.start));
  final starts = <DateTime>[];
  DateTime? end;
  for (final s in slots) {
    if (end == null || !s.start.isAtSameMomentAs(end)) starts.add(s.start);
    end = s.end;
  }
  return starts;
}
