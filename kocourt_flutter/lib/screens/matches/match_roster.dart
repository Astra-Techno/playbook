/// Extra seats the host asked for. The host already occupies one seat.
int matchSpotsLeft(int playersNeeded, int participantCount) {
  final needed = playersNeeded < 1 ? 1 : playersNeeded;
  final others = participantCount <= 0 ? 0 : participantCount - 1;
  final left = needed - others;
  return left < 0 ? 0 : left;
}

bool matchIsFull(int playersNeeded, int participantCount) =>
    matchSpotsLeft(playersNeeded, participantCount) == 0;

bool sameUser(dynamic a, dynamic b) {
  final left = int.tryParse('$a');
  final right = int.tryParse('$b');
  return left != null && left > 0 && left == right;
}

int? matchId(dynamic value) {
  final id = int.tryParse('$value');
  if (id == null || id < 1) return null;
  return id;
}

/// When the game starts, from the api's `date` and `start_time`, or null.
DateTime? matchStart(Map<String, dynamic> match) {
  final date = '${match['date'] ?? ''}'.trim();
  final time = '${match['start_time'] ?? ''}'.trim();
  if (date.isEmpty) return null;
  return DateTime.tryParse(time.isEmpty ? date : '$date $time');
}

/// A game whose start time has passed can no longer be joined, left or cancelled.
bool matchExpired(Map<String, dynamic> match, DateTime now) {
  final start = matchStart(match);
  return start != null && !start.isAfter(now);
}

/// Games still to come first (soonest on top), then expired ones (latest first).
List<Map<String, dynamic>> sortMatches(List<Map<String, dynamic>> matches, DateTime now) {
  final far = DateTime(9999);
  int byStart(Map<String, dynamic> a, Map<String, dynamic> b) => (matchStart(a) ?? far).compareTo(matchStart(b) ?? far);
  final upcoming = matches.where((m) => !matchExpired(m, now)).toList()..sort(byStart);
  final expired = matches.where((m) => matchExpired(m, now)).toList()..sort((a, b) => byStart(b, a));
  return [...upcoming, ...expired];
}
