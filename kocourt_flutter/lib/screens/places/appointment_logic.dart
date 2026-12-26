// Appointments (salons, garages, washes, astrologers): what the customer sees and sends.
// Plain logic, no widgets, so it is unit-tested. See docs/services/APPOINTMENTS.md.

import 'package:flutter/material.dart' show IconData, Icons;
import 'package:kocourt_shared/kocourt_shared.dart' show rupees, clock, clockRange, friendlyDay;

/// Appointment kinds. Must match the appointment kinds in backend/src/BusinessCategory.php.
/// The server lists a clinic or dentist only once its registration is checked.
const appointmentKinds = [
  'salon', 'barber', 'beauty_parlour', 'car_service', 'bike_service', 'vehicle_wash', 'tyres', 'astrologer',
  'clinic', 'dentist', 'lab_test', 'siddha', 'physiotherapy', //
  'mobile_repair', 'laptop_repair', 'wheel_alignment', 'car_ac', 'puc_test', 'auto_service', 'spa', 'eye_clinic', 'vet_clinic', 'pet_grooming', 'tailor', 'esevai', 'accountant',
];

bool isAppointmentBusiness(Object? category) => appointmentKinds.contains('$category');

/// The most services in one booking, and how far ahead a customer can book (as the server).
const maxServices = 5;
const daysAhead = 30;

/// The bookable appointment kinds in GET /places/categories.
List<Map<String, dynamic>> appointmentKindsOf(Object? reply) {
  final list = reply is Map ? reply['categories'] : null;
  return [
    for (final c in (list is List ? list : const []))
      if (c is Map && c['model'] == 'appointment' && c['bookable'] == true) Map<String, dynamic>.from(c),
  ];
}

/// Short tab words for the kinds, before the server's labels arrive.
String appointmentTab(String key) =>
    const {
      'salon': 'Salons',
      'barber': 'Barber shops',
      'beauty_parlour': 'Beauty parlours',
      'car_service': 'Car service',
      'bike_service': 'Bike service',
      'vehicle_wash': 'Wash',
      'tyres': 'Tyres',
      'astrologer': 'Astrologers',
      // Home services (visit_logic.dart) share the same tabs.
      'ac_service': 'AC service',
      'plumber': 'Plumbers',
      'ro_service': 'RO service',
      'tank_cleaning': 'Tank cleaning',
      'deep_cleaning': 'Deep cleaning',
      'tuition': 'Tuition',
      'abacus': 'Abacus',
      'spoken_english': 'Spoken English',
      'bharatanatyam': 'Bharatanatyam',
      'carnatic_music': 'Carnatic music',
      'silambam': 'Silambam',
      'vehicle_battery': 'Batteries',
      // Wedding services, licensed trades and health care
      'caterer': 'Caterers',
      'flower_decoration': 'Flowers',
      'decorator': 'Stage decoration',
      'photographer': 'Photo and video',
      'nadaswaram': 'Nadaswaram',
      'pandal': 'Pandal',
      'sound_light': 'Sound and lights',
      'invitation_print': 'Invitations',
      'priest': 'Priests',
      'bridal_makeup': 'Bridal makeup',
      'mehendi': 'Mehendi',
      'return_gifts': 'Return gifts',
      'sweets_bulk': 'Sweets',
      'electrician': 'Electricians',
      'pest_control': 'Pest control',
      'clinic': 'Doctors',
      'dentist': 'Dentists',
      'lab_test': 'Lab tests',
      'siddha': 'Siddha',
      'physiotherapy': 'Physiotherapy',
      // Second batch of kinds
      'carpenter': 'Carpenters',
      'fridge_repair': 'Fridge repair',
      'washing_machine': 'Washing machines',
      'tv_repair': 'TV repair',
      'inverter_service': 'Inverters',
      'gas_stove_repair': 'Gas stoves',
      'motor_pump_repair': 'Motor pumps',
      'locksmith': 'Locksmiths',
      'mobile_repair': 'Mobile repair',
      'laptop_repair': 'Laptop repair',
      'painter': 'Painters',
      'mason': 'Masons',
      'waterproofing': 'Waterproofing',
      'welding': 'Welding',
      'cctv': 'CCTV',
      'solar': 'Solar',
      'borewell_drilling': 'Borewells',
      'sofa_cleaning': 'Sofa cleaning',
      'termite_control': 'Termites',
      'laundry': 'Laundry',
      'towing': 'Towing',
      'wheel_alignment': 'Wheel alignment',
      'car_ac': 'Car AC',
      'puc_test': 'PUC test',
      'auto_service': 'Auto service',
      'spa': 'Spa',
      'eye_clinic': 'Eye clinics',
      'vet_clinic': 'Vets',
      'pet_grooming': 'Grooming',
      'tailor': 'Tailors',
      'esevai': 'e-Sevai',
      'accountant': 'Tax and accounts',
      'packers_movers': 'Packers and movers',
      'interior_designer': 'Interiors',
      'wedding_planner': 'Planners',
      'band': 'Bands',
      'anchor': 'Anchors',
      'cake_order': 'Cakes',
      'fitness_gym': 'Gyms',
      'yoga_class': 'Yoga',
      'martial_arts': 'Karate',
      'dance_class': 'Dance',
      'music_lessons': 'Instruments',
      'drawing_class': 'Drawing',
      'chess_class': 'Chess',
      'computer_course': 'Computers',
      'exam_coaching': 'Exam coaching',
      'driving_school': 'Driving',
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
  return p == null ? null : (p == 0 ? 'Free' : 'From ${rupees(p)}');
}

/// The shown services on the menu.
List<Map<String, dynamic>> menuOf(Object? appointment) {
  final menu = appointment is Map ? appointment['menu'] : null;
  return [
    for (final m in (menu is List ? menu : const []))
      if (m is Map && m['active'] != false) Map<String, dynamic>.from(m),
  ];
}

/// The weekdays a business is closed, Sunday = 0 as the server counts.
Set<int> closedDaysOf(Object? hours) => {
  for (final d in (hours is Map && hours['closed_days'] is List ? hours['closed_days'] as List : const []))
    if (d is num) d.toInt(),
};

bool closedOn(DateTime day, Set<int> closed) => closed.contains(day.weekday % 7);

const _dayNames = ['Sundays', 'Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays'];

/// The business's hours today, for a card or the page: "Open now · till 9 PM", "Opens 9 AM",
/// "Closed for today", "Closed today · shut on Tuesdays".
String hoursToday(Object? hours, {DateTime? now}) {
  if (hours is! Map) return '';
  final n = now ?? DateTime.now();
  final closed = closedDaysOf(hours);
  if (closedOn(n, closed)) return 'Closed today · shut on ${[for (final d in closed.toList()..sort()) _dayNames[d]].join(', ')}';
  int at(Object? hhmm) {
    final p = '${hhmm ?? ''}'.split(':');
    return p.length < 2 ? -1 : (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
  }

  final open = at(hours['open_time']), close = at(hours['close_time']);
  if (open < 0 || close < 0) return '';
  final minute = n.hour * 60 + n.minute;
  if (minute < open) return 'Opens ${clock(hours['open_time'])} today';
  if (minute < close) return 'Open now · till ${clock(hours['close_time'])}';
  return 'Closed for today';
}

/// "9 AM – 9 PM · shut on Tuesdays", for the page.
String hoursLine(Object? hours) {
  if (hours is! Map) return '';
  final closed = closedDaysOf(hours);
  return [
    '${clock(hours['open_time'])} – ${clock(hours['close_time'])}',
    if (closed.isNotEmpty) 'shut on ${[for (final d in closed.toList()..sort()) _dayNames[d]].join(', ')}',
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

/// Why a day shows no times, for the customer; null when it has some free.
String? noTimesReason(Object? reply) {
  if (reply is! Map) return null;
  final why = switch ('${reply['closed']}') {
    'closed' => 'Closed on this day of the week. Pick another day.',
    'not_taking' => 'Not taking bookings on this date. Pick another day.',
    'too_late' => 'No time left today. Try tomorrow.',
    'too_long' => 'These services together take longer than they are open. Choose fewer.',
    _ => null,
  };
  if (why != null) return why;
  return freeTimes(reply).isEmpty ? 'Fully booked on this day. Pick another day.' : null;
}

/// The body for POST /places/:id/appointments.
Map<String, dynamic> bookBody({required DateTime day, required String time, required List<int> serviceIds, String note = ''}) => {
  'date': '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}',
  'time': time,
  'service_ids': serviceIds,
  if (note.trim().isNotEmpty) 'note': note.trim(),
};

DateTime? _at(Object? v) => DateTime.tryParse('${v ?? ''}'.replaceFirst(' ', 'T'));

/// Where an appointment stands, in a word, for its card and page.
String appointmentState(Map a, {DateTime? now}) {
  final n = now ?? DateTime.now();
  if (a['status'] == 'cancelled') return 'Cancelled';
  return switch ('${a['attendance']}') {
    'done' => 'Done',
    'no_show' => 'Missed',
    'arrived' => 'Checked in',
    _ => (_at(a['end'])?.isBefore(n) ?? false) ? 'Past' : 'Booked',
  };
}

/// "Wed 6 Jan · 10–10:45 AM".
String appointmentWhen(Map a, {DateTime? now}) {
  final start = _at(a['start']), end = _at(a['end']);
  if (start == null) return '';
  return '${friendlyDay(start, now: now)} · ${end == null ? clock(start) : clockRange(start, end)}';
}

/// "Haircut, Shave · ₹210 · pay at the shop".
String appointmentLine(Map a) => [
  if ('${a['services'] ?? ''}'.isNotEmpty) '${a['services']}',
  if (a['total'] != null) rupees(a['total']),
  if (a['status'] == 'confirmed') 'pay at the shop',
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
