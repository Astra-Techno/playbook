// Places booked by the session (halls, farm houses, studios): the owner's setup, the
// month calendar and diary entries. Plain logic, no widgets, so it is unit-tested.
//
// The kinds of place come from the server (GET /places/:id/setup → categories); the
// set below only decides which menu a venue shows before anything is loaded, and
// must match the session kinds in backend/src/BusinessCategory.php.
import 'appointment_fields.dart';
import 'visit_fields.dart';
import 'class_fields.dart';

const sessionKinds = {'hall', 'farmhouse', 'studio', 'community_hall', 'temple_hall'};

bool isSessionPlace(Object? category) => sessionKinds.contains('$category');

/// Businesses priced per job (caterers, decorators, photographers…): set up like a place,
/// without sessions. Must match the quote kinds in backend/src/BusinessCategory.php.
const serviceKinds = {
  'caterer', 'flower_decoration', 'decorator', 'photographer', 'nadaswaram', 'pandal', 'sound_light', //
  'invitation_print', 'priest', 'bridal_makeup', 'mehendi', 'return_gifts', 'sweets_bulk', //
  'painter', 'mason', 'waterproofing', 'welding', 'cctv', 'solar', 'borewell_drilling', 'packers_movers', 'interior_designer', 'wedding_planner', 'band', 'anchor', 'cake_order',
};

bool isServiceBusiness(Object? category) => serviceKinds.contains('$category');

/// Booked through enquiries and quotes: a place by the session, or a service priced per job.
bool isEnquiryBusiness(Object? category) => isSessionPlace(category) || isServiceBusiness(category);

/// Any business that is not a sports venue booked by the hour: halls, services,
/// appointments, home visits and classes. These have no sport, amenities or hourly rate.
bool isOtherBusiness(Object? category) =>
    isEnquiryBusiness(category) || isAppointmentBusiness(category) || isVisitBusiness(category) || isClassBusiness(category);

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));
double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

List<Map<String, dynamic>> _categories(Object? setup, String model) {
  final list = setup is Map ? setup['categories'] : null;
  if (list is! List) return const [];
  return [
    for (final c in list)
      if (c is Map && c['model'] == model) Map<String, dynamic>.from(c),
  ];
}

/// The kinds a place booked by the session can be, from the setup reply.
List<Map<String, dynamic>> sessionCategories(Object? setup) => _categories(setup, 'session');

/// The kinds of business priced per job, from the setup reply.
List<Map<String, dynamic>> serviceCategories(Object? setup) => _categories(setup, 'quote');

Map<String, dynamic>? categoryOf(Object? setup, String? key) {
  for (final c in [...sessionCategories(setup), ...serviceCategories(setup), ...appointmentCategories(setup), ...visitCategories(setup), ...classCategories(setup)]) {
    if (c['key'] == key) return c;
  }
  return null;
}

/// The detail fields of a kind of place: key, label, type (bool, number, enum), options.
List<Map<String, dynamic>> detailFields(Map<String, dynamic>? category) {
  final list = category?['details'];
  if (list is! List) return const [];
  return [
    for (final f in list)
      if (f is Map) Map<String, dynamic>.from(f),
  ];
}

/// What still stops players booking, from the server's `ready` list, in plain words.
List<String> missingSteps(Object? setup) {
  final ready = setup is Map ? setup['ready'] : null;
  if (ready is! List) return const [];
  const words = {
    'kind': 'Choose what kind of place this is',
    'profile': 'Save the details and terms',
    'sessions': 'Add at least one session, with its price',
    'events_at_once': 'Say how many events you can cover at the same time',
    'at_once': 'Say how many customers you serve at once',
    'menu': 'Add at least one service to your menu',
    'per_window': 'Say how many visits you can make in each window',
    'location': 'Set your location on the map in Edit Venue, so customers know how far you travel',
    'batches': 'Add at least one batch, with its days, time, seats and fee',
    'licence': 'Send your licence for KoCourt to check',
  };
  // A licence already sent is waiting on KoCourt, not on the business.
  final licence = setup is Map ? setup['licence'] : null;
  final waiting = licence is Map && licence['state'] == 'pending';
  return [
    for (final k in ready)
      if (k == 'licence' && waiting) 'KoCourt is checking your licence (up to two working days)' else if (words.containsKey(k)) words[k]!,
  ];
}

/// The setup change that makes a place an hourly sports venue again.
const Map<String, dynamic> hourlyAgainBody = {'category': 'sports'};

/// The body for PUT /places/:id/setup. Details keep only filled-in values of this kind.
Map<String, dynamic> setupBody({
  required String category,
  required String capacity,
  required Map<String, Object?> details,
  required List<Map<String, dynamic>> fields,
  required String advancePercent,
  required String balanceDueDays,
  required bool balanceOnline,
  required bool instantBooking,
  required bool gstRegistered,
  required String gstin,
  bool service = false,
  String eventsAtOnce = '',
  String priceFrom = '',
  String areaKm = '',
  Map<String, dynamic>? appointment,
  Map<String, dynamic>? visit,
}) {
  final clean = <String, Object?>{};
  for (final f in fields) {
    final key = '${f['key']}';
    final value = details[key];
    if (value == null || value == '') continue;
    if (f['type'] == 'number') {
      final n = int.tryParse('$value'.trim());
      if (n != null) clean[key] = n;
    } else if (f['type'] == 'bool') {
      if (value is bool) clean[key] = value;
    } else {
      clean[key] = '$value';
    }
  }
  return {
    'category': category,
    'capacity': int.tryParse(capacity.trim()),
    'details': clean,
    'advance_percent': num.tryParse(advancePercent.trim()),
    'balance_due_days': int.tryParse(balanceDueDays.trim()),
    'balance_online': balanceOnline,
    // A service always quotes first, so it never takes instant bookings.
    'instant_booking': service ? false : (appointment != null || visit != null || instantBooking),
    'gst_registered': gstRegistered,
    'gstin': gstin.trim().toUpperCase(),
    // Appointments are booked straight away and paid at the shop.
    ...?appointment,
    // Visits too, paid after the work.
    ...?visit,
    if (service) ...{
      'events_at_once': int.tryParse(eventsAtOnce.trim()),
      'price_from': num.tryParse(priceFrom.replaceAll(',', '').trim()),
      'area_km': int.tryParse(areaKm.trim()),
    },
  };
}

/// 'HH:MM' from what the owner typed: "6", "6:30", "06:30", "18" all work.
String? cleanClock(String text) {
  final m = RegExp(r'^\s*(\d{1,2})(?::(\d{2}))?\s*$').firstMatch(text);
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2) ?? '0');
  if (h > 23 || min > 59) return null;
  return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
}

/// A session that ends at or before it starts runs past midnight.
bool endsNextDay(String start, String end) => end.compareTo(start) <= 0;

/// "6 AM", "4:30 PM" from "06:00" or "16:30:00".
String hour12(Object? t) {
  final parts = '${t ?? ''}'.split(':');
  final h = int.tryParse(parts.first) ?? 0;
  final m = parts.length > 1 ? parts[1] : '00';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12${m == '00' ? '' : ':$m'} ${h < 12 ? 'AM' : 'PM'}';
}

/// Kinds whose families book a wedding from the afternoon before to the wedding afternoon.
const weddingHallKinds = {'hall', 'temple_hall', 'community_hall'};

/// A ready-made wedding package: reception from 3 PM the day before, muhurtham, out by 2 PM.
Map<String, dynamic> weddingPackage({String name = 'Wedding (reception + muhurtham)'}) =>
    {'name': name, 'start_time': '15:00', 'end_time': '14:00', 'starts_day_before': true};

/// Whether a session starts on the evening before its date (a wedding package).
bool startsDayBefore(Map session) => session['starts_day_before'] == true || session['starts_day_before'] == 1;

/// "6 AM – 3 PM", "4 PM – 1 AM (next day)" or "3 PM (day before) – 2 PM".
String sessionHours(Map session, {String nextDay = 'next day', String dayBefore = 'day before'}) {
  const c = hour12;

  if (startsDayBefore(session)) return '${c(session['start_time'])} ($dayBefore) – ${c(session['end_time'])}';
  final next = session['ends_next_day'] == true || session['ends_next_day'] == 1;
  return '${c(session['start_time'])} – ${c(session['end_time'])}${next ? ' ($nextDay)' : ''}';
}

/// "₹45,000", "₹1,25,000" (Indian grouping), whole rupees.
String inr(Object? value) {
  final n = (_num(value) ?? 0).round();
  final s = n.abs().toString();
  String grouped;
  if (s.length <= 3) {
    grouped = s;
  } else {
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  }
  return '${n < 0 ? '-' : ''}₹$grouped';
}

/// A special-date rate in words: "₹60,000" or "20% off" or "10% more".
String rateWords(Map rate) {
  final price = _num(rate['price']);
  if (price != null) return inr(price);
  final pct = _num(rate['percent']) ?? 0;
  final p = pct.abs() % 1 == 0 ? pct.abs().toInt().toString() : pct.abs().toString();
  return pct < 0 ? '$p% off' : '$p% more';
}

/// The month grid: weeks starting Monday, with null for days outside the month.
List<List<String?>> monthWeeks(String month) {
  final parts = month.split('-');
  final first = DateTime(int.parse(parts[0]), int.parse(parts[1]));
  final days = DateTime(first.year, first.month + 1, 0).day;
  final cells = <String?>[for (var i = 1; i < first.weekday; i++) null];
  for (var d = 1; d <= days; d++) {
    cells.add('${first.year}-${first.month.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}');
  }
  while (cells.length % 7 != 0) {
    cells.add(null);
  }
  return [for (var i = 0; i < cells.length; i += 7) cells.sublist(i, i + 7)];
}

String shiftMonth(String month, int by) {
  final parts = month.split('-');
  final d = DateTime(int.parse(parts[0]), int.parse(parts[1]) + by);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

/// The days of a month reply, by date.
Map<String, Map<String, dynamic>> daysByDate(Object? reply) {
  final list = reply is Map ? reply['days'] : null;
  if (list is! List) return const {};
  return {
    for (final d in list)
      if (d is Map && d['date'] != null) '${d['date']}': Map<String, dynamic>.from(d),
  };
}

/// One word for a day in the grid: 'free' (all free), 'full' (none free), 'some', 'past'.
String dayState(Map<String, dynamic>? day) {
  final sessions = day?['sessions'];
  if (sessions is! List || sessions.isEmpty) return 'none';
  final states = [
    for (final s in sessions)
      if (s is Map) '${s['status']}',
  ];
  if (states.every((s) => s == 'past')) return 'past';
  final free = states.where((s) => s == 'free').length;
  if (free == states.length) return 'free';
  if (free == 0) return 'full';
  return 'some';
}

/// One word for a service's day in the grid: 'free' (nothing on), 'some' (events, room left),
/// 'full' (booked or held to the limit), 'blocked' or 'past'.
String serviceDayState(Map<String, dynamic>? day) {
  if (day == null) return 'none';
  final status = '${day['status']}';
  if (status == 'past' || status == 'blocked') return status;
  if (status == 'booked' || status == 'held') return 'full';
  final busy = (day['events'] as List? ?? const []).isNotEmpty || (day['quotes'] as List? ?? const []).isNotEmpty;
  return busy ? 'some' : 'free';
}

String serviceDayWord(String state) =>
    const {'free': 'Nothing booked', 'some': 'Room for more', 'full': 'Fully booked', 'blocked': 'Not taking work', 'past': 'Past'}[state] ?? '';

/// "6 AM – 2 PM" from two 'YYYY-MM-DD HH:MM:SS' times, with "(next day)" past midnight.
String eventHours(Object? start, Object? end, {String nextDay = 'next day'}) {
  final a = '${start ?? ''}';
  final b = '${end ?? ''}';
  if (a.length < 16 || b.length < 16) return '';
  final next = b.substring(0, 10).compareTo(a.substring(0, 10)) > 0;
  return sessionHours({'start_time': a.substring(11, 16), 'end_time': b.substring(11, 16), 'ends_next_day': next}, nextDay: nextDay);
}

/// The body for POST /places/:id/diary, or the reason it can't be sent yet.
({Map<String, dynamic>? body, String? error}) diaryBody({
  required String date,
  required List<int> sessionIds,
  required int? spaceId,
  required String name,
  required String phone,
  required String event,
  required String guests,
  required String total,
  required String advance,
  required String? method,
  required String notes,
}) {
  if (sessionIds.isEmpty) return (body: null, error: 'Choose the sessions booked');
  if (name.trim().length < 2) return (body: null, error: 'Enter the customer’s name');
  if (event.trim().length < 2) return (body: null, error: 'Say what the event is');
  final t = num.tryParse(total.replaceAll(',', '').trim());
  if (t == null || t < 0) return (body: null, error: 'Enter the total agreed for the booking');
  final a = advance.trim().isEmpty ? 0 : num.tryParse(advance.replaceAll(',', '').trim());
  if (a == null || a < 0) return (body: null, error: 'Enter the advance paid, or leave it blank');
  if (a > t) return (body: null, error: 'The advance cannot be more than the total');
  if (a > 0 && method == null) return (body: null, error: 'Say how the advance was paid: cash or UPI');
  return (
    body: {
      'date': date,
      'session_ids': sessionIds,
      'sub_court_id': ?spaceId,
      'customer_name': name.trim(),
      'customer_phone': phone.replaceAll(RegExp(r'\D'), ''),
      'event_type': event.trim(),
      if (_int(guests.trim()) != null) 'guests': _int(guests.trim()),
      'total': t,
      'advance_paid': a,
      if (a > 0) 'method': method,
      'notes': notes.trim(),
    },
    error: null,
  );
}

/// One date of a service job: the day and its hours ("06:00"–"22:00" unless changed).
typedef JobDate = ({String date, String from, String to});

/// The body for POST /places/:id/diary at a service business (a caterer, a photographer…):
/// a job taken by phone, on one or more dates, or the reason it can't be sent yet.
({Map<String, dynamic>? body, String? error}) serviceDiaryBody({
  required List<JobDate> dates,
  required String name,
  required String phone,
  required String event,
  required String guests,
  required String venue,
  required String total,
  required String advance,
  required String? method,
  required String notes,
}) {
  if (dates.isEmpty) return (body: null, error: 'Choose the dates');
  if (dates.length > 7) return (body: null, error: 'Up to 7 dates in one job');
  for (final d in dates) {
    if (d.to.compareTo(d.from) <= 0 && d.to != '00:00') return (body: null, error: 'Each date must end after it starts');
  }
  if (name.trim().length < 2) return (body: null, error: 'Enter the customer’s name');
  if (event.trim().length < 2) return (body: null, error: 'Say what the event is');
  if (venue.trim().length < 3) return (body: null, error: 'Say where the event is: the hall or the address');
  final t = num.tryParse(total.replaceAll(',', '').trim());
  if (t == null || t < 0) return (body: null, error: 'Enter the total agreed for the job');
  final a = advance.trim().isEmpty ? 0 : num.tryParse(advance.replaceAll(',', '').trim());
  if (a == null || a < 0) return (body: null, error: 'Enter the advance paid, or leave it blank');
  if (a > t) return (body: null, error: 'The advance cannot be more than the total');
  if (a > 0 && method == null) return (body: null, error: 'Say how the advance was paid: cash or UPI');
  final sorted = [...dates]..sort((x, y) => '${x.date} ${x.from}'.compareTo('${y.date} ${y.from}'));
  return (
    body: {
      'dates': [for (final d in sorted) {'date': d.date, 'from': d.from, 'to': d.to}],
      'customer_name': name.trim(),
      'customer_phone': phone.replaceAll(RegExp(r'\D'), ''),
      'event_type': event.trim(),
      if (_int(guests.trim()) != null) 'guests': _int(guests.trim()),
      'venue_text': venue.trim(),
      'total': t,
      'advance_paid': a,
      if (a > 0) 'method': method,
      'notes': notes.trim(),
    },
    error: null,
  );
}

/// English words for what the server sends; the screens pass them through ot().
String statusWord(String status) =>
    const {'free': 'Free', 'booked': 'Booked', 'held': 'Held for a quote', 'blocked': 'Blocked', 'past': 'Past'}[status] ?? status;

String dayWord(String state) => const {'free': 'All sessions free', 'some': 'Some sessions free', 'full': 'Fully booked', 'past': 'Past'}[state] ?? '';

String optionWord(String option) =>
    const {
      'none': 'None',
      'partial': 'Partly',
      'full': 'Fully',
      'optional': 'Optional',
      'mandatory': 'Must use the hall’s',
      'allowed': 'Allowed',
      'in_house': 'Only the hall’s own',
      'not_allowed': 'Not allowed',
      'veg': 'Veg',
      'non_veg': 'Non-veg',
      'both': 'Veg and non-veg',
    }[option] ??
    option;

/// A rate as a template and its value, for otf(): ('{0}', ['₹60,000']) or ('{0}% off', ['20']).
(String, List<Object>) rateTemplate(Map rate) {
  final price = _num(rate['price']);
  if (price != null) return ('{0}', [inr(price)]);
  final pct = _num(rate['percent']) ?? 0;
  final p = pct.abs() % 1 == 0 ? pct.abs().toInt().toString() : pct.abs().toString();
  return (pct < 0 ? '{0}% off' : '{0}% more', [p]);
}

/// Monday-first weekday letters from Sunday-first ones.
List<String> mondayFirst(List<String> sundayFirst) => [...sundayFirst.skip(1), sundayFirst.first];

// ── Enquiries and balances (PR 5b) ─────────────────────────────────────────

/// Enquiries from GET /places/:id/enquiries.
List<Map<String, dynamic>> enquiryRows(Object? reply) {
  final list = reply is Map ? reply['enquiries'] : null;
  if (list is! List) return const [];
  return [
    for (final e in list)
      if (e is Map) Map<String, dynamic>.from(e),
  ];
}

String enquiryStatusWord(String status) =>
    const {'new': 'New', 'quoted': 'Quote sent', 'booked': 'Booked', 'declined': 'Declined', 'expired': 'Expired', 'withdrawn': 'Withdrawn'}[status] ?? status;

/// Open enquiries need the owner; 'new' ones first, as the server sends them.
bool enquiryOpen(Map e) => e['status'] == 'new' || e['status'] == 'quoted';

/// The sessions asked for, grouped by date: [('2027-02-14', ['Morning', 'Evening'])].
List<(String, List<String>)> enquiryDates(Map e) {
  final out = <String, List<String>>{};
  for (final s in (e['sessions'] as List? ?? const [])) {
    if (s is Map) (out['${s['date']}'] ??= []).add('${s['name'] ?? ''}');
  }
  return [for (final k in out.keys) (k, out[k]!)];
}

/// The body for POST /enquiries/:id/quote, or why it can't be sent yet.
/// Home work: the site visit the customer asked for, or the time set. Null when there is none.
({String? wanted, DateTime? at, String window})? siteVisit(Map e) {
  final v = e['site_visit'];
  if (v is! Map) return null;
  return (
    wanted: v['wanted_on'] == null ? null : '${v['wanted_on']}',
    at: DateTime.tryParse('${v['at'] ?? ''}'.replaceFirst(' ', 'T')),
    window: '${v['window'] ?? ''}',
  );
}

/// Visit times every half hour from 7 AM to 9 PM, as "HH:MM".
List<String> visitTimes() => [
  for (var m = 7 * 60; m <= 21 * 60; m += 30) '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}',
];

/// The first time to offer for a part of the day the customer asked for.
String visitStart(String window) => switch (window) {
  'afternoon' => '12:00',
  'evening' => '16:00',
  _ => '09:00',
};

/// Days the business can visit: today up to 14 days, before the first job date.
List<DateTime> visitDays(Map e, DateTime today) {
  final first = enquiryDates(e).map((d) => DateTime.parse(d.$1)).fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
  final day = DateTime(today.year, today.month, today.day);
  return [
    for (var i = 0; i <= 14; i++)
      if (first == null || !day.add(Duration(days: i)).isAfter(first)) day.add(Duration(days: i)),
  ];
}

/// How long a quote holds the dates: 24, 48 or 72 hours, or 7 or 14 days for peak dates.
const quoteHours = [24, 48, 72, 168, 336];

({Map<String, dynamic>? body, String? error}) quoteBody({required String price, required String note, required int hours, String token = ''}) {
  final p = num.tryParse(price.replaceAll(',', '').trim());
  if (p == null || p <= 0) return (body: null, error: 'Enter the price for all the sessions');
  if (note.trim().length > 300) return (body: null, error: 'Keep the note under 300 characters');
  if (!quoteHours.contains(hours)) return (body: null, error: 'A quote is valid for 24, 48 or 72 hours, or 7 or 14 days');
  // A token advance books a peak date for a small amount; the rest is the balance.
  final t = token.replaceAll(',', '').trim();
  final tk = t.isEmpty ? null : int.tryParse(t);
  if (t.isNotEmpty && (tk == null || tk < 500)) return (body: null, error: 'The token: at least ₹500, or leave it out');
  if (tk != null && tk >= p) return (body: null, error: 'The token must be less than the price');
  return (body: {'price': p, 'note': note.trim(), 'valid_hours': hours, 'token': ?tk}, error: null);
}

/// Balances from GET /places/:id/balances.
List<Map<String, dynamic>> balanceRows(Object? reply) {
  final list = reply is Map ? reply['balances'] : null;
  if (list is! List) return const [];
  return [
    for (final b in list)
      if (b is Map) Map<String, dynamic>.from(b),
  ];
}

/// Days until a balance is due, by calendar day: 0 today, negative when late.
int daysUntil(String dueAt, DateTime now) {
  final d = DateTime.parse(dueAt.substring(0, 10));
  return DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
}

/// A balance's due line as a template for otf(): ('Due today', []), ('Due in {0} days', [3]), ('{0} days late', [2]).
(String, List<Object>) dueTemplate(String? dueAt, DateTime now) {
  if (dueAt == null || dueAt.length < 10) return ('No due date', const []);
  final n = daysUntil(dueAt, now);
  if (n == 0) return ('Due today', const []);
  if (n == 1) return ('Due tomorrow', const []);
  if (n == -1) return ('1 day late', const []);
  if (n < 0) return ('{0} days late', [-n]);
  return ('Due in {0} days', [n]);
}
