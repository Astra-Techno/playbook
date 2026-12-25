// Visits (home services: AC service, plumbers, cleaning…): the owner's setup, menu and day.
// Plain logic, no widgets, so it is unit-tested. See docs/services/VISITS.md.

/// Visit kinds. Must match the visit kinds in backend/src/BusinessCategory.php. Electricians
/// and pest control are found by customers only once their licence is checked (licence_fields.dart).
const visitKinds = {'vehicle_battery', 'ac_service', 'plumber', 'ro_service', 'tank_cleaning', 'deep_cleaning', 'electrician', 'pest_control'};

bool isVisitBusiness(Object? category) => visitKinds.contains('$category');

/// The kinds of home service, from the setup reply: bookable ones only.
List<Map<String, dynamic>> visitCategories(Object? setup) {
  final list = setup is Map ? setup['categories'] : null;
  if (list is! List) return const [];
  return [
    for (final c in list)
      if (c is Map && c['model'] == 'visit' && c['bookable'] == true) Map<String, dynamic>.from(c),
  ];
}

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'.trim()));

/// The visit part of PUT /places/:id/setup: visits per window, hours, closed weekdays, distance.
Map<String, dynamic> visitSetupFields({
  required String perWindow,
  required String openTime,
  required String closeTime,
  required Set<int> closedDays,
  required String areaKm,
}) => {'per_window': _int(perWindow), 'open_time': openTime, 'close_time': closeTime, 'closed_days': (closedDays.toList()..sort()), 'area_km': _int(areaKm)};

/// Common jobs for a kind, to start a menu with one tap: name, minutes, price.
List<(String, int, int)> visitMenuSuggestions(String? kind) => switch (kind) {
  'ac_service' => const [
    ('AC service (split)', 60, 599),
    ('AC service (window)', 45, 499),
    ('Gas refill', 90, 2500),
    ('AC installation', 120, 1500),
    ('Not cooling: check', 30, 299),
  ],
  'plumber' => const [('Tap or leak repair', 30, 199), ('Blocked drain', 45, 349), ('Toilet repair', 45, 399), ('Water heater fitting', 60, 499)],
  'ro_service' => const [('RO service', 45, 399), ('Filter change', 30, 799), ('RO installation', 60, 499)],
  'tank_cleaning' => const [('Tank cleaning (up to 1000 L)', 90, 800), ('Sump cleaning', 120, 1200)],
  'deep_cleaning' => const [
    ('Kitchen deep cleaning', 180, 1999),
    ('Bathroom cleaning', 60, 499),
    ('Full home (2 BHK)', 360, 4999),
    ('Sofa cleaning (5 seats)', 90, 999),
  ],
  'vehicle_battery' => const [('Battery check', 15, 0), ('Battery fitting', 30, 150), ('Jump start', 20, 299)],
  'electrician' => const [
    ('Fan fitting', 30, 199),
    ('Switch or socket repair', 30, 149),
    ('Light fitting', 30, 149),
    ('Wiring check', 60, 399),
    ('Inverter fitting', 90, 599),
  ],
  'pest_control' => const [
    ('Cockroach treatment (2 BHK)', 60, 1199),
    ('Termite treatment', 180, 3999),
    ('Mosquito treatment', 60, 899),
    ('Bed bug treatment', 90, 1499),
  ],
  _ => const [],
};

/// The free arrival windows from GET /places/:id/windows: 'HH:MM' starts, with their end.
List<(String, String)> freeWindows(Object? reply) {
  final list = reply is Map ? reply['windows'] : null;
  if (list is! List) return const [];
  return [
    for (final w in list)
      if (w is Map && w['free'] == true) ('${w['from']}', '${w['to']}'),
  ];
}

/// Why a day has no windows for the business, in plain words; null when it has some.
String? noWindowsReason(Object? reply) => switch (reply is Map ? '${reply['closed']}' : '') {
  'closed' => 'You are closed on this day of the week.',
  'not_taking' => 'You stopped taking bookings on this date.',
  'too_late' => 'No window left today.',
  _ => null,
};

/// The body for a visit the business takes by phone, or the first thing wrong with it.
({Map<String, dynamic>? body, String? error}) phoneVisitBody({
  required String date,
  required String? window,
  required List<int> serviceIds,
  required String address,
  required String name,
  required String phone,
  required String note,
}) {
  if (serviceIds.isEmpty) return (body: null, error: 'Choose a job');
  if (window == null || window.isEmpty) return (body: null, error: 'Choose an arrival window');
  final a = address.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (a.length < 8) return (body: null, error: 'Enter the address: house, street and area');
  if (a.length > 200) return (body: null, error: 'Keep the address under 200 characters');
  final n = name.trim();
  if (n.length < 2) return (body: null, error: "Enter the customer's name");
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.isNotEmpty && digits.length != 10) return (body: null, error: 'The mobile number has 10 digits');
  if (note.trim().length > 300) return (body: null, error: 'Keep the note under 300 characters');
  return (
    body: {
      'date': date,
      'window': window,
      'service_ids': serviceIds,
      'address': a,
      'customer_name': n,
      if (digits.isNotEmpty) 'customer_phone': digits,
      if (note.trim().isNotEmpty) 'note': note.trim(),
    },
    error: null,
  );
}

/// What a visit's mark says; also the button for giving it.
String visitMarkWord(Object? attendance) => switch ('$attendance') {
  'on_the_way' => 'On the way',
  'done' => 'Done',
  'no_access' => 'No one home',
  _ => '',
};

/// Which marks the business can give now: on the way and done from two hours before the
/// window, no one home once it has started. Nothing after done or no one home but done.
List<String> visitMarksNow(Map v, DateTime now) {
  if (v['status'] != 'confirmed') return const [];
  final start = DateTime.tryParse('${v['start'] ?? ''}'.replaceFirst(' ', 'T'));
  if (start == null) return const [];
  final current = '${v['attendance'] ?? ''}';
  final early = !start.subtract(const Duration(hours: 2)).isAfter(now);
  final finished = current == 'done' || current == 'no_access';
  return [
    if (early && !finished && current != 'on_the_way') 'on_the_way',
    if (early && current != 'done') 'done',
    if (!start.isAfter(now) && !finished) 'no_access',
  ];
}

/// A map link for the visit: the marked spot, or else a search for the address.
Uri visitMapLink(Map v) {
  final lat = v['lat'];
  final lng = v['lng'];
  final query = lat is num && lng is num ? '$lat,$lng' : '${v['address'] ?? ''}';
  return Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': query});
}
