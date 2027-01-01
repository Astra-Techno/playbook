// Visits (home services: AC service, plumbers, cleaning…): the owner's setup, menu and day.
// Plain logic, no widgets, so it is unit-tested. See docs/services/VISITS.md.

/// Visit kinds. Must match the visit kinds in backend/src/BusinessCategory.php. Electricians
/// and pest control are found by customers only once their licence is checked (licence_fields.dart).
const visitKinds = {'vehicle_battery', 'ac_service', 'plumber', 'ro_service', 'tank_cleaning', 'deep_cleaning', 'electrician', 'pest_control', //
  'carpenter', 'fridge_repair', 'washing_machine', 'tv_repair', 'inverter_service', 'gas_stove_repair', 'motor_pump_repair', 'locksmith', 'sofa_cleaning', 'termite_control', 'laundry', 'towing',
};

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
  'carpenter' => const [('Door repair', 60, 299), ('Furniture repair', 60, 399), ('Lock fitting', 30, 199), ('Shelf fitting', 45, 299)],
  'fridge_repair' => const [('Not cooling: check', 30, 299), ('Fridge gas refill', 90, 1800), ('Thermostat change', 60, 799)],
  'washing_machine' => const [('Washing machine check', 30, 299), ('Drain or motor repair', 60, 899), ('Washing machine installation', 45, 399)],
  'tv_repair' => const [('TV check', 30, 299), ('Wall mounting', 45, 399), ('Set-top box setup', 30, 199)],
  'inverter_service' => const [('Inverter check', 30, 249), ('Battery water top-up', 20, 149), ('Inverter installation', 60, 599)],
  'gas_stove_repair' => const [('Burner cleaning', 30, 199), ('Gas stove repair', 45, 299), ('Gas pipe change', 20, 149)],
  'motor_pump_repair' => const [('Motor check', 30, 299), ('Motor rewinding', 120, 1500), ('Pump installation', 90, 799)],
  'locksmith' => const [('Door unlock', 30, 299), ('New key', 15, 99), ('Lock change', 30, 349)],
  'sofa_cleaning' => const [('Sofa cleaning (5 seats)', 90, 999), ('Carpet cleaning', 60, 699), ('Mattress cleaning', 45, 599)],
  'termite_control' => const [('Termite inspection', 30, 0), ('Termite treatment (2 BHK)', 180, 3999), ('Wood treatment', 60, 999)],
  'laundry' => const [('Wash and iron (per kg)', 15, 80), ('Ironing (per piece)', 10, 10), ('Dry cleaning (per piece)', 15, 150)],
  'towing' => const [('Jump start', 20, 299), ('Towing in town', 60, 1500), ('Flat tyre help', 30, 299)],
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

// ── Urgent visits today, and repeat visits ─────────────────────────────────

/// How soon an urgent visit can arrive, and the repeats a business can offer (VisitCare).
const urgentMinuteChoices = [60, 90, 120];
const repeatChoices = [3, 6];

/// The urgent and repeat part of the setup body, or the first thing wrong with it.
({Map<String, dynamic>? body, String? error}) visitCareFields({required bool urgentOn, required int minutes, required String fee, required Set<int> repeatMonths}) {
  num? charge;
  if (urgentOn) {
    charge = fee.trim().isEmpty ? 0 : num.tryParse(fee.replaceAll(',', '').trim());
    if (charge == null || charge < 0 || charge > 2000) return (body: null, error: 'The urgent charge is ₹0 to ₹2000');
  }
  return (
    body: {
      'urgent': urgentOn ? {'minutes': minutes, 'fee': charge} : null,
      'repeat_months': (repeatMonths.toList()..sort()),
    },
    error: null,
  );
}

/// On the day's list: "Urgent", "Every 3 months".
List<String> visitTags(Map v, {String Function(String) t = _same}) => [
  if (v['urgent'] == true) t('Urgent'),
  if (v['repeat_months'] is num) t('Every {0} months').replaceAll('{0}', '${v['repeat_months']}'),
];

String _same(String s) => s;

