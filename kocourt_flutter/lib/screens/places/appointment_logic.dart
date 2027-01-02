// Appointments (salons, garages, washes, astrologers): what the customer sees and sends.
// Plain logic, no widgets, so it is unit-tested. See docs/services/APPOINTMENTS.md.

import 'package:flutter/material.dart' show IconData, Icons;
import 'package:kocourt_shared/kocourt_shared.dart' show rupees, clock, clockRange;
import '../../core/lang.dart';

/// Appointment kinds. Must match the appointment kinds in backend/src/BusinessCategory.php.
/// The server lists a clinic or dentist only once its registration is checked.
final appointmentKinds = [
  'salon', 'barber', 'beauty_parlour', 'car_service', 'bike_service', 'vehicle_wash', 'tyres', 'astrologer',
  'clinic', 'dentist', 'lab_test', 'siddha', 'physiotherapy', //
  'mobile_repair', 'laptop_repair', 'wheel_alignment', 'car_ac', 'puc_test', 'auto_service', 'spa', 'eye_clinic', 'vet_clinic', 'pet_grooming', 'tailor', 'esevai', 'accountant',
];

bool isAppointmentBusiness(Object? category) => appointmentKinds.contains('$category');

/// The most services in one booking, and how far ahead a customer can book (as the server).
final maxServices = 5;
final daysAhead = 30;

/// The bookable appointment kinds in GET /places/categories.
List<Map<String, dynamic>> appointmentKindsOf(Object? reply) {
  final list = reply is Map ? reply['categories'] : null;
  return [
    for (final c in (list is List ? list : []))
      if (c is Map && c['model'] == 'appointment' && c['bookable'] == true) Map<String, dynamic>.from(c),
  ];
}

/// Short tab words for the kinds, before the server's labels arrive.
String appointmentTab(String key) =>
    {
      'salon': tr('Salons'),
      'barber': tr('Barber shops'),
      'beauty_parlour': tr('Beauty parlours'),
      'car_service': tr('Car service'),
      'bike_service': tr('Bike service'),
      'vehicle_wash': tr('Wash'),
      'tyres': tr('Tyres'),
      'astrologer': tr('Astrologers'),
      // Home services (visit_logic.dart) share the same tabs.
      'ac_service': 'AC service',
      'plumber': tr('Plumbers'),
      'ro_service': 'RO service',
      'tank_cleaning': tr('Tank cleaning'),
      'deep_cleaning': tr('Deep cleaning'),
      'tuition': tr('Tuition'),
      'abacus': tr('Abacus'),
      'spoken_english': tr('Spoken English'),
      'bharatanatyam': tr('Bharatanatyam'),
      'carnatic_music': tr('Carnatic music'),
      'silambam': tr('Silambam'),
      'vehicle_battery': tr('Batteries'),
      // Wedding services, licensed trades and health care
      'caterer': tr('Caterers'),
      'flower_decoration': tr('Flowers'),
      'decorator': tr('Stage decoration'),
      'photographer': tr('Photo and video'),
      'nadaswaram': tr('Nadaswaram'),
      'pandal': tr('Pandal'),
      'sound_light': tr('Sound and lights'),
      'invitation_print': tr('Invitations'),
      'priest': tr('Priests'),
      'bridal_makeup': tr('Bridal makeup'),
      'mehendi': tr('Mehendi'),
      'return_gifts': tr('Return gifts'),
      'sweets_bulk': tr('Sweets'),
      'electrician': tr('Electricians'),
      'pest_control': tr('Pest control'),
      'clinic': tr('Doctors'),
      'dentist': tr('Dentists'),
      'lab_test': tr('Lab tests'),
      'siddha': tr('Siddha'),
      'physiotherapy': tr('Physiotherapy'),
      // Second batch of kinds
      'carpenter': tr('Carpenters'),
      'fridge_repair': tr('Fridge repair'),
      'washing_machine': tr('Washing machines'),
      'tv_repair': 'TV repair',
      'inverter_service': tr('Inverters'),
      'gas_stove_repair': tr('Gas stoves'),
      'motor_pump_repair': tr('Motor pumps'),
      'locksmith': tr('Locksmiths'),
      'mobile_repair': tr('Mobile repair'),
      'laptop_repair': tr('Laptop repair'),
      'painter': tr('Painters'),
      'mason': tr('Masons'),
      'waterproofing': tr('Waterproofing'),
      'welding': tr('Welding'),
      'cctv': 'CCTV',
      'solar': tr('Solar'),
      'borewell_drilling': tr('Borewells'),
      'sofa_cleaning': tr('Sofa cleaning'),
      'termite_control': tr('Termites'),
      'laundry': tr('Laundry'),
      'towing': tr('Towing'),
      'wheel_alignment': tr('Wheel alignment'),
      'car_ac': tr('Car AC'),
      'puc_test': 'PUC test',
      'auto_service': tr('Auto service'),
      'spa': tr('Spa'),
      'eye_clinic': tr('Eye clinics'),
      'vet_clinic': tr('Vets'),
      'pet_grooming': tr('Grooming'),
      'tailor': tr('Tailors'),
      'esevai': tr('e-Sevai'),
      'accountant': tr('Tax and accounts'),
      'packers_movers': tr('Packers and movers'),
      'interior_designer': tr('Interiors'),
      'wedding_planner': tr('Planners'),
      'band': tr('Bands'),
      'anchor': tr('Anchors'),
      'cake_order': tr('Cakes'),
      'fitness_gym': tr('Gyms'),
      'yoga_class': tr('Yoga'),
      'martial_arts': tr('Karate'),
      'dance_class': tr('Dance'),
      'music_lessons': tr('Instruments'),
      'drawing_class': tr('Drawing'),
      'chess_class': tr('Chess'),
      'computer_course': tr('Computers'),
      'exam_coaching': tr('Exam coaching'),
      'driving_school': tr('Driving'),
    }[key] ??
    key;

/// A plain icon for a kind with no photo yet.
IconData appointmentIcon(String kind) => switch (kind) {
  'car_service' => Icons.directions_car_outlined,
  'bike_service' => Icons.two_wheeler_rounded,
  'vehicle_wash' => Icons.local_car_wash_outlined,
  'tyres' => Icons.tire_repair_outlined,
  'astrologer' => Icons.auto_awesome_outlined,
  'beauty_parlour' => Icons.face_retouching_natural_outlined,
  'mobile_repair' => Icons.phone_android_rounded,
  'laptop_repair' => Icons.laptop_rounded,
  'wheel_alignment' => Icons.album_outlined,
  'car_ac' => Icons.ac_unit_outlined,
  'puc_test' => Icons.eco_outlined,
  'auto_service' => Icons.electric_rickshaw_outlined,
  'spa' => Icons.spa_outlined,
  'eye_clinic' => Icons.visibility_outlined,
  'vet_clinic' => Icons.pets_rounded,
  'pet_grooming' => Icons.cruelty_free_outlined,
  'tailor' => Icons.checkroom_rounded,
  'esevai' => Icons.description_outlined,
  'accountant' => Icons.receipt_long_outlined,
  _ => Icons.content_cut_rounded,
};

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// "30 min", "1 h", "1 h 30 min".
String durationWord(Object? minutes) {
  final m = _int(minutes);
  if (m < 60) return '$m min';
  final rest = m % 60;
  return rest == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h $rest min';
}

/// "From ₹60" on a card, from the cheapest service.
String? appointmentFromPrice(Object? price) {
  final p = num.tryParse('${price ?? ''}');
  return p == null ? null : (p == 0 ? tr('Free') : trf('From {0}', [rupees(p)]));
}

/// The shown services on the menu.
List<Map<String, dynamic>> menuOf(Object? appointment) {
  final menu = appointment is Map ? appointment['menu'] : null;
  return [
    for (final m in (menu is List ? menu : []))
      if (m is Map && m['active'] != false) Map<String, dynamic>.from(m),
  ];
}

/// The weekdays a business is closed, Sunday = 0 as the server counts.
Set<int> closedDaysOf(Object? hours) => {
  for (final d in (hours is Map && hours['closed_days'] is List ? hours['closed_days'] as List : []))
    if (d is num) d.toInt(),
};

bool closedOn(DateTime day, Set<int> closed) => closed.contains(day.weekday % 7);

List<String> get _dayNames => [tr('Sundays'), tr('Mondays'), tr('Tuesdays'), tr('Wednesdays'), tr('Thursdays'), tr('Fridays'), tr('Saturdays')];

/// The business's hours today, for a card or the page: "Open now · till 9 PM", "Opens 9 AM",
/// "Closed for today", "Closed today · shut on Tuesdays".
String hoursToday(Object? hours, {DateTime? now}) {
  if (hours is! Map) return '';
  final n = now ?? DateTime.now();
  final closed = closedDaysOf(hours);
  if (closedOn(n, closed)) return trf('Closed today · shut on {0}', [[for (final d in closed.toList()..sort()) _dayNames[d]].join(', ')]);
  int at(Object? hhmm) {
    final p = '${hhmm ?? ''}'.split(':');
    return p.length < 2 ? -1 : (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
  }

  final open = at(hours['open_time']), close = at(hours['close_time']);
  if (open < 0 || close < 0) return '';
  final minute = n.hour * 60 + n.minute;
  if (minute < open) return trf('Opens {0} today', [clock(hours['open_time'])]);
  if (minute < close) return trf('Open now · till {0}', [clock(hours['close_time'])]);
  return tr('Closed for today');
}

/// "9 AM – 9 PM · shut on Tuesdays", for the page.
String hoursLine(Object? hours) {
  if (hours is! Map) return '';
  final closed = closedDaysOf(hours);
  return [
    '${clock(hours['open_time'])} – ${clock(hours['close_time'])}',
    if (closed.isNotEmpty) trf('shut on {0}', [[for (final d in closed.toList()..sort()) _dayNames[d]].join(', ')]),
  ].join(' · ');
}

/// The days a customer can pick from: today and the next [daysAhead], each with whether the
/// business is shut that weekday.
List<({DateTime day, bool closed})> bookingDays(Set<int> closed, {DateTime? now, int days = 14}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  return [
    for (var i = 0; i < days; i++)
      (day: DateTime(today.year, today.month, today.day + i), closed: closedOn(DateTime(today.year, today.month, today.day + i), closed)),
  ];
}

/// The first day open for bookings, from today.
DateTime firstOpenDay(Set<int> closed, {DateTime? now}) =>
    bookingDays(closed, now: now, days: 8).firstWhere((d) => !d.closed, orElse: () => bookingDays(closed, now: now).first).day;

/// The chosen services, in menu order: their minutes and total.
({List<Map<String, dynamic>> items, int minutes, num total}) picked(List<Map<String, dynamic>> menu, Iterable<int> ids) {
  final items = [
    for (final m in menu)
      if (ids.contains(_int(m['id']))) m,
  ];
  return (
    items: items,
    minutes: items.fold<int>(0, (s, m) => s + _int(m['minutes'])),
    total: items.fold<num>(0, (s, m) => s + (num.tryParse('${m['price'] ?? 0}') ?? 0)),
  );
}

/// The free start times from GET /places/:id/slots.
List<String> freeTimes(Object? reply) {
  final times = reply is Map ? reply['times'] : null;
  return [
    for (final t in (times is List ? times : const []))
      if (t is Map && t['free'] == true) '${t['time']}',
  ];
}

/// Free times by part of the day, keeping only parts that have some.
List<(String, List<String>)> timeGroups(List<String> times) {
  int hour(String t) => int.tryParse(t.split(':').first) ?? 0;
  final parts = [
    (
      tr('Morning'),
      [
        for (final t in times)
          if (hour(t) < 12) t,
      ],
    ),
    (
      tr('Afternoon'),
      [
        for (final t in times)
          if (hour(t) >= 12 && hour(t) < 17) t,
      ],
    ),
    (
      tr('Evening'),
      [
        for (final t in times)
          if (hour(t) >= 17) t,
      ],
    ),
  ];
  return [
    for (final p in parts)
      if (p.$2.isNotEmpty) p,
  ];
}

/// Every start time of GET /places/:id/slots, free or already taken.
List<({String time, bool free})> slotTimes(Object? reply) {
  final times = reply is Map ? reply['times'] : null;
  return [
    for (final t in (times is List ? times : const []))
      if (t is Map && t['time'] != null) (time: '${t['time']}', free: t['free'] == true),
  ];
}

typedef SlotHour = ({int hour, List<({String time, bool free})> times, int free});

/// All times grouped by hour (taken ones too, shown greyed): one row of hours, then that hour's
/// quarter-hours, so a whole day of 15-minute times fits in two short rows.
List<SlotHour> slotHours(Object? reply) {
  final byHour = <int, List<({String time, bool free})>>{};
  for (final t in slotTimes(reply)) {
    final h = int.tryParse(t.time.split(':').first);
    if (h != null) (byHour[h] ??= []).add(t);
  }
  final hours = byHour.keys.toList()..sort();
  return [
    for (final h in hours) (hour: h, times: byHour[h]!, free: byHour[h]!.where((t) => t.free).length),
  ];
}

/// The hour to open: the one holding the chosen time, else the first with a free time.
int openHour(List<SlotHour> hours, String? chosen) {
  final held = hours.indexWhere((h) => h.times.any((t) => t.time == chosen));
  if (held >= 0) return held;
  final free = hours.indexWhere((h) => h.free > 0);
  return free >= 0 ? free : 0;
}

/// Why a day shows no times, for the customer; null when it has some free.
String? noTimesReason(Object? reply) {
  if (reply is! Map) return null;
  final why = switch ('${reply['closed']}') {
    'closed' => tr('Closed on this day of the week. Pick another day.'),
    'not_taking' => tr('Not taking bookings on this date. Pick another day.'),
    'too_late' => tr('No time left today. Try tomorrow.'),
    'too_long' => tr('These services together take longer than they are open. Choose fewer.'),
    _ => null,
  };
  if (why != null) return why;
  return freeTimes(reply).isEmpty ? tr('Fully booked on this day. Pick another day.') : null;
}

/// The body for POST /places/:id/appointments.
Map<String, dynamic> bookBody({required DateTime day, required String time, required List<int> serviceIds, String note = '', String? pickupAddress, bool dropBack = false, int? personId}) => {
  'date': '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}',
  'time': time,
  'service_ids': serviceIds,
  if (note.trim().isNotEmpty) 'note': note.trim(),
  if ((pickupAddress ?? '').trim().isNotEmpty) 'pickup': {'address': pickupAddress!.trim(), 'drop': dropBack},
  'person_id': ?personId,
};

// ── Vehicles left for the day ──────────────────────────────────────────────

/// A garage where the vehicle is dropped off and collected later (bike, car, auto, car AC).
bool isDropOff(Map? appointment) => appointment?['dropoff'] == true;

/// Whether the garage says it picks vehicles up and drops them back.
bool offersPickup(Map? appointment) => isDropOff(appointment) && appointment?['pickup'] == true;

/// The clock the work should be done by, from a drop-off time and its minutes: "12:30 PM".
String readyAbout(String hhmm, int minutes) {
  final p = hhmm.split(':');
  final m = (int.tryParse(p.first) ?? 0) * 60 + (p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0) + minutes;
  return clock('${(m ~/ 60) % 24}:${(m % 60).toString().padLeft(2, '0')}');
}

/// "Ready by 5:30 PM" once the garage has said, else "Ready by about 12:30 PM"; with the day when it is not the drop-off day.
String readyLine(Map a, {DateTime? now}) {
  final start = _at(a['start']), ready = _at(a['ready_by']);
  if (ready == null) return '';
  final sameDay = start != null && start.year == ready.year && start.month == ready.month && start.day == ready.day;
  final when = sameDay ? clock(ready) : '${trDay(ready, now: now)}, ${clock(ready)}';
  return trf(a['ready_set'] == true ? 'Ready by {0}' : 'Ready by about {0}', [when]);
}

DateTime? _at(Object? v) => DateTime.tryParse('${v ?? ''}'.replaceFirst(' ', 'T'));

/// Where an appointment stands, in a word, for its card and page.
String appointmentState(Map a, {DateTime? now}) {
  final n = now ?? DateTime.now();
  if (a['status'] == 'cancelled') return tr('Cancelled');
  return switch ('${a['attendance']}') {
    'done' => tr('Done'),
    'no_show' => tr('Missed'),
    'arrived' => a['dropoff'] == true ? tr('Dropped off') : tr('Checked in'),
    'ready' => tr('Ready to collect'),
    _ => (_at(a['end'])?.isBefore(n) ?? false) ? tr('Past') : tr('Booked'),
  };
}

/// "Wed 6 Jan · 10–10:45 AM".
String appointmentWhen(Map a, {DateTime? now}) {
  final start = _at(a['start']), end = _at(a['end']);
  if (start == null) return '';
  if (a['token'] is Map) return '${trDay(start, now: now)} · ${trf('Token {0}', ['${(a['token'] as Map)['no']}'])} · ${trf('about {0}', [clock(start)])}';
  if (a['dropoff'] == true) return '${trDay(start, now: now)} · ${trf('drop off {0}', [clock(start)])}';
  return '${trDay(start, now: now)} · ${end == null ? clock(start) : clockRange(start, end)}';
}

/// "Haircut, Shave · ₹210 · pay at the shop".
String appointmentLine(Map a) => [
  if ('${a['services'] ?? ''}'.isNotEmpty) '${a['services']}',
  if (a['total'] != null) rupees(a['total']),
  if (a['status'] == 'confirmed') tr('pay at the shop'),
].join(' · ');

/// A booking row of GET /bookings that is an appointment, shaped like GET /appointments/mine.
Map<String, dynamic> appointmentFromBooking(Map b) => {
  'id': b['id'],
  'place': b['court_name'],
  'start': b['start_time'],
  'end': b['end_time'],
  'services': b['event_type'],
  'total': num.tryParse('${b['total_price'] ?? ''}'),
  'status': b['status'],
  'attendance': b['attendance'],
};

bool isAppointmentRow(Map b) => b['type'] == 'appointment';

// ── Clinics that give tokens ───────────────────────────────────────────────

/// Tokens open this many days ahead (ClinicToken::AHEAD_DAYS on the server).
const tokenDaysAhead = 7;

/// A clinic that sees patients by token number in sessions, not at exact times.
bool isTokenClinic(Map? appointment) => appointment?['tokens'] is Map;

/// The sessions of GET /places/:id/tokens.
List<Map<String, dynamic>> tokenSessions(Object? reply) => [
  if (reply is Map && reply['sessions'] is List)
    for (final s in reply['sessions'] as List)
      if (s is Map) Map<String, dynamic>.from(s),
];

/// Under a session: "Next: token 13 · about 11 AM · 17 left", or why none can be taken.
String tokenSessionLine(Map s) => switch ('${s['state']}') {
  'full' => tr('All tokens taken'),
  'over' => tr('Over for today'),
  'closed' => tr('Closed on this day'),
  'not_taking' => tr('Not taking bookings on this date'),
  _ => trf('Next: token {0} · about {1} · {2} left', ['${s['next_token']}', _at(s['next_time']) == null ? '' : clock(_at(s['next_time'])!), '${s['left']}']),
};

/// The body for POST /places/:id/tokens.
Map<String, dynamic> tokenBody({required DateTime day, required int session, List<int> serviceIds = const [], String note = ''}) => {
  'date': '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}',
  'session': session,
  if (serviceIds.isNotEmpty) 'service_ids': serviceIds,
  if (note.trim().isNotEmpty) 'note': note.trim(),
};

/// On a token's ticket: who is in now. "Not started yet", "Now serving token 7 · 5 ahead of you", "Your turn".
String tokenQueueLine(Map token) {
  final no = (token['no'] as num?)?.toInt() ?? 0;
  final serving = (token['serving'] as num?)?.toInt() ?? 0;
  if (serving <= 0) return tr('Not started yet');
  if (serving == no) return tr('Your turn now');
  if (serving > no) return trf('Now serving token {0}', ['$serving']);
  final ahead = (token['ahead'] as num?)?.toInt() ?? 0;
  return '${trf('Now serving token {0}', ['$serving'])} · ${ahead == 0 ? tr('you are next') : trf('{0} ahead of you', ['$ahead'])}';
}

// ── Picking a person ───────────────────────────────────────────────────────

/// The people a business lists for customers to pick: [{id, name}].
List<Map<String, dynamic>> peopleOf(Map? appointment) => [
  if (appointment?['people'] is List)
    for (final p in appointment!['people'] as List)
      if (p is Map && p['id'] is num) Map<String, dynamic>.from(p),
];

/// "with Ravi", or "with anyone free" when the customer did not mind.
String withWhom(List<Map<String, dynamic>> people, int? personId) {
  final p = people.where((x) => x['id'] == personId).firstOrNull;
  return p == null ? tr('with anyone free') : trf('with {0}', ['${p['name']}']);
}

// ── Getting ready (lab tests, clinics) ─────────────────────────────────────

/// How to get ready for the services, once each ("12 hours fasting. Water is fine.").
List<String> prepNotes(Iterable items) => [
  ...{
    for (final m in items)
      if (m is Map && '${m['prep'] ?? ''}'.trim().isNotEmpty) '${m['prep']}'.trim(),
  },
];

/// "Book by 10:30 AM" for a fasting test, from the slots' latest start; null when any time is fine.
String? bookByLine(Object? slots) {
  final t = slots is Map ? slots['latest_start'] : null;
  if (t is! String || !t.contains(':')) return null;
  final p = t.split(':');
  return trf('These services start by {0}.', [clock(DateTime(2000, 1, 1, int.parse(p[0]), int.parse(p[1])))]);
}


// Book again: the last visit's services travel in the link (?again=3,7), so the place page opens
// with them chosen and only a time is left to tap.

/// The place page link for Book again: the same services or jobs as [booking], when it lists them.
String bookAgainLink(Map booking) {
  final ids = [
    for (final item in (booking['items'] is List ? booking['items'] as List : const []))
      if (item is Map && item['id'] is num) (item['id'] as num).toInt(),
  ];
  final path = '/places/${booking['place_id']}';
  return ids.isEmpty ? path : '$path?again=${ids.join(',')}';
}

/// The ids a Book again link carries; junk is dropped.
/// A confirm link from an AI assistant (backend McpServer::linkQuery): ?s=1,2&day=&at=&fn=&meals=&guests=&until=.
/// The booking assistant's reply shape ({prefill, missing}) to fill the page in, {expired: true} once
/// `until` (unix seconds) has passed, or null when the page was not opened from such a link. Same as the website.
Map<String, dynamic>? linkFill(Map<String, String> q, DateTime now) {
  final until = int.tryParse(q['until'] ?? '');
  final day = q['day'] ?? '';
  if (day.isEmpty || until == null) return null;
  if (until * 1000 < now.millisecondsSinceEpoch) return {'expired': true};
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) return null;
  final prefill = <String, dynamic>{'date': day};
  final services = againIds(q['s']);
  if (services.isNotEmpty) prefill['services'] = services;
  final at = q['at'] ?? '';
  if (RegExp(r'^\d{2}:\d{2}$').hasMatch(at) || at == 'urgent') prefill['time'] = at;
  final fn = q['fn'] ?? '';
  if (fn.isNotEmpty) prefill['function'] = fn.length > 40 ? fn.substring(0, 40) : fn;
  final meals = (q['meals'] ?? '').split(',').where(const {'breakfast', 'lunch', 'dinner'}.contains).toList();
  if (meals.isNotEmpty) prefill['meals'] = meals;
  final guests = int.tryParse(q['guests'] ?? '');
  if (guests != null && guests > 0 && guests <= 20000) prefill['guests'] = guests;
  return {'prefill': prefill, 'missing': const <String>[]};
}

List<int> againIds(String? raw) => [
      for (final part in (raw ?? '').split(','))
        if (int.tryParse(part.trim()) case final id? when id > 0) id,
    ];

/// What is already chosen when the place page opens: the Book again services still on the menu
/// (at most [max]), else the only item when the menu has just one.
List<int> startPicks(List<Map<String, dynamic>> menu, List<int> again, int max) {
  final onMenu = {for (final m in menu) if (m['id'] is num) (m['id'] as num).toInt()};
  final kept = <int>[];
  for (final id in again) {
    if (onMenu.contains(id) && !kept.contains(id) && kept.length < max) kept.add(id);
  }
  if (kept.isNotEmpty) return kept;
  return menu.length == 1 && onMenu.isNotEmpty ? [onMenu.first] : [];
}
