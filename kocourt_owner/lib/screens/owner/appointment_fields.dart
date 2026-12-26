// Appointments (salons, garages…): the owner's setup, menu and day. Plain logic, no
// widgets, so it is unit-tested. See docs/services/APPOINTMENTS.md.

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
({Map<String, dynamic>? body, String? error}) menuItemBody({required String name, required String minutes, required String price, bool active = true}) {
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (n.length < 2 || n.length > 60) return (body: null, error: 'Name the service');
  final m = _int(minutes);
  if (m == null || m < 5 || m > 480 || m % 5 != 0) return (body: null, error: 'Say how long it takes: 5 minutes to 8 hours, in steps of 5');
  final p = num.tryParse(price.replaceAll(',', '').trim());
  if (p == null || p < 0 || p > 100000) return (body: null, error: 'Enter the price in rupees (0 for free)');
  return (body: {'name': n, 'minutes': m, 'price': p, 'active': active}, error: null);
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

/// What a visit's mark says.
String attendanceWord(Object? attendance) => switch ('$attendance') {
  'arrived' => 'Arrived',
  'done' => 'Done',
  'no_show' => 'No-show',
  _ => '',
};

/// Which marks the business can give now: arrived and done from an hour before, no-show once started.
List<String> marksNow(Map a, DateTime now) {
  if (a['status'] != 'confirmed') return const [];
  final start = DateTime.tryParse('${a['start'] ?? ''}'.replaceFirst(' ', 'T'));
  if (start == null) return const [];
  final current = '${a['attendance'] ?? ''}';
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
