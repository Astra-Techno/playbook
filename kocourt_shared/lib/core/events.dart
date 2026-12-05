import 'format.dart';

/// Event kinds (the server's TournamentDraft::KINDS) with their labels. Both apps use these.
const eventKinds = {
  'tournament': 'Tournament',
  'run': 'Run',
  'camp': 'Camp',
  'trial': 'Selection trial',
  'other': 'Other',
};

String eventKindLabel(Object? kind) => eventKinds['${kind ?? ''}'] ?? 'Tournament';

/// What a player's entry means, in one line.
String eventEntryMessage(Object? state, {Object? fee, bool payAtEvent = false}) {
  final amount = num.tryParse('${fee ?? 0}') ?? 0;
  switch ('${state ?? ''}') {
    case 'confirmed':
      return "You're in.";
    case 'pending_approval':
      return payAtEvent && amount > 0
          ? 'Spot requested. Pay ${rupees(amount)} at the event and the organiser confirms you.'
          : 'Waiting for the organiser to confirm you.';
    case 'pending':
      return 'Spot held. Complete the payment to confirm it.';
    case 'waitlisted':
      return "You're on the waitlist. We'll tell you if a spot opens.";
    default:
      return '';
  }
}

/// "12 left", "Full", or null when the class has no limit (capacity 0).
String? eventSpotsLeft(Object? capacity, Object? taken) {
  final cap = int.tryParse('${capacity ?? 0}') ?? 0;
  if (cap <= 0) return null;
  final left = cap - (int.tryParse('${taken ?? 0}') ?? 0);
  return left <= 0 ? 'Full' : '$left left';
}

/// Partner names from a box with one name per line: trimmed, blanks and repeats dropped.
List<String> entryPartners(String text) {
  final seen = <String>{};
  return [
    for (final line in text.split(RegExp(r'[\n,]')))
      if (line.trim().isNotEmpty && seen.add(line.trim().toLowerCase())) line.trim(),
  ];
}

/// Why a doubles or team entry is not ready, or null when it is.
String? entryProblem(String format, List<String> partners) {
  if (format == 'doubles' && partners.length != 1) return "Add your partner's name.";
  if (format == 'team' && (partners.isEmpty || partners.length > 12)) return 'Add 1 to 12 players besides you.';
  return null;
}

/// "Free" or the lowest fee as rupees.
String eventFeeLabel(Object? fee) {
  final amount = num.tryParse('${fee ?? ''}');
  return amount == null || amount <= 0 ? 'Free' : rupees(amount);
}

/// The organiser unpublished the event (back to draft). Lists without a status are published.
bool eventTakenDown(Map<String, dynamic> event) => event['status'] != null && '${event['status']}' != 'published';

/// Why an event no longer takes entries, or null while it does. Entries close at the
/// registration deadline, or at the start when there is none (the server checks the same).
String? eventEntriesClosed(Map<String, dynamic> event, DateTime now) {
  if (eventTakenDown(event)) return 'Not taking entries';
  DateTime? at(Object? value) => DateTime.tryParse('${value ?? ''}');
  final end = at(event['end_time']) ?? at(event['start_time']);
  if (end != null && !end.isAfter(now)) return 'This event is over';
  final cutoff = at(event['registration_deadline']) ?? at(event['start_time']);
  if (cutoff != null && !cutoff.isAfter(now)) return 'Registration closed';
  return null;
}
