import 'package:flutter/painting.dart' show Color;
// Home's main menu (sections near the customer) and the Upcoming strip. Plain logic, no
// widgets, so it is unit-tested. Replies come from GET /explore/sections and
// GET /explore/upcoming (backend/src/Controllers/ExploreController.php).

import 'package:kocourt_shared/kocourt_shared.dart' show rupees, clockRange, clock;
import '../places/class_logic.dart' show dayInLine;
import '../../core/lang.dart';

/// The sections the menu shows before the server answers, or when it can't: sports always.
// A getter, so the labels follow the chosen language.
List<Map<String, dynamic>> get fallbackSections => [
  {'key': 'sports', 'label': tr('Sports and fitness'), 'count': 0, 'kinds': []},
];

/// Short menu words for the sections (the server's labels are longer, for headings).
String sectionTab(String key) =>
    {
      'foryou': tr('For you'),
      'sports': tr('Sports'),
      'venues': tr('Halls'),
      'events': tr('Wedding services'),
      'vehicles': tr('Vehicles'),
      'home': tr('Home services'),
      'beauty': tr('Beauty'),
      'health': tr('Health'),
      'learning': tr('Classes'),
      'repairs': tr('Repairs'),
      'everyday': tr('Everyday'),
      'pets': tr('Pets'),
    }[key] ??
    key;

/// The sections of a reply, sports always first so the app is never empty.
List<Map<String, dynamic>> sectionRows(Object? reply) {
  final list = reply is Map ? reply['sections'] : null;
  final rows = <Map<String, dynamic>>[
    for (final s in (list is List ? list : const []))
      if (s is Map && s['key'] != null) Map<String, dynamic>.from(s),
  ];
  if (!rows.any((s) => s['key'] == 'sports')) rows.insert(0, Map<String, dynamic>.from(fallbackSections.first));
  return rows;
}

/// The kinds of business a section has nearby ('caterer', 'photographer'…), in the server's order.
List<String> sectionKinds(Map? section) => [
  for (final k in (section?['kinds'] as List? ?? const []))
    if (k is Map && k['key'] != null) '${k['key']}',
];

/// The section to open: the saved one while it is still in the menu, else the first.
String pickSection(String? saved, List<Map<String, dynamic>> sections) {
  if (saved != null && sections.any((s) => s['key'] == saved)) return saved;
  return sections.isEmpty ? 'sports' : '${sections.first['key']}';
}

/// The items of GET /explore/upcoming.
List<Map<String, dynamic>> upcomingRows(Object? reply) {
  final list = reply is Map ? reply['items'] : null;
  return [
    for (final i in (list is List ? list : const []))
      if (i is Map && i['kind'] != null) Map<String, dynamic>.from(i),
  ];
}

DateTime? _at(Object? v) => DateTime.tryParse('${v ?? ''}'.replaceFirst(' ', 'T'));

/// What an Upcoming card says: a top line (what to do, or when), the venue, a detail line,
/// whether it needs the customer now, and where tapping goes.
({String top, String title, String line, bool urgent, String? route}) upcomingCard(Map item, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final start = _at(item['start']);
  final end = _at(item['end']);
  final venue = '${item['venue'] ?? ''}';
  String when() => start == null ? '' : trDay(start, now: n);
  switch ('${item['kind']}') {
    case 'quote':
      final until = _at(item['expires_at']);
      return (
        top: tr('Price ready · pay to book'),
        title: venue,
        line: [if (item['price'] != null) rupees(item['price']), if (until != null) trf('held until {0}', [trDay(until, now: n)])].join(' · '),
        urgent: true,
        route: '/enquiries',
      );
    case 'day':
      final balance = item['balance'] is Map ? item['balance'] as Map : null;
      final due = _at(balance?['due_at']);
      final dueSoon = due != null && due.difference(n).inDays < 7;
      final event = '${item['event_type'] ?? ''}'.trim();
      final sessions = int.tryParse('${item['sessions'] ?? 1}') ?? 1;
      final service = item['model'] == 'quote';
      final unit = service ? (sessions == 1 ? 'date' : 'dates') : (sessions == 1 ? 'session' : 'sessions');
      return (
        top: balance != null && dueSoon ? (due.isBefore(n) ? tr('Balance overdue') : trf('Balance due {0}', [trDay(due, now: n)])) : when(),
        title: venue,
        line: [
          if (event.isNotEmpty) event,
          if (sessions > 1) '$sessions $unit' else if (start != null && end != null) clockRange(start, end),
          if (balance != null) '${rupees(balance['amount'])} balance',
        ].join(' · '),
        urgent: balance != null && dueSoon,
        route: item['payment_id'] != null ? '/hall-booking/${item['payment_id']}' : '/bookings',
      );
    case 'appointment':
      return (
        top: when(),
        title: venue,
        line: [
          if (start != null && end != null) clockRange(start, end),
          if ('${item['services'] ?? ''}'.isNotEmpty) '${item['services']}',
          if (item['total'] != null) trf('{0} at the shop', [rupees(item['total'])]),
        ].join(' · '),
        urgent: false,
        route: item['appointment_id'] != null ? '/appointments/${item['appointment_id']}' : '/bookings',
      );
    case 'visit':
      // A home service coming to the customer: the arrival window leads.
      return (
        top: item['attendance'] == 'on_the_way' ? tr('On the way now') : when(),
        title: venue,
        line: [
          if (start != null && end != null) trf('arrives {0}', [clockRange(start, end)]),
          if ('${item['services'] ?? ''}'.isNotEmpty) '${item['services']}',
          if (item['total'] != null) trf('{0} after the work', [rupees(item['total'])]),
        ].join(' · '),
        urgent: item['attendance'] == 'on_the_way',
        route: item['visit_id'] != null ? '/visits/${item['visit_id']}' : '/bookings',
      );
    case 'class':
      // A fee due soon leads; otherwise the next class.
      final due = _at(item['due_on']);
      final fee = '${item['fee_state']}';
      final owing = fee == 'due' || fee == 'overdue' || (due != null && due.difference(n).inDays < 2 && fee != 'paid');
      return (
        top: fee == 'overdue' ? tr('Fee overdue') : (owing && due != null ? trf('Fee due {0}', [dayInLine(due, now: n)]) : when()),
        title: venue,
        line: [
          if ('${item['batch'] ?? ''}'.isNotEmpty) '${item['batch']}',
          if ('${item['student'] ?? ''}'.isNotEmpty) '${item['student']}',
          if (owing && item['fee'] != null) trf('{0} at the class', [rupees(item['fee'])]) else if (start != null && end != null) clockRange(start, end),
        ].join(' · '),
        urgent: fee == 'overdue',
        route: item['student_id'] != null ? '/classes/${item['student_id']}' : '/bookings',
      );
    default:
      return (
        top: when(),
        title: venue,
        line: start != null && end != null ? clockRange(start, end) : '',
        urgent: false,
        route: item['booking_id'] != null ? '/booking-confirmation/${item['booking_id']}' : '/bookings',
      );
  }
}

/// Everyday words that point to a section, for Home's search ("haircut" is Beauty).
const _sectionWords = {
  'beauty': ['salon', 'haircut', 'hair', 'parlour', 'parlor', 'spa', 'makeup', 'facial', 'shave'],
  'home': ['ac', 'plumber', 'electrician', 'carpenter', 'ro', 'pest', 'clean', 'paint', 'repair'],
  'venues': ['hall', 'mahal', 'marriage', 'wedding', 'party', 'function', 'farm', 'mandapam'],
  'events': ['caterer', 'catering', 'food', 'photo', 'video', 'decoration', 'decor', 'stage', 'nadaswaram', 'mehendi', 'makeup'],
  'health': ['doctor', 'dentist', 'clinic', 'physio', 'lab', 'scan'],
  'learning': ['class', 'tuition', 'dance', 'music', 'abacus', 'coaching', 'silambam', 'yoga', 'swim'],
  'sports': ['badminton', 'turf', 'football', 'cricket', 'court', 'tennis', 'gym', 'pickleball', 'nets', 'game'],
  'vehicles': ['bike', 'car', 'scooter', 'service', 'wash', 'tyre', 'battery', 'towing'],
  'repairs': ['mobile', 'phone', 'tv', 'laptop', 'fridge', 'washing', 'repair'],
  'everyday': ['tailor', 'laundry', 'iron', 'xerox', 'print', 'key'],
  'pets': ['pet', 'dog', 'cat', 'vet', 'grooming'],
};

/// Home search: sections and kinds near the customer whose name, Tamil name or everyday
/// words match [query]. An empty query lists every section.
List<({String label, String section})> searchSections(List<Map<String, dynamic>> sections, String query) {
  final q = query.trim().toLowerCase();
  final out = <({String label, String section})>[];
  final seen = <String>{};
  void add(String label, String section) {
    if (seen.add('$section|$label')) out.add((label: label, section: section));
  }

  for (final s in sections) {
    final key = '${s['key']}';
    final names = [sectionTab(key), '${s['label'] ?? ''}', '${s['label_ta'] ?? ''}'];
    if (q.isEmpty || names.any((n) => n.toLowerCase().contains(q)) || (_sectionWords[key] ?? const []).any((w) => w.startsWith(q) || q.startsWith(w))) {
      add(sectionTab(key), key);
    }
    if (q.isEmpty) continue;
    for (final k in (s['kinds'] as List? ?? const [])) {
      if (k is! Map) continue;
      final label = '${k['label'] ?? ''}', ta = '${k['label_ta'] ?? ''}';
      if (label.toLowerCase().contains(q) || (ta.isNotEmpty && ta.contains(q))) add(inTamil && ta.isNotEmpty ? ta : label, key);
    }
  }
  return out;
}

/// Home's rows across every section, from GET /explore/near: (popular, freeNow), each a list of cards.
({List<Map<String, dynamic>> popular, List<Map<String, dynamic>> freeNow}) nearRows(Object? reply) {
  List<Map<String, dynamic>> rows(Object? v) =>
      v is List ? [for (final r in v) if (r is Map) Map<String, dynamic>.from(r)] : <Map<String, dynamic>>[];
  final data = reply is Map ? reply : const {};
  return (popular: rows(data['popular']), freeNow: rows(data['free_now']));
}

/// "Free 9 AM", "Free today", "Tomorrow 9 AM", "Free tomorrow": when a card from /explore/near has room.
String freeWhenLine(Map item, {DateTime? now}) {
  final free = item['free'];
  if (free is! Map) return '';
  final at = free['at'] == null ? '' : clock(free['at']);
  final day = int.tryParse('${free['day']}') ?? 0;
  // Further on (a section's "This weekend"): the weekday, "Sat 9 AM" or "Free Sat".
  if (day > 1) {
    final n = now ?? DateTime.now();
    final weekday = trWeekday(DateTime(n.year, n.month, n.day + day));
    return at.isEmpty ? trf('Free {0}', [weekday]) : '$weekday $at';
  }
  if (day == 1) return at.isEmpty ? tr('Free tomorrow') : trf('Tomorrow {0}', [at]);
  return at.isEmpty ? tr('Free today') : trf('Free {0}', [at]);
}

/// The days a section landing's free row can show, and what the server calls them.
const sectionFreeDays = ['today', 'tomorrow', 'weekend'];

/// The free row's chip for [day] and its heading.
String sectionDayChip(String day) => switch (day) {
  'tomorrow' => tr('Tomorrow'),
  'weekend' => tr('This weekend'),
  _ => tr('Today'),
};

String sectionFreeTitle(String day) => switch (day) {
  'tomorrow' => tr('Free tomorrow'),
  'weekend' => tr('Free this weekend'),
  _ => tr('Free right now'),
};

/// Classes run in batches: a class section has no free row.
bool sectionHasFreeRow(String section) => section != 'learning' && section != 'sports';

/// A section list's sorts, as the server names them, with their chip labels.
const sectionSorts = ['nearby', 'rating', 'price'];

String sectionSortLabel(String sort) => switch (sort) {
  'rating' => tr('Best rated'),
  'price' => tr('Lowest price'),
  _ => tr('Nearby'),
};

/// "★ 4.5 (12)" for a card with reviews, '' without.
String ratingLine(Map item) {
  final r = num.tryParse('${item['rating'] ?? ''}');
  if (r == null) return '';
  final n = int.tryParse('${item['reviews'] ?? ''}') ?? 0;
  return n > 0 ? '★ $r ($n)' : '★ $r';
}

/// "₹500 an hour", "from ₹150", "₹299 a visit", "₹800 a month", "from ₹35,000": a card's price, or ''.
String nearPriceLine(Map item) {
  final price = item['from_price'];
  if (price == null || (num.tryParse('$price') ?? 0) <= 0) return '';
  final r = rupees(price);
  return switch ('${item['unit']}') {
    'hour' => trf('{0} an hour', [r]),
    'visit' => trf('{0} a visit', [r]),
    'month' => trf('{0} a month', [r]),
    _ => trf('from {0}', [r]),
  };
}

/// The kind on a card, in the customer's language: "Salon", "Badminton"…
String nearKind(Map item) => '${(inTamil ? item['kind_ta'] : null) ?? item['kind'] ?? ''}';

/// The greeting at the top of a section: what the page is for, with the customer's first
/// name where it reads well ("Plan your event, Ravi"); the same line without it when signed out.
String sectionGreeting(String section, String first) {
  final (named, plain) = switch (section) {
    'sports' => ('Game on, {0}', 'Find your game'),
    'venues' => ('Plan your event, {0}', 'Plan your event'),
    'events' => ('Make it a day to remember', 'Make it a day to remember'),
    'beauty' => ('Look your best, {0}', 'Look your best'),
    'home' || 'repairs' => ('Get it fixed today', 'Get it fixed today'),
    'health' => ('Take care, {0}', 'Take care'),
    'learning' => ('Learn something new', 'Learn something new'),
    'vehicles' => ('Keep it running, {0}', 'Keep it running'),
    _ => ('Hello, {0}', 'What do you need today?'),
  };
  return first.trim().isEmpty ? tr(plain) : trf(named, [first.trim()]);
}

/// The rest of Home, from GET /explore/home: banners and collections (set by admins),
/// trending (booked most this week) and top rated.
({
  List<Map<String, dynamic>> banners,
  List<Map<String, dynamic>> collections,
  List<Map<String, dynamic>> trending,
  List<Map<String, dynamic>> topRated,
}) homeRows(Object? reply) {
  List<Map<String, dynamic>> rows(Object? v) =>
      v is List ? [for (final r in v) if (r is Map) Map<String, dynamic>.from(r)] : <Map<String, dynamic>>[];
  final data = reply is Map ? reply : const {};
  return (
    banners: rows(data['banners']).where((b) => '${b['title'] ?? ''}'.trim().isNotEmpty).toList(),
    collections: rows(data['collections']).where((c) => '${c['title'] ?? ''}'.trim().isNotEmpty).toList(),
    trending: rows(data['trending']),
    topRated: rows(data['top_rated']),
  );
}

/// A Home card's words in the reader's language: `<field>_ta` in Tamil when the admin gave one.
String cardText(Map<String, dynamic> card, String field) {
  final en = '${card[field] ?? ''}'.trim();
  final ta = '${card['${field}_ta'] ?? ''}'.trim();
  return inTamil && ta.isNotEmpty ? ta : en;
}

/// The two colours of a Home card's gradient, by the tone an admin chose (navy when unknown).
List<Color> cardTone(Object? tone) => switch ('$tone') {
      'blue' => const [Color(0xFF2E5C9A), Color(0xFF1B3A6B)],
      'bronze' => const [Color(0xFFA86A1C), Color(0xFF6E4110)],
      'wine' => const [Color(0xFF8A2846), Color(0xFF5A1E2E)],
      'green' => const [Color(0xFF1F7A55), Color(0xFF14523A)],
      'plum' => const [Color(0xFF5B3A7A), Color(0xFF2D1B3D)],
      _ => const [Color(0xFF22396B), Color(0xFF16284C)],
    };

/// "Booked 12 times this week" for a trending card, or '' when it was not booked.
String bookedLine(Object? n) {
  final count = n is num ? n.toInt() : int.tryParse('$n') ?? 0;
  if (count <= 0) return '';
  return count == 1 ? tr('Booked once this week') : trf('Booked {0} times this week', [count]);
}

/// "12 places" under a collection (near the customer), or '' when the count is unknown or zero.
String collectionCountLine(Object? n) {
  final count = n is num ? n.toInt() : int.tryParse('$n') ?? 0;
  if (count <= 0) return '';
  return count == 1 ? tr('1 place') : trf('{0} places', [count]);
}
