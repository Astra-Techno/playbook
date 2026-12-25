import 'dart:math' show min;

import 'slot_block.dart' show slotStartHasPassed;

/// "Pick the time, then the court" for one venue and one day, from GET /courts/day-board.
/// Same rules as the website's frontend/src/utils/dayBoard.js. Pure; tested in test/day_board_test.dart.

enum HourState { past, free, members, full }

/// Whether the player's membership opens a peak band ('morning' or 'evening').
typedef Covers = bool Function(String band);

bool _noCover(String band) => false;

class HourRow {
  const HourRow({required this.hour, required this.state, this.free = 0, this.from, this.price = 0, this.varies = false, this.left});

  final int hour;
  final HourState state;

  /// Courts this player can book at this hour.
  final int free;

  /// The lowest price among them; null when none is free.
  final double? from;

  /// The lowest price of the hour, free or not, so the price band has no gaps.
  final double price;

  /// Courts cost different amounts at this hour, so [price] reads "from".
  final bool varies;

  /// Places left when the venue is one shared space (a gym or pool).
  final int? left;
}

class CourtOption {
  const CourtOption({required this.id, required this.name, required this.taken, required this.locked, required this.total, this.left});

  /// Null when the venue is one court without spaces.
  final int? id;
  final String name;

  /// Chosen hours this court is not free for, and those kept for members.
  final List<int> taken;
  final List<int> locked;
  final double total;
  final int? left;

  bool get free => taken.isEmpty && locked.isEmpty;
}

List<Map> _spaces(Map? board) => [for (final s in (board?['spaces'] as List? ?? const [])) if (s is Map) s];

Map? _slotAt(Map space, int hour) {
  for (final s in (space['slots'] as List? ?? const [])) {
    if (s is Map && '${s['hour']}' == '$hour') return s;
  }
  return null;
}

double _price(Map? slot) => double.tryParse('${slot?['price'] ?? ''}') ?? 0;
int? _left(Map? slot) => int.tryParse('${slot?['left'] ?? ''}');
bool _isFree(Map? slot) => slot?['free'] == true;
bool _open(Map? slot, Covers covers) => slot?['members'] == null || covers('${slot!['members']}');

/// One row per bookable hour of the day.
List<HourRow> hourRows(Map? board, {required String date, required DateTime now, Covers covers = _noCover}) {
  final spaces = _spaces(board);
  return [
    for (final h in (board?['hours'] as List? ?? const []))
      if (int.tryParse('$h') case final int hour) _row(spaces, hour, slotStartHasPassed(date, hour, now), covers),
  ];
}

HourRow _row(List<Map> spaces, int hour, bool past, Covers covers) {
  final all = [for (final s in spaces) ?_slotAt(s, hour)];
  final free = all.where(_isFree).toList();
  final mine = free.where((s) => _open(s, covers)).toList();
  return HourRow(
    hour: hour,
    state: past
        ? HourState.past
        : mine.isNotEmpty
            ? HourState.free
            : free.isNotEmpty
                ? HourState.members
                : HourState.full,
    free: mine.length,
    from: mine.isEmpty ? null : mine.map(_price).reduce(min),
    price: all.isEmpty ? 0 : all.map(_price).reduce(min),
    varies: all.map(_price).toSet().length > 1,
    left: spaces.length == 1 && mine.isNotEmpty ? _left(mine.first) : null,
  );
}

/// Every court for the chosen hours: its total, or the hours that stop it.
List<CourtOption> courtsFor(Map? board, List<int> hours, {Covers covers = _noCover}) {
  if (hours.isEmpty) return const [];
  return [
    for (final space in _spaces(board))
      () {
        final slots = {for (final h in hours) h: _slotAt(space, h)};
        final lefts = [for (final s in slots.values) ?_left(s)];
        return CourtOption(
          id: int.tryParse('${space['id'] ?? ''}'),
          name: '${space['name'] ?? ''}',
          taken: [for (final h in hours) if (!_isFree(slots[h])) h],
          locked: [for (final h in hours) if (_isFree(slots[h]) && !_open(slots[h], covers)) h],
          total: slots.values.fold(0, (sum, s) => sum + _price(s)),
          left: lefts.isEmpty ? null : lefts.reduce(min),
        );
      }(),
  ];
}

/// The court to have ticked for these hours: the one already chosen while it is free, or
/// the only one that is. With several free the player picks, so this is null.
CourtOption? courtToTick(List<CourtOption> courts, int? chosenId) {
  final free = courts.where((c) => c.free).toList();
  if (chosenId != null) {
    for (final c in free) {
      if (c.id == chosenId) return c;
    }
  }
  return free.length == 1 ? free.first : null;
}

/// The next hour after [hour] with a free court, or null.
int? nextFreeAfter(List<HourRow> rows, int hour) {
  for (final r in rows) {
    if (r.hour > hour && r.state == HourState.free) return r.hour;
  }
  return null;
}

/// Start and end of one hour as the server wants them; 11 PM ends on the next day.
({String start, String end}) hourWindow(String date, int hour) {
  String two(int n) => n.toString().padLeft(2, '0');
  if (hour < 23) return (start: '$date ${two(hour)}:00:00', end: '$date ${two(hour + 1)}:00:00');
  final d = DateTime.parse(date);
  final next = DateTime(d.year, d.month, d.day + 1);
  return (start: '$date 23:00:00', end: '${next.year}-${two(next.month)}-${two(next.day)} 00:00:00');
}

/// What one court costs at one hour (the server quote is the real price).
double courtHourPrice(Map? board, int? courtId, int hour) {
  for (final s in _spaces(board)) {
    if (int.tryParse('${s['id'] ?? ''}') == courtId) return _price(_slotAt(s, hour));
  }
  return 0;
}
