// Saved places, "Tell me when it frees up", Book again and reminder choices: the rules apart from the
// widgets (step 5 Saved and Reminders boards, docs/discovery/DISCOVERY.md).
// Server: GET /favorites?full=1, GET/DELETE /watches, POST /places/{id}/watch, GET /explore/again, GET/POST /me/reminders.
import 'package:kocourt_shared/core/format.dart';

import '../../core/lang.dart';
import '../home/sections_logic.dart';

/// The section chips over Saved: All first, then each section that has a saved place, with how many.
List<(String key, String label, int count)> savedChips(List<Map<String, dynamic>> places) {
  final counts = <String, int>{};
  for (final p in places) {
    final s = '${p['section'] ?? 'sports'}';
    counts[s] = (counts[s] ?? 0) + 1;
  }
  return [
    ('all', tr('All'), places.length),
    for (final e in counts.entries) (e.key, sectionTab(e.key), e.value),
  ];
}

List<Map<String, dynamic>> savedIn(List<Map<String, dynamic>> places, String chip) =>
    chip == 'all' ? places : places.where((p) => '${p['section'] ?? 'sports'}' == chip).toList();

DateTime? _day(Object? ymd) => DateTime.tryParse('${ymd ?? ''}');

/// "6 – 8 PM" for hours 18 to 20.
String hoursLabel(int start, int end) => clockRange('$start:00', '$end:00');

/// "Sat 4 Jan · 6 – 8 PM · any court", "Today · 7 – 8 PM · Court A".
String watchLine(Map w, {DateTime? now}) {
  final day = _day(w['day']);
  final start = int.tryParse('${w['start_hour']}') ?? 0;
  final end = int.tryParse('${w['end_hour']}') ?? start + 1;
  final court = '${w['sub_court'] ?? ''}'.trim();
  return [
    if (day != null) trDay(day, now: now),
    hoursLabel(start, end),
    court.isEmpty ? tr('any court') : court,
  ].join(' · ');
}

bool watchTold(Map w) => w['state'] == 'told';

/// The full weekday ("Tuesday") a Book again card names.
String fullWeekday(DateTime d) => tr(const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][d.weekday - 1]);

/// "Tuesday 6 PM at Smash Arena?"
String againTitle(Map a) {
  final day = _day(a['date']);
  final at = clock(a['start']);
  return trf('{0} {1} at {2}?', [day == null ? '' : fullWeekday(day), at, '${a['venue'] ?? ''}']);
}

/// "You played there 3 times in the last 5 weeks. Court A is free."
String againLine(Map a) {
  final weeks = int.tryParse('${a['weeks']}') ?? 2;
  final played = trf('You played there {0} times in the last 5 weeks.', [weeks]);
  final court = '${a['sub_court'] ?? ''}'.trim();
  return [played, court.isEmpty ? tr('A court is free.') : trf('{0} is free.', [court])].where((s) => s.isNotEmpty).join(' ');
}

/// "Book ₹320": the offer price when an offer covers that hour.
String againButton(Map a) {
  final offer = a['offer_price'];
  final price = offer is num && offer > 0 ? offer : a['price'];
  return price is num && price > 0 ? trf('Book {0}', [rupees(price)]) : tr('Book');
}

/// Where Book again opens: the court on that date with those hours (and that court) picked.
String againLink(Map a) {
  final start = DateTime.tryParse('${a['start']}'.replaceFirst(' ', 'T'));
  final hours = int.tryParse('${a['hours']}') ?? 1;
  final q = <String, String>{
    'date': '${a['date']}',
    if (start != null) 'hour': '${start.hour}',
    if (hours > 1) 'hours': '$hours',
    if (a['sub_court_id'] != null) 'space': '${a['sub_court_id']}',
  };
  return Uri(path: '/courts/${a['court_id']}', queryParameters: q).toString();
}

/// The key a "Not now" is kept under, so the same suggestion stays hidden and the next one shows.
String againKey(Map a) => '${a['court_id']}:${a['date']}:${a['start']}';

/// "Off", "1 hour before", "2 hours before", "4 hours before", "1 day before".
String leadLabel(int minutes) => switch (minutes) {
      0 => tr('Off'),
      60 => tr('1 hour before'),
      1440 => tr('1 day before'),
      _ => trf('{0} hours before', [minutes ~/ 60]),
    };

const reminderLeads = [0, 60, 120, 240, 1440];
