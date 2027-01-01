// Appointments (salons, garages…): the owner's setup, menu and day. Plain logic, no
// widgets, so it is unit-tested. See docs/services/APPOINTMENTS.md.

import 'package:kocourt_shared/kocourt_shared.dart' show clock;

/// Appointment kinds customers can book now. Must match the appointment kinds without a
/// licence in backend/src/BusinessCategory.php; health care waits for a registration check.
const appointmentKinds = {
  'car_service', 'bike_service', 'vehicle_wash', 'tyres', 'salon', 'beauty_parlour', 'barber', 'astrologer',
  // Health care: found by customers only once its registration is checked (licence_fields.dart).
  'clinic', 'dentist', 'lab_test', 'siddha', 'physiotherapy', 'eye_clinic', 'vet_clinic',
  'mobile_repair', 'laptop_repair', 'wheel_alignment', 'car_ac', 'puc_test', 'auto_service', 'spa', 'pet_grooming', 'tailor', 'esevai', 'accountant',
};

bool isAppointmentBusiness(Object? category) => appointmentKinds.contains('$category');

/// Weekday names from Sunday (0), as the server counts them.
const weekdayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

/// The kinds of appointment business, from the setup reply: bookable ones only.
List<Map<String, dynamic>> appointmentCategories(Object? setup) {
  final list = setup is Map ? setup['categories'] : null;
  if (list is! List) return const [];
  return [
    for (final c in list)
      if (c is Map && c['model'] == 'appointment' && c['bookable'] == true) Map<String, dynamic>.from(c),
  ];
}

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'.trim()));

/// "30 min", "1 h", "1 h 30 min".
String durationWord(Object? minutes) {
  final m = _int(minutes) ?? 0;
  if (m < 60) return '$m min';
  final h = m ~/ 60;
  final rest = m % 60;
  return rest == 0 ? '$h h' : '$h h $rest min';
}

/// The appointment part of PUT /places/:id/setup: customers at once, hours, closed weekdays.
Map<String, dynamic> appointmentSetupFields({required String atOnce, required String openTime, required String closeTime, required Set<int> closedDays}) => {
  'at_once': _int(atOnce),
  'open_time': openTime,
  'close_time': closeTime,
  'closed_days': (closedDays.toList()..sort()),
};

/// The body for adding or changing a service on the menu, or the first thing wrong with it.
({Map<String, dynamic>? body, String? error}) menuItemBody({required String name, required String minutes, required String price, bool active = true, String? prep, String? latestStart}) {
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (n.length < 2 || n.length > 60) return (body: null, error: 'Name the service');
  final m = _int(minutes);
  if (m == null || m < 5 || m > 480 || m % 5 != 0) return (body: null, error: 'Say how long it takes: 5 minutes to 8 hours, in steps of 5');
  final p = num.tryParse(price.replaceAll(',', '').trim());
  if (p == null || p < 0 || p > 100000) return (body: null, error: 'Enter the price in rupees (0 for free)');
  final note = prep?.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (note != null && note.length > 200) return (body: null, error: 'Keep the preparation note under 200 letters');
  return (
    body: {
      'name': n,
      'minutes': m,
      'price': p,
      'active': active,
      // Only appointment services have these; a home visit's job leaves them out.
      'prep': ?note,
      if (prep != null) 'latest_start': latestStart ?? '',
    },
    error: null,
  );
}

/// Common services for a kind, to start a menu with one tap: name, minutes, price.
List<(String, int, int)> menuSuggestions(String? kind) => switch (kind) {
  'salon' || 'barber' => const [('Haircut', 30, 150), ('Shave', 15, 60), ('Beard trim', 15, 80), ('Hair colour', 60, 500), ('Head massage', 20, 100)],
  'beauty_parlour' => const [('Threading', 15, 50), ('Facial', 45, 400), ('Waxing', 30, 300), ('Hair spa', 60, 600), ('Bridal makeup trial', 90, 1500)],
  'car_service' => const [('General service', 180, 2500), ('Oil change', 45, 1200), ('Water wash', 30, 300), ('Wheel alignment', 30, 400)],
  'bike_service' => const [('General service', 90, 600), ('Oil change', 20, 350), ('Water wash', 20, 100), ('Brake check', 20, 150)],
  'vehicle_wash' => const [('Bike wash', 20, 100), ('Car wash', 30, 300), ('Car interior cleaning', 60, 800)],
  'tyres' => const [('Puncture repair', 20, 100), ('Tyre fitting', 30, 200), ('Wheel balancing', 30, 300)],
  'astrologer' => const [('Horoscope matching', 30, 300), ('Consultation', 30, 500)],
  'clinic' => const [('Consultation', 15, 300), ('Follow-up visit', 10, 150), ('Online consultation', 15, 250)],
  'dentist' => const [('Check-up', 20, 300), ('Cleaning and polishing', 45, 1000), ('Filling', 45, 1200), ('Tooth removal', 30, 1000)],
  'lab_test' => const [('Blood count (CBC)', 15, 300), ('Blood sugar', 10, 100), ('Thyroid profile', 15, 500), ('Home sample collection', 20, 100)],
  'siddha' => const [('Consultation', 20, 200), ('Varmam therapy', 45, 600), ('Oil massage', 60, 800)],
  'physiotherapy' => const [('Assessment', 30, 400), ('Therapy session', 45, 500), ('Home visit session', 60, 800)],
  'mobile_repair' => const [('Screen change', 60, 1500), ('Battery change', 30, 800), ('Charging port repair', 45, 500), ('Software update', 30, 300)],
  'laptop_repair' => const [('Laptop check', 30, 300), ('Windows installation', 60, 600), ('Keyboard change', 45, 1500), ('Cleaning and cooling', 60, 800)],
  'wheel_alignment' => const [('Wheel alignment', 30, 400), ('Wheel balancing', 30, 300), ('Tyre rotation', 20, 200)],
  'car_ac' => const [('Car AC check', 30, 300), ('Car AC gas refill', 60, 1800), ('Cooling coil cleaning', 90, 1500)],
  'puc_test' => const [('Bike PUC test', 10, 100), ('Car PUC test', 15, 150)],
  'auto_service' => const [('General service', 90, 800), ('Oil change', 20, 350), ('Brake check', 20, 150)],
  'spa' => const [('Full body massage', 60, 1500), ('Foot massage', 30, 500), ('Head massage', 20, 100)],
  'eye_clinic' => const [('Eye check-up', 20, 300), ('Spectacle fitting', 30, 0), ('Contact lens fitting', 30, 500)],
  'vet_clinic' => const [('Consultation', 15, 300), ('Vaccination', 15, 500), ('Deworming', 10, 200)],
  'pet_grooming' => const [('Bath and dry', 60, 600), ('Haircut and trim', 60, 900), ('Nail clipping', 15, 200)],
  'tailor' => const [('Blouse stitching', 30, 400), ('Shirt stitching', 20, 500), ('Churidar stitching', 30, 500), ('Alteration', 15, 100)],
  'esevai' => const [('Certificate application', 20, 60), ('Aadhaar update help', 20, 50), ('Form filling', 15, 30)],
  'accountant' => const [('Income tax return filing', 30, 1000), ('GST registration', 30, 1500), ('Consultation', 15, 300)],
  _ => const [],
};

/// The body for a booking the business takes by phone or for a walk-in, or what is wrong.
({Map<String, dynamic>? body, String? error}) phoneBookingBody({
  required String date,
  required String? time,
  required List<int> serviceIds,
  required String name,
  required String phone,
  required String note,
}) {
  if (serviceIds.isEmpty) return (body: null, error: 'Choose a service');
  if (time == null || time.isEmpty) return (body: null, error: 'Choose a time');
  final n = name.trim();
  if (n.length < 2) return (body: null, error: "Enter the customer's name");
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.isNotEmpty && digits.length != 10) return (body: null, error: 'The mobile number has 10 digits');
  if (note.trim().length > 300) return (body: null, error: 'Keep the note under 300 characters');
  return (
    body: {
      'date': date,
      'time': time,
      'service_ids': serviceIds,
      'customer_name': n,
      if (digits.isNotEmpty) 'customer_phone': digits,
      if (note.trim().isNotEmpty) 'note': note.trim(),
    },
    error: null,
  );
}

/// What a visit's mark says. A vehicle is dropped off, made ready, then collected.
String attendanceWord(Object? attendance, {bool dropOff = false}) => switch ('$attendance') {
  'arrived' => dropOff ? 'Dropped off' : 'Arrived',
  'ready' => 'Ready',
  'done' => dropOff ? 'Collected' : 'Done',
  'no_show' => 'No-show',
  _ => '',
};

/// A garage's booking: the vehicle is left for the day (bike, car, auto, car AC service).
bool isDropOffBooking(Map a) => a['dropoff'] == true;

/// "Ready by 5:30 PM", or "Ready by about 12:30 PM" until the business has said; with the day when later.
String readyByLine(Map a, {String Function(String) t = _same}) {
  final start = DateTime.tryParse('${a['start'] ?? ''}'.replaceFirst(' ', 'T'));
  final ready = DateTime.tryParse('${a['ready_by'] ?? ''}'.replaceFirst(' ', 'T'));
  if (ready == null) return '';
  final sameDay = start != null && start.year == ready.year && start.month == ready.month && start.day == ready.day;
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final when = sameDay ? clock(ready) : '${t(days[ready.weekday - 1])} ${ready.day}, ${clock(ready)}';
  return (a['ready_set'] == true ? t('Ready by {0}') : t('Ready by about {0}')).replaceAll('{0}', when);
}

String _same(String s) => s;

/// The ready-by to send for a clock the business picked: on the drop-off day, or the next day when
/// the clock is not after the drop-off ("2027-01-06 17:30").
String readyByValue(Object? start, int hour, int minute) {
  final s = DateTime.tryParse('$start'.replaceFirst(' ', 'T'));
  if (s == null) return '';
  var at = DateTime(s.year, s.month, s.day, hour, minute);
  if (!at.isAfter(s)) at = at.add(const Duration(days: 1));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${at.year}-${two(at.month)}-${two(at.day)} ${two(at.hour)}:${two(at.minute)}';
}

/// Which marks the business can give now: arrived and done from an hour before, no-show once started.
List<String> marksNow(Map a, DateTime now) {
  if (a['status'] != 'confirmed') return const [];
  final start = DateTime.tryParse('${a['start'] ?? ''}'.replaceFirst(' ', 'T'));
  if (start == null) return const [];
  final current = '${a['attendance'] ?? ''}';
  final onTheDay = !start.subtract(const Duration(hours: 1)).isAfter(now);
  if (isDropOffBooking(a)) {
    return [
      if (onTheDay && current != 'arrived' && current != 'ready' && current != 'done') 'arrived',
      if (onTheDay && current != 'ready' && current != 'done') 'ready',
      if (onTheDay && current != 'done') 'done',
      if (!start.isAfter(now) && current != 'no_show' && current != 'done' && current != 'arrived' && current != 'ready') 'no_show',
    ];
  }
  return [
    if (!start.subtract(const Duration(hours: 1)).isAfter(now) && current != 'arrived' && current != 'done') 'arrived',
    if (!start.subtract(const Duration(hours: 1)).isAfter(now) && current != 'done') 'done',
    if (!start.isAfter(now) && current != 'no_show' && current != 'done') 'no_show',
  ];
}

/// The free start times from GET /places/:id/slots.
List<String> freeTimes(Object? reply) {
  final times = reply is Map ? reply['times'] : null;
  if (times is! List) return const [];
  return [
    for (final t in times)
      if (t is Map && t['free'] == true) '${t['time']}',
  ];
}

/// Free times by part of the day, keeping only parts that have some.
List<(String, List<String>)> timeGroups(List<String> times) {
  int hour(String t) => int.tryParse(t.split(':').first) ?? 0;
  final parts = [
    (
      'Morning',
      [
        for (final t in times)
          if (hour(t) < 12) t,
      ],
    ),
    (
      'Afternoon',
      [
        for (final t in times)
          if (hour(t) >= 12 && hour(t) < 17) t,
      ],
    ),
    (
      'Evening',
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

/// Why a day has no times, in plain words; null when it has some.
String? noTimesReason(Object? reply) => switch (reply is Map ? '${reply['closed']}' : '') {
  'closed' => 'You are closed on this day of the week.',
  'not_taking' => 'You stopped taking bookings on this date.',
  'too_late' => 'No time left today for this.',
  'too_long' => 'This does not fit in your opening hours.',
  _ => null,
};

// ── Clinics that give tokens ───────────────────────────────────────────────

/// Kinds that can see patients by token number instead of exact times (ClinicToken::KINDS).
const tokenKinds = {'clinic', 'dentist', 'eye_clinic', 'siddha', 'vet_clinic'};

/// One token session as typed in Business setup.
typedef TokenSessionInput = ({String name, String start, String end, String limit});

/// The sessions a clinic starts with: a morning and an evening.
const defaultTokenSessions = <TokenSessionInput>[
  (name: 'Morning', start: '09:00', end: '13:00', limit: '30'),
  (name: 'Evening', start: '17:00', end: '21:00', limit: '30'),
];

/// The sessions stored for a clinic, as inputs for the form; the defaults when it has none.
List<TokenSessionInput> tokenSessionInputs(Object? tokens) {
  final list = tokens is Map && tokens['sessions'] is List ? tokens['sessions'] as List : const [];
  final out = <TokenSessionInput>[
    for (final s in list)
      if (s is Map) (name: '${s['name'] ?? ''}', start: '${s['start'] ?? ''}', end: '${s['end'] ?? ''}', limit: '${s['limit'] ?? ''}'),
  ];
  return out.isEmpty ? defaultTokenSessions : out;
}

int _mins(String hhmm) {
  final p = hhmm.split(':');
  return (int.tryParse(p.first) ?? 0) * 60 + (p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
}

/// The `tokens` part of PUT /places/:id/setup (null turns tokens off), or the first thing wrong.
({Map<String, dynamic>? body, String? error}) tokenSetupFields({required bool on, required String minutes, required List<TokenSessionInput> sessions}) {
  if (!on) return (body: null, error: null);
  final m = _int(minutes);
  if (m == null || m < 3 || m > 60) return (body: null, error: 'Minutes per patient: 3 to 60');
  if (sessions.isEmpty) return (body: null, error: 'Add at least one session');
  final out = <Map<String, dynamic>>[];
  for (final s in sessions) {
    final name = s.name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.length < 2 || name.length > 30) return (body: null, error: 'Name each session: Morning, Evening…');
    if (_mins(s.end) - _mins(s.start) < 30) return (body: null, error: '$name must be at least 30 minutes long');
    final limit = _int(s.limit);
    if (limit == null || limit < 1 || limit > 200) return (body: null, error: 'Tokens in $name: 1 to 200');
    out.add({'name': name, 'start': s.start, 'end': s.end, 'limit': limit});
  }
  out.sort((a, b) => '${a['start']}'.compareTo('${b['start']}'));
  for (var i = 1; i < out.length; i++) {
    if (_mins('${out[i]['start']}') < _mins('${out[i - 1]['end']}')) return (body: null, error: 'Sessions must not overlap');
  }
  return (body: {'minutes': m, 'sessions': out}, error: null);
}

/// A queue on the day screen: "Now serving 7 · 6 waiting", or "Not started · 12 tokens".
String queueLine(Map q, {String Function(String) t = _same}) {
  final serving = (q['serving'] as num?)?.toInt() ?? 0;
  final taken = (q['taken'] as num?)?.toInt() ?? 0;
  final top = ((q['next_token'] as num?)?.toInt() ?? 1) - 1;
  if (serving <= 0) return t('Not started · {0} tokens').replaceAll('{0}', '$taken');
  return t('Now serving {0} · {1} given').replaceAll('{0}', '$serving').replaceAll('{1}', '$top');
}

// ── People customers can pick, and a gap between customers ─────────────────

/// Minutes a business can keep free after each customer (AppointmentPeople::GAPS).
const gapChoices = [0, 5, 10, 15];

/// The people stored for a business, as {id, name}.
List<({int? id, String name})> peopleInputs(Object? people) => [
  if (people is List)
    for (final p in people)
      if (p is Map) (id: (p['id'] as num?)?.toInt(), name: '${p['name'] ?? ''}'),
];

/// The people part of PUT /places/:id/setup, or the first thing wrong with it.
({List<Map<String, dynamic>>? body, String? error}) peopleFields(List<({int? id, String name})> people) {
  final out = <Map<String, dynamic>>[];
  final seen = <String>{};
  for (final p in people) {
    final name = p.name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) continue;
    if (name.length < 2 || name.length > 40) return (body: null, error: 'Give each person a name (2 to 40 letters)');
    if (!seen.add(name.toLowerCase())) return (body: null, error: '$name is listed twice');
    out.add({if (p.id != null) 'id': p.id, 'name': name});
  }
  if (out.length > 10) return (body: null, error: 'Up to 10 people');
  return (body: out, error: null);
}

/// On the day's list: "with Ravi".
String? withPerson(Map a, {String Function(String) t = _same}) {
  final p = a['person'];
  return p is Map ? t('with {0}').replaceAll('{0}', '${p['name']}') : null;
}

