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

/// "Free" or the lowest fee as rupees.
String eventFeeLabel(Object? fee) {
  final amount = num.tryParse('${fee ?? ''}');
  return amount == null || amount <= 0 ? 'Free' : rupees(amount);
}
