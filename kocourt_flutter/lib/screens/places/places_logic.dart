/// Plain logic for halls, farm houses and studios in the player app: card facts, search
/// filters, the month grid, enquiry bodies and words. No widgets, so it is unit tested.
library;

import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

/// Kinds of place booked by the session (the server's BusinessCategory "session" model).
final sessionKinds = ['hall', 'farmhouse', 'studio', 'community_hall', 'temple_hall'];

bool isSessionPlace(Object? category) => sessionKinds.contains('$category');

/// Category entries from GET /places/categories that are booked by the session.
List<Map<String, dynamic>> placeKinds(Object? reply) {
  final list = reply is Map ? reply['categories'] : null;
  if (list is! List) return [];
  return [
    for (final c in list)
      if (c is Map && c['model'] == 'session') Map<String, dynamic>.from(c),
  ];
}

/// Short tab labels for the kinds of place.
String kindTab(String key) =>
    {'hall': tr('Halls'), 'farmhouse': tr('Farm houses'), 'studio': tr('Studios'), 'community_hall': tr('Community halls'), 'temple_hall': tr('Temple halls')}[key] ?? key;

/// "Seats 600", "Up to 40 guests", "Up to 10 people", from the category's capacity label.
String? capacityLine(Object? capacity, Object? label) {
  final n = int.tryParse('${capacity ?? ''}');
  if (n == null || n <= 0) return null;
  return switch ('$label') {
    'Seating' => trf('Seats {0}', [n]),
    'Guests' => trf('Up to {0} guests', [n]),
    'People' => trf('Up to {0} people', [n]),
    'Guests served' => trf('Serves up to {0} guests', [n]),
    _ => trf('For {0}', [n]),
  };
}

/// What a card says about a place: "Seats 600 · AC · 8 rooms · Veg only".
String placeFacts(Map place, {Object? capacityLabel}) {
  final d = place['details'] is Map ? place['details'] as Map : {};
  final rooms = int.tryParse('${d['rooms'] ?? ''}') ?? 0;
  return [
    ?capacityLine(place['capacity'], capacityLabel ?? _defaultLabel('${place['category']}')),
    if (d['ac'] == 'full' || d['ac'] == true) 'AC',
    if (d['ac'] == 'partial') tr('Part AC'),
    if (rooms > 0) rooms == 1 ? tr('1 room') : trf('{0} rooms', [rooms]),
    if (d['pool'] == true) tr('Pool'),
    if (d['veg_only'] == true) tr('Veg only'),
  ].join(' · ');
}

String _defaultLabel(String category) =>
    // English on purpose: capacityLine matches it, like the server's capacity_label.
    const {'hall': 'Seating', 'farmhouse': 'Guests', 'studio': 'People', 'community_hall': 'Seating', 'temple_hall': 'Seating'}[category] ?? '';

/// "From ₹40,000 / session", or null when the place has no prices yet.
String? fromPrice(Object? price) {
  final n = num.tryParse('${price ?? ''}');
  return n == null || n <= 0 ? null : trf('From {0} / session', [rupees(n)]);
}

/// Quick filters for a kind of place, from its details marked `filter`: (label, query key, value).
List<(String, String, String)> quickFilters(Map? kind) {
  final out = <(String, String, String)>[];
  for (final f in (kind?['details'] as List? ?? [])) {
    if (f is! Map || f['filter'] != true) continue;
    final key = '${f['key']}';
    switch ('${f['type']}') {
      case 'bool':
        out.add((_filterLabel(key, tr('${f['label']}')), key, '1'));
      case 'enum':
        if (key == 'ac') out.add((tr('Full AC'), key, 'full'));
      case 'number':
        if (key == 'rooms') out.add((tr('5+ rooms'), key, '5'));
    }
  }
  return out;
}

String _filterLabel(String key, String label) => {'veg_only': tr('Veg only'), 'pool': tr('Pool'), 'ac': 'AC'}[key] ?? label;

/// Query for GET /places.
Map<String, dynamic> placesQuery({required String category, DateTime? date, int? guests, Map<String, String> filters = const {}, double? lat, double? lng}) => {
  'category': category,
  if (date != null) 'date': ymd(date),
  if (guests != null && guests > 0) 'guests': guests,
  ...filters,
  if (lat != null && lng != null) ...{'lat': lat, 'lng': lng},
};

/// The places whose name, area or landmark holds [query] (any case); all of them for an empty one.
List<Map<String, dynamic>> placesMatching(List<Map<String, dynamic>> places, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return places;
  return [
    for (final p in places)
      if ('${p['name'] ?? ''} ${p['location'] ?? ''} ${p['landmark'] ?? ''}'.toLowerCase().contains(q)) p,
  ];
}

String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

/// The weeks of a month, Monday first; null for days of other months.
List<List<DateTime?>> monthWeeks(DateTime month) {
  final first = DateTime(month.year, month.month, 1);
  final days = DateTime(month.year, month.month + 1, 0).day;
  final cells = <DateTime?>[for (var i = 1; i < first.weekday; i++) null, for (var d = 1; d <= days; d++) DateTime(month.year, month.month, d)];
  while (cells.length % 7 != 0) {
    cells.add(null);
  }
  return [for (var i = 0; i < cells.length; i += 7) cells.sublist(i, i + 7)];
}

/// Calendar days from GET /places/:id/calendar, by date.
Map<String, Map<String, dynamic>> calendarDays(Object? reply) {
  final days = reply is Map ? reply['days'] : null;
  if (days is! List) return {};
  return {
    for (final d in days)
      if (d is Map) '${d['date']}': Map<String, dynamic>.from(d),
  };
}

/// A date's state for the grid: free (all sessions), some, full, past, or none (no sessions).
String dayState(Map? day) {
  final sessions = (day?['sessions'] as List? ?? []).whereType<Map>().toList();
  if (sessions.isEmpty) return 'none';
  if (sessions.every((s) => s['status'] == 'past')) return 'past';
  final free = sessions.where((s) => s['status'] == 'free').length;
  if (free == 0) return 'full';
  return free == sessions.length ? 'free' : 'some';
}

/// A special label on a date (a muhurtham day), from any of its sessions.
String? dayLabel(Map? day) {
  for (final s in (day?['sessions'] as List? ?? [])) {
    if (s is Map && '${s['label'] ?? ''}'.trim().isNotEmpty) return '${s['label']}';
  }
  return null;
}

/// What the player sees for a session's status.
String sessionWord(String status) => {'free': tr('Free'), 'booked': tr('Booked'), 'held': tr('Taken'), 'blocked': tr('Not available'), 'past': tr('Past')}[status] ?? status;

/// The sum of the listed prices of the chosen sessions.
num listedTotal(List<Map> sessions) => sessions.fold<num>(0, (sum, s) => sum + (num.tryParse('${s['price'] ?? ''}') ?? 0));

/// Body for POST /places/:id/enquiries, or why it can't be sent yet.
({Map<String, dynamic>? body, String? error}) enquiryBody({
  required List<Map> sessions,
  required String eventType,
  required String guests,
  required String message,
  int? spaceId,
}) {
  if (sessions.isEmpty) return (body: null, error: tr('Choose at least one session'));
  final event = eventType.trim();
  if (event.length < 2) return (body: null, error: tr('Say what the event is'));
  if (event.length > 60) return (body: null, error: tr('Keep the event under 60 characters'));
  final g = guests.trim();
  final n = g.isEmpty ? null : int.tryParse(g);
  if (g.isNotEmpty && (n == null || n <= 0 || n > 100000)) return (body: null, error: tr('Enter the number of guests'));
  if (message.trim().length > 500) return (body: null, error: tr('Keep the message under 500 characters'));
  return (
    body: {
      'sub_court_id': ?spaceId,
      'sessions': [
        for (final s in sessions) {'date': sessionDate(s), 'session_id': s['session_id']},
      ],
      'event_type': event,
      'guests': ?n,
      if (message.trim().isNotEmpty) 'message': message.trim(),
    },
    error: null,
  );
}

/// Common events, offered as chips on the enquiry form.
// A getter, so the chips follow the chosen language.
List<String> get eventTypes => [tr('Wedding'), tr('Reception'), tr('Engagement'), tr('Birthday'), tr('Party'), tr('Meeting')];

/// Enquiries from GET /enquiries/mine.
List<Map<String, dynamic>> myEnquiries(Object? reply) {
  final list = reply is Map ? reply['enquiries'] : null;
  if (list is! List) return [];
  return [
    for (final e in list)
      if (e is Map) Map<String, dynamic>.from(e),
  ];
}

/// What the player sees for an enquiry's state.
String enquiryWord(String status) =>
    {
      'new': tr('Waiting for the place'),
      'quoted': tr('Price ready'),
      'booked': tr('Booked'),
      'declined': tr('Not available'),
      'expired': tr('Expired'),
      'withdrawn': tr('Withdrawn'),
    }[status] ??
    status;

bool enquiryOpen(Map e) => e['status'] == 'new' || e['status'] == 'quoted';

/// The line under "Your enquiries" on My bookings: what needs the customer first.
/// "1 quote to pay · 2 waiting for a reply", or "All answered" when nothing is open.
String enquiriesLine(List<Map<String, dynamic>> rows, DateTime now) {
  final pay = rows.where((e) => canPayQuote(e, now)).length;
  final waiting = rows.where((e) => e['status'] == 'new').length;
  final parts = [
    if (pay > 0) trf(pay == 1 ? '{0} quote to pay' : '{0} quotes to pay', [pay]),
    if (waiting > 0) trf('{0} waiting for a reply', [waiting]),
  ];
  return parts.isEmpty ? tr('All answered') : parts.join(' · ');
}

/// A quote can be paid while it is open and has not run out.
bool canPayQuote(Map e, DateTime now) {
  if (e['status'] != 'quoted' || e['quote'] is! Map) return false;
  final at = DateTime.tryParse('${e['quote']['expires_at'] ?? ''}'.replaceFirst(' ', 'T'));
  return at == null || at.isAfter(now);
}

/// The first session's start, for dates on the checkout terms.
DateTime? firstStart(Map e) {
  DateTime? best;
  for (final s in (e['sessions'] as List? ?? const [])) {
    final d = s is Map ? DateTime.tryParse('${s['start'] ?? ''}'.replaceFirst(' ', 'T')) : null;
    if (d != null && (best == null || d.isBefore(best))) best = d;
  }
  return best;
}

/// The date a calendar session is booked on. A wedding package starts the day before it.
String sessionDate(Map s) {
  final d = '${s['date'] ?? ''}';
  return d.length == 10 ? d : '${s['start'] ?? ''}'.padRight(10).substring(0, 10).trim();
}

/// A session's hours on its date: "6 AM – 3 PM", "4 PM – 1 AM (next day)",
/// or for a wedding package "3 PM the day before – 2 PM".
String sessionTimes(Map s) {
  final a = DateTime.tryParse('${s['start']}'.replaceFirst(' ', 'T'));
  final b = DateTime.tryParse('${s['end']}'.replaceFirst(' ', 'T'));
  if (a == null || b == null) return '';
  final date = sessionDate(s);
  final from = '${s['start']}'.substring(0, 10), to = '${s['end']}'.substring(0, 10);
  if (from.compareTo(date) < 0) return '${clock(a)} ${tr('the day before')} – ${clock(b)}';
  return '${clockRange(a, b)}${to.compareTo(date) > 0 ? ' ${tr('(next day)')}' : ''}';
}

/// Dates and sessions of an enquiry, one line per date: "Sat 20 Mar 2027 · Morning, Evening".
List<String> enquiryLines(Map e, {DateTime? now}) {
  final byDate = <String, List<String>>{};
  for (final s in (e['sessions'] as List? ?? [])) {
    if (s is Map) (byDate['${s['date']}'] ??= []).add('${s['name'] ?? ''}');
  }
  return [for (final MapEntry(:key, :value) in byDate.entries) '${trDay(DateTime.parse(key), now: now)} · ${value.join(', ')}'];
}

/// A place's details as plain lines, using the category's field list for labels.
List<String> detailLines(Object? details, List? fields) {
  // A business with no details used to come as an empty list; anything but a map is none.
  final d = details is Map ? details : {};
  final out = <String>[];
  for (final f in (fields ?? [])) {
    if (f is! Map) continue;
    final key = '${f['key']}';
    final v = d[key];
    if (v == null || v == '') continue;
    final label = tr('${f['label']}');
    switch ('${f['type']}') {
      case 'bool':
        if (v == true) out.add(label);
      case 'number':
        final n = num.tryParse('$v');
        if (n != null && n > 0) out.add('$label: ${n.round()}');
      case 'enum':
        final word = optionLine(key, '$v');
        if (word != null) out.add(word);
    }
  }
  return out;
}

/// An option of a detail as a full phrase, or null when it says nothing worth showing.
String? optionLine(String key, String option) => {
  'ac.none': tr('No air conditioning'),
  'ac.partial': tr('Partly air-conditioned'),
  'ac.full': tr('Fully air-conditioned'),
  'own_catering.optional': tr('Hall catering available'),
  'own_catering.mandatory': tr('Hall catering only'),
  'decoration.allowed': tr('Your own decoration allowed'),
  'decoration.in_house': tr('Decoration by the hall only'),
  'decoration.not_allowed': tr('No decoration'),
  'food.veg': tr('Veg'),
  'food.non_veg': tr('Non-veg'),
  'food.both': tr('Veg and non-veg'),
}['$key.$option'];

/// "25% advance to book · balance 7 days before".
String termsLine(Map? profile) {
  final pct = num.tryParse('${profile?['advance_percent'] ?? ''}');
  final days = int.tryParse('${profile?['balance_due_days'] ?? ''}');
  if (pct == null) return '';
  if (pct >= 100) return tr('Pay in full to book');
  final due = days == null ? '' : (days == 0 ? tr(' · balance on the day') : (days == 1 ? tr(' · balance 1 day before') : trf(' · balance {0} days before', [days])));
  return trf('{0}% advance to book{1}', [pct.round(), due]);
}

// ── Hall bookings in the player's list and ticket (PR 6b) ─────────────────

/// Folds the sessions of one hall booking (same booking_group) into a single row for the
/// bookings list: earliest start, latest end, the summed price, and `hall_sessions` count.
/// Other bookings pass through unchanged, in their order.
List<Map<String, dynamic>> foldHallBookings(List<Map<String, dynamic>> rows) {
  final out = <Map<String, dynamic>>[];
  final byGroup = <String, Map<String, dynamic>>{};
  for (final r in rows) {
    if (r['type'] != 'day') {
      out.add(r);
      continue;
    }
    // A hall row without a group (none should exist) still gets the hall card, on its own.
    final group = '${r['booking_group'] ?? ''}'.isEmpty ? 'b${r['id']}' : '${r['booking_group']}';
    final seen = byGroup[group];
    if (seen == null) {
      final first = Map<String, dynamic>.from(r)
        ..['hall_sessions'] = 1
        ..['total_price'] = num.tryParse('${r['total_price'] ?? ''}') ?? 0;
      byGroup[group] = first;
      out.add(first);
      continue;
    }
    seen['hall_sessions'] = (seen['hall_sessions'] as int) + 1;
    seen['total_price'] = (seen['total_price'] as num) + (num.tryParse('${r['total_price'] ?? ''}') ?? 0);
    if ('${r['start_time']}'.compareTo('${seen['start_time']}') < 0) seen['start_time'] = r['start_time'];
    if ('${r['end_time']}'.compareTo('${seen['end_time']}') > 0) seen['end_time'] = r['end_time'];
    // One cancelled session does not cancel the booking; any confirmed one keeps it confirmed.
    if (r['status'] == 'confirmed') seen['status'] = 'confirmed';
  }
  return out;
}

bool isHallRow(Map b) => b['type'] == 'day' && b['hall_sessions'] != null;

/// The advance and balance parts of GET /places/orders/:id.
Map? installment(Map order, String kind) {
  for (final i in (order['installments'] as List? ?? const [])) {
    if (i is Map && i['kind'] == kind) return i;
  }
  return null;
}

/// What has been paid so far, online and at the venue.
num paidSoFar(Map order) => [
  for (final i in (order['installments'] as List? ?? const []))
    if (i is Map && i['status'] == 'paid') num.tryParse('${i['amount'] ?? ''}') ?? 0,
].fold<num>(0, (a, b) => a + b);

/// The balance line on the ticket: ('₹52,500 due by Sat 8 May', overdue?) or null when nothing is owed.
(String, bool)? balanceLine(Map order, DateTime now) {
  final b = installment(order, 'balance');
  if (b == null || b['status'] != 'due') return null;
  final due = DateTime.tryParse('${b['due_at'] ?? ''}'.replaceFirst(' ', 'T'));
  final amount = rupees(b['amount']);
  if (due == null) return (trf('{0} balance due', [amount]), false);
  final late = DateTime(due.year, due.month, due.day).isBefore(DateTime(now.year, now.month, now.day));
  return (late ? trf('{0} balance was due {1}', [amount, trDay(due, now: now)]) : trf('{0} due by {1}', [amount, trDay(due, now: now)]), late);
}

/// The player can pay the balance in the app when the place allows it and it is still due.
bool canPayBalance(Map order) => order['status'] == 'confirmed' && order['balance_online'] == true && installment(order, 'balance')?['status'] == 'due';

/// The share of the advance a cancellation now would return, by the booking's own terms
/// (0–100), or null when the player can't cancel in the app.
num? refundPercentNow(Map? terms, DateTime firstStart, DateTime now) {
  if (terms == null || terms['cancellation.enabled'] != true) return null;
  final hours = firstStart.difference(now).inMinutes / 60;
  final full = num.tryParse('${terms['cancellation.full_hours']}') ?? 0;
  final partial = num.tryParse('${terms['cancellation.partial_hours']}') ?? 0;
  if (hours >= full) return 100;
  if (partial > 0 && hours >= partial) return num.tryParse('${terms['cancellation.partial_percent']}') ?? 0;
  return num.tryParse('${terms['cancellation.late_percent']}') ?? 0;
}

/// Sessions of an order as lines: "Sat 15 May 2027 · 6 AM–3 PM", with "(ends next day)".
List<String> orderSessionLines(Map order, {DateTime? now}) => [
  for (final s in (order['sessions'] as List? ?? const []))
    if (s is Map && s['status'] == 'confirmed')
      () {
        final a = DateTime.parse('${s['start']}'.replaceFirst(' ', 'T'));
        final b = DateTime.parse('${s['end']}'.replaceFirst(' ', 'T'));
        final next = b.day != a.day || b.month != a.month ? tr(' (ends next day)') : '';
        return '${trDay(a, now: now)} · ${clockRange(a, b)}$next';
      }(),
];

DateTime? orderFirstStart(Map order) {
  DateTime? best;
  for (final s in (order['sessions'] as List? ?? const [])) {
    final d = s is Map ? DateTime.tryParse('${s['start']}'.replaceFirst(' ', 'T')) : null;
    if (d != null && (best == null || d.isBefore(best))) best = d;
  }
  return best;
}

/// The app order a booked enquiry became, for its ticket (GET /enquiries/mine gives payment_id).
int? bookedPaymentId(Map enquiry) {
  final id = int.tryParse('${enquiry['payment_id'] ?? ''}');
  return id != null && id > 0 ? id : null;
}

// ── Wedding and event services (businesses priced per job) ─────────────────

/// Caterers, decorators, photographers… They come to the family's event, price each job,
/// and show which dates still have room. Must match the quote kinds in BusinessCategory.php.
const serviceKinds = [
  'caterer', 'flower_decoration', 'decorator', 'photographer', 'nadaswaram', 'pandal', 'sound_light', //
  'invitation_print', 'priest', 'bridal_makeup', 'mehendi', 'return_gifts', 'sweets_bulk', //
  'painter', 'mason', 'waterproofing', 'welding', 'cctv', 'solar', 'borewell_drilling', 'packers_movers', 'interior_designer', 'wedding_planner', 'band', 'anchor', 'cake_order',
];

bool isServiceBusiness(Object? category) => serviceKinds.contains('$category');

/// Category entries from GET /places/categories that are priced per job.
List<Map<String, dynamic>> serviceKindsOf(Object? reply) {
  final list = reply is Map ? reply['categories'] : null;
  if (list is! List) return const [];
  return [
    for (final c in list)
      if (c is Map && c['model'] == 'quote') Map<String, dynamic>.from(c),
  ];
}

/// "From ₹250", the starting price a service shows.
String? serviceFromPrice(Object? price) {
  final n = num.tryParse('${price ?? ''}');
  return n == null || n <= 0 ? null : trf('From {0}', [rupees(n)]);
}

/// "Travels up to 60 km".
String? travelLine(Object? km) {
  final n = int.tryParse('${km ?? ''}');
  return n == null || n <= 0 ? null : trf('Travels up to {0} km', [n]);
}

/// One word for a service's date: 'free' (room left), 'full' (booked, held or not working), 'past'.
String serviceDayState(Map? day) {
  if (day == null) return 'none';
  final status = '${day['status']}';
  if (status == 'past') return 'past';
  return status == 'free' && (int.tryParse('${day['left'] ?? 0}') ?? 0) > 0 ? 'free' : 'full';
}

/// One date the family wants the service: the day and the hours of their event.
/// The meals of a function day, in order: (key, words, from, to). A day's hours run from its
/// first chosen meal to its last; no meal chosen means hours of the family's own.
const mealTimes = [
  ('breakfast', 'Breakfast', '06:00', '11:00'),
  ('lunch', 'Lunch', '11:00', '16:00'),
  ('dinner', 'Dinner', '17:00', '23:00'),
];

/// The functions a family picks first, and what each usually needs: (days from the main date,
/// the part of the function, its meals). A wedding is the reception dinner the evening before,
/// then the muhurtham breakfast and the lunch on the day.
const functionPlans = <String, List<(int, String, List<String>)>>{
  'Wedding': [(-1, 'Reception', ['dinner']), (0, 'Muhurtham', ['breakfast', 'lunch'])],
  'Reception': [(0, 'Reception', ['dinner'])],
  'Engagement': [(0, 'Engagement', ['lunch'])],
  'Housewarming': [(0, 'Housewarming', ['breakfast', 'lunch'])],
  'Birthday': [(0, 'Birthday', ['dinner'])],
  'Naming ceremony': [(0, 'Naming ceremony', ['lunch'])],
  'Puberty function': [(0, 'Puberty function', ['lunch'])],
  'Party': [(0, 'Party', ['dinner'])],
  'Meeting': [(0, 'Meeting', ['lunch'])],
};

/// The dates a function needs from its main date, skipping days already past or taken
/// ([open] says whether a date can be booked).
List<ServiceDate> functionPlan(String function, String mainDate, {bool Function(String date)? open}) {
  final main = DateTime.parse(mainDate);
  final out = <ServiceDate>[];
  for (final (offset, part, m) in functionPlans[function] ?? const <(int, String, List<String>)>[]) {
    final d = DateTime(main.year, main.month, main.day + offset);
    final key = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    if (offset != 0 && open != null && !open(key)) continue;
    out.add(ServiceDate(key, meals: m, part: part));
  }
  return out;
}

class ServiceDate {
  /// With [from] and [to]: hours of the family's own. Otherwise the [meals] given, or all three.
  ServiceDate(this.date, {String? from, String? to, Iterable<String>? meals, this.part = ''})
      : meals = {...?meals},
        _from = from ?? '06:00',
        _to = to ?? '23:00' {
    if (meals == null && from == null && to == null) this.meals.addAll(const ['breakfast', 'lunch', 'dinner']);
  }
  final String date;
  /// The meals chosen, or empty for hours of the family's own ("Other time").
  final Set<String> meals;
  /// The part of the function on this day ("Reception", "Muhurtham"), or ''.
  String part;
  String _from;
  String _to;

  bool get custom => meals.isEmpty;
  List<(String, String, String, String)> get _chosen => [for (final m in mealTimes) if (meals.contains(m.$1)) m];
  String get from => custom ? _from : _chosen.first.$3;
  String get to => custom ? _to : _chosen.last.$4;
  set from(String v) => _from = v;
  set to(String v) => _to = v;

  /// Turns a meal on or off; the last meal cannot be turned off (use [ownTime] instead).
  void toggleMeal(String key) {
    if (meals.contains(key)) {
      if (meals.length > 1) meals.remove(key);
    } else {
      meals.add(key);
    }
  }

  /// Hours of the family's own, starting from the hours shown now.
  void ownTime() {
    _from = from;
    _to = to;
    meals.clear();
  }

  /// "Breakfast + Lunch", in the chosen language; '' for hours of their own.
  String get mealsLine => [for (final m in _chosen) tr(m.$2)].join(' + ');

  bool get nextDay => to.compareTo(from) <= 0;
  Map<String, String> toJson() => {'date': date, 'from': from, 'to': to};
}

/// The plan for the business, one line a day: "Sat 25 Jan · Reception: Dinner". Empty when
/// every day is hours of the family's own with no part.
String planNote(List<ServiceDate> dates) {
  final lines = [
    for (final d in dates)
      if (d.part.isNotEmpty || !d.custom) '${trDay(DateTime.parse(d.date))}${d.part.isEmpty ? '' : ' · ${tr(d.part)}'}: ${d.custom ? hoursLine(d.from, d.to) : d.mealsLine}',
  ];
  return lines.join('\n');
}

/// "6 AM – 2 PM", or "6 PM – 1 AM (next day)", from two 'HH:MM'.
String hoursLine(String from, String to) {
  String c(String t) {
    final p = t.split(':');
    final h = int.tryParse(p.first) ?? 0;
    final m = p.length > 1 ? p[1] : '00';
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12${m == '00' ? '' : ':$m'} ${h < 12 ? 'AM' : 'PM'}';
  }

  return '${c(from)} – ${c(to)}${to.compareTo(from) <= 0 ? ' (next day)' : ''}';
}

/// Halls the family has booked in the app, to say where a service should come: from
/// GET /enquiries/mine, booked enquiries at places by the session, with their dates.
List<({int placeId, String name, List<String> dates})> bookedHalls(List<Map<String, dynamic>> enquiries) {
  final out = <int, ({int placeId, String name, List<String> dates})>{};
  for (final e in enquiries) {
    if (e['status'] != 'booked' || e['model'] == 'quote') continue;
    final id = int.tryParse('${e['place_id']}');
    if (id == null) continue;
    final dates = [
      for (final s in (e['sessions'] as List? ?? const []))
        if (s is Map && s['date'] != null) '${s['date']}',
    ];
    final had = out[id];
    out[id] = (placeId: id, name: '${e['place'] ?? 'Your hall'}', dates: {...?had?.dates, ...dates}.toList()..sort());
  }
  return out.values.toList();
}

/// The body for POST /places/:id/enquiries to a service, or the reason it can't be sent yet.
({Map<String, dynamic>? body, String? error}) serviceEnquiryBody({
  required List<ServiceDate> dates,
  required String eventType,
  required String guests,
  required String message,
  int? venueCourtId,
  String venueText = '',
  ({String date, String window})? siteVisit,
  bool homeWork = false,
}) {
  if (dates.isEmpty) return (body: null, error: tr('Choose at least one date'));
  if (dates.length > 7) return (body: null, error: tr('Choose up to 7 dates'));
  final event = eventType.trim();
  if (event.length < 2) return (body: null, error: tr(homeWork ? 'Say what work you need' : 'Say what the event is'));
  if (event.length > 60) return (body: null, error: tr('Keep the event under 60 characters'));
  final g = guests.trim();
  final n = g.isEmpty ? null : int.tryParse(g);
  if (g.isNotEmpty && (n == null || n <= 0 || n > 100000)) return (body: null, error: tr('Enter the number of guests'));
  final where = venueText.trim();
  if (venueCourtId == null && where.length < 3) return (body: null, error: tr(homeWork ? 'Enter the address of the site' : 'Say where the event is: your hall, or an address'));
  if (where.length > 200) return (body: null, error: tr('Keep the address under 200 characters'));
  if (message.trim().length > 500) return (body: null, error: tr('Keep the message under 500 characters'));
  final sorted = [...dates]..sort((a, b) => a.date.compareTo(b.date));
  if (siteVisit != null && siteVisit.date.compareTo(sorted.first.date) > 0) return (body: null, error: tr('The site visit must be before the work starts'));
  return (
    body: {
      'dates': [for (final d in sorted) d.toJson()],
      'event_type': event,
      'guests': ?n,
      if (venueCourtId != null) 'venue_court_id': venueCourtId else 'venue_text': where,
      if (message.trim().isNotEmpty) 'message': message.trim(),
      if (siteVisit != null) 'site_visit': {'date': siteVisit.date, 'window': siteVisit.window},
    },
    error: null,
  );
}

// ── Site visit before the quote (painters, masons, CCTV, solar…) ─────────────

/// The parts of the day a customer can ask for, with their hours (ServiceBooking::VISIT_WINDOWS).
const visitWindows = [('morning', '9 AM – 12 PM'), ('afternoon', '12 – 4 PM'), ('evening', '4 – 7 PM')];

/// "Morning" from "morning"; Tamil has no capitals and is left as it is.
String capitalised(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Days for the visit: today to 14 days ahead, on or before the first work date.
List<DateTime> siteVisitDays(String firstWorkDate, DateTime now) {
  final first = DateTime.parse(firstWorkDate);
  final today = DateTime(now.year, now.month, now.day);
  return [
    for (var i = 0; i <= 14; i++)
      if (!today.add(Duration(days: i)).isAfter(first)) today.add(Duration(days: i)),
  ];
}

/// "Site visit: Sat 3 Jan, 10:30 AM", or what was asked while the business has not set a time.
String? siteVisitLine(Map e) {
  final v = e['site_visit'];
  if (v is! Map) return null;
  final at = DateTime.tryParse('${v['at'] ?? ''}'.replaceFirst(' ', 'T'));
  if (at != null) return trf('Site visit: {0}, {1}', [trDay(at), clock(at)]);
  final on = DateTime.tryParse('${v['wanted_on'] ?? ''}');
  if (on == null) return null;
  final label = visitWindows.where((w) => w.$1 == v['window']).map((w) => tr(w.$1)).firstOrNull ?? '';
  return trf('Site visit asked for {0}, {1}. Waiting for a time.', [trDay(on), label]);
}

// ── One enquiry to several businesses ──────────────────────────────────────

/// How many businesses one enquiry can go to (Enquiry::MAX_SEVERAL on the server).
const maxSeveral = 3;

/// Others of the same kind the family could also ask, from GET /places for the first date:
/// not this one, with room, nearest first, a few at most.
List<Map<String, dynamic>> otherChoices(Object? reply, int selfId, {int limit = 6}) {
  final list = reply is Map ? reply['places'] : null;
  if (list is! List) return const [];
  return [
    for (final p in list)
      if (p is Map && p['id'] != selfId && (int.tryParse('${p['free_sessions'] ?? 1}') ?? 1) > 0) Map<String, dynamic>.from(p),
  ].take(limit).toList();
}

/// The open enquiries in groups: those sent together (one request_key) share a group, the
/// rest are alone. Inside a group, priced quotes come first, cheapest first, then those
/// still waiting. Groups keep the order of their first enquiry.
List<List<Map<String, dynamic>>> enquiryGroups(List<Map<String, dynamic>> rows) {
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final e in rows) {
    final key = '${e['request_key'] ?? ''}';
    (groups[key.isEmpty ? 'e${e['id']}' : key] ??= []).add(e);
  }
  num price(Map e) => e['status'] == 'quoted' && e['quote'] is Map ? (num.tryParse('${e['quote']['price']}') ?? double.infinity) : double.infinity;
  return [for (final g in groups.values) g..sort((a, b) => price(a).compareTo(price(b)))];
}

/// The cheapest priced quote in a group, for the "lowest price" mark; null with fewer than two prices.
int? cheapestQuote(List<Map> group) {
  final quoted = [
    for (final e in group)
      if (e['status'] == 'quoted' && e['quote'] is Map && num.tryParse('${e['quote']['price']}') != null) e,
  ];
  if (quoted.length < 2) return null;
  quoted.sort((a, b) => num.parse('${a['quote']['price']}').compareTo(num.parse('${b['quote']['price']}')));
  return quoted.first['id'] as int?;
}

/// A withdrawn enquiry whose request was booked with another business reads "You chose another".
String enquiryWordAmong(Map e, List<Map> all) {
  final key = '${e['request_key'] ?? ''}';
  if (e['status'] == 'withdrawn' && key.isNotEmpty && all.any((o) => o['id'] != e['id'] && o['request_key'] == key && o['status'] == 'booked')) {
    return tr('You chose another');
  }
  return enquiryWord('${e['status']}');
}
